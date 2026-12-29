import Foundation
import GRDB

/// Optional time goals extend an existing habit. Manual logs remain separate
/// from app sessions. No change here can create or edit foreground activity.
public struct Practice: Sendable, Codable, Equatable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case learning, hobby, goal }
    public enum Period: String, Codable, CaseIterable, Sendable { case quarter, year }
    public struct Step: Sendable, Codable, Identifiable, Equatable {
        public let id: UUID
        public var name: String
        public var hours: Int
        public init(_ title: String, hours: Int) {
            id = UUID()
            name = title
            self.hours = hours
        }
    }
    public var kind: Kind
    public var period: Period
    public var hours: Int
    public var apps = Set<String>()
    public var steps = [Step]()
    public var addOffline = false

    public init(_ kind: Kind = .learning, period: Period = .quarter, hours: Int = 25) {
        self.kind = kind
        self.period = period
        self.hours = hours
    }
    public var valid: Bool {
        guard (1...10000).contains(hours), steps.count <= 30, apps.count <= 24,
            Set(steps.map(\.id)).count == steps.count, Set(steps.map(\.hours)).count == steps.count,
            apps.allSatisfy({ !$0.isEmpty && $0.count <= 512 && $0 != Confidential.id })
        else { return false }
        return steps.allSatisfy {
            (1...hours).contains($0.hours) && $0.name.count <= 120
                && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
    public func range(on date: Date, calendar: Calendar = .current) -> DateInterval? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = calendar.timeZone
        guard let first = cal.dateInterval(of: .year, for: date)?.start else { return nil }
        let count = period == .quarter ? 3 : 12
        let offset = ((cal.component(.month, from: date) - 1) / count) * count
        guard let start = cal.date(byAdding: .month, value: offset, to: first),
            let end = cal.date(byAdding: .month, value: count, to: start)
        else { return nil }
        return .init(start: start, end: end)
    }
}

public struct PracticeProgress: Identifiable, Sendable {
    public let id: UUID
    public let range: DateInterval
    public let manual, tracked, credited, target: TimeInterval
    public let activeDays, sampleDays: Int
    public let dailyPace: TimeInterval?
    public let forecast: Date?
    public var remaining: TimeInterval { max(0, target - credited) }
}

extension Store {
    public func practiceProgress(
        _ plan: Routine, on date: Date, now: Date = .now, calendar cal: Calendar = .current
    ) throws -> [PracticeProgress] {
        guard mode == .personal else { throw ModeError.wrongHistory }
        guard plan.valid else { throw HistoryError.invalid }
        let habits = plan.habits.filter { $0.practice != nil }
        guard !habits.isEmpty else { return [] }
        let ids = Set(habits.flatMap { Array($0.practice?.apps ?? []) })
        let until = cal.dateInterval(of: .day, for: date)?.end ?? date
        let stop = min(until, now)
        let first = habits.compactMap { $0.practice?.range(on: date, calendar: cal)?.start }.min() ?? stop
        let (usage, aliases) = try db.read { db in
            var values = [String: [Int: TimeInterval]]()
            guard first < stop, !ids.isEmpty else { return (values, [String: String]()) }
            let records = try AppInfo.fetchAll(db)
            let windows = WindowsApps(records)
            let targets = windows.expanded(ids)
            let visible = windows.selection(records, filter: nil, visibleOnly: true)
            for (id, app) in visible where targets.contains(id) {
                try Task.checkCancellation()
                let cursor = try Row.fetchCursor(
                    db,
                    sql: """
                        SELECT start,end FROM sessions WHERE app = ? AND start < ? AND end > ? ORDER BY start
                        """, arguments: [id, stop, first])
                while let row = try cursor.next() {
                    try Task.checkCancellation()
                    var position = max(first, row["start"] as Date)
                    let end = min(stop, row["end"] as Date)
                    while position < end {
                        guard let span = cal.dateInterval(of: .day, for: position), span.end > position else {
                            break
                        }
                        let finish = min(span.end, end)
                        values[app.id, default: [:]][Habit.key(position, cal), default: 0] +=
                            finish.timeIntervalSince(position)
                        position = finish
                    }
                }
            }
            return (values, windows.aliases)
        }
        var results = [PracticeProgress]()
        for habit in habits {
            try Task.checkCancellation()
            guard let goal = habit.practice, let range = goal.range(on: date, calendar: cal) else { continue }
            let targets = Set(goal.apps.map { aliases[$0] ?? $0 })
            let today = cal.startOfDay(for: min(now, date))
            let recent = cal.date(byAdding: .day, value: -28, to: today) ?? today
            var cursor = range.start
            var manual = 0.0
            var tracked = 0.0
            var credited = 0.0
            var paceTotal = 0.0
            var active = 0
            var observed = 0
            while cursor < min(stop, range.end) {
                let key = Habit.key(cursor, cal)
                if key >= habit.started && !plan.isResting(on: cursor, calendar: cal) && !habit.rest.contains(key)
                {
                    let logged = Double(habit.minutes[key, default: 0]) * 60
                    let apps = targets.reduce(0.0) { $0 + (usage[$1]?[key] ?? 0) }
                    let earned = goal.addOffline ? logged + apps : max(logged, apps)
                    manual += logged
                    tracked += apps
                    credited += earned
                    if cursor >= recent && cursor < today {
                        paceTotal += earned
                        observed += 1
                        if earned > 0 { active += 1 }
                    }
                }
                guard let next = cal.date(byAdding: .day, value: 1, to: cursor), next > cursor else { break }
                cursor = next
            }
            let pace = active >= 3 && observed > 0 ? paceTotal / Double(observed) : nil
            let target = Double(goal.hours) * 3600
            var forecast: Date?
            if let pace, pace > 0, credited < target, today >= range.start {
                var effort = target - credited
                var future = today
                // Stop once the goal period ends. A missed deadline is not a future promise.
                while let next = cal.date(byAdding: .day, value: 1, to: future), next < range.end && next > future
                {
                    future = next
                    if plan.isResting(on: next, calendar: cal) || habit.rest.contains(Habit.key(next, cal)) {
                        continue
                    }
                    effort -= pace
                    if effort <= 0.001 {
                        forecast = next
                        break
                    }
                }
            }
            results.append(
                PracticeProgress(
                    id: habit.id, range: range, manual: manual, tracked: tracked, credited: credited,
                    target: target, activeDays: active, sampleDays: observed, dailyPace: pace, forecast: forecast))
        }
        return results
    }
}
