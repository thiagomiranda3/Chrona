import Foundation
import GRDB

/// Calendar notes have no link to a particular session, so they still describe
/// the same time after a user splits, reclassifies or merges a visit.
public struct JournalEntry: Codable, FetchableRecord, PersistableRecord, Identifiable, Equatable, Sendable {
    public static let databaseTableName = "journal"
    public enum Kind: String, Codable, CaseIterable, Sendable, DatabaseValueConvertible {
        case daily, note, milestone, capsule, phase
    }
    public let id: String
    public let kind: Kind
    public var start: Date
    public var end: Date
    public var text: String

    public init(_ kind: Kind, start: Date, end: Date, text: String = "") {
        id = UUID().uuidString
        self.kind = kind
        self.start = start
        self.end = end
        self.text = text
    }

    public func sealed(at date: Date) -> Bool { kind == .capsule && end > date }
    public var valid: Bool {
        guard UUID(uuidString: id) != nil, start.timeIntervalSince1970 >= 0,
            end.timeIntervalSince1970 < 253_402_300_800, end.timeIntervalSince(start) >= 0.001,
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= 65536
        else { return false }
        switch kind {
        case .daily: return end.timeIntervalSince(start) <= 26 * 3600
        case .phase: return text.count <= 120
        default: return true
        }
    }
}

public struct JournalDraft: Sendable {
    public struct Activity: Sendable, Equatable, Identifiable {
        public var id: Date { range.start }
        public let range: DateInterval
        public let recorded: TimeInterval
        public let category: String?
        public let share: Double
        public let tags: [String]
        public let names: [String]
    }
    public let activities: [Activity]
    public struct Block: Sendable {
        public let range: DateInterval
        public let names: [String]
        public let recorded: TimeInterval
        public var gap: Bool { names.isEmpty }
    }
    public let blocks: [Block]
    public let range: DateInterval
    public let recorded: TimeInterval
    public var missing: TimeInterval { max(0, range.duration - recorded) }

    /// Five-minute gaps split blocks. Shorter gaps still count as missing
    /// and never contribute to the total or to any application's time.
    public init(_ input: Archive, during range: DateInterval) {
        self.range = range
        var apps = [String: AppInfo]()
        var tags = [String: Set<String>]()
        for app in input.apps where !app.ignored && app.id != Confidential.id {
            apps[app.id] = app
            let values = app.tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            tags[app.id] = Set(
                values.filter {
                    !$0.isEmpty && $0.count <= 60 && $0.rangeOfCharacter(from: .controlCharacters) == nil
                })
        }
        var suggested = [Activity]()
        var labels = [String: Double]()
        var categories = [String: Double]()
        var result = [Block]()
        var cursor = range.start
        var start = cursor
        var totals = [String: Double]()
        var total: Double = 0
        func finish() {
            if !totals.isEmpty {
                let top = totals.keys.sorted { a, b in
                    let x = totals[a, default: 0]
                    let y = totals[b, default: 0]
                    return x == y ? a < b : x > y
                }
                result.append(
                    Block(
                        range: .init(start: start, end: cursor),
                        names: Array(top.prefix(3)), recorded: totals.values.reduce(0, +)))
                let amount = totals.values.reduce(0, +)
                let ranked = categories.keys.sorted {
                    categories[$0] == categories[$1]
                        ? $0 < $1 : categories[$0, default: 0] > categories[$1, default: 0]
                }
                let best = ranked.first
                let share = best.map { categories[$0, default: 0] / amount } ?? 0
                let relevant = labels.keys.filter { labels[$0, default: 0] >= amount * 0.2 }.sorted {
                    labels[$0] == labels[$1] ? $0 < $1 : labels[$0, default: 0] > labels[$1, default: 0]
                }
                suggested.append(
                    Activity(
                        range: DateInterval(start: start, end: cursor), recorded: amount,
                        category: share > 0.5 ? best : nil, share: share, tags: Array(relevant.prefix(3)),
                        names: Array(top.prefix(3))))
                totals.removeAll(keepingCapacity: true)
                categories.removeAll(keepingCapacity: true)
                labels.removeAll(keepingCapacity: true)
            }
        }
        for row in input.sessions.sorted(by: { $0.start < $1.start }) {
            guard let app = apps[row.app], let value = row.clipped(to: range) else { continue }
            let from = max(cursor, value.start)
            guard value.end > from else { continue }
            if from.timeIntervalSince(cursor) >= 300 || (totals.isEmpty && from > cursor) {
                finish()
                result.append(Block(range: .init(start: cursor, end: from), names: [], recorded: 0))
            }
            if totals.isEmpty { start = from }
            let duration = value.end.timeIntervalSince(from)
            totals[app.name, default: 0] += duration
            let category = value.purpose?.rawValue ?? app.category
            if category != AppInfo.uncategorized && category != AppInfo.otherApps && !category.isEmpty {
                categories[category, default: 0] += duration
            }
            for tag in tags[row.app] ?? [] { labels[tag, default: 0] += duration }
            total += duration
            cursor = value.end
        }
        finish()
        if cursor < range.end {
            result.append(Block(range: .init(start: cursor, end: range.end), names: [], recorded: 0))
        }
        blocks = result
        activities = suggested
        recorded = total
    }
}

