import AppKit
import Foundation

public enum FullscreenDetector {
    private static let ignoredOwners: Set<String> = [
        "Window Server",
        "Dock",
        "Finder",
        "Control Center",
        "SystemUIServer",
        "Wallpaper",
        "Instead"
    ]

    /// Returns true if `windowFrame` (in Cocoa screen coordinates) covers an entire screen frame.
    /// Regular maximized windows sit below the menu bar (`visibleFrame`) and return false.
    public static func isFullscreenFrame(_ windowFrame: CGRect, on screens: [CGRect]) -> Bool {
        let tolerance: CGFloat = 2
        for screen in screens {
            if abs(windowFrame.minX - screen.minX) <= tolerance &&
               abs(windowFrame.minY - screen.minY) <= tolerance &&
               abs(windowFrame.width - screen.width) <= tolerance &&
               abs(windowFrame.height - screen.height) <= tolerance {
                return true
            }
        }
        return false
    }

    @MainActor
    public static func hasFullscreenWindowOnAnyScreen() -> Bool {
        let screenFrames = NSScreen.screens.map(\.frame)
        guard let primaryHeight = screenFrames.first?.height, !screenFrames.isEmpty else { return false }

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        for info in windowInfoList {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let owner = info[kCGWindowOwnerName as String] as? String,
                  !ignoredOwners.contains(owner),
                  let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = boundsDict["X"],
                  let y = boundsDict["Y"],
                  let w = boundsDict["Width"],
                  let h = boundsDict["Height"] else {
                continue
            }

            let cocoaFrame = CGRect(x: x, y: primaryHeight - y - h, width: w, height: h)
            if isFullscreenFrame(cocoaFrame, on: screenFrames) {
                return true
            }
        }
        return false
    }
}

@MainActor
final class BrowserMonitor {
    private enum BrowserKind {
        case safari
        case chromium
        case arc
    }

    private static let supportedBrowsers: [String: BrowserKind] = [
        "com.apple.Safari": .safari,
        "com.apple.SafariTechnologyPreview": .safari,
        "com.kagi.kagimacOS": .safari,
        "com.google.Chrome": .chromium,
        "com.google.Chrome.canary": .chromium,
        "com.brave.Browser": .chromium,
        "com.microsoft.edgemac": .chromium,
        "com.vivaldi.Vivaldi": .chromium,
        "com.operasoftware.Opera": .chromium,
        "org.chromium.Chromium": .chromium,
        "company.thebrowser.Browser": .arc,
        "company.thebrowser.dia": .chromium
    ]

    private var timer: Timer?
    private var isPolling = false
    private var dismissedTriggerForCurrentVisit: String? = nil
    private var dismissedUntil: [String: Date] = [:]
    private var lastMatchedTrigger: String? = nil
    private var lastMatchedContext: TriggerContext? = nil

    var onNudgeChanged: ((String?, CGRect?) -> Void)?
    var onErrorChanged: ((String?) -> Void)?
    var onFullscreenChanged: ((Bool) -> Void)?

    private let getSiteRules: () -> [SiteRule]
    private let getAppRules: () -> [AppRule]
    private let getWorkSchedule: () -> WorkSchedule
    private let getDismissCooldownMinutes: () -> Int
    private let getHideDuringFullscreen: () -> Bool
    private let isTestNudgeActive: () -> Bool

    init(
        getSiteRules: @escaping () -> [SiteRule],
        getAppRules: @escaping () -> [AppRule],
        getWorkSchedule: @escaping () -> WorkSchedule,
        getDismissCooldownMinutes: @escaping () -> Int,
        getHideDuringFullscreen: @escaping () -> Bool,
        isTestNudgeActive: @escaping () -> Bool
    ) {
        self.getSiteRules = getSiteRules
        self.getAppRules = getAppRules
        self.getWorkSchedule = getWorkSchedule
        self.getDismissCooldownMinutes = getDismissCooldownMinutes
        self.getHideDuringFullscreen = getHideDuringFullscreen
        self.isTestNudgeActive = isTestNudgeActive
    }

