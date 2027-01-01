import AppKit
import SwiftUI

final class DesktopWidgetPanel: NSPanel {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }
}

@MainActor
final class WidgetWindowController: NSObject, NSWindowDelegate {
    let panel: DesktopWidgetPanel
    private var settingsWindow: NSWindow?

    private let state: AppState
    private let onDismissNudge: () -> Void

    private let desktopOriginKey = "Instead.desktopOrigin"
    private let widgetSize = CGSize(width: 280, height: 312)

    private var savedDesktopOrigin: CGPoint?
    private var isCurrentlyElevated = false

    init(
        state: AppState,
        onDismissNudge: @escaping () -> Void
    ) {
        self.state = state
        self.onDismissNudge = onDismissNudge

        let initialOrigin = Self.loadSavedOrigin(key: desktopOriginKey) ?? Self.defaultDesktopOrigin(size: widgetSize)
        self.savedDesktopOrigin = initialOrigin

        let panel = DesktopWidgetPanel(
            contentRect: NSRect(origin: initialOrigin, size: widgetSize),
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
        panel.contentView = hostingView

        applyDesktopMode()
    }

    func updateMovable() {
        panel.isMovableByWindowBackground = !state.lockPosition
    }

    func showInitial() {
        let origin = savedDesktopOrigin ?? Self.defaultDesktopOrigin(size: widgetSize)
        panel.setFrame(NSRect(origin: origin, size: widgetSize), display: true)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func settleToDesktopIfIdle() {
        guard !state.isNudging else { return }
        if state.stickToDesktop {
            applyDesktopMode()
            panel.orderFront(nil)
        } else {
            panel.orderOut(nil)
        }
    }

    func updateMode(nudging: Bool) {
        if nudging {
            applyNudgeMode()
        } else {
            if state.stickToDesktop {
                applyDesktopMode()
                panel.orderFront(nil)
            } else {
                isCurrentlyElevated = false
                panel.orderOut(nil)
            }
        }
    }

    func bringToFrontForEditing() {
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
            onResetPosition: { [weak self] in self?.resetDesktopPosition() }
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 470),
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

    func resetDesktopPosition() {
        let origin = Self.defaultDesktopOrigin(size: widgetSize)
        savedDesktopOrigin = origin
        Self.saveOrigin(origin, key: desktopOriginKey)
        panel.setFrame(NSRect(origin: origin, size: widgetSize), display: true)
    }

    private func applyDesktopMode() {
        isCurrentlyElevated = false
        let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.level = desktopLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        let targetOrigin = savedDesktopOrigin ?? Self.defaultDesktopOrigin(size: widgetSize)
        panel.setFrame(NSRect(origin: targetOrigin, size: widgetSize), display: true)
    }

    private func applyNudgeMode() {
        isCurrentlyElevated = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        // Keep fixed position on screen; simply elevate over the active window.
        let targetOrigin = savedDesktopOrigin ?? Self.defaultDesktopOrigin(size: widgetSize)
        panel.setFrame(NSRect(origin: targetOrigin, size: widgetSize), display: true)
        panel.orderFrontRegardless()
    }

    func windowDidMove(_ notification: Notification) {
        guard !state.lockPosition else { return }
        savedDesktopOrigin = panel.frame.origin
        Self.saveOrigin(panel.frame.origin, key: desktopOriginKey)
    }

    private static func defaultDesktopOrigin(size: CGSize) -> CGPoint {
        let mouse = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = activeScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        return CGPoint(
            x: visible.maxX - size.width - 28,
            y: visible.maxY - size.height - 28
        )
    }

    private static func saveOrigin(_ point: CGPoint, key: String) {
        UserDefaults.standard.set([Double(point.x), Double(point.y)], forKey: key)
    }

    private static func loadSavedOrigin(key: String) -> CGPoint? {
        guard let arr = UserDefaults.standard.array(forKey: key) as? [Double], arr.count == 2 else {
            return nil
        }
        return CGPoint(x: arr[0], y: arr[1])
    }
}
