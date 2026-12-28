import Foundation

/// One occurrence of a local clock hour. An autumn clock change can produce two rows for one date.
public struct AppHourHistory: Sendable {
    public struct Row: Identifiable, Sendable, Equatable {
        public let interval: DateInterval
        public var id: Date { interval.start }
        public fileprivate(set) var seconds: Double
        public fileprivate(set) var sessions: Int
    }

    public let rows: [Row]
    public let days: Int
    public let seconds: Double

    public init(
        _ report: Report, app: String, hour: Int, mostTime: Bool = false, calendar: Calendar = .current,
        checking check: () throws -> Void = Task.checkCancellation
    ) throws {
        try check()
        var items = [Row]()
        var dates = Set<Date>()
        var total = 0.0
        var window = DateInterval(start: .distantPast, duration: 0)
        var chosen = false
        var splits = 0
        let zone = calendar.timeZone
        if (0..<24).contains(hour) {
            for (index, session) in report.sessions.enumerated() {
                if index.isMultiple(of: 256) { try check() }
                guard session.app == app else { continue }
                var cursor = session.start
                while cursor < session.end {
                    if cursor >= window.end || cursor < window.start {
                        splits += 1
                        if splits.isMultiple(of: 128) { try check() }
                        guard var bounds = calendar.dateInterval(of: .hour, for: cursor) else { break }
                        // Foundation can return overlapping hour windows for a 30-minute shift.
                        if zone.secondsFromGMT(for: bounds.start)
                            != zone.secondsFromGMT(for: bounds.end.addingTimeInterval(-0.001)),
                            let transition = zone.nextDaylightSavingTimeTransition(after: bounds.start),
                            transition < bounds.end
                        {
                            bounds =
                                transition <= cursor
                                ? DateInterval(start: transition, end: bounds.end)
                                : DateInterval(start: bounds.start, end: transition)
                        }
                        window = bounds
                        chosen = calendar.component(.hour, from: cursor) == hour
                    }
                    let next = min(window.end, session.end)
                    guard next > cursor else { break }
                    if chosen {
                        let seconds = next.timeIntervalSince(cursor)
                        if items.last?.interval == window {
                            items[items.count - 1].sessions += 1
                            items[items.count - 1].seconds += seconds
                        } else {
                            dates.insert(calendar.startOfDay(for: cursor))
                            items.append(Row(interval: window, seconds: seconds, sessions: 1))
                        }
                        total += seconds
                    }
                    cursor = next
                }
            }
        }
        try check()
        if mostTime {
            var comparisons = 0
            try items.sort {
                comparisons += 1
                if comparisons.isMultiple(of: 1024) { try check() }
                return $0.seconds == $1.seconds ? $0.id > $1.id : $0.seconds > $1.seconds
            }
        } else {
            items.reverse()
        }
        try check()
        rows = items
        days = dates.count
        seconds = total
    }
}
