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
    public init(
        title: String, project: String, start: Date, end: Date, timed: Bool = false, billable: Bool? = nil,
        planID: String? = nil
    ) {
        self.billable = billable
        self.planID = planID
        self.id = UUID().uuidString
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.project = project
        self.start = start
        self.end = end
        self.timed = timed
    }
    public var seconds: Double { end.timeIntervalSince(start) }
    func valid(at now: Date) -> Bool {
        !id.isEmpty && (planID == nil || UUID(uuidString: planID ?? "") != nil)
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
    public func workEntries(in range: DateInterval? = nil) throws -> [WorkEntry] {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try db.read { db in
            var rows = WorkEntry.order(Column("start"))
            if let range { rows = rows.filter(Column("start") < range.end && Column("end") > range.start) }
            return try rows.fetchAll(db)
        }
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
        appSeconds = report.total
        var index = 0
        for entry in entries {
            guard let row = entry.clipped(to: range) else { continue }
            taskSeconds += row.seconds
            while index < report.sessions.count, report.sessions[index].end <= row.start { index += 1 }
            var n = index
            while n < report.sessions.count, report.sessions[n].start < row.end {
                let app = report.sessions[n]
                overlap += max(0, min(app.end, row.end).timeIntervalSince(max(app.start, row.start)))
                n += 1
            }
        }
    }
}
