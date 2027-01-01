import Foundation

public enum TriggerSchedule: String, Codable, CaseIterable, Sendable {
    case always
    case duringWorktime
    case outsideWorktime

    public var label: String {
        switch self {
        case .always: return "Always"
        case .duringWorktime: return "Worktime"
        case .outsideWorktime: return "Off-hours"
        }
    }

    public func isActive(isWorktime: Bool) -> Bool {
        switch self {
        case .always: return true
        case .duringWorktime: return isWorktime
        case .outsideWorktime: return !isWorktime
        }
    }
}

public struct WorkSchedule: Codable, Equatable, Sendable {
    public var enabled: Bool
    /// Minutes since midnight (default: 08:00 = 480)
    public var startMinutes: Int
    /// Minutes since midnight (default: 17:30 = 1050)
    public var endMinutes: Int
    /// Calendar weekdays (1 = Sunday, 2 = Monday ... 7 = Saturday). Default: Mon–Fri (2...6).
    public var workdays: Set<Int>
    /// ISO 3166-1 alpha-2 country code (e.g. "NL", "US", "DE", "GB"), or "NONE" to disable holiday checks.
    public var holidayCountryCode: String
    /// Optional extra days off in "YYYY-MM-DD" format.
    public var customHolidays: [String]

    public init(
        enabled: Bool = true,
        startMinutes: Int = 8 * 60,
        endMinutes: Int = 17 * 60 + 30,
        workdays: Set<Int> = [2, 3, 4, 5, 6],
        holidayCountryCode: String = HolidayCalendar.defaultCountryCode(),
        customHolidays: [String] = []
    ) {
        self.enabled = enabled
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
        self.workdays = workdays
        self.holidayCountryCode = holidayCountryCode
        self.customHolidays = customHolidays
    }

    public func isWorktime(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard enabled else { return false }

        let weekday = calendar.component(.weekday, from: date)
        guard workdays.contains(weekday) else { return false }

        if holidayName(at: date, calendar: calendar) != nil {
            return false
        }

        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let nowMinutes = hour * 60 + minute

        if startMinutes <= endMinutes {
            return nowMinutes >= startMinutes && nowMinutes < endMinutes
        } else {
            // Overnight shift support (e.g. 22:00 -> 06:00)
            return nowMinutes >= startMinutes || nowMinutes < endMinutes
        }
    }

    public func holidayName(at date: Date = Date(), calendar: Calendar = .current) -> String? {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = comps.year, let month = comps.month, let day = comps.day else { return nil }

        let iso = String(format: "%04d-%02d-%02d", year, month, day)
        if customHolidays.contains(iso) {
            return "Custom Holiday"
        }

        return HolidayCalendar.holidayName(year: year, month: month, day: day, countryCode: holidayCountryCode)
    }

    public func statusSummary(at date: Date = Date(), calendar: Calendar = .current) -> String {
        guard enabled else { return "Worktime schedule disabled" }
        if let holiday = holidayName(at: date, calendar: calendar) {
            return "Holiday (\(holiday)) — off-hours"
        }
        if isWorktime(at: date, calendar: calendar) {
            return "Currently worktime (\(Self.formatMinutes(startMinutes))–\(Self.formatMinutes(endMinutes)))"
        }
        return "Currently off-hours"
    }

    public static func formatMinutes(_ minutes: Int) -> String {
        let clamped = max(0, min(23 * 60 + 59, minutes))
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }
}

public enum HolidayCalendar {
    public struct CountryOption: Identifiable, Hashable, Sendable {
        public let code: String
        public let name: String
        public var id: String { code }
    }

    public static let supportedCountries: [CountryOption] = [
        CountryOption(code: "NONE", name: "None (ignore holidays)"),
        CountryOption(code: "NL", name: "Netherlands"),
        CountryOption(code: "BE", name: "Belgium"),
        CountryOption(code: "DE", name: "Germany"),
        CountryOption(code: "US", name: "United States"),
        CountryOption(code: "GB", name: "United Kingdom"),
        CountryOption(code: "FR", name: "France"),
        CountryOption(code: "CA", name: "Canada"),
        CountryOption(code: "AU", name: "Australia"),
        CountryOption(code: "CH", name: "Switzerland"),
        CountryOption(code: "ES", name: "Spain"),
        CountryOption(code: "IT", name: "Italy"),
        CountryOption(code: "SE", name: "Sweden"),
        CountryOption(code: "NO", name: "Norway"),
        CountryOption(code: "DK", name: "Denmark"),
        CountryOption(code: "IE", name: "Ireland")
    ]

