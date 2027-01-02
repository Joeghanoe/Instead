import Foundation
import Testing
@testable import InsteadApp

@Suite("SiteMatcher")
struct SiteMatcherTests {
    @Test("youtube.com matches root and www, but not music.youtube.com")
    func youtubeSubdomainExclusion() {
        let rules = ["youtube.com"]

        #expect(SiteMatcher.matchingRule(for: "https://youtube.com/watch?v=abc", rules: rules) == "youtube.com")
        #expect(SiteMatcher.matchingRule(for: "https://www.youtube.com/", rules: rules) == "youtube.com")
        #expect(SiteMatcher.matchingRule(for: "https://music.youtube.com/watch?v=abc", rules: rules) == nil)
        #expect(SiteMatcher.matchingRule(for: "https://studio.youtube.com/", rules: rules) == nil)
        #expect(SiteMatcher.matchingRule(for: "https://notyoutube.com/", rules: rules) == nil)
    }

    @Test("Wildcard rules match all subdomains")
    func wildcardMatching() {
        let rules = ["*.reddit.com"]

        #expect(SiteMatcher.matchingRule(for: "https://reddit.com/r/swift", rules: rules) == "*.reddit.com")
        #expect(SiteMatcher.matchingRule(for: "https://old.reddit.com/r/swift", rules: rules) == "*.reddit.com")
        #expect(SiteMatcher.matchingRule(for: "https://www.reddit.com/", rules: rules) == "*.reddit.com")
        #expect(SiteMatcher.matchingRule(for: "https://notreddit.com/", rules: rules) == nil)
    }

    @Test("Normalizes user-entered URLs cleanly")
    func normalization() {
        #expect(SiteMatcher.normalizeRule("https://www.YouTube.com/watch?v=123") == "youtube.com")
        #expect(SiteMatcher.normalizeRule("  music.youtube.com/ ") == "music.youtube.com")
        #expect(SiteMatcher.normalizeRule("*.X.com") == "*.x.com")
        #expect(SiteMatcher.normalizeRule("not-a-domain") == nil)
    }

    @Test("Site and app rules respect worktime schedules")
    func scheduleFiltering() {
        let siteRules = [
            SiteRule(pattern: "youtube.com", schedule: .always),
            SiteRule(pattern: "slack.com", schedule: .outsideWorktime),
            SiteRule(pattern: "reddit.com", schedule: .duringWorktime)
        ]

        // During worktime: slack.com is allowed, reddit.com & youtube.com trigger
        #expect(SiteMatcher.matchingRule(for: "https://slack.com", rules: siteRules, isWorktime: true) == nil)
        #expect(SiteMatcher.matchingRule(for: "https://reddit.com", rules: siteRules, isWorktime: true)?.pattern == "reddit.com")
        #expect(SiteMatcher.matchingRule(for: "https://youtube.com", rules: siteRules, isWorktime: true)?.pattern == "youtube.com")

        // Outside worktime: slack.com & youtube.com trigger, reddit.com does not
        #expect(SiteMatcher.matchingRule(for: "https://slack.com", rules: siteRules, isWorktime: false)?.pattern == "slack.com")
        #expect(SiteMatcher.matchingRule(for: "https://reddit.com", rules: siteRules, isWorktime: false) == nil)

        // Desktop app matching
        let appRules = [
            AppRule(name: "Slack", bundleIdentifier: "com.tinyspeck.slackmacgap", schedule: .outsideWorktime)
        ]
        #expect(AppMatcher.matchingRule(bundleIdentifier: "com.tinyspeck.slackmacgap", appName: "Slack", rules: appRules, isWorktime: true) == nil)
        #expect(AppMatcher.matchingRule(bundleIdentifier: "com.tinyspeck.slackmacgap", appName: "Slack", rules: appRules, isWorktime: false)?.name == "Slack")
    }
}

@Suite("WorkSchedule & Holidays")
struct WorkScheduleTests {
    private var utcCal: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        utcCal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    @Test("Weekday 08:00-17:30 worktime bounds and weekends")
    func weekdayBounds() {
        let schedule = WorkSchedule(
            enabled: true,
            startMinutes: 8 * 60,
            endMinutes: 17 * 60 + 30,
            workdays: [2, 3, 4, 5, 6],
            holidayCountryCode: "NL"
        )

        // Monday 2027-01-04
        #expect(!schedule.isWorktime(at: makeDate(2027, 1, 4, 7, 59), calendar: utcCal))
        #expect(schedule.isWorktime(at: makeDate(2027, 1, 4, 8, 0), calendar: utcCal))
        #expect(schedule.isWorktime(at: makeDate(2027, 1, 4, 17, 29), calendar: utcCal))
        #expect(!schedule.isWorktime(at: makeDate(2027, 1, 4, 17, 30), calendar: utcCal))

        // Saturday 2027-01-02
        #expect(!schedule.isWorktime(at: makeDate(2027, 1, 2, 10, 0), calendar: utcCal))
    }

