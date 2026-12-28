import Foundation
import GRDB

public final class Store: Sendable {
    let db: DatabaseQueue
    public static var location: URL {
        URL.applicationSupportDirectory.appending(path: "Chrona/history.sqlite")
    }
    public let mode: TrackingMode
    public convenience init(url: URL = Store.location, readOnly: Bool = false, mode: TrackingMode = .personal) throws {
        try self.init(url: url, readOnly: readOnly, mode: mode, migrate: !readOnly)
    }
    public static func forClient(url: URL, mode: TrackingMode) throws -> Store {
        guard FileManager.default.fileExists(atPath: url.path) else { throw HistoryError.disabled }
        return try Store(url: url, readOnly: false, mode: mode, migrate: false)
    }
    private init(url: URL, readOnly: Bool, mode: TrackingMode, migrate: Bool) throws {
        self.mode = mode
        var configuration = Configuration()
        configuration.readonly = readOnly
        configuration.busyMode = .timeout(3)
        if migrate {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        }
        db = try DatabaseQueue(path: url.path, configuration: configuration)
        // A separate application ID prevents a copied/symlinked file being opened as the other mode.
        let isNew = try db.read { db -> Bool in
            let id = try Int.fetchOne(db, sql: "PRAGMA application_id") ?? 0
            let fresh = try !db.tableExists("sessions")
            guard mode == .personal ? id == 0 : (id == 0x4348_5250 || (fresh && id == 0 && migrate)) else {
                throw ModeError.wrongHistory
            }
            return fresh
        }
        guard migrate else { return }
        if isNew && mode == .professional {
            try db.write { try $0.execute(sql: "PRAGMA application_id = 0x43485250") }
        }
        var migrator = DatabaseMigrator()
        migrator.registerMigration("history-v1") { db in
            try db.execute(
                sql: """
                    CREATE TABLE apps(id TEXT PRIMARY KEY, name TEXT NOT NULL, category TEXT NOT NULL,
                    tags TEXT NOT NULL, groupName TEXT NOT NULL, color TEXT NOT NULL, rating TEXT NOT NULL,
                    ignored BOOLEAN NOT NULL, idleMinutes INTEGER NOT NULL, project TEXT NOT NULL);
                    CREATE TABLE sessions(id TEXT PRIMARY KEY, app TEXT NOT NULL REFERENCES apps(id),
                    start DATETIME NOT NULL, end DATETIME NOT NULL, project TEXT NOT NULL,
                    domain TEXT NOT NULL, reason TEXT NOT NULL, CHECK(end >= start));
                    CREATE INDEX sessionsEnd ON sessions(end);
                    CREATE INDEX byApp ON sessions(app,start);
                    CREATE TABLE settings(key TEXT PRIMARY KEY, value BLOB NOT NULL);
                    """)
        }
        migrator.registerMigration("long-session-index") { db in
            try db.execute(
                sql: """
                    CREATE INDEX sessionsLong ON sessions("end")
                    WHERE julianday("end") - julianday(start) >= 1
                    """)
        }
        migrator.registerMigration("reviewed-sessions") { db in
            try db.execute(
                sql: """
                    CREATE TABLE reviewedSessions (
                        id TEXT PRIMARY KEY NOT NULL REFERENCES sessions(id) ON DELETE CASCADE
                    ) WITHOUT ROWID;
                    CREATE TRIGGER resetSessionReview AFTER UPDATE ON sessions
                    BEGIN
                        DELETE FROM reviewedSessions WHERE id = OLD.id;
                    END;
                    """)
        }
        migrator.registerMigration("optional-environment") { db in
            try db.execute(sql: "ALTER TABLE sessions ADD COLUMN context TEXT")
        }
        migrator.registerMigration("session-purpose") { db in
            try db.execute(sql: "ALTER TABLE sessions ADD COLUMN purpose TEXT")
        }
        migrator.registerMigration("automatic-categories") { db in
            try db.execute(sql: "ALTER TABLE apps ADD COLUMN automaticCategory BOOLEAN")
        }
        if mode == .professional {
            migrator.registerMigration("professional-work") { db in
                try db.execute(
                    sql: """
                        CREATE TABLE workEntries(id TEXT PRIMARY KEY NOT NULL, title TEXT NOT NULL,
                            project TEXT NOT NULL, start DATETIME NOT NULL, end DATETIME NOT NULL,
                            timed BOOLEAN NOT NULL, CHECK(end > start));
                        CREATE INDEX workEnd ON workEntries(end);
                        """)
            }
            migrator.registerMigration("work-planning") { db in
                try db.execute(
                    sql: """
                        ALTER TABLE workEntries ADD COLUMN billable BOOLEAN;
                        ALTER TABLE workEntries ADD COLUMN planID TEXT;
                        CREATE INDEX workPlan ON workEntries(planID);
                        """)
            }
            migrator.registerMigration("work-labels") { db in
                try db.execute(
                    sql: """
                        ALTER TABLE workEntries ADD COLUMN tags TEXT;
                        ALTER TABLE workEntries ADD COLUMN team TEXT;
                        """)
            }
        }
        if mode == .personal {
            migrator.registerMigration("personal-journal") { db in
                try db.execute(
                    sql: """
                        CREATE TABLE journal(id TEXT PRIMARY KEY NOT NULL, kind TEXT NOT NULL,
                            start DATETIME NOT NULL, end DATETIME NOT NULL, text TEXT NOT NULL,
                            CHECK(end > start));
                        CREATE INDEX journalDate ON journal(start);
                        CREATE INDEX journalProjects ON sessions(start) WHERE project != '';
                        CREATE UNIQUE INDEX journalDaily ON journal(start) WHERE kind = 'daily';
                        """)
            }
        }
        try migrator.migrate(db)
    }
    public func save(_ app: AppInfo) throws { try db.write { try app.save($0) } }
    public func save(_ session: Session) throws {
        try db.write { db in
            if session.seconds < 0.001 { _ = try session.delete(db) } else { try session.save(db) }
        }
    }
    public func apps() throws -> [AppInfo] {
        try db.read { try AppInfo.order(Column("name").collating(.localizedCaseInsensitiveCompare)).fetchAll($0) }
    }
    public func set<T: Encodable & Sendable>(_ key: String, _ value: T) throws {
        let data = try JSONEncoder().encode(value)
        try db.write { try Self.put($0, key, data) }
    }
    static func put(_ db: Database, _ key: String, _ data: Data) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO settings VALUES (?,?)", arguments: [key, data])
    }
    static func value<T: Decodable>(_ db: Database, _ key: String, _ fallback: T) throws -> T {
        guard let data = try Data.fetchOne(db, sql: "SELECT value FROM settings WHERE key=?", arguments: [key])
        else { return fallback }
        return try JSONDecoder().decode(T.self, from: data)
    }
    public func get<T: Decodable & Sendable>(_ key: String, _ fallback: T) throws -> T {
        try db.read { try Self.value($0, key, fallback) }
    }
    // Bound the end-index scan even for the oldest day in a long archive. A session
    // ending later than the cutoff can overlap only if it lasted at least 24 hours.
    // The disjoint second branch uses the sparse index, including on DST boundaries.
    static let overlapping = """
        SELECT * FROM sessions
        WHERE "end" > ? AND "end" <= ? AND start < ?
        UNION ALL
        SELECT * FROM sessions
        WHERE "end" > ? AND start < ? AND julianday("end") - julianday(start) >= 1
        """

    static func bounds(_ interval: DateInterval) -> StatementArguments {
        let cutoff = interval.end.addingTimeInterval(86400)
        return [interval.start, cutoff, interval.end, cutoff, interval.end]
    }

    public func menu(
        at now: Date, current: Session?, apps: [String: AppInfo], focus: Int, idle: Int,
        chart: Bool, calendar: Calendar = .current
    ) throws -> MenuSnapshot {
        let interval = DateInterval(start: calendar.startOfDay(for: now), end: now)
        return try db.read { db in
            try MenuSnapshot(
                db: db, sql: "SELECT id, app, start, end FROM (\(Self.overlapping)) ORDER BY start",
                arguments: Self.bounds(interval), interval: interval, current: current, apps: apps,
                focus: focus, idle: idle, chart: chart, calendar: calendar)
        }
    }

    private static func rows(_ db: Database, _ interval: DateInterval?) throws -> [Session] {
        guard let interval else { return try Session.order(Column("start")).fetchAll(db) }
        return try Session.fetchAll(db, sql: overlapping + " ORDER BY start", arguments: bounds(interval))
    }
    /// Dashboard reads never need invoices, plans, licenses, goals or other
    /// settings. Select relevant rows before decoding sessions and honor
    /// cancellation as the user changes pages and periods.
    public func dashboard(_ interval: DateInterval?, filter: UsageFilter? = nil) throws -> Archive {
        try db.read { db in
            try Task.checkCancellation()
            let apps = try AppInfo.fetchAll(db)
            var sql = interval == nil ? "SELECT * FROM sessions" : "SELECT * FROM (\(Self.overlapping))"
            var arguments: StatementArguments = interval.map(Self.bounds) ?? []
            var fallback: Set<String>?
            if let filter {
                let ids = apps.filter(filter.matches).map(\.id)
                if ids.isEmpty { return Archive(apps: apps, sessions: [], mode: self.mode) }
                if ids.count <= 900 {
                    sql += " WHERE app IN (" + Array(repeating: "?", count: ids.count).joined(separator: ",") + ")"
                    arguments += StatementArguments(ids)
                } else {
                    fallback = Set(ids)
                }
            }
            let cursor = try Session.fetchCursor(db, sql: sql + " ORDER BY start", arguments: arguments)
            var rows = [Session]()
            var index = 0
            while let row = try cursor.next() {
                if index.isMultiple(of: 256) { try Task.checkCancellation() }
                if fallback?.contains(row.app) != false { rows.append(row) }
                index += 1
            }
            try Task.checkCancellation()
            return Archive(apps: apps, sessions: rows, mode: self.mode)
        }
    }

    public func history(_ interval: DateInterval? = nil, mcp: Bool = false) throws -> Archive {
        try db.read { db in
            if mcp, try !Self.value(db, "mcp", false) { throw HistoryError.disabled }
            let projects: [Project] = try Self.value(db, "projects", [])
            var sessions = try Self.rows(db, interval)
            if mcp {
                for i in sessions.indices { sessions[i].purpose = nil }
            }
            return Archive(
                apps: try AppInfo.fetchAll(db), sessions: sessions,
                projects: mcp ? projects.map { Project($0.id, client: $0.client, rate: $0.rate) } : projects,
                goals: try Self.value(db, "goals", []),
                workdays: try Self.value(db, "workdays", Set([2, 3, 4, 5, 6])),
                focusMinutes: try Self.value(db, "focus", 25), mode: self.mode,
                equipment: interval == nil && !mcp && self.mode == .personal
                    ? try Self.value(db, "equipment", []) : nil,
                licenses: interval == nil && !mcp && self.mode == .personal
                    ? try Self.value(db, "licenses", []) : nil,
                experiments: interval == nil && !mcp && self.mode == .personal
                    ? try Self.value(db, "experiments", []) : nil,
                workEntries: try interval == nil && !mcp && self.mode == .professional
                    && (try db.tableExists("workEntries"))
                    ? WorkEntry.order(Column("start")).fetchAll(db) : nil,
                business: interval == nil && !mcp && self.mode == .professional
                    ? try Self.value(db, "business", BusinessBook()) : nil,
                routine: interval == nil && !mcp && self.mode == .personal
                    ? try Self.value(db, "routine", Routine()) : nil,
                journal: try interval == nil && !mcp && self.mode == .personal && (try db.tableExists("journal"))
                    ? JournalEntry.order(Column("start"), Column("id")).fetchAll(db) : nil)
        }
    }
    /// Sum clipped intervals in SQLite, reading one result per app instead of decoding every session.
    /// GRDB stores these dates to milliseconds. Round each difference before addition to avoid
    /// accumulating Julian-day floating point errors over long periods.
    public func comparison(in interval: DateInterval, filter: UsageFilter? = nil, visibleOnly: Bool = false) throws
        -> Report
    {
        try db.read { db in
            var result = Report(Archive(apps: [], sessions: []))
            let apps = try AppInfo.fetchAll(db).filter {
                (!visibleOnly || (!$0.ignored && $0.id != Confidential.id)) && (filter?.matches($0) ?? true)
            }
            let categories = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0.category) })
            guard !categories.isEmpty else { return result }
            try Task.checkCancellation()
            let totals = try Row.fetchCursor(
                db,
                sql: """
                    SELECT app, SUM(CAST(ROUND(
                        (julianday(MIN("end", ?)) - julianday(MAX(start, ?))) * 86400000
                    ) AS INTEGER)) AS milliseconds
                    FROM (\(Self.overlapping))
                    GROUP BY app
                    """, arguments: StatementArguments([interval.end, interval.start]) + Self.bounds(interval))
            while let row = try totals.next() {
                try Task.checkCancellation()
                let id: String = row["app"]
                let ms: Int64 = row["milliseconds"]
                guard ms > 0, let category = categories[id] else { continue }
                let duration = Double(ms) / 1000
                result.total += duration
                result.apps[id, default: 0] += duration
                result.categories[category, default: 0] += duration
            }
            return result
        }
    }
    public func restore(_ archive: Archive) throws {
        try mode.validate(archive)
        let sorted = archive.sessions.sorted { $0.start < $1.start }
        let ids = Set(archive.apps.map(\.id))
        let latest = Date.now.addingTimeInterval(1)
        let entries = (archive.workEntries ?? []).sorted { $0.start < $1.start }
        let journal = archive.journal ?? []
        guard mode == .personal || archive.journal == nil,
            journal.allSatisfy(\.valid), Set(journal.map(\.id)).count == journal.count,
            mode == .professional || (archive.workEntries == nil && archive.business == nil),
            archive.business?.valid != false,
            Set(entries.map(\.id)).count == entries.count, entries.allSatisfy({ $0.valid(at: latest) }),
            zip(entries, entries.dropFirst()).allSatisfy({ $0.end <= $1.start }),
            ids.count == archive.apps.count, !ids.contains(""),
            archive.apps.allSatisfy({ (0...240).contains($0.idleMinutes) }),
            Set(sorted.map(\.id)).count == sorted.count,
            sorted.allSatisfy({
                ids.contains($0.app) && $0.seconds >= 0.0005 && $0.end <= latest
                    && $0.start >= Date(timeIntervalSince1970: 0)
            }),
            zip(sorted, sorted.dropFirst()).allSatisfy({ $0.end <= $1.start }),
            Set(archive.projects.map(\.id)).count == archive.projects.count,
            archive.projects.allSatisfy({
                !$0.id.isEmpty && $0.rate.isFinite && $0.rate >= 0 && ($0.budget ?? 0).isFinite
                    && ($0.budget ?? 0) >= 0
            }),
            Set(archive.goals.map(\.id)).count == archive.goals.count,
            archive.goals.allSatisfy({
                (1...44640).contains($0.minutes) && ["day", "week", "month"].contains($0.period)
                    && ($0.restDayMinutes == nil
                        || ($0.period == "day" && (1...1440).contains($0.restDayMinutes ?? 0)))
            }),
            mode == .personal
                || (archive.equipment == nil && archive.licenses == nil && archive.experiments == nil
                    && archive.routine == nil),
            archive.routine?.valid != false,
            Set((archive.licenses ?? []).map(\.id)).count == (archive.licenses ?? []).count,
            (archive.licenses ?? []).allSatisfy({ $0.valid(at: latest) }),
            Set((archive.equipment ?? []).map(\.id)).count == (archive.equipment ?? []).count,
            (archive.equipment ?? []).allSatisfy({ $0.valid(at: latest) }),
            Set((archive.experiments ?? []).map(\.id)).count == (archive.experiments ?? []).count,
            (archive.experiments ?? []).allSatisfy({
                (1...90).contains($0.days) && (1...24).contains($0.hour) && (0...1440).contains($0.limit)
                    && $0.start >= Date(timeIntervalSince1970: 0) && $0.start <= latest
            }),
            (archive.workdays ?? []).isSubset(of: Set(1...7)),
            (1...240).contains(archive.focusMinutes ?? 25)
        else { throw HistoryError.invalid }
        try db.write { db in
            try db.execute(sql: "DELETE FROM sessions; DELETE FROM apps; DELETE FROM settings")
            if self.mode == .professional {
                try db.execute(sql: "DELETE FROM workEntries")
                for row in entries { try row.insert(db) }
                if let book = archive.business { try Self.put(db, "business", JSONEncoder().encode(book)) }
            }
            if self.mode == .personal {
                try db.execute(sql: "DELETE FROM journal")
                for entry in journal { try entry.insert(db) }
            }
            for app in archive.apps { try app.insert(db) }
            for row in sorted { try row.insert(db) }
            try Self.put(db, "projects", JSONEncoder().encode(archive.projects))
            try Self.put(db, "goals", JSONEncoder().encode(archive.goals))
            if let routine = archive.routine {
                try Self.put(db, "routine", JSONEncoder().encode(routine))
                try Self.put(db, "timeOff", JSONEncoder().encode(routine.breaks ?? []))
            }
            if let gear = archive.equipment { try Self.put(db, "equipment", JSONEncoder().encode(gear)) }
            if let licenses = archive.licenses { try Self.put(db, "licenses", JSONEncoder().encode(licenses)) }
            if let experiments = archive.experiments {
                try Self.put(db, "experiments", JSONEncoder().encode(experiments))
            }
            if let days = archive.workdays { try Self.put(db, "workdays", JSONEncoder().encode(days)) }
            if let focus = archive.focusMinutes { try Self.put(db, "focus", JSONEncoder().encode(focus)) }
        }
    }
    /// Deleting time records must preserve app exclusions, rules and user preferences.
    public func clearHistory() throws {
        try db.write { db in
            try db.execute(
                sql:
                    "DELETE FROM sessions; DELETE FROM settings WHERE key IN ('categoryCheckpoints','storageTrend','inventory','ruleRecap','access.v1','clients.v1')"
            )
            if self.mode == .personal {
                var routine = try Self.value(db, "routine", Routine())
                try db.execute(sql: "DELETE FROM journal")
                routine.clearCheckIns()
                try Self.put(db, "routine", JSONEncoder().encode(routine))
            }
            if self.mode == .professional { try db.execute(sql: "DELETE FROM workEntries") }
        }
    }
    public func edit(_ row: Session) throws {
        try db.write { db in
            guard row.seconds >= 0.001, row.start >= Date(timeIntervalSince1970: 0), row.end <= Date.now,
                try Session.filter(
                    Column("id") != row.id && Column("end") > row.start && Column("start") < row.end
                ).fetchCount(db) == 0
            else { throw HistoryError.invalid }
            try row.update(db)
        }
    }
    public func remove(_ interval: DateInterval) throws {
        try db.write { db in
            if self.mode == .personal, let recap = try Self.value(db, "ruleRecap", nil as LocalRecap?),
                recap.range.intersects(interval)
            {
                try db.execute(sql: "DELETE FROM settings WHERE key='ruleRecap'")
            }
            for row in try Self.rows(db, interval) {
                _ = try row.delete(db)
                if row.start < interval.start {
                    var before = row
                    before.end = interval.start
                    try before.insert(db)
                }
                if row.end > interval.end {
                    var after = row
                    after.id = UUID().uuidString
                    after.start = interval.end
                    try after.insert(db)
                }
            }
        }
    }
}

