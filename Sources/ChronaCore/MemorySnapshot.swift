import Foundation
import GRDB

// Keep the DB read separate from calendar aggregation so history writes can
// proceed. A slot replaces the repeated String in the temporary visit buffer.
struct IndexedMemoryVisit: Sendable {
    let slot: Int
    let start: Date
    let end: Date
}

struct MemoryVisit: Sendable {
    let app: String
    let start: Date
    let end: Date
    var seconds: Double { end.timeIntervalSince(start) }
}

/// Keep a coherent view of the retained timeline without retaining visits on the page.
public struct MemorySnapshot: Sendable {
    public let book: MemoryBook
    public let milestones: [JournalEntry]
    public let id = UUID()

    public struct Balance: Sendable {
        public struct Day: Sendable, Identifiable {
            public let id: Date
            public let total: Double?
            public let distracted: Double
            public let overTotal, overDistraction: Bool
        }
        public let wins, streak, missing: Int
        public let days: [Day]
    }

    public func balance(days: Int, hours: Int, minutes: Int, now: Date = .now, calendar: Calendar = .current)
        async throws -> Balance
    {
        try balance(days: days, hours: hours, minutes: minutes, now: now, calendar: calendar) {
            try Task.checkCancellation()
        }
    }

    func balance(days: Int, hours: Int, minutes: Int, now: Date, calendar: Calendar, check: () throws -> Void)
        throws -> Balance
    {
        guard (1...90).contains(days), (1...23).contains(hours), (0...720).contains(minutes)
        else { throw HistoryError.invalid }
        var history = [Balance.Day]()
        var wins = 0
        var streak = 0
        var missing = 0
        var date = calendar.startOfDay(for: now)
        // After the challenge period only an uninterrupted streak can extend the result.
        for n in 1...max(days, book.daily.count + 1) {
            try check()
            guard let prior = calendar.date(byAdding: .day, value: -1, to: date) else {
                throw HistoryError.invalid
            }
            date = calendar.startOfDay(for: prior)
            let total = book.daily[date]
            let distracted = book.distracted[date, default: 0]
            let overTotal = (total ?? 0) > Double(hours * 3600)
            let overDistraction = distracted > Double(minutes * 60)
            if n <= days {
                history.append(
                    Balance.Day(
                        id: date, total: total, distracted: distracted,
                        overTotal: overTotal, overDistraction: overDistraction))
            }
            if total != nil {
                if !overTotal && !overDistraction {
                    if n <= days { wins += 1 }
                    if streak == n - 1 { streak += 1 }
                }
            } else if n <= days {
                missing += 1
            }
            if n >= days && streak < n { break }
        }
        try check()
        return Balance(wins: wins, streak: streak, missing: missing, days: history)
    }
}

extension Store {
    public func memorySnapshot(focusMinutes: Int, now: Date = .now, calendar: Calendar = .current)
        async throws -> MemorySnapshot
    {
        try Task.checkCancellation()
        let personal = mode == .personal
        let (apps, visits, plan, markers) = try await db.read { db in
            let records = try AppInfo.fetchAll(db)
            let windows = WindowsApps(records)
            let apps = records.filter { !$0.ignored && $0.id != Confidential.id && windows.aliases[$0.id] == nil }
            var slots = Dictionary(uniqueKeysWithValues: apps.enumerated().map { ($0.element.id, $0.offset) })
            for (alias, owner) in windows.aliases { slots[alias] = slots[owner] }
            let plan = personal ? try Self.value(db, "routine", Routine()) : nil
            let markers =
                personal
                ? try JournalEntry.filter(Column("kind") == JournalEntry.Kind.milestone.rawValue)
                    .order(Column("start").desc, Column("id")).limit(100).fetchAll(db)
                : []
            try Task.checkCancellation()
            var visits = [IndexedMemoryVisit]()
            if !slots.isEmpty {
                let cursor = try Row.fetchCursor(db, sql: "SELECT app, start, end FROM sessions ORDER BY start")
                var count = 0
                while let row = try cursor.next() {
                    if count.isMultiple(of: 256) { try Task.checkCancellation() }
                    count += 1
                    guard let slot = slots[try row.decode(String.self, atIndex: 0)] else { continue }
                    visits.append(
                        IndexedMemoryVisit(
                            slot: slot, start: try row.decode(atIndex: 1), end: try row.decode(atIndex: 2)))
                }
            }
            return (apps, visits, plan, markers)
        }
        try Task.checkCancellation()
        var iterator = visits.makeIterator()
        let categories = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0.category) })
        let groups = Dictionary(
            uniqueKeysWithValues: apps.filter { !$0.groupName.isEmpty }.map { ($0.id, $0.groupName) })
        let distracting = Set(apps.filter { $0.rating == "Distracting" }.map(\.id))
        let book = try MemoryBook(
            now: now, calendar: calendar, plan: plan, categories: categories, groups: groups,
            distracting: distracting, focusMinutes: focusMinutes,
            next: {
                guard let visit = iterator.next() else { return nil }
                return MemoryVisit(app: apps[visit.slot].id, start: visit.start, end: visit.end)
            },
            check: { try Task.checkCancellation() })
        try Task.checkCancellation()
        return MemorySnapshot(book: book, milestones: markers)
    }
}