    func start() {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    @discardableResult
    func dismissCurrentVisit() -> TriggerContext? {
        let context = lastMatchedContext
        dismissedTriggerForCurrentVisit = lastMatchedTrigger
        let cooldownMinutes = getDismissCooldownMinutes()
        if let key = lastMatchedTrigger, cooldownMinutes > 0 {
            dismissedUntil[key] = Date().addingTimeInterval(TimeInterval(cooldownMinutes * 60))
        }
        onNudgeChanged?(nil, nil)
        return context
    }

    private func tick() {
        let shouldHide = getHideDuringFullscreen() && FullscreenDetector.hasFullscreenWindowOnAnyScreen()
        onFullscreenChanged?(shouldHide)
        if shouldHide {
            clearVisitIfNeeded()
            return
        }

        if isTestNudgeActive() { return }
        guard !isPolling else { return }

        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleID = frontApp.bundleIdentifier else {
            clearVisitIfNeeded()
            return
        }

        // Keep current nudge state if our own app is frontmost.
        if bundleID == Bundle.main.bundleIdentifier {
            return
        }

        let appName = frontApp.localizedName ?? bundleID
        let pid = frontApp.processIdentifier
        let schedule = getWorkSchedule()
        let isWorktime = schedule.isWorktime()

        // 1. Check watched desktop apps first.
        if let matchedApp = AppMatcher.matchingRule(
            bundleIdentifier: bundleID,
            appName: appName,
            rules: getAppRules(),
            isWorktime: isWorktime
        ) {
            onErrorChanged?(nil)
            let windowFrame = Self.frontWindowFrame(forPID: pid)
            let context = TriggerContext(
                triggerKey: "app:\(matchedApp.name)",
                triggerType: "app",
                triggerTarget: matchedApp.name,
                appName: appName,
                bundleID: bundleID,
                url: nil
            )
            handleMatchedTrigger(context, windowFrame: windowFrame)
            return
        }

        // 2. If frontmost app is a supported browser, check active tab URL.
        guard let kind = Self.supportedBrowsers[bundleID] else {
            clearVisitIfNeeded()
            return
        }

        let siteRules = getSiteRules()
        isPolling = true

        Task.detached(priority: .utility) {
            let result = Self.queryActiveURL(appName: appName, kind: kind)
            let windowFrame = Self.frontWindowFrame(forPID: pid)

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isPolling = false

                switch result {
                case .success(let urlString):
                    self.onErrorChanged?(nil)
                    guard let urlString,
                          let matched = SiteMatcher.matchingRule(
                              for: urlString,
                              rules: siteRules,
                              isWorktime: isWorktime
                          ) else {
                        self.clearVisitIfNeeded()
                        return
                    }
                    let context = TriggerContext(
                        triggerKey: "site:\(matched.pattern)",
                        triggerType: "site",
                        triggerTarget: matched.pattern,
                        appName: appName,
                        bundleID: bundleID,
                        url: urlString
                    )
                    self.handleMatchedTrigger(context, windowFrame: windowFrame)

                case .failure(let message):
                    self.onErrorChanged?(message)
                }
            }
        }
    }

    private func handleMatchedTrigger(_ context: TriggerContext, windowFrame: CGRect?) {
        let triggerKey = context.triggerKey
        if dismissedTriggerForCurrentVisit != nil && dismissedTriggerForCurrentVisit != triggerKey {
            dismissedTriggerForCurrentVisit = nil
        }

        lastMatchedTrigger = triggerKey
        lastMatchedContext = context

        if dismissedTriggerForCurrentVisit == triggerKey {
            onNudgeChanged?(nil, nil)
            return
        }

        if let until = dismissedUntil[triggerKey] {
            if until > Date() {
                onNudgeChanged?(nil, nil)
                return
            } else {
                dismissedUntil.removeValue(forKey: triggerKey)
            }
        }

        onNudgeChanged?(triggerKey, windowFrame)
    }

    private func clearVisitIfNeeded() {
        lastMatchedTrigger = nil
        lastMatchedContext = nil
        dismissedTriggerForCurrentVisit = nil
        onNudgeChanged?(nil, nil)
    }

    private enum QueryResult: Sendable {
        case success(String?)
        case failure(String)
    }

    private nonisolated static func queryActiveURL(appName: String, kind: BrowserKind) -> QueryResult {
        let escapedName = appName.replacingOccurrences(of: "\"", with: "\\\"")
        let scriptSource: String
        switch kind {
        case .safari:
            scriptSource = """
            tell application "\(escapedName)"
                if (count of windows) > 0 then
                    return URL of current tab of front window
                end if
            end tell
            """
        case .arc, .chromium:
            scriptSource = """
            tell application "\(escapedName)"
                if (count of windows) > 0 then
                    return URL of active tab of front window
                end if
            end tell
            """
        }

        guard let script = NSAppleScript(source: scriptSource) else {
            return .success(nil)
        }
        var errorDict: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorDict)
        if let errorDict {
            let errorNumber = errorDict[NSAppleScript.errorNumber] as? Int ?? 0
            if errorNumber == -1743 {
                return .failure("Allow Automation access for \(appName) in System Settings → Privacy & Security → Automation.")
            }
            return .success(nil)
        }
        return .success(descriptor.stringValue)
    }

    private nonisolated static func frontWindowFrame(forPID pid: pid_t) -> CGRect? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        for info in windowInfoList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = boundsDict["X"],
                  let y = boundsDict["Y"],
                  let w = boundsDict["Width"],
                  let h = boundsDict["Height"],
                  w > 120, h > 120 else {
                continue
            }

            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            let cocoaY = primaryHeight - y - h
            return CGRect(x: x, y: cocoaY, width: w, height: h)
        }
        return nil
    }
}
