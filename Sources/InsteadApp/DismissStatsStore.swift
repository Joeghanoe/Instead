import Foundation
import SQLite3

public struct TriggerContext: Equatable, Sendable {
    public let triggerKey: String
    public let triggerType: String   // "site" or "app"
    public let triggerTarget: String // e.g. "youtube.com" or "T3 Code (Nightly)"
    public let appName: String       // e.g. "Microsoft Edge" or "T3 Code (Nightly)"
    public let bundleID: String
    public let url: String?

    public init(
        triggerKey: String,
        triggerType: String,
        triggerTarget: String,
        appName: String,
        bundleID: String,
        url: String? = nil
    ) {
        self.triggerKey = triggerKey
        self.triggerType = triggerType
        self.triggerTarget = triggerTarget
        self.appName = appName
        self.bundleID = bundleID
        self.url = url
    }
}

public struct HourlyCount: Identifiable, Equatable, Sendable {
    public let hour: Int
    public let count: Int
    public var id: Int { hour }
}

public struct TargetCount: Identifiable, Equatable, Sendable {
    public let appName: String
    public let triggerType: String
    public let triggerTarget: String
    public let count: Int
    public var id: String { "\(appName)|\(triggerType)|\(triggerTarget)" }

    public var displayLabel: String {
        if triggerType == "site" {
            return "\(appName) · \(triggerTarget)"
        }
        return appName
    }
}

public struct DailyDismissSummary: Equatable, Sendable {
    public let dateDay: String
    public let totalToday: Int
    public let totalAllTime: Int
    public let byHour: [HourlyCount]
    public let byTarget: [TargetCount]
}

public final class DismissStatsStore: @unchecked Sendable {
    private static let transientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public let databaseURL: URL
    private let queue = DispatchQueue(label: "com.local.instead.stats.sqlite")
    private var db: OpaquePointer?

