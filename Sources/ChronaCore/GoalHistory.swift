import Foundation
import GRDB

/// Reevaluate completed calendar periods with today's goal and app metadata.
/// An empty period cannot establish that the user stayed below a limit.
public struct GoalHistory: Sendable {
    public struct Entry: Identifiable, Sendable {
        public let range: DateInterval
        public var id: Date { range.start }
        public let seconds, threshold: Double
        public let timeOff: Bool
        public let success: Bool?
    }
    public let entries: [Entry]
    public var recorded: Int { entries.count { $0.success != nil } }
    public var successes: Int { entries.count { $0.success == true } }
}

private struct GoalBucket {
    var observed = false
    var seconds = 0.0
    var categorySeconds = 0.0
    var context = ""
    var block: DateInterval?

    mutating func closeBlock(minimum: Double) {
        if let block, block.duration >= minimum { seconds += block.duration }
        block = nil
    }

    mutating func add(_ app: AppInfo, from start: Date, to end: Date, goal: Goal, minimum: Double) {
        if goal.selection == nil || (!app.ignored && app.id != Confidential.id) { observed = true }
        let duration = end.timeIntervalSince(start)
        if let selection = goal.selection {
            if selection.includes(app) { seconds += duration }
        } else if goal.target == "Focus" {
            let key = app.groupName.isEmpty ? app.id : app.groupName
            if let previous = block, key == context, start.timeIntervalSince(previous.end) < 1 {
                block = DateInterval(start: previous.start, end: end)
            } else {
                closeBlock(minimum: minimum)
                context = key
                block = DateInterval(start: start, end: end)
            }
        } else if goal.target == "Total" {
            seconds += duration
        } else {
            if goal.target == app.id { seconds += duration }
            if goal.target == app.category { categorySeconds += duration }
        }
    }
}

extension Store {
    public func goalHistory(
        for goal: Goal, count: Int, workdays: Set<Int>, focusMinutes: Int,
        mode expected: TrackingMode, now: Date = .now, calendar: Calendar = .current
    ) throws -> GoalHistory {
        guard mode == expected else { throw ModeError.wrongHistory }
        let unit: Calendar.Component
        switch goal.period {
        case "day" where (1...90).contains(count): unit = .day
        case "week" where (1...26).contains(count): unit = .weekOfYear
        case "month" where (1...12).contains(count): unit = .month
        default: throw GoalChangeError.invalid
        }
        guard let stop = calendar.dateInterval(of: unit, for: now)?.start else { throw GoalChangeError.invalid }
        var periods = [DateInterval]()
        var end = stop
        for _ in 0..<count {
            guard let previous = calendar.dateInterval(of: unit, for: end.addingTimeInterval(-1)),
                previous.start < end
            else { throw GoalChangeError.invalid }
            periods.append(previous)
            end = previous.start
        }
        let ranges = Array(periods.reversed())
        let span = DateInterval(start: end, end: stop)
        let minimum = Double(focusMinutes) * 60
        try Task.checkCancellation()
        return try db.read { db in
            try Task.checkCancellation()
            let records = try AppInfo.fetchAll(db)
            let index = WindowsApps(records)
            let apps = index.selection(records, filter: nil)
            let goal = index.resolved(goal)
            let breaks = mode == .personal ? try Self.value(db, "timeOff", [TimeOff]()) : []
            // Keep each eligible span intact across midnight within weeks and months.
            let pauses = TimeOff.spans(breaks, in: span, calendar: calendar)
            var windows = [(index: Int, start: Date, end: Date)]()
            var paused = Set<Int>()
            for (index, period) in ranges.enumerated() {
                var start = period.start
                for pause in pauses where pause.end > start && pause.start < period.end {
                    if start < pause.start { windows.append((index, start, pause.start)) }
                    start = pause.end
                }
                if start < period.end { windows.append((index, start, period.end)) }
                if windows.last?.index != index { paused.insert(index) }
            }

            var totals = Array(repeating: GoalBucket(), count: count)
            let cursor = try Row.fetchCursor(
                db, sql: "SELECT app, start, end FROM (\(Self.overlapping)) ORDER BY start",
                arguments: Self.bounds(span))
            var first = 0
            var rows = 0
            while first < windows.count, let row = try cursor.next() {
                rows += 1
                if rows.isMultiple(of: 256) { try Task.checkCancellation() }
                let id: String = row["app"]
                guard let app = apps[id] else { continue }
                let start: Date = row["start"]
                let end: Date = row["end"]
                while first < windows.count && windows[first].end <= start { first += 1 }
                for i in first..<windows.count {
                    let window = windows[i]
                    if window.start >= end { break }
                    let a = max(start, window.start)
                    let b = min(end, window.end)
                    if a < b {
                        totals[window.index].add(app, from: a, to: b, goal: goal, minimum: minimum)
                    }
                }
            }
            try Task.checkCancellation()
            let entries = ranges.indices.reversed().map { index -> GoalHistory.Entry in
                let range = ranges[index]
                var item = totals[index]
                item.closeBlock(minimum: minimum)
                let target =
                    Double(goal.targetMinutes(on: range.start, workdays: workdays, calendar: calendar)) * 60
                let seconds = item.seconds > 0 ? item.seconds : item.categorySeconds
                let success = goal.isLimit ? seconds < target : seconds >= target
                return .init(
                    range: range, seconds: seconds, threshold: target, timeOff: paused.contains(index),
                    success: item.observed ? success : nil)
            }
            return GoalHistory(entries: entries)
        }
    }
}
