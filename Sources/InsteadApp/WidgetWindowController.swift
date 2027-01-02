import AppKit
import SwiftUI

final class DesktopWidgetPanel: NSPanel {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }
}

@MainActor
final class WidgetWindowController: NSObject, NSWindowDelegate {
    let panel: DesktopWidgetPanel
    private var settingsWindow: NSWindow?
    private var updateWindow: NSWindow?

    private let state: AppState
    private let updater: UpdateManager
    private let statsStore: DismissStatsStore
    private let onDismissNudge: () -> Void

    private let desktopTopLeftKey = "Instead.desktopTopLeft"
    private let widgetWidth: CGFloat = 280

    /// Saved top-left anchor `(x, maxY)` in Cocoa screen coordinates so the widget grows downward from a fixed top edge.
    private var savedTopLeft: CGPoint?
    private var activeNudgeTargetFrame: CGRect?
    private var isCurrentlyElevated = false

    init(
        state: AppState,
        updater: UpdateManager,
        statsStore: DismissStatsStore,
        onDismissNudge: @escaping () -> Void
    ) {
        self.state = state
        self.updater = updater
        self.statsStore = statsStore
        self.onDismissNudge = onDismissNudge

        let initialTopLeft = Self.loadSavedPoint(key: desktopTopLeftKey) ?? Self.defaultTopLeft(width: widgetWidth)
        self.savedTopLeft = initialTopLeft

        let initialHeight = Self.computeHeight(for: state)
        let initialRect = NSRect(
            x: initialTopLeft.x,
            y: initialTopLeft.y - initialHeight,
            width: widgetWidth,
            height: initialHeight
        )

        let panel = DesktopWidgetPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // Native window shadow on a borderless transparent panel draws a 1px rectangular outline on macOS.
        panel.hasShadow = false
        panel.isMovableByWindowBackground = !state.lockPosition
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        self.panel = panel
        super.init()
        panel.delegate = self
        panel.onEscapePressed = { [weak self] in
            if self?.state.isNudging == true {
                self?.onDismissNudge()
            }
        }

        let rootView = WidgetView(
            state: state,
            onDismissNudge: onDismissNudge,
            onOpenSettings: { [weak self] in self?.openSettings() }
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.layer?.cornerRadius = 20
        hostingView.layer?.cornerCurve = .continuous
        hostingView.layer?.masksToBounds = true
        panel.contentView = hostingView

        applyDesktopMode()
    }

    func updateMovable() {
        panel.isMovableByWindowBackground = !state.lockPosition
    }

    func syncSize() {
        let targetFrame = currentTargetFrame()
        if panel.frame != targetFrame {
            panel.setFrame(targetFrame, display: true)
        }
    }

    func showInitial() {
        panel.setFrame(currentTargetFrame(), display: true)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func settleToDesktopIfIdle() {
        if state.isHiddenForFullscreen {
            isCurrentlyElevated = false
            panel.orderOut(nil)
            return
        }
        guard !state.isNudging else { return }
        if state.stickToDesktop {
            applyDesktopMode()
            panel.orderFront(nil)
        } else {
            panel.orderOut(nil)
        }
    }

    func updateMode(nudging: Bool, targetWindowFrame: CGRect? = nil) {
        if state.isHiddenForFullscreen {
            isCurrentlyElevated = false
            activeNudgeTargetFrame = nil
            panel.orderOut(nil)
            return
        }
        if nudging {
            activeNudgeTargetFrame = targetWindowFrame
            applyNudgeMode()
        } else {
            activeNudgeTargetFrame = nil
            if state.stickToDesktop {
                applyDesktopMode()
                panel.orderFront(nil)
            } else {
                isCurrentlyElevated = false
                panel.orderOut(nil)
            }
        }
    }

    func surfaceError() {
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.setFrame(currentTargetFrame(), display: true)
        panel.orderFrontRegardless()
    }

    func bringToFrontForEditing() {
        panel.setFrame(currentTargetFrame(), display: true)
        panel.level = .floating
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openSettings() {
        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = SettingsView(
            state: state,
            updater: updater,
            statsStore: statsStore,
            onResetPosition: { [weak self] in self?.resetDesktopPosition() },
            onOpenUpdateDialog: { [weak self] in self?.openUpdateDialog() }
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 490, height: 470),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = ""
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        let hostingView = NSHostingView(rootView: view)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        window.contentView = hostingView
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow = window
    }

    func openUpdateDialog() {
        if let updateWindow {
            updateWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = UpdateDialogView(
            updater: updater,
            onClose: { [weak self] in
                self?.updateWindow?.close()
            }
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 340),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = ""
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        let hostingView = NSHostingView(rootView: view)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        window.contentView = hostingView
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.updateWindow = window
    }

    func resetDesktopPosition() {
        let topLeft = Self.defaultTopLeft(width: widgetWidth)
        savedTopLeft = topLeft
        Self.savePoint(topLeft, key: desktopTopLeftKey)
        panel.setFrame(currentTargetFrame(), display: true)
    }

    private func applyDesktopMode() {
        isCurrentlyElevated = false
        let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.level = desktopLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.setFrame(currentTargetFrame(), display: true)
    }

    private func applyNudgeMode() {
        isCurrentlyElevated = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.setFrame(currentTargetFrame(), display: true)
        panel.orderFrontRegardless()
    }

    func windowDidMove(_ notification: Notification) {
        guard !state.lockPosition else { return }
        let topLeft = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
        savedTopLeft = topLeft
        Self.savePoint(topLeft, key: desktopTopLeftKey)
    }

    private func currentTargetFrame() -> NSRect {
        let height = Self.computeHeight(for: state)
        let candidateTopLeft = savedTopLeft ?? Self.defaultTopLeft(width: widgetWidth)
        let candidateFrame = NSRect(
            x: candidateTopLeft.x,
            y: candidateTopLeft.y - height,
            width: widgetWidth,
            height: height
        )

        // When nudging on a multi-monitor setup, appear on the monitor where the watched window is.
        if state.isNudging, let targetWindow = activeNudgeTargetFrame,
           let targetScreen = NSScreen.screens.first(where: { $0.frame.intersects(targetWindow) }) {
            if targetScreen.visibleFrame.intersects(candidateFrame) {
                return candidateFrame
            }
            let topLeft = Self.topLeft(on: targetScreen, width: widgetWidth)
            return NSRect(x: topLeft.x, y: topLeft.y - height, width: widgetWidth, height: height)
        }

        // If the saved position is on a disconnected monitor or off-screen, clamp onto an active screen.
        let isVisibleOnAnyScreen = NSScreen.screens.contains { screen in
            screen.visibleFrame.intersects(candidateFrame)
        }
        if isVisibleOnAnyScreen {
            return candidateFrame
        }

        let fallbackTopLeft = Self.defaultTopLeft(width: widgetWidth)
        return NSRect(
            x: fallbackTopLeft.x,
            y: fallbackTopLeft.y - height,
            width: widgetWidth,
            height: height
        )
    }

    private static func computeHeight(for state: AppState) -> CGFloat {
        let rowCount = max(1, state.notes.count + (state.canAddNote ? 1 : 0))
        let rowsHeight = CGFloat(rowCount) * 22 + CGFloat(max(0, rowCount - 1)) * 4
        let verticalPadding: CGFloat = 28
        let dismissHeight: CGFloat = state.isNudging ? 26 : 0
        let errorHeight: CGFloat = state.lastBrowserError != nil ? 62 : 0
        return max(56, verticalPadding + rowsHeight + dismissHeight + errorHeight)
    }

    private static func defaultTopLeft(width: CGFloat) -> CGPoint {
        let mouse = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let activeScreen else {
            return CGPoint(x: 1200 - width - 28, y: 800 - 28)
        }
        return topLeft(on: activeScreen, width: width)
    }

    private static func topLeft(on screen: NSScreen, width: CGFloat) -> CGPoint {
        let visible = screen.visibleFrame
        return CGPoint(
            x: visible.maxX - width - 28,
            y: visible.maxY - 28
        )
    }

    private static func savePoint(_ point: CGPoint, key: String) {
        UserDefaults.standard.set([Double(point.x), Double(point.y)], forKey: key)
    }

    private static func loadSavedPoint(key: String) -> CGPoint? {
        guard let arr = UserDefaults.standard.array(forKey: key) as? [Double], arr.count == 2 else {
            return nil
        }
        return CGPoint(x: arr[0], y: arr[1])
    }
}