    public init(databaseURL: URL? = nil) {
        if let databaseURL {
            self.databaseURL = databaseURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("Instead", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.databaseURL = dir.appendingPathComponent("stats.sqlite")
        }

        queue.sync {
            openAndMigrate()
        }
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private func openAndMigrate() {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(databaseURL.path, &handle, flags, nil) == SQLITE_OK, let handle else {
            if let handle { sqlite3_close(handle) }
            return
        }
        self.db = handle

        let schemaSQL = """
        PRAGMA journal_mode = WAL;
        CREATE TABLE IF NOT EXISTS dismiss_events (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            timestamp TEXT NOT NULL,
            date_day TEXT NOT NULL,
            hour INTEGER NOT NULL,
            trigger_type TEXT NOT NULL,
            trigger_target TEXT NOT NULL,
            app_name TEXT NOT NULL,
            bundle_id TEXT NOT NULL,
            url TEXT
        );
        CREATE INDEX IF NOT EXISTS idx_dismiss_events_day_hour
            ON dismiss_events (date_day, hour);
        CREATE INDEX IF NOT EXISTS idx_dismiss_events_day_app
            ON dismiss_events (date_day, app_name, trigger_target);
        CREATE VIEW IF NOT EXISTS hourly_dismiss_counts AS
        SELECT
            date_day,
            hour,
            app_name,
            trigger_type,
            trigger_target,
            COUNT(*) AS dismiss_count
        FROM dismiss_events
        GROUP BY date_day, hour, app_name, trigger_type, trigger_target;
        """
        sqlite3_exec(handle, schemaSQL, nil, nil, nil)
    }

    public func recordDismiss(
        context: TriggerContext,
        at date: Date = Date(),
        calendar: Calendar = .current
    ) {
        let comps = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        let dateDay = String(format: "%04d-%02d-%02d", comps.year ?? 2027, comps.month ?? 1, comps.day ?? 1)
        let hour = comps.hour ?? 0

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.timeZone = calendar.timeZone
        let timestamp = isoFormatter.string(from: date)

        queue.sync {
            guard let db else { return }
            let sql = """
            INSERT INTO dismiss_events
                (timestamp, date_day, hour, trigger_type, trigger_target, app_name, bundle_id, url)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
            defer { sqlite3_finalize(stmt) }

            bindText(stmt, index: 1, value: timestamp)
            bindText(stmt, index: 2, value: dateDay)
            sqlite3_bind_int(stmt, 3, Int32(hour))
            bindText(stmt, index: 4, value: context.triggerType)
            bindText(stmt, index: 5, value: context.triggerTarget)
            bindText(stmt, index: 6, value: context.appName)
            bindText(stmt, index: 7, value: context.bundleID)
            if let url = context.url {
                bindText(stmt, index: 8, value: url)
            } else {
                sqlite3_bind_null(stmt, 8)
            }

            sqlite3_step(stmt)
        }
    }

    public func summary(for date: Date = Date(), calendar: Calendar = .current) -> DailyDismissSummary {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let dateDay = String(format: "%04d-%02d-%02d", comps.year ?? 2027, comps.month ?? 1, comps.day ?? 1)

        return queue.sync {
            guard let db else {
                return DailyDismissSummary(dateDay: dateDay, totalToday: 0, totalAllTime: 0, byHour: [], byTarget: [])
            }

            let totalToday = querySingleInt(
                db: db,
                sql: "SELECT COUNT(*) FROM dismiss_events WHERE date_day = ?;",
                param: dateDay
            )
            let totalAllTime = querySingleInt(
                db: db,
                sql: "SELECT COUNT(*) FROM dismiss_events;",
                param: nil
            )

            var byHour: [HourlyCount] = []
            do {
                let sql = """
                SELECT hour, COUNT(*)
                FROM dismiss_events
                WHERE date_day = ?
                GROUP BY hour
                ORDER BY hour ASC;
                """
                var stmt: OpaquePointer?
                if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
                    defer { sqlite3_finalize(stmt) }
                    bindText(stmt, index: 1, value: dateDay)
                    while sqlite3_step(stmt) == SQLITE_ROW {
                        let h = Int(sqlite3_column_int(stmt, 0))
                        let c = Int(sqlite3_column_int(stmt, 1))
                        byHour.append(HourlyCount(hour: h, count: c))
                    }
                }
            }

            var byTarget: [TargetCount] = []
            do {
                let sql = """
                SELECT app_name, trigger_type, trigger_target, COUNT(*) AS cnt
                FROM dismiss_events
                WHERE date_day = ?
                GROUP BY app_name, trigger_type, trigger_target
                ORDER BY cnt DESC, app_name ASC;
                """
                var stmt: OpaquePointer?
                if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
                    defer { sqlite3_finalize(stmt) }
                    bindText(stmt, index: 1, value: dateDay)
                    while sqlite3_step(stmt) == SQLITE_ROW {
                        let appName = columnText(stmt, index: 0)
                        let triggerType = columnText(stmt, index: 1)
                        let triggerTarget = columnText(stmt, index: 2)
                        let count = Int(sqlite3_column_int(stmt, 3))
                        byTarget.append(TargetCount(
                            appName: appName,
                            triggerType: triggerType,
                            triggerTarget: triggerTarget,
                            count: count
                        ))
                    }
                }
            }

            return DailyDismissSummary(
                dateDay: dateDay,
                totalToday: totalToday,
                totalAllTime: totalAllTime,
                byHour: byHour,
                byTarget: byTarget
            )
        }
    }

    private func querySingleInt(db: OpaquePointer, sql: String, param: String?) -> Int {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        if let param {
            bindText(stmt, index: 1, value: param)
        }
        if sqlite3_step(stmt) == SQLITE_ROW {
            return Int(sqlite3_column_int(stmt, 0))
        }
        return 0
    }

    private func bindText(_ stmt: OpaquePointer, index: Int32, value: String) {
        sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, Self.transientDestructor)
    }

    private func columnText(_ stmt: OpaquePointer, index: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cStr)
    }
}
