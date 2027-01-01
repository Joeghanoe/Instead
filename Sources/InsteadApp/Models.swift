import Foundation
import Observation

public struct NoteItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var text: String

    public init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = text
    }
}

public struct SiteRule: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var pattern: String
    public var schedule: TriggerSchedule

    public init(id: UUID = UUID(), pattern: String, schedule: TriggerSchedule = .always) {
        self.id = id
        self.pattern = pattern
        self.schedule = schedule
    }
}

public struct AppRule: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var bundleIdentifier: String?
    public var schedule: TriggerSchedule

    public init(id: UUID = UUID(), name: String, bundleIdentifier: String? = nil, schedule: TriggerSchedule = .outsideWorktime) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.schedule = schedule
    }
}

public enum SiteMatcher {
    /// Normalizes a user-entered rule like "https://www.youtube.com/watch?v=123" -> "youtube.com",
    /// or preserves a wildcard prefix like "*.reddit.com".
    public static func normalizeRule(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty else { return nil }

        let isWildcard = s.hasPrefix("*.")
        if isWildcard {
            s = String(s.dropFirst(2))
        }

        if s.contains("://"), let url = URL(string: s), let host = url.host?.lowercased() {
            s = host
        } else {
            if let slashIdx = s.firstIndex(of: "/") {
                s = String(s[..<slashIdx])
            }
            if let colonIdx = s.firstIndex(of: ":") {
                s = String(s[..<colonIdx])
            }
        }

        if s.hasPrefix("www.") {
            s = String(s.dropFirst(4))
        }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !s.isEmpty, s.contains(".") else { return nil }
        return isWildcard ? "*.\(s)" : s
    }

    public static func extractHost(from urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let url = URL(string: trimmed), let host = url.host?.lowercased(), !host.isEmpty {
            return host
        }
        if !trimmed.contains("://"),
           let url = URL(string: "https://\(trimmed)"),
           let host = url.host?.lowercased(), !host.isEmpty {
            return host
        }
        return nil
    }

    public static func matchingRule(for urlString: String, rules: [String]) -> String? {
        let siteRules = rules.map { SiteRule(pattern: $0, schedule: .always) }
        return matchingRule(for: urlString, rules: siteRules, isWorktime: false)?.pattern
    }

    /// Returns the first matching rule for a given URL string whose schedule is active.
    ///
    /// Matching rules:
    /// - `"youtube.com"` matches `youtube.com` and `www.youtube.com`, but NOT `music.youtube.com`.
    /// - `"*.youtube.com"` matches `youtube.com`, `www.youtube.com`, `music.youtube.com`, etc.
    public static func matchingRule(for urlString: String, rules: [SiteRule], isWorktime: Bool) -> SiteRule? {
        guard let host = extractHost(from: urlString) else { return nil }
        let hostWithoutWWW = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host

        for rule in rules {
            guard rule.schedule.isActive(isWorktime: isWorktime) else { continue }
            guard let normalized = normalizeRule(rule.pattern) else { continue }
            if normalized.hasPrefix("*.") {
                let base = String(normalized.dropFirst(2))
                if host == base || host.hasSuffix(".\(base)") {
                    return rule
                }
            } else {
                if host == normalized || hostWithoutWWW == normalized {
                    return rule
                }
            }
        }
        return nil
    }
}

public enum AppMatcher {
    public static func matchingRule(
        bundleIdentifier: String?,
        appName: String?,
        rules: [AppRule],
        isWorktime: Bool
    ) -> AppRule? {
        let lowerBundle = bundleIdentifier?.lowercased()
        let lowerName = appName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        for rule in rules {
            guard rule.schedule.isActive(isWorktime: isWorktime) else { continue }
            if let ruleBundle = rule.bundleIdentifier?.lowercased(), !ruleBundle.isEmpty,
               let lowerBundle, ruleBundle == lowerBundle {
                return rule
            }
            let ruleName = rule.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !ruleName.isEmpty, let lowerName, ruleName == lowerName {
                return rule
            }
        }
        return nil
    }
}

@MainActor
@Observable
final class AppState {
    static let maxNotes = 10

    var notes: [NoteItem] {
        didSet { save() }
    }
    var siteRules: [SiteRule] {
        didSet { save() }
    }
    var appRules: [AppRule] {
        didSet { save() }
    }
    var workSchedule: WorkSchedule {
        didSet { save() }
    }
    var nudgeHeadline: String {
        didSet { save() }
    }
    var stickToDesktop: Bool {
        didSet { save() }
    }
    var lockPosition: Bool {
        didSet { save() }
    }
    /// Minutes to suppress re-triggering the same app or website after clicking Dismiss (0 = until leaving).
    var dismissCooldownMinutes: Int {
        didSet { save() }
    }
    var hideDuringFullscreen: Bool {
        didSet { save() }
    }

