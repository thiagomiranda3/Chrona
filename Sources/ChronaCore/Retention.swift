import Foundation
import GRDB

public struct RetentionPolicy: Codable, Sendable, Equatable {
    public enum Kind: String, CaseIterable, Sendable {
        case sessions, domains, context, purpose, tasks, journal, habits, ratings, versions, recap, access
        public static func available(_ mode: TrackingMode) -> [Kind] {
            let common: [Kind] = [.sessions, .domains, .context, .purpose, .access]
            return common + (mode == .professional ? [.tasks] : [.journal, .habits, .ratings, .versions, .recap])
        }
    }
    public var base: Int
    public var periods = [String: Int]()
    public var apps = [String: Int]()
    public var categories = [String: Int]()
    public init(base: Int = 0) { self.base = base }
    public var valid: Bool {
        let periodsValid = periods.allSatisfy { Kind(rawValue: $0.key) != nil && (0...36500).contains($0.value) }
        return periodsValid && (0...36500).contains(base)
            && [apps, categories].allSatisfy {
                $0.count <= 1000
                    && $0.allSatisfy {
                        !$0.key.isEmpty && $0.key.utf8.count <= 2048 && (0...36500).contains($0.value)
                    }
            }
    }
    public var active: Bool {
        base > 0 || [apps, categories, periods].contains { $0.values.contains { $0 > 0 } }
    }
    public func days(_ kind: Kind) -> Int {
        if let days = periods[kind.rawValue] { return days }
        switch kind {
        case .context, .domains, .purpose: return 0  // These fields disappear with their session unless shortened explicitly.
        default: return base
        }
    }
    public func duration(for app: AppInfo) -> Int {
        apps[app.id] ?? categories[app.category] ?? days(.sessions)
    }
}

extension Store {
    public func retention(
        _ policy: RetentionPolicy, at now: Date, calendar: Calendar = .current,
        apply: Bool = false
    ) throws -> RetentionPreview {
        guard policy.valid, now <= Date(), now.timeIntervalSince1970 > 0 else { throw HistoryError.invalid }
        let operation: @Sendable (Database) throws -> RetentionPreview = { db in
            try self.retentionChanges(db, policy: policy, apply: apply, calendar: calendar) { days in
                guard days > 0 else { return nil }
                return calendar.date(byAdding: .day, value: -days, to: now)
            }
        }
        return try apply ? db.write(operation) : db.read(operation)
    }

