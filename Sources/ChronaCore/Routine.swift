import Foundation
import GRDB

/// A check-in belongs to a civil date, so travelling does not move a rest day.
public struct Habit: Codable, Sendable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    public var started: Int
    public var targetMinutes: Int
    public var lifetimeHours: Int
    public var minutes: [Int: Int] = [:]
    public var rest: Set<Int> = []

    public init(
        _ name: String, start: Date = .now, target: Int = 30, hours: Int = 0, calendar: Calendar = .current
    ) {
        self.name = name
        started = Self.key(start, calendar)
        targetMinutes = target
        lifetimeHours = hours
    }

    public static func key(_ date: Date, _ calendar: Calendar = .current) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = calendar.timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 0) * 10000 + (c.month ?? 0) * 100 + (c.day ?? 0)
    }

    private static func validDate(_ key: Int) -> Bool {
        guard (19_000_101...99_991_231).contains(key) else { return false }
        return DateComponents(
            calendar: Calendar(identifier: .gregorian), year: key / 10000, month: key / 100 % 100, day: key % 100
        ).isValidDate
    }
    var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 120
            && Self.validDate(started) && (1...1440).contains(targetMinutes)
            && (0...100000).contains(lifetimeHours)
            && rest.isDisjoint(with: minutes.keys) && rest.allSatisfy { $0 >= started && Self.validDate($0) }
            && minutes.allSatisfy { $0.key >= started && Self.validDate($0.key) && (1...1440).contains($0.value) }
    }

    public enum Mark: Equatable, Sendable { case inactive, pending, partial, done, missed, rest }
    public func mark(on date: Date, now: Date = .now, calendar: Calendar = .current) -> Mark {
        let k = Self.key(date, calendar)
        if k < started { return .inactive }
        if rest.contains(k) { return .rest }
        if let value = minutes[k] { return value >= targetMinutes ? .done : .partial }
        return k >= Self.key(now, calendar) ? .pending : .missed
    }

    public func progress(through date: Date, now: Date = .now, calendar cal: Calendar = .current)
        -> (streak: Int, wins: Int, due: Int, total: Int)
    {
        let end = min(cal.startOfDay(for: date), cal.startOfDay(for: now))
        let last = Self.key(end, cal)
        let total = minutes.reduce(0) { $0 + ($1.key <= last ? $1.value : 0) }
        var wins = 0
        var due = 0
        var streak = 0
        var intact = true
        var cursor = end
        var offset = 0
        while intact || offset < 7 {
            let state = mark(on: cursor, now: now, calendar: cal)
            if state == .inactive { break }
            if state != .rest {
                if offset < 7 {
                    due += 1
                    if state == .done { wins += 1 }
                }
                if state == .done {
                    if intact { streak += 1 }
                } else if !cal.isDate(cursor, inSameDayAs: now) {
                    intact = false
                }
            }
            guard let previous = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
            offset += 1
        }
        return (streak, wins, due, total)
    }
}

public struct IdealBlock: Codable, Sendable, Identifiable, Equatable {
    public var id = UUID()
    public var title: String
    public var category: String?
    public var start: Int
    public var end: Int
    public var weekdays: Set<Int>
    public init(_ title: String, category: String? = nil, start: Int, end: Int, weekdays: Set<Int> = Set(1...7)) {
        self.title = title
        self.category = category
        self.start = start
        self.end = end
        self.weekdays = weekdays
    }
    public func window(on day: Date, calendar cal: Calendar = .current) -> DateInterval? {
        guard weekdays.contains(cal.component(.weekday, from: day)),
            let span = cal.dateInterval(of: .day, for: day)
        else { return nil }
        func time(_ minute: Int) -> Date? {
            if minute == 0 { return span.start }
            if minute == 1440 { return span.end }
            return cal.date(
                bySettingHour: minute / 60, minute: minute % 60, second: 0, of: span.start,
                matchingPolicy: .nextTime, repeatedTimePolicy: .first)
        }
        guard let a = time(start), let b = time(end), a < b, b <= span.end else { return nil }
        return DateInterval(start: a, end: b)
    }
    public func usage(in report: Report, on day: Date, calendar: Calendar = .current) -> (
        matched: Double, other: Double, gap: Double
    )? {
        guard let span = window(on: day, calendar: calendar) else { return nil }
        var matched = 0.0
        var other = 0.0
        for row in report.sessions {
            let length = min(row.end, span.end).timeIntervalSince(max(row.start, span.start))
            guard length > 0 else { continue }
            if category == nil || category == report.appCategories[row.app] {
                matched += length
            } else {
                other += length
            }
        }
        return (matched, other, max(0, span.duration - matched - other))
    }
}

public struct Routine: Codable, Equatable, Sendable {
    public var habits: [Habit] = []
    public var blocks: [IdealBlock] = []
    public var budgets: [String: Int] = [:]
    public init() {}

    public var valid: Bool {
        guard Set(habits.map(\.id)).count == habits.count, habits.allSatisfy(\.valid),
            Set(blocks.map(\.id)).count == blocks.count,
            budgets.allSatisfy({ !$0.key.isEmpty && (1...1440).contains($0.value) }),
            budgets.values.reduce(0, +) <= 1440
        else { return false }
        var ends = [Int: Int]()
        for block in blocks.sorted(by: { $0.start < $1.start }) {
            guard !block.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, block.title.count <= 120,
                block.category?.isEmpty != true, !block.weekdays.isEmpty, block.weekdays.isSubset(of: Set(1...7)),
                block.start >= 0, block.start < block.end, block.end <= 1440
            else { return false }
            for day in block.weekdays {
                guard block.start >= ends[day, default: 0] else { return false }
                ends[day] = block.end
            }
        }
        return true
    }

    mutating func clearCheckIns() {
        for i in habits.indices {
            habits[i].minutes.removeAll()
            habits[i].rest.removeAll()
        }
    }
}

extension Store {
    public func routine() throws -> Routine {
        guard mode == .personal else { throw ModeError.wrongHistory }
        return try get("routine", Routine())
    }
    public func saveRoutine(_ next: Routine, replacing old: Routine) throws {
        guard mode == .personal else { throw ModeError.wrongHistory }
        guard next.valid else { throw HistoryError.invalid }
        try db.write { db in
            guard try Self.value(db, "routine", Routine()) == old else { throw HistoryError.invalid }
            try Self.put(db, "routine", JSONEncoder().encode(next))
        }
    }
}