public struct JournalHit: Identifiable, Sendable {
    public let id: String
    public let start, end: Date
    public let text: String
    public let entry: JournalEntry?

    public static func topic(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        for prefix in [
            "quando comecei a aprender ", "quando eu comecei a aprender ", "quando comecei a usar ",
            "quando eu comecei a usar ", "quando comecei ", "quando usei ",
            "when did i start learning ", "when did i start using ", "when did i start ",
            "when did i first use ",
        ] {
            if value.lowercased().hasPrefix(prefix) {
                return String(value.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return value
    }
}

extension Store {
    public func saveJournal(_ value: JournalEntry, replacing old: JournalEntry? = nil) throws {
        guard mode == .personal else { throw ModeError.wrongHistory }
        guard value.valid, old == nil || (value.id == old?.id && value.kind == old?.kind)
        else { throw HistoryError.invalid }
        try db.write { db in
            guard try JournalEntry.fetchOne(db, key: value.id) == old else { throw ProtectionError.changed }
            if value.kind == .daily,
                try JournalEntry.filter(Column("kind") == "daily")
                    .filter(Column("start") == value.start && Column("id") != value.id).fetchCount(db) > 0
            {
                throw ProtectionError.changed
            }
            try value.save(db)
        }
    }

    public func removeJournal(_ old: JournalEntry) throws {
        guard mode == .personal else { throw ModeError.wrongHistory }
        try db.write { db in
            guard try JournalEntry.fetchOne(db, key: old.id) == old else { throw ProtectionError.changed }
            _ = try old.delete(db)
        }
    }

    public func journal(_ kind: JournalEntry.Kind? = nil, in range: DateInterval? = nil, limit: Int = 100) throws
        -> [JournalEntry]
    {
        guard mode == .personal else { throw ModeError.wrongHistory }
        return try db.read { db in
            var query = JournalEntry.all()
            if let kind { query = query.filter(Column("kind") == kind.rawValue) }
            if let range { query = query.filter(Column("start") < range.end && Column("end") > range.start) }
            return try query.order(Column("start").desc, Column("id")).limit(max(1, min(limit, 500))).fetchAll(db)
        }
    }

    public func journalForDay(_ range: DateInterval) throws -> [JournalEntry] {
        guard mode == .personal else { throw ModeError.wrongHistory }
        return try db.read { db in
            try JournalEntry.fetchAll(
                db,
                sql: """
                    SELECT * FROM journal WHERE
                        (kind IN ('daily','milestone') AND start >= ? AND start < ?)
                        OR (kind = 'capsule' AND end >= ? AND end < ?)
                        OR (kind = 'note' AND start < ? AND end > ?)
                    ORDER BY kind = 'daily' DESC, start DESC LIMIT 100
                    """, arguments: [range.start, range.end, range.start, range.end, range.end, range.start])
        }
    }

    public func searchJournal(_ query: String, now: Date = .now, categories: [String: String] = [:]) throws
        -> [JournalHit]
    {
        guard mode == .personal else { throw ModeError.wrongHistory }
        let topic = JournalHit.topic(query)
        guard !topic.isEmpty else { return [] }
        return try db.read { db in
            var hits = [JournalHit]()
            let entries = try JournalEntry.order(Column("start"), Column("id")).fetchCursor(db)
            while let entry = try entries.next() {
                try Task.checkCancellation()
                if !entry.sealed(at: now) && entry.text.localizedStandardContains(topic) {
                    hits.append(
                        .init(
                            id: "j" + entry.id, start: entry.start, end: entry.end, text: entry.text, entry: entry)
                    )
                    if hits.count == 50 { break }
                }
            }
            let apps = try AppInfo.fetchAll(db).filter { !$0.ignored && $0.id != Confidential.id }
            let visible = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0.name) })
            let matched = Set(
                apps.filter {
                    [$0.name, $0.tags, $0.category, categories[$0.category] ?? ""].contains {
                        $0.localizedStandardContains(topic)
                    }
                }.map(\.id))
            // Read only the earliest matches for each app via the existing byApp
            // index. The project pass uses a sparse date index, even for a miss.
            func add(_ row: Row, name: String) {
                let id: String = row["id"]
                let project: String = row["project"]
                let title = project.isEmpty ? name : name + " · " + project
                hits.append(.init(id: "s" + id, start: row["start"], end: row["end"], text: title, entry: nil))
            }
            for app in matched {
                try Task.checkCancellation()
                guard let name = visible[app] else { continue }
                let cursor = try Row.fetchCursor(
                    db,
                    sql: """
                        SELECT id, start, end, project FROM sessions
                        WHERE app = ? AND end > start ORDER BY start LIMIT 50
                        """, arguments: [app])
                while let row = try cursor.next() { add(row, name: name) }
            }
            var count = 0
            let cursor = try Row.fetchCursor(
                db,
                sql: """
                    SELECT id, start, end, app, project FROM sessions
                    WHERE project != '' AND end > start ORDER BY start
                    """)
            while let row = try cursor.next() {
                try Task.checkCancellation()
                let app: String = row["app"]
                guard !matched.contains(app), let name = visible[app] else { continue }
                let project: String = row["project"]
                guard project.localizedStandardContains(topic) else { continue }
                add(row, name: name)
                count += 1
                if count == 50 { break }
            }
            hits.sort { a, b in a.start == b.start ? a.id < b.id : a.start < b.start }
            return Array(hits.prefix(50))
        }
    }
}

