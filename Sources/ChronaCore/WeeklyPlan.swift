import Foundation

/// Inclusive local dates. A planned break does not change the foreground ledger.
public struct TimeOff: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let start, end: Int
    public init(from: Date, through: Date, calendar: Calendar = .current) {
        id = UUID()
        start = Habit.key(from, calendar)
        end = Habit.key(through, calendar)
    }
    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let key = Habit.key(date, calendar)
        return start <= key && key <= end
    }
    public func date(_ key: Int, calendar: Calendar = .current) -> Date? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.date(from: DateComponents(year: key / 10000, month: key / 100 % 100, day: key % 100))
    }
    static func spans(_ breaks: [TimeOff], in range: DateInterval, calendar cal: Calendar) -> [DateInterval] {
        breaks.compactMap { value -> DateInterval? in
            guard let start = value.date(value.start, calendar: cal),
                let end = value.date(value.end, calendar: cal),
                let stop = cal.date(byAdding: .day, value: 1, to: end),
                start < range.end, stop > range.start, start < stop
            else { return nil }
            return DateInterval(start: start, end: stop)
        }.sorted { $0.start < $1.start }
    }
}

extension Routine {
    public func isResting(on day: Date, calendar: Calendar = .current) -> Bool {
        breaks?.contains { $0.contains(day, calendar: calendar) } == true
    }

    /// Split only where necessary. A visit crossing a vacation boundary may
    /// contribute to a goal on both sides of the break.
    public func eligible(_ input: Archive, in range: DateInterval, calendar cal: Calendar = .current) -> Archive {
        guard let breaks, !breaks.isEmpty else { return input }
        let spans = TimeOff.spans(breaks, in: range, calendar: cal)
        guard !spans.isEmpty else { return input }
        var result = [Session]()
        for row in input.sessions {
            guard var part = row.clipped(to: range) else { continue }
            for span in spans {
                if span.start >= part.end { break }
                if span.end <= part.start { continue }
                if part.start < span.start {
                    var left = part
                    left.end = span.start
                    result.append(left)
                }
                part.start = max(part.start, span.end)
                if part.start >= part.end { break }
            }
            if part.end > part.start { result.append(part) }
        }
        return Archive(apps: input.apps, sessions: result, mode: input.mode)
    }
}

public struct WeeklyPlan: Sendable {
    public struct Slot: Sendable, Identifiable {
        public let block: IdealBlock
        public let span: DateInterval
        public let due, matched, other: TimeInterval
        public var id: UUID { block.id }
        public var missing: TimeInterval { max(0, due - matched - other) }
    }
    public struct Day: Sendable, Identifiable {
        public let id: Date
        public let resting: Bool
        public let slots: [Slot]
        public var planned: TimeInterval { slots.reduce(0) { $0 + $1.span.duration } }
        public var due: TimeInterval { slots.reduce(0) { $0 + $1.due } }
        public var matched: TimeInterval { slots.reduce(0) { $0 + $1.matched } }
        public var other: TimeInterval { slots.reduce(0) { $0 + $1.other } }
    }

    public let days: [Day]
    public let interval: DateInterval
    public var planned: TimeInterval { days.reduce(0) { $0 + $1.planned } }
    public var due: TimeInterval { days.reduce(0) { $0 + $1.due } }
    public var matched: TimeInterval { days.reduce(0) { $0 + $1.matched } }
    public var other: TimeInterval { days.reduce(0) { $0 + $1.other } }
    public var missing: TimeInterval { max(0, due - matched - other) }
    public var coverage: Double? { due > 0 ? min(1, matched / due) : nil }

    public init(plan: Routine, report: Report, date: Date, now: Date = .now, calendar cal: Calendar = .current)
        throws
    {
        guard let range = cal.dateInterval(of: .weekOfYear, for: date), plan.valid else {
            throw HistoryError.invalid
        }
        interval = range
        let blocks = plan.blocks.sorted { $0.start < $1.start }
        var rows = [Day]()
        var cursor = range.start
        var index = 0
        while cursor < range.end {
            try Task.checkCancellation()
            let pause = plan.isResting(on: cursor, calendar: cal)
            var slots = [Slot]()
            if !pause {
                for block in blocks {
                    guard let window = block.window(on: cursor, calendar: cal) else { continue }
                    let stop = min(window.end, now)
                    let due = max(0, stop.timeIntervalSince(window.start))
                    var matched = 0.0
                    var other = 0.0
                    while index < report.sessions.count, report.sessions[index].end <= window.start { index += 1 }
                    var scan = index
                    while scan < report.sessions.count, report.sessions[scan].start < stop {
                        let row = report.sessions[scan]
                        let seconds = max(0, min(row.end, stop).timeIntervalSince(max(row.start, window.start)))
                        if block.category == nil || block.category == report.appCategories[row.app] {
                            matched += seconds
                        } else {
                            other += seconds
                        }
                        scan += 1
                    }
                    slots.append(Slot(block: block, span: window, due: due, matched: matched, other: other))
                }
            }
            rows.append(Day(id: cursor, resting: pause, slots: slots))
            guard let next = cal.date(byAdding: .day, value: 1, to: cursor), next > cursor else { break }
            cursor = next
        }
        days = rows
    }
}