extension Store {
    /// Pending and confirmed rows share the same snapshot. Keep the original times for editing.
    public func review(in interval: DateInterval, excluding active: String?) throws -> [ReviewItem] {
        try db.read { db in
            let query = """
                SELECT candidate.*,
                    EXISTS(SELECT 1 FROM reviewedSessions WHERE id = candidate.id) AS reviewed
                FROM (\(Self.overlapping)) AS candidate ORDER BY start DESC, id
                """
            let cursor = try Row.fetchCursor(db, sql: query, arguments: Self.bounds(interval))
            var items = [ReviewItem]()
            while let row = try cursor.next() {
                try Task.checkCancellation()
                let session = try Session(row: row)
                guard let reason = ReviewReason.flag(session, active: active) else { continue }
                items.append(ReviewItem(session: session, reason: reason, reviewed: row["reviewed"]))
            }
            return items
        }
    }

    public func setReviewed(_ reviewed: Bool, for item: ReviewItem) throws {
        try db.write { db in
            guard try Session.fetchOne(db, key: item.id) == item.session else { throw HistoryError.invalid }
            let sql =
                reviewed
                ? "INSERT OR IGNORE INTO reviewedSessions(id) VALUES (?)"
                : "DELETE FROM reviewedSessions WHERE id = ?"
            try db.execute(sql: sql, arguments: [item.id])
        }
    }
}