public struct PhaseSummary: Sendable {
    public let total, focus: TimeInterval
    public let switches, days, length: Int
    public let top: String?
    public var average: Double { total / Double(length) }

    public init(
        store: Store, phase: JournalEntry, focus minutes: Int, now: Date = .now, calendar: Calendar = .current
    ) throws {
        guard store.mode == .personal else { throw ModeError.wrongHistory }
        guard phase.kind == .phase, phase.valid, phase.start < now else { throw HistoryError.invalid }
        let interval = DateInterval(start: phase.start, end: min(now, phase.end))
        let raw = try store.dashboard(interval)
        let apps = raw.apps.filter { !$0.ignored && $0.id != Confidential.id }
        let visible = Set(apps.map(\.id))
        let report = Report(
            Archive(apps: apps, sessions: raw.sessions.filter { visible.contains($0.app) }),
            in: interval, calendar: calendar, focusMinutes: minutes)
        total = report.total
        focus = report.focusSeconds
        switches = report.switches
        days = report.daily.count
        let last = max(interval.start, interval.end.addingTimeInterval(-0.000001))
        length = max(
            1,
            (calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: interval.start),
                to: calendar.startOfDay(for: last)
            ).day ?? 0) + 1)
        top = report.categories.keys.sorted().max {
            report.categories[$0, default: 0] < report.categories[$1, default: 0]
        }
    }
}

