import AppKit
import SwiftUI

@main
@MainActor
final class InsteadAppDelegate: NSObject, NSApplicationDelegate {
    private var state: AppState!
    private var windowController: WidgetWindowController!
    private var monitor: BrowserMonitor!
    private var statusItem: NSStatusItem!

    static func main() {
        let app = NSApplication.shared
        let delegate = InsteadAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        state = AppState()

        windowController = WidgetWindowController(
            state: state,
            onDismissNudge: { [weak self] in
                self?.dismissNudge()
            }
        )

        monitor = BrowserMonitor(
            getSiteRules: { [weak self] in
                self?.state.siteRules ?? []
            },
            getAppRules: { [weak self] in
                self?.state.appRules ?? []
            },
            getWorkSchedule: { [weak self] in
                self?.state.workSchedule ?? WorkSchedule()
            },
            isTestNudgeActive: { [weak self] in
                self?.state.isTestNudge ?? false
            }
        )

        monitor.onNudgeChanged = { [weak self] triggerKey in
            guard let self else { return }
            let shouldNudge = triggerKey != nil
            if self.state.activeTriggerKey != triggerKey || self.state.isNudging != shouldNudge {
                self.state.activeTriggerKey = triggerKey
                self.state.isNudging = shouldNudge
                self.windowController.updateMode(nudging: shouldNudge)
            }
        }

        monitor.onErrorChanged = { [weak self] errorMessage in
            self?.state.lastBrowserError = errorMessage
        }

        setupMainMenu()
        setupStatusItem()
        windowController.showInitial()
        monitor.start()
        observeWindowPrefs()
    }

    func applicationDidResignActive(_ notification: Notification) {
        windowController.settleToDesktopIfIdle()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowController.bringToFrontForEditing()
        return true
    }

    private func observeWindowPrefs() {
        withObservationTracking {
            _ = state.stickToDesktop
            _ = state.lockPosition
            _ = state.notes.count
            _ = state.isNudging
            _ = state.lastBrowserError
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.windowController.updateMovable()
                self.windowController.syncSize()
                if !self.state.isNudging {
                    self.windowController.updateMode(nudging: false)
                }
                self.observeWindowPrefs()
            }
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Instead")
        appMenu.addItem(withTitle: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        appMenu.addItem(withTitle: "Reset Position", action: #selector(menuResetPosition), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Instead", action: #selector(menuQuit), keyEquivalent: "q")
        for item in appMenu.items {
            item.target = self
        }
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "list.bullet", accessibilityDescription: "Instead")
            button.image?.isTemplate = true
        }

        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "Reset Position", action: #selector(menuResetPosition), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Instead", action: #selector(menuQuit), keyEquivalent: "q")
        for item in menu.items {
            item.target = self
        }
        statusItem.menu = menu
    }

    private func dismissNudge() {
        monitor.dismissCurrentVisit()
    }

    @objc private func menuOpenSettings() {
        windowController.openSettings()
    }

    @objc private func menuResetPosition() {
        windowController.resetDesktopPosition()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