extension Store {
    /// Recheck each category inside one transaction. Never save an old copy of the other app rules.
    public func applyCategories(_ changes: [String: CategorySuggestion], review: CategoryReview) throws {
        guard mode == review.mode else { throw ModeError.wrongHistory }
        let eligible = Dictionary(
            uniqueKeysWithValues: review.apps.filter(\.usesAutomaticCategory).map { ($0.id, $0) })
        try db.write { db in
            for (id, suggestion) in changes {
                guard let old = eligible[id], suggestion.source != .manual || old.needsCategory else {
                    throw HistoryError.invalid
                }
                try db.execute(
                    sql:
                        "UPDATE apps SET category = ?, automaticCategory = ? WHERE id = ? AND category = ? AND automaticCategory IS ?",
                    arguments: [
                        suggestion.category, suggestion.source != .manual, id, old.category, old.automaticCategory,
                    ])
                guard db.changesCount == 1 else { throw HistoryError.invalid }
            }
        }
    }
}

public struct CategoryCheckpoint: Codable, Equatable, Sendable {
    public let date: Date
    public let classified: Int
    public let apps: Int
    public let timeShare: Double?
}

extension Store {
    public func firstActivity() throws -> [String: Date] {
        try db.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT app, MIN(start) AS earliest FROM sessions GROUP BY app")
            return Dictionary(uniqueKeysWithValues: rows.map { ($0["app"] as String, $0["earliest"] as Date) })
        }
    }

    public func categoryCheckpoints() throws -> [CategoryCheckpoint] {
        try get("categoryCheckpoints", [])
    }

    /// Store only two anonymous aggregates. Coverage compares the last thirty
    /// calendar days, including today. Sampling never stores names or domains.
    public func measureCategories(now: Date = .now, calendar cal: Calendar = .current) throws -> CategoryCheckpoint
    {
        guard let start = cal.date(byAdding: .day, value: -29, to: cal.startOfDay(for: now)) else {
            throw HistoryError.invalid
        }
        let totals = try comparison(in: DateInterval(start: start, end: now))
        let records = try apps().filter { $0.id != Confidential.id && !$0.ignored && totals.apps[$0.id] != nil }
        let review = CategoryReview(mode: mode, apps: records, seconds: totals.apps)
        let coverage = review.coverage()
        return CategoryCheckpoint(
            date: now, classified: coverage.count, apps: records.count, timeShare: coverage.timeShare)
    }
    public func recordCategories(_ item: CategoryCheckpoint) throws {
        guard item.apps > 0 else { return }
        try db.write { db in
            var recent: [CategoryCheckpoint] = try Self.value(db, "categoryCheckpoints", [])
            guard item.date > (recent.last?.date ?? .distantPast) else { return }
            recent.append(item)
            try Self.put(db, "categoryCheckpoints", JSONEncoder().encode(Array(recent.suffix(2))))
        }
    }
}