    func retentionChanges(
        _ db: Database, policy: RetentionPolicy, apply: Bool, calendar: Calendar,
        cutoff: (Int) -> Date?
    ) throws -> RetentionPreview {
        func date(_ kind: RetentionPolicy.Kind) -> Date? { cutoff(policy.days(kind)) }
        var extra = [String: Int]()
        func impact(_ table: String, _ limit: Date?, _ ids: [String] = []) throws -> RetentionPreview.Impact {
            try Task.checkCancellation()
            var removed = 0
            var clipped = 0
            var seconds = 0.0
            let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
            let clause = ids.isEmpty ? "" : " AND app IN (\(placeholders))"
            if let limit {
                let sql = """
                    SELECT COUNT(*) AS affected,
                        COUNT(CASE WHEN "end" <= ? THEN 1 END) AS removed,
                        COALESCE(SUM(ROUND((julianday(MIN("end",?))-julianday(start))*86400000)),0) AS ms
                    FROM \(table) WHERE start < ? \(clause)
                    """
                let args = StatementArguments([limit, limit, limit]) + StatementArguments(ids)
                guard let row = try Row.fetchOne(db, sql: sql, arguments: args) else { throw HistoryError.invalid }
                removed = row["removed"]
                clipped = (row["affected"] as Int) - removed
                seconds = (row["ms"] as Double) / 1000
                if apply && removed > 0 {
                    try db.execute(
                        sql: "DELETE FROM \(table) WHERE end <= ? \(clause)",
                        arguments: StatementArguments([limit]) + StatementArguments(ids))
                }
                if apply && clipped > 0 {
                    try db.execute(
                        sql: "UPDATE \(table) SET start=? WHERE start < ? \(clause)",
                        arguments: StatementArguments([limit, limit]) + StatementArguments(ids))
                }
            }
            if table == "sessions" {
                for kind in [RetentionPolicy.Kind.domains, .context, .purpose] {
                    guard let until = date(kind), until > (limit ?? .distantPast) else { continue }
                    let field = kind == .domains ? "domain" : kind.rawValue
                    let test = kind == .domains ? "domain <> ''" : "\(field) IS NOT NULL"
                    let clear = kind == .domains ? "''" : "NULL"
                    let end = limit == nil ? "" : " AND end > ?"
                    let condition = "WHERE end <= ? \(end) AND \(test) \(clause)"
                    let args = StatementArguments([until, limit].compactMap { $0 }) + StatementArguments(ids)
                    let count =
                        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sessions " + condition, arguments: args)
                        ?? 0
                    extra[kind.rawValue, default: 0] += count
                    if apply && count > 0 {
                        try db.execute(sql: "UPDATE sessions SET \(field)=\(clear) " + condition, arguments: args)
                    }
                }
            }
            return .init(removed: removed, clipped: clipped, seconds: seconds)
        }

        var visits = RetentionPreview.Impact(removed: 0, clipped: 0, seconds: 0)
        if policy.apps.isEmpty && policy.categories.isEmpty {
            visits = try impact("sessions", date(.sessions))
        } else {
            let groups = Dictionary(grouping: try AppInfo.fetchAll(db), by: { policy.duration(for: $0) })
            for (days, apps) in groups {
                for start in stride(from: 0, to: apps.count, by: 400) {
                    let ids = apps[start...].prefix(400).map(\.id)
                    let part = try impact("sessions", cutoff(days), ids)
                    visits = .init(
                        removed: visits.removed + part.removed, clipped: visits.clipped + part.clipped,
                        seconds: visits.seconds + part.seconds)
                }
            }
        }
        var entries = 0
        var habits = 0
        var rest = 0
        var ratings = 0
        if mode == .personal {
            if let limit = date(.journal) {
                let old = JournalEntry.filter(Column("start") < limit)
                entries = try old.fetchCount(db)
                if apply && entries > 0 { _ = try old.deleteAll(db) }
            }
            if let limit = date(.recap), let recap = try Self.value(db, "ruleRecap", nil as LocalRecap?),
                recap.range.start < limit
            {
                extra["recap"] = 1
                if apply { try db.execute(sql: "DELETE FROM settings WHERE key='ruleRecap'") }
            }
            if let limit = date(.versions), var log = try Self.value(db, "inventory", nil as InventoryLog?) {
                let before = log.events.count
                log.prune(limit)
                extra["versions"] = before - log.events.count
                if apply && before > log.events.count { try Self.put(db, "inventory", JSONEncoder().encode(log)) }
            }
            if date(.habits) != nil || date(.ratings) != nil {
                let old = try Self.value(db, "routine", Routine())
                var next = old
                next.prune(habitsBefore: date(.habits), ratingsBefore: date(.ratings), calendar: calendar)
                for (a, b) in zip(old.habits, next.habits) {
                    habits += a.minutes.count - b.minutes.count
                    rest += a.rest.count - b.rest.count
                }
                ratings = (old.reflections?.count ?? 0) - (next.reflections?.count ?? 0)
                ratings += (old.feedback?.count ?? 0) - (next.feedback?.count ?? 0)
                ratings += (old.dismissedReturns?.count ?? 0) - (next.dismissedReturns?.count ?? 0)
                if apply && next != old { try Self.put(db, "routine", JSONEncoder().encode(next)) }
            }
        }
        if let limit = date(.access) {
            let all = try Self.value(db, "access.v1", [AccessEvent]())
            let kept = all.filter { $0.date >= limit }
            extra["access"] = all.count - kept.count
            if apply && kept.count < all.count { try Self.put(db, "access.v1", JSONEncoder().encode(kept)) }
        }
        if mode == .professional, let limit = date(.tasks) {
            let count = try Self.clearReported(
                db, before: StaffMember.dayKey(limit, calendar: calendar), apply: apply)
            if count > 0 { extra["reported"] = count }
        }
        let tasks = mode == .professional ? try impact("workEntries", date(.tasks)) : nil
        return RetentionPreview(
            sessions: visits, tasks: tasks, habitDays: habits, restDays: rest,
            reflections: ratings, journalEntries: entries, other: extra)
    }
}