public enum JournalMarkdown {
    /// Fence literal note text so even embedded Markdown and plugin blocks stay inert.
    public static func document(
        date: String, summary: String?, entries: [JournalEntry], selected: Set<String>,
        now: Date = .now, label: (JournalEntry.Kind) -> String
    ) -> String {
        func literal(_ text: String) -> String {
            var count = 0
            var longest = 2
            for char in text.utf8 {
                count = char == 96 ? count + 1 : 0
                longest = max(longest, count)
            }
            let fence = String(repeating: "\u{60}", count: longest + 1)
            return fence + "\n" + text + "\n" + fence
        }
        var sections: [String] = []
        if let summary, !summary.isEmpty { sections.append(literal(summary)) }
        for entry in entries where selected.contains(entry.id) && !entry.sealed(at: now) {
            sections.append("## " + label(entry.kind) + "\n\n" + literal(entry.text))
        }
        if sections.isEmpty { return "" }
        return "# Chrona · " + date + "\n\n" + sections.joined(separator: "\n\n") + "\n"
    }
    public static func write(_ markdown: String, to folder: URL, day: Date, calendar: Calendar = .current) throws
        -> URL
    {
        guard !markdown.isEmpty, folder.isFileURL else { throw HistoryError.invalid }
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let date = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        let file = folder.appending(path: "Chrona " + date + " " + UUID().uuidString.prefix(8) + ".md")
        try Data(markdown.utf8).write(to: file, options: .withoutOverwriting)
        return file
    }
}

/// A separate review copy. Only explicitly included rows can enter a note or text file.
public struct ActivityDraft: Identifiable, Sendable {
    public let activity: JournalDraft.Activity
    public var id: Date { activity.id }
    public var title: String
    public var tags: String
    public var included = false
    public init(_ activity: JournalDraft.Activity, title: String) {
        self.activity = activity
        self.title = title
        self.tags = activity.tags.joined(separator: ", ")
    }
    public var valid: Bool {
        title.isWorkLabel && tags.count <= 300 && (title + tags).rangeOfCharacter(from: .controlCharacters) == nil
    }
    public static func note(
        _ drafts: [Self], locale: Locale, times: Bool = false,
        apps: Bool = false, tags: Bool = false, zone: TimeZone = .current
    ) throws -> JournalEntry {
        let visible = drafts.filter(\.included).sorted { $0.id < $1.id }
        guard let start = visible.first?.activity.range.start, let end = visible.last?.activity.range.end,
            visible.allSatisfy(\.valid), Set(visible.map(\.id)).count == visible.count
        else { throw HistoryError.invalid }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = zone
        formatter.timeStyle = .short
        let lines = visible.map { row in
            let span = row.activity.range
            var fields = [String]()
            if times {
                fields.append(formatter.string(from: span.start) + " – " + formatter.string(from: span.end))
            }
            fields.append(row.title.trimmingCharacters(in: .whitespaces))
            if tags && !row.tags.isEmpty { fields.append(row.tags) }
            if apps { fields.append(row.activity.names.joined(separator: ", ")) }
            let seconds = Int(row.activity.recorded.rounded())
            fields.append(String(format: "%02d:%02d:%02d", seconds / 3600, seconds % 3600 / 60, seconds % 60))
            return fields.joined(separator: " · ")
        }
        let note = JournalEntry(.note, start: start, end: end, text: lines.joined(separator: "\n"))
        guard note.valid else { throw HistoryError.invalid }
        return note
    }
}