    public static func defaultCountryCode() -> String {
        let region = Locale.current.region?.identifier.uppercased() ?? "US"
        if supportedCountries.contains(where: { $0.code == region }) {
            return region
        }
        return "US"
    }

    public static func holidayName(year: Int, month: Int, day: Int, countryCode: String) -> String? {
        let code = countryCode.uppercased()
        guard code != "NONE" else { return nil }
        let holidays = holidaysForYear(year, countryCode: code)
        return holidays[MonthDay(month: month, day: day)]
    }

    private struct MonthDay: Hashable {
        let month: Int
        let day: Int
    }

    private static func holidaysForYear(_ year: Int, countryCode: String) -> [MonthDay: String] {
        var map: [MonthDay: String] = [:]

        func add(_ month: Int, _ day: Int, _ name: String) {
            map[MonthDay(month: month, day: day)] = name
        }

        func addObservedWeekday(_ month: Int, _ day: Int, _ name: String) {
            add(month, day, name)
            let wd = weekday(year: year, month: month, day: day)
            if wd == 1 { // Sunday -> Monday
                if let next = offset(year: year, month: month, day: day, byDays: 1) {
                    add(next.month, next.day, "\(name) (Observed)")
                }
            } else if wd == 7 { // Saturday -> Friday
                if let prev = offset(year: year, month: month, day: day, byDays: -1) {
                    add(prev.month, prev.day, "\(name) (Observed)")
                }
            }
        }

        func addEasterOffset(_ days: Int, _ name: String) {
            let easter = easterSunday(year: year)
            if let md = offset(year: year, month: easter.month, day: easter.day, byDays: days) {
                add(md.month, md.day, name)
            }
        }

        switch countryCode {
        case "NL":
            add(1, 1, "New Year's Day")
            addEasterOffset(-2, "Good Friday")
            addEasterOffset(0, "Easter Sunday")
            addEasterOffset(1, "Easter Monday")
            // King's Day: April 27, or April 26 if April 27 falls on a Sunday
            if weekday(year: year, month: 4, day: 27) == 1 {
                add(4, 26, "King's Day")
            } else {
                add(4, 27, "King's Day")
            }
            add(5, 5, "Liberation Day")
            addEasterOffset(39, "Ascension Day")
            addEasterOffset(49, "Whit Sunday")
            addEasterOffset(50, "Whit Monday")
            add(12, 25, "Christmas Day")
            add(12, 26, "Second Day of Christmas")

        case "BE":
            add(1, 1, "New Year's Day")
            addEasterOffset(1, "Easter Monday")
            add(5, 1, "Labour Day")
            addEasterOffset(39, "Ascension Day")
            addEasterOffset(50, "Whit Monday")
            add(7, 21, "Belgian National Day")
            add(8, 15, "Assumption Day")
            add(11, 1, "All Saints' Day")
            add(11, 11, "Armistice Day")
            add(12, 25, "Christmas Day")

        case "DE":
            add(1, 1, "New Year's Day")
            addEasterOffset(-2, "Good Friday")
            addEasterOffset(1, "Easter Monday")
            add(5, 1, "Labour Day")
            addEasterOffset(39, "Ascension Day")
            addEasterOffset(50, "Whit Monday")
            add(10, 3, "German Unity Day")
            add(12, 25, "Christmas Day")
            add(12, 26, "Second Day of Christmas")

        case "US":
            addObservedWeekday(1, 1, "New Year's Day")
            if let mlk = nthWeekday(year: year, month: 1, weekday: 2, nth: 3) { add(1, mlk, "Martin Luther King Jr. Day") }
            if let pres = nthWeekday(year: year, month: 2, weekday: 2, nth: 3) { add(2, pres, "Presidents' Day") }
            if let mem = lastWeekday(year: year, month: 5, weekday: 2) { add(5, mem, "Memorial Day") }
            addObservedWeekday(6, 19, "Juneteenth")
            addObservedWeekday(7, 4, "Independence Day")
            if let lab = nthWeekday(year: year, month: 9, weekday: 2, nth: 1) { add(9, lab, "Labor Day") }
            if let col = nthWeekday(year: year, month: 10, weekday: 2, nth: 2) { add(10, col, "Columbus / Indigenous Peoples' Day") }
            addObservedWeekday(11, 11, "Veterans Day")
            if let thx = nthWeekday(year: year, month: 11, weekday: 5, nth: 4) { add(11, thx, "Thanksgiving Day") }
            addObservedWeekday(12, 25, "Christmas Day")

        case "GB":
            addObservedWeekday(1, 1, "New Year's Day")
            addEasterOffset(-2, "Good Friday")
            addEasterOffset(1, "Easter Monday")
            if let earlyMay = nthWeekday(year: year, month: 5, weekday: 2, nth: 1) { add(5, earlyMay, "Early May Bank Holiday") }
            if let spring = lastWeekday(year: year, month: 5, weekday: 2) { add(5, spring, "Spring Bank Holiday") }
            if let summer = lastWeekday(year: year, month: 8, weekday: 2) { add(8, summer, "Summer Bank Holiday") }
            addObservedWeekday(12, 25, "Christmas Day")
            addObservedWeekday(12, 26, "Boxing Day")

        case "FR":
            add(1, 1, "New Year's Day")
            addEasterOffset(1, "Easter Monday")
            add(5, 1, "Labour Day")
            add(5, 8, "Victory in Europe Day")
            addEasterOffset(39, "Ascension Day")
            addEasterOffset(50, "Whit Monday")
            add(7, 14, "Bastille Day")
            add(8, 15, "Assumption Day")
            add(11, 1, "All Saints' Day")
            add(11, 11, "Armistice Day")
            add(12, 25, "Christmas Day")

        case "CA":
            addObservedWeekday(1, 1, "New Year's Day")
            addEasterOffset(-2, "Good Friday")
            if let vic = lastWeekdayBefore(year: year, month: 5, day: 25, weekday: 2) { add(5, vic, "Victoria Day") }
            addObservedWeekday(7, 1, "Canada Day")
            if let lab = nthWeekday(year: year, month: 9, weekday: 2, nth: 1) { add(9, lab, "Labour Day") }
            addObservedWeekday(9, 30, "National Day for Truth and Reconciliation")
            if let thx = nthWeekday(year: year, month: 10, weekday: 2, nth: 2) { add(10, thx, "Thanksgiving") }
            addObservedWeekday(11, 11, "Remembrance Day")
            addObservedWeekday(12, 25, "Christmas Day")

        case "AU":
            addObservedWeekday(1, 1, "New Year's Day")
            addObservedWeekday(1, 26, "Australia Day")
            addEasterOffset(-2, "Good Friday")
            addEasterOffset(1, "Easter Monday")
            add(4, 25, "Anzac Day")
            addObservedWeekday(12, 25, "Christmas Day")
            addObservedWeekday(12, 26, "Boxing Day")

        case "CH":
            add(1, 1, "New Year's Day")
            addEasterOffset(-2, "Good Friday")
            addEasterOffset(1, "Easter Monday")
            addEasterOffset(39, "Ascension Day")
            addEasterOffset(50, "Whit Monday")
            add(8, 1, "Swiss National Day")
            add(12, 25, "Christmas Day")

        case "ES":
            add(1, 1, "New Year's Day")
            add(1, 6, "Epiphany")
            addEasterOffset(-2, "Good Friday")
            add(5, 1, "Labour Day")
            add(8, 15, "Assumption Day")
            add(10, 12, "National Day of Spain")
            add(11, 1, "All Saints' Day")
            add(12, 6, "Constitution Day")
            add(12, 8, "Immaculate Conception")
            add(12, 25, "Christmas Day")

        case "IT":
            add(1, 1, "New Year's Day")
            add(1, 6, "Epiphany")
            addEasterOffset(1, "Easter Monday")
            add(4, 25, "Liberation Day")
            add(5, 1, "Labour Day")
            add(6, 2, "Republic Day")
            add(8, 15, "Ferragosto")
            add(11, 1, "All Saints' Day")
            add(12, 8, "Immaculate Conception")
            add(12, 25, "Christmas Day")
            add(12, 26, "St. Stephen's Day")

        case "SE":
            add(1, 1, "New Year's Day")
            add(1, 6, "Epiphany")
            addEasterOffset(-2, "Good Friday")
            addEasterOffset(1, "Easter Monday")
            add(5, 1, "May Day")
            addEasterOffset(39, "Ascension Day")
            add(6, 6, "National Day of Sweden")
            add(12, 24, "Christmas Eve")
            add(12, 25, "Christmas Day")
            add(12, 26, "Second Day of Christmas")
            add(12, 31, "New Year's Eve")

        case "NO":
            add(1, 1, "New Year's Day")
            addEasterOffset(-3, "Maundy Thursday")
            addEasterOffset(-2, "Good Friday")
            addEasterOffset(1, "Easter Monday")
            add(5, 1, "Labour Day")
            add(5, 17, "Constitution Day")
            addEasterOffset(39, "Ascension Day")
            addEasterOffset(50, "Whit Monday")
            add(12, 25, "Christmas Day")
            add(12, 26, "Second Day of Christmas")

        case "DK":
            add(1, 1, "New Year's Day")
            addEasterOffset(-3, "Maundy Thursday")
            addEasterOffset(-2, "Good Friday")
            addEasterOffset(1, "Easter Monday")
            addEasterOffset(39, "Ascension Day")
            addEasterOffset(50, "Whit Monday")
            add(12, 25, "Christmas Day")
            add(12, 26, "Second Day of Christmas")

        case "IE":
            addObservedWeekday(1, 1, "New Year's Day")
            if let brigid = nthWeekday(year: year, month: 2, weekday: 2, nth: 1) { add(2, brigid, "St. Brigid's Day") }
            addObservedWeekday(3, 17, "St. Patrick's Day")
            addEasterOffset(1, "Easter Monday")
            if let may = nthWeekday(year: year, month: 5, weekday: 2, nth: 1) { add(5, may, "May Bank Holiday") }
            if let jun = nthWeekday(year: year, month: 6, weekday: 2, nth: 1) { add(6, jun, "June Bank Holiday") }
            if let aug = nthWeekday(year: year, month: 8, weekday: 2, nth: 1) { add(8, aug, "August Bank Holiday") }
            if let oct = lastWeekday(year: year, month: 10, weekday: 2) { add(10, oct, "October Bank Holiday") }
            addObservedWeekday(12, 25, "Christmas Day")
            addObservedWeekday(12, 26, "St. Stephen's Day")

        default:
            add(1, 1, "New Year's Day")
            add(12, 25, "Christmas Day")
        }

        return map
    }

