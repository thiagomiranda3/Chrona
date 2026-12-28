import Foundation
import GRDB

public struct WorkEntry: Identifiable, Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    public static let databaseTableName = "workEntries"
    public let id: String
    public var title: String
    public var project: String
    public var start: Date
    public var end: Date
    public let timed: Bool
    public var billable: Bool?
    public var planID: String?
    public var tags: String?
    public var team: String?
    public var labels: [String] {
        var seen = Set<String>()
        let values = (tags ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return values.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
    public var validLabels: Bool {
        guard (team?.count ?? 0) <= 80, (tags?.count ?? 0) <= 1200,
            (team ?? "").rangeOfCharacter(from: .controlCharacters) == nil,
            (tags ?? "").rangeOfCharacter(from: .controlCharacters) == nil
        else { return false }
        let normalized = labels
        return normalized.count <= 20 && normalized.allSatisfy { $0.count <= 60 }
    }
    public mutating func cleanLabels() {
        let result = labels.joined(separator: ", ")
        tags = result.isEmpty ? nil : result
        let name = (team ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        team = name.isEmpty ? nil : name
    }
    public func matches(team selected: String?, tag: String?) -> Bool {
        if let selected, (team ?? "").caseInsensitiveCompare(selected) != .orderedSame { return false }
        if let tag { return labels.contains { $0.caseInsensitiveCompare(tag) == .orderedSame } }
        return true
    }
    public init(
        title: String, project: String, start: Date, end: Date, timed: Bool = false, billable: Bool? = nil,
        planID: String? = nil, tags: String? = nil, team: String? = nil
    ) {
        self.billable = billable
        self.planID = planID
        self.tags = tags
        self.team = team
        self.id = UUID().uuidString
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.project = project
        self.start = start
        self.end = end
        self.timed = timed
    }
    public var seconds: Double { end.timeIntervalSince(start) }
    func valid(at now: Date) -> Bool {
        validLabels && !id.isEmpty && (planID == nil || UUID(uuidString: planID ?? "") != nil)
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 200
            && start.timeIntervalSince1970 >= 0 && seconds >= 0.001 && end <= now
    }
    public func clipped(to range: DateInterval?) -> Self? {
        guard let range else { return self }
        var row = self
        row.start = max(start, range.start)
        row.end = min(end, range.end)
        return row.seconds > 0 ? row : nil
    }
}

public enum WorkError: Error { case invalid, overlap, stale }

extension Store {
    static func workRows(in range: DateInterval?, excluding running: String?) -> QueryInterfaceRequest<
        WorkEntry
    > {
        var rows = WorkEntry.order(Column("start"))
        if let range { rows = rows.filter(Column("start") < range.end && Column("end") > range.start) }
        if let running { rows = rows.filter(Column("id") != running) }
        return rows
    }

    public func workEntries(in range: DateInterval? = nil) throws -> [WorkEntry] {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try db.read { db in
            try Self.workRows(in: range, excluding: nil).fetchAll(db)
        }
    }

    /// Bound reads to one visible month or week and preserve cancellation across the database read.
    public func workCalendar(
        containing date: Date, weekly: Bool, plans: [WorkPlan], projects: [Project],
        workspace: String?, running: String?, calendar: Calendar
    ) async throws -> WorkCalendar {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try Task.checkCancellation()
        guard let span = calendar.dateInterval(of: weekly ? .weekOfYear : .month, for: date) else {
            throw WorkError.invalid
        }
        var names = [String: String]()
        if workspace != nil {
            for project in projects where names[project.id] == nil { names[project.id] = project.workspace ?? "" }
        }
        let spaces = names
        let entries = try await db.read { db in
            try Task.checkCancellation()
            let cursor = try Self.workRows(in: span, excluding: running).fetchCursor(db)
            var rows = [WorkEntry]()
            var count = 0
            while let row = try cursor.next() {
                if count.isMultiple(of: 128) { try Task.checkCancellation() }
                count += 1
                if workspace == nil || workspace == (spaces[row.project] ?? "") { rows.append(row) }
            }
            return rows
        }
        try Task.checkCancellation()
        let matching = try plans.filter { plan in
            try Task.checkCancellation()
            return workspace == nil || workspace == (spaces[plan.project] ?? "")
        }
        return try WorkCalendar(
            span: span, plans: matching, entries: entries, calendar: calendar,
            checking: Task.checkCancellation)
    }

    /// Load the saved rows and available plans together. Keep the original dates for editing.
    public func taskSnapshot(report: Report, range: DateInterval?, running: String?) async throws
        -> (entries: [WorkEntry], summary: WorkSummary, plans: [WorkPlan])
    {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try Task.checkCancellation()
        let (plans, rows) = try await db.read { db in
            let plans = try Self.value(db, "business", BusinessBook()).plans
            try Task.checkCancellation()
            return (plans, try Self.workRows(in: range, excluding: running).fetchAll(db))
        }
        try Task.checkCancellation()
        let summary = try WorkSummary(entries: rows, report: report, range: range) { try Task.checkCancellation() }
        let newestFirst = Array(rows.reversed())
        try Task.checkCancellation()
        return (newestFirst, summary, plans)
    }

    /// Read invoices, expenses and entries in one snapshot, then release the database before grouping.
    public func timesheetSnapshot(
        projects: [Project], range: DateInterval?, running: String?, workspace: String? = nil,
        client: String? = nil, project: String? = nil, team: String? = nil, tag: String? = nil
    ) async throws -> (BusinessBook, Timesheet) {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try Task.checkCancellation()
        let (book, entries) = try await db.read { db in
            let book = try Self.value(db, "business", BusinessBook())
            try Task.checkCancellation()
            let entries = try Self.workRows(in: range, excluding: running).fetchAll(db)
            return (book, entries)
        }
        try Task.checkCancellation()
        let sheet = try Timesheet(
            entries: entries, projects: projects, book: book, range: range,
            workspace: workspace, client: client, project: project, team: team, tag: tag,
            check: { try Task.checkCancellation() })
        try Task.checkCancellation()
        return (book, sheet)
    }

    /// A timer saves elapsed time, never a promise to keep counting across a crash.
    @discardableResult public func saveWork(
        _ row: WorkEntry, replacing previous: WorkEntry? = nil, now: Date = .now
    ) throws -> WorkEntry {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard row.valid(at: now) else { throw WorkError.invalid }
        return try db.write { db in
            if previous != nil { try Self.checkUnbilled(db, row.id) }
            guard try WorkEntry.fetchOne(db, key: row.id) == previous else { throw WorkError.stale }
            guard
                try WorkEntry.filter(
                    Column("id") != row.id && Column("start") < row.end && Column("end") > row.start
                )
                .fetchCount(db) == 0
            else { throw WorkError.overlap }
            try row.save(db)
            guard let saved = try WorkEntry.fetchOne(db, key: row.id) else { throw WorkError.stale }
            return saved
        }
    }

    public func deleteWork(_ row: WorkEntry) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            try Self.checkUnbilled(db, row.id)
            guard try WorkEntry.fetchOne(db, key: row.id) == row else { throw WorkError.stale }
            _ = try row.delete(db)
        }
    }

    public func pruneWork(before cutoff: Date) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            try Self.clearReported(db, before: StaffMember.dayKey(cutoff))
            try db.execute(sql: "DELETE FROM workEntries WHERE end <= ?", arguments: [cutoff])
            try db.execute(sql: "UPDATE workEntries SET start = ? WHERE start < ?", arguments: [cutoff, cutoff])
        }
    }
}