    // Transient UI / nudge state
    var activeTriggerKey: String? = nil
    var isNudging: Bool = false
    var isHiddenForFullscreen: Bool = false
    var isTestNudge: Bool = false
    var lastBrowserError: String? = nil

    private struct PersistedData: Codable {
        var notes: [NoteItem]
        var watchedSites: [String]?
        var siteRules: [SiteRule]?
        var appRules: [AppRule]?
        var workSchedule: WorkSchedule?
        var nudgeHeadline: String
        var stickToDesktop: Bool
        var lockPosition: Bool?
        var dismissCooldownMinutes: Int?
        var hideDuringFullscreen: Bool?
    }

    private let storageURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Instead", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storageURL = dir.appendingPathComponent("state.json")

        if let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode(PersistedData.self, from: data) {
            self.notes = Array(decoded.notes.prefix(Self.maxNotes))
            if let rules = decoded.siteRules {
                self.siteRules = rules
            } else if let legacy = decoded.watchedSites {
                self.siteRules = legacy.map { SiteRule(pattern: $0, schedule: .always) }
            } else {
                self.siteRules = [SiteRule(pattern: "youtube.com", schedule: .always)]
            }
            self.appRules = decoded.appRules ?? []
            self.workSchedule = decoded.workSchedule ?? WorkSchedule()
            self.nudgeHeadline = decoded.nudgeHeadline
            self.stickToDesktop = decoded.stickToDesktop
            self.lockPosition = decoded.lockPosition ?? true
            self.dismissCooldownMinutes = decoded.dismissCooldownMinutes ?? 15
            self.hideDuringFullscreen = decoded.hideDuringFullscreen ?? true
        } else {
            self.notes = [
                NoteItem(text: "Take a 10-minute walk outside"),
                NoteItem(text: "Read a chapter of your book"),
                NoteItem(text: "Work on that side project")
            ]
            self.siteRules = [
                SiteRule(pattern: "youtube.com", schedule: .always),
                SiteRule(pattern: "reddit.com", schedule: .always),
                SiteRule(pattern: "x.com", schedule: .always)
            ]
            self.appRules = []
            self.workSchedule = WorkSchedule()
            self.nudgeHeadline = "Hey! You're about to \"doomscroll\" again."
            self.stickToDesktop = true
            self.lockPosition = true
            self.dismissCooldownMinutes = 15
            self.hideDuringFullscreen = true
            save()
        }
    }

    func save() {
        let payload = PersistedData(
            notes: notes,
            watchedSites: nil,
            siteRules: siteRules,
            appRules: appRules,
            workSchedule: workSchedule,
            nudgeHeadline: nudgeHeadline,
            stickToDesktop: stickToDesktop,
            lockPosition: lockPosition,
            dismissCooldownMinutes: dismissCooldownMinutes,
            hideDuringFullscreen: hideDuringFullscreen
        )
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    var canAddNote: Bool {
        notes.count < Self.maxNotes
    }

    @discardableResult
    func addNote(_ text: String) -> Bool {
        guard canAddNote else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        notes.append(NoteItem(text: trimmed))
        return true
    }

    @discardableResult
    func insertEmptyNote(after id: UUID?) -> UUID? {
        guard canAddNote else { return nil }
        let newItem = NoteItem(text: "")
        if let id, let idx = notes.firstIndex(where: { $0.id == id }) {
            notes.insert(newItem, at: idx + 1)
        } else {
            notes.append(newItem)
        }
        return newItem.id
    }

    func deleteNote(id: UUID) {
        notes.removeAll { $0.id == id }
    }

    @discardableResult
    func addSiteRule(_ raw: String, schedule: TriggerSchedule = .always) -> Bool {
        guard let normalized = SiteMatcher.normalizeRule(raw) else { return false }
        if let idx = siteRules.firstIndex(where: { $0.pattern == normalized }) {
            siteRules[idx].schedule = schedule
        } else {
            siteRules.append(SiteRule(pattern: normalized, schedule: schedule))
        }
        return true
    }

    func removeSiteRule(id: UUID) {
        siteRules.removeAll { $0.id == id }
    }

    @discardableResult
    func addAppRule(name: String, bundleIdentifier: String? = nil, schedule: TriggerSchedule = .outsideWorktime) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let idx = appRules.firstIndex(where: {
            ($0.bundleIdentifier != nil && $0.bundleIdentifier == bundleIdentifier) ||
            $0.name.lowercased() == trimmed.lowercased()
        }) {
            appRules[idx].schedule = schedule
        } else {
            appRules.append(AppRule(name: trimmed, bundleIdentifier: bundleIdentifier, schedule: schedule))
        }
        return true
    }

    func removeAppRule(id: UUID) {
        appRules.removeAll { $0.id == id }
    }
}
