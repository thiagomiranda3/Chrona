import Foundation

/// Angles refer to elapsed fractions of the actual civil day. Repeated hours have
/// independent intervals. A gap is never attributed to either neighbor.
public struct DayMap: Sendable {
    public struct Arc: Sendable {
        public let start, end: Double
        public let category: String
    }

    public struct Hour: Identifiable, Sendable {
        public let id: Date
        public let end: Date
        public var seconds = 0.0
        public var categories = [String: Double]()
        public var switches = 0
        public var routes = [Route: Int]()
    }

    public struct Route: Sendable, Hashable {
        public let from, to: String
    }

    public struct Peak: Identifiable, Sendable {
        public let id: Date
        public let block: DateInterval?
    }

    public let day: DateInterval
    public let arcs: [Arc]
    public let hours: [Hour]
    public let categories: [String: Double]
    public let peaks: [Peak]
    public let routes: [Route: Int]

    public init(store: Store, date: Date, focus: Int, calendar cal: Calendar = .current) throws {
        guard store.mode == .personal else { throw ModeError.wrongHistory }
        guard let span = cal.dateInterval(of: .day, for: date),
            let start = cal.date(byAdding: .day, value: -27, to: span.start)
        else { throw HistoryError.invalid }
        day = span
        let interval = DateInterval(start: start, end: span.end)
        let raw = try store.dashboard(interval)
        let apps = raw.apps.filter { !$0.ignored && $0.id != Confidential.id }
        let info = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        let report = Report(
            Archive(apps: apps, sessions: raw.sessions), in: interval, calendar: cal, focusMinutes: focus)
        try Task.checkCancellation()
        var cursor = span.start
        var hours = [Hour]()
        while cursor < span.end {
            guard let edge = cal.dateInterval(of: .hour, for: cursor)?.end, edge > cursor else {
                throw HistoryError.invalid
            }
            let end = min(edge, span.end)
            hours.append(Hour(id: cursor, end: end))
            cursor = end
        }
        var arcs = [Arc]()
        var categories = [String: Double]()
        var previous: Session?
        var routes = [Route: Int]()
        var index = 0
        for original in report.sessions where original.end > span.start {
            guard let row = original.clipped(to: span), let app = info[row.app] else { continue }
            categories[app.category, default: 0] += row.seconds
            let a = row.start.timeIntervalSince(span.start) / span.duration
            let b = row.end.timeIntervalSince(span.start) / span.duration
            if let last = arcs.last, last.category == app.category, last.end == a {
                arcs[arcs.count - 1] = Arc(start: last.start, end: b, category: app.category)
            } else {
                arcs.append(Arc(start: a, end: b, category: app.category))
            }
            while index < hours.count && hours[index].end <= row.start { index += 1 }
            guard index < hours.count else { break }
            if let prior = previous, let before = info[prior.app], row.start.timeIntervalSince(prior.end) < 1,
                (before.groupName.isEmpty ? before.id : before.groupName)
                    != (app.groupName.isEmpty ? app.id : app.groupName)
            {
                let route = Route(from: prior.app, to: app.id)
                hours[index].switches += 1
                hours[index].routes[route, default: 0] += 1
                routes[route, default: 0] += 1
            }
            previous = row
            var h = index
            while h < hours.count && hours[h].id < row.end {
                let seconds = min(hours[h].end, row.end).timeIntervalSince(max(hours[h].id, row.start))
                hours[h].seconds += seconds
                hours[h].categories[app.category, default: 0] += seconds
                h += 1
            }
        }
        self.hours = hours
        self.arcs = arcs
        self.categories = categories
        self.routes = routes

        var peaks = [Peak]()
        var blockIndex = 0
        for offset in 0..<28 {
            guard let date = cal.date(byAdding: .day, value: offset, to: start),
                let range = cal.dateInterval(of: .day, for: date)
            else { continue }
            while blockIndex < report.focus.count && report.focus[blockIndex].end <= range.start {
                blockIndex += 1
            }
            var best: DateInterval?
            var i = blockIndex
            while i < report.focus.count && report.focus[i].start < range.end {
                if let part = report.focus[i].intersection(with: range), part.duration > (best?.duration ?? 0) {
                    best = part
                }
                i += 1
            }
            peaks.append(Peak(id: date, block: best))
        }
        self.peaks = peaks
    }
}