/// Both ledgers are chronological and internally non-overlapping. Count shared seconds just once.
public struct WorkSummary: Sendable {
    public private(set) var taskSeconds = 0.0
    public private(set) var overlap = 0.0
    public let appSeconds: Double
    public var combined: Double { appSeconds + taskSeconds - overlap }

    public init(entries: [WorkEntry], report: Report, range: DateInterval?) {
        self.init(entries: entries, report: report, range: range, check: {})
    }

    init(entries: [WorkEntry], report: Report, range: DateInterval?, check: () throws -> Void) rethrows {
        appSeconds = report.total
        var index = 0
        for (offset, entry) in entries.enumerated() {
            if offset.isMultiple(of: 256) { try check() }
            guard let row = entry.clipped(to: range) else { continue }
            taskSeconds += row.seconds
            while index < report.sessions.count, report.sessions[index].end <= row.start {
                if index.isMultiple(of: 512) { try check() }
                index += 1
            }
            var n = index
            while n < report.sessions.count, report.sessions[n].start < row.end {
                if n.isMultiple(of: 512) { try check() }
                let app = report.sessions[n]
                overlap += max(0, min(app.end, row.end).timeIntervalSince(max(app.start, row.start)))
                n += 1
            }
        }
    }
}

/// An explicit decision about one completed timer. Never adjust the foreground ledger.
public struct IdleReview: Sendable, Identifiable {
    public var id: String { entry.id }
    public let entry: WorkEntry
    public let idle: [DateInterval]
    public let remaining: [DateInterval]
    public var seconds: Double { idle.reduce(0) { $0 + $1.duration } }

    public init?(_ entry: WorkEntry, gaps: [DateInterval]) {
        guard entry.timed, entry.end > entry.start else { return nil }
        var merged = [DateInterval]()
        for item in gaps.sorted(by: { $0.start < $1.start }) {
            let a = max(entry.start, item.start)
            let b = min(entry.end, item.end)
            guard b.timeIntervalSince(a) >= 0.001 else { continue }
            if let prev = merged.last, a <= prev.end {
                merged[merged.count - 1] = DateInterval(start: prev.start, end: max(prev.end, b))
            } else {
                merged.append(DateInterval(start: a, end: b))
            }
        }
        guard !merged.isEmpty else { return nil }
        var cursor = entry.start
        var kept = [DateInterval]()
        for gap in merged {
            if gap.start.timeIntervalSince(cursor) >= 0.001 {
                kept.append(DateInterval(start: cursor, end: gap.start))
            }
            cursor = gap.end
        }
        if entry.end.timeIntervalSince(cursor) >= 0.001 {
            kept.append(DateInterval(start: cursor, end: entry.end))
        }
        self.entry = entry
        idle = merged
        remaining = kept
    }
}

extension Store {
    public func excludeIdle(_ review: IdleReview) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            let original = review.entry
            try Self.checkUnbilled(db, original.id)
            guard try WorkEntry.fetchOne(db, key: original.id) == original else { throw WorkError.stale }
            _ = try original.delete(db)
            for (index, span) in review.remaining.enumerated() {
                var row =
                    index == 0
                    ? original
                    : WorkEntry(
                        title: original.title, project: original.project, start: span.start, end: span.end,
                        timed: true, billable: original.billable, planID: original.planID,
                        tags: original.tags, team: original.team)
                row.start = span.start
                row.end = span.end
                try row.insert(db)
            }
        }
    }
}