    /// Anonymous Gregorian algorithm for Easter Sunday.
    private static func easterSunday(year: Int) -> MonthDay {
        let a = year % 19
        let b = year / 100
        let c = year % 100
        let d = b / 4
        let e = b % 4
        let f = (b + 8) / 25
        let g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4
        let k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = ((h + l - 7 * m + 114) % 31) + 1
        return MonthDay(month: month, day: day)
    }

    private static var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private static func weekday(year: Int, month: Int, day: Int) -> Int {
        let cal = gregorianUTC
        guard let date = cal.date(from: DateComponents(year: year, month: month, day: day)) else { return 1 }
        return cal.component(.weekday, from: date)
    }

    private static func offset(year: Int, month: Int, day: Int, byDays: Int) -> MonthDay? {
        let cal = gregorianUTC
        guard let base = cal.date(from: DateComponents(year: year, month: month, day: day)),
              let shifted = cal.date(byAdding: .day, value: byDays, to: base) else { return nil }
        let comps = cal.dateComponents([.month, .day], from: shifted)
        guard let m = comps.month, let d = comps.day else { return nil }
        return MonthDay(month: m, day: d)
    }

    private static func nthWeekday(year: Int, month: Int, weekday targetWeekday: Int, nth: Int) -> Int? {
        let firstWD = weekday(year: year, month: month, day: 1)
        let delta = (targetWeekday - firstWD + 7) % 7
        let day = 1 + delta + (nth - 1) * 7
        let cal = gregorianUTC
        guard let date = cal.date(from: DateComponents(year: year, month: month, day: day)),
              cal.component(.month, from: date) == month else { return nil }
        return day
    }

    private static func lastWeekday(year: Int, month: Int, weekday targetWeekday: Int) -> Int? {
        let cal = gregorianUTC
        guard let start = cal.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = cal.range(of: .day, in: .month, for: start) else { return nil }
        let lastDay = range.count
        let lastWD = weekday(year: year, month: month, day: lastDay)
        let delta = (lastWD - targetWeekday + 7) % 7
        return lastDay - delta
    }

    private static func lastWeekdayBefore(year: Int, month: Int, day beforeDay: Int, weekday targetWeekday: Int) -> Int? {
        for d in stride(from: beforeDay - 1, through: 1, by: -1) {
            if weekday(year: year, month: month, day: d) == targetWeekday {
                return d
            }
        }
        return nil
    }
}