public struct StorageReading: Codable, Equatable, Sendable {
    public let date: Date
    public let allocated, reusable: Int64
    public var occupied: Int64 { allocated - reusable }
}

public struct RetentionPreview: Equatable, Sendable {
    public struct Impact: Equatable, Sendable {
        public let removed, clipped: Int
        public let seconds: Double
    }
    public let sessions: Impact
    public let tasks: Impact?
    public let habitDays, restDays, reflections, journalEntries: Int
}

extension Store {
    /// The main database's allocated pages include reusable space. Journal
    /// size and future file shrinkage cannot be inferred from a row count.
    public func storageReading(at date: Date = .now) throws -> StorageReading {
        try db.read { db in
            let size = try Int64.fetchOne(db, sql: "PRAGMA page_size") ?? 0
            let pages = try Int64.fetchOne(db, sql: "PRAGMA page_count") ?? 0
            let free = try Int64.fetchOne(db, sql: "PRAGMA freelist_count") ?? 0
            return StorageReading(date: date, allocated: size * pages, reusable: free * size)
        }
    }

    public func storageTrend() throws -> [StorageReading] {
        try get("storageTrend", [])
    }

    public func sampleStorage(at date: Date = .now, calendar cal: Calendar = .current) throws {
        let next = try storageReading(at: date)
        try db.write { db in
            var values: [StorageReading] = try Self.value(db, "storageTrend", [])
            if let recent = values.last, date <= recent.date || cal.isDate(date, inSameDayAs: recent.date) {
                return
            }
            values.append(next)
            try Self.put(db, "storageTrend", JSONEncoder().encode(Array(values.suffix(30))))
        }
    }