    @Test("National holidays and custom days off override worktime")
    func nationalHolidays() {
        let schedule = WorkSchedule(
            enabled: true,
            startMinutes: 8 * 60,
            endMinutes: 17 * 60 + 30,
            workdays: [2, 3, 4, 5, 6],
            holidayCountryCode: "NL",
            customHolidays: ["2027-03-10"]
        )

        // Friday 2027-01-01 is New Year's Day
        #expect(schedule.holidayName(at: makeDate(2027, 1, 1, 12, 0), calendar: utcCal) == "New Year's Day")
        #expect(!schedule.isWorktime(at: makeDate(2027, 1, 1, 12, 0), calendar: utcCal))

        // Tuesday 2027-04-27 is King's Day in NL
        #expect(schedule.holidayName(at: makeDate(2027, 4, 27, 10, 0), calendar: utcCal) == "King's Day")
        #expect(!schedule.isWorktime(at: makeDate(2027, 4, 27, 10, 0), calendar: utcCal))

        // Custom day off: Wednesday 2027-03-10
        #expect(schedule.holidayName(at: makeDate(2027, 3, 10, 10, 0), calendar: utcCal) == "Custom Holiday")
        #expect(!schedule.isWorktime(at: makeDate(2027, 3, 10, 10, 0), calendar: utcCal))
    }
}

@Suite("SemVer")
struct SemVerTests {
    @Test("Compares semantic versions with or without v prefix")
    func versionComparison() {
        #expect(SemVer.isNewer("v1.0.1", than: "1.0.0"))
        #expect(SemVer.isNewer("1.2.0", than: "1.1.9"))
        #expect(SemVer.isNewer("2.0.0", than: "v1.9.9"))
        #expect(!SemVer.isNewer("v1.0.0", than: "1.0.0"))
        #expect(!SemVer.isNewer("1.0.0", than: "1.0.1"))
    }
}

@Suite("FullscreenDetector")
struct FullscreenDetectorTests {
    @Test("Detects full-screen windows on primary or secondary monitors, ignoring regular maximized windows")
    func fullscreenDetection() {
        let primary = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let secondary = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
        let screens = [primary, secondary]

        // Fullscreen video on primary monitor
        #expect(FullscreenDetector.isFullscreenFrame(CGRect(x: 0, y: 0, width: 1512, height: 982), on: screens))
        // Fullscreen video on 2nd monitor
        #expect(FullscreenDetector.isFullscreenFrame(CGRect(x: 1512, y: 0, width: 2560, height: 1440), on: screens))
        // Regular maximized window (stops below 33pt menu bar) should NOT trigger fullscreen
        #expect(!FullscreenDetector.isFullscreenFrame(CGRect(x: 0, y: 0, width: 1512, height: 949), on: screens))
        // Normal window on 2nd monitor
        #expect(!FullscreenDetector.isFullscreenFrame(CGRect(x: 1600, y: 100, width: 1200, height: 800), on: screens))
    }
}

@Suite("DismissStatsStore")
struct DismissStatsStoreTests {
    @Test("Logs dismiss events to SQLite and aggregates by hour and app/target")
    func sqliteTrackingAndHourlySummary() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("InsteadStatsTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = DismissStatsStore(databaseURL: tmpDir.appendingPathComponent("stats.sqlite"))

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
        }

        let yt = TriggerContext(
            triggerKey: "site:youtube.com",
            triggerType: "site",
            triggerTarget: "youtube.com",
            appName: "Microsoft Edge",
            bundleID: "com.microsoft.edgemac",
            url: "https://www.youtube.com/"
        )
        let t3 = TriggerContext(
            triggerKey: "app:T3 Code (Nightly)",
            triggerType: "app",
            triggerTarget: "T3 Code (Nightly)",
            appName: "T3 Code (Nightly)",
            bundleID: "com.t3tools.t3code"
        )

        // Yesterday event (should count in all-time, not today)
        store.recordDismiss(context: yt, at: makeDate(2027, 1, 1, 20, 15), calendar: cal)

        // Today events across two hours
        store.recordDismiss(context: yt, at: makeDate(2027, 1, 2, 10, 5), calendar: cal)
        store.recordDismiss(context: yt, at: makeDate(2027, 1, 2, 10, 40), calendar: cal)
        store.recordDismiss(context: t3, at: makeDate(2027, 1, 2, 14, 10), calendar: cal)

        let summary = store.summary(for: makeDate(2027, 1, 2, 15, 0), calendar: cal)
        #expect(summary.dateDay == "2027-01-02")
        #expect(summary.totalToday == 3)
        #expect(summary.totalAllTime == 4)
        #expect(summary.byHour == [HourlyCount(hour: 10, count: 2), HourlyCount(hour: 14, count: 1)])
        #expect(summary.byTarget.first?.displayLabel == "Microsoft Edge · youtube.com")
        #expect(summary.byTarget.first?.count == 2)
        #expect(summary.byTarget.last?.displayLabel == "T3 Code (Nightly)")
        #expect(summary.byTarget.last?.count == 1)
    }
}