    public func previewRetention(before cutoff: Date, calendar cal: Calendar = .current) throws -> RetentionPreview
    {
        try db.read { db in
            func impact(_ work: Bool) throws -> RetentionPreview.Impact {
                try Task.checkCancellation()
                let table = work ? "workEntries" : "sessions"
                let sql = """
                    SELECT COUNT(*) AS affected,
                        COUNT(CASE WHEN "end" <= ? THEN 1 END) AS removed,
                        COALESCE(SUM(ROUND((julianday(MIN("end",?))-julianday(start))*86400000)),0) AS ms
                    FROM \(table) WHERE start < ?
                    """
                guard let row = try Row.fetchOne(db, sql: sql, arguments: [cutoff, cutoff, cutoff]) else {
                    throw HistoryError.invalid
                }
                let removed: Int = row["removed"]
                let affected: Int = row["affected"]
                let ms: Double = row["ms"]
                return .init(removed: removed, clipped: affected - removed, seconds: ms / 1000)
            }
            let day = Habit.key(cutoff, cal)
            let plan = self.mode == .personal ? try Self.value(db, "routine", Routine()) : Routine()
            var logs = 0
            var rest = 0
            for habit in plan.habits {
                logs += habit.minutes.keys.filter { $0 < day }.count
                rest += habit.rest.filter { $0 < day }.count
            }
            return RetentionPreview(
                sessions: try impact(false), tasks: self.mode == .professional ? try impact(true) : nil,
                habitDays: logs, restDays: rest,
                reflections: plan.reflections?.keys.filter { $0 / 10 < day }.count ?? 0,
                journalEntries: self.mode == .personal
                    ? try JournalEntry.filter(Column("start") < cutoff).fetchCount(db) : 0)
        }
    }

    /// Scheduled cleanup follows the user's existing retention setting. Keep
    /// foreground and optional task ledgers consistent in one transaction.
    public func retainHistory(from cutoff: Date, calendar cal: Calendar = .current) throws {
        guard cutoff <= Date(), cutoff.timeIntervalSince1970 >= 0 else { throw HistoryError.invalid }
        try db.write { db in
            try db.execute(sql: "DELETE FROM sessions WHERE end <= ?", arguments: [cutoff])
            try db.execute(sql: "UPDATE sessions SET start = ? WHERE start < ?", arguments: [cutoff, cutoff])
            if self.mode == .professional {
                try db.execute(sql: "DELETE FROM workEntries WHERE end <= ?", arguments: [cutoff])
                try db.execute(
                    sql: "UPDATE workEntries SET start = ? WHERE start < ?", arguments: [cutoff, cutoff])
            } else {
                try db.execute(sql: "DELETE FROM journal WHERE start < ?", arguments: [cutoff])
                if let recap = try Self.value(db, "ruleRecap", nil as LocalRecap?), recap.range.start < cutoff {
                    try db.execute(sql: "DELETE FROM settings WHERE key='ruleRecap'")
                }
                if var log = try Self.value(db, "inventory", nil as InventoryLog?) {
                    log.prune(cutoff)
                    try Self.put(db, "inventory", JSONEncoder().encode(log))
                }
                let old = try Self.value(db, "routine", Routine())
                var next = old
                next.prune(before: cutoff, calendar: cal)
                if old != next { try Self.put(db, "routine", JSONEncoder().encode(next)) }
            }
        }
    }
}
