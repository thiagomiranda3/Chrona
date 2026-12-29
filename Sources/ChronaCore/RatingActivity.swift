import Foundation
import GRDB

/// Descriptive Personal summaries for days with a rating and visible foreground activity.
public struct RatingActivity: Sendable {
    public enum Band: String, CaseIterable, Sendable {
        case low = "1–2"
        case middle = "3"
        case high = "4–5"

        fileprivate init(_ value: Int) {
            self = value < 3 ? .low : value == 3 ? .middle : .high
        }
    }

    public struct Group: Sendable {
        public fileprivate(set) var rated = 0
        public fileprivate(set) var recorded = 0
        fileprivate var seconds: Double = 0
        fileprivate var categories = [String: Double]()

        /// A recorded day with no use of the category contributes zero. An unrecorded day is omitted.
        public func mean(_ category: String? = nil) -> Double? {
            guard recorded > 0 else { return nil }
            return (category.map { categories[$0, default: 0] } ?? seconds) / Double(recorded)
        }
    }

    public struct Comparison: Sendable {
        fileprivate var groups = [Band: Group]()
        public fileprivate(set) var categories = [String]()
        public subscript(_ band: Band) -> Group { groups[band] ?? Group() }
    }

    fileprivate var comparisons = [RatingHistory.Metric: Comparison]()
    public subscript(_ metric: RatingHistory.Metric) -> Comparison { comparisons[metric] ?? Comparison() }

    fileprivate struct Sample {
        let span: DateInterval
        let day: RatingHistory.Day
        var values = [String: Double]()
    }

    fileprivate init(_ samples: [Sample]) throws {
        for metric in RatingHistory.Metric.allCases {
            var result = Comparison()
            var totals = [String: Double]()
            for sample in samples {
                try Task.checkCancellation()
                guard let score = sample.day[metric] else { continue }
                let band = Band(score)
                result.groups[band, default: Group()].rated += 1
                guard !sample.values.isEmpty else { continue }
                result.groups[band, default: Group()].recorded += 1
                for (index, pair) in sample.values.enumerated() {
                    if index.isMultiple(of: 256) { try Task.checkCancellation() }
                    result.groups[band, default: Group()].seconds += pair.value
                    result.groups[band, default: Group()].categories[pair.key, default: 0] += pair.value
                    totals[pair.key, default: 0] += pair.value
                }
            }
            var comparisons = 0
            result.categories = try totals.sorted {
                comparisons += 1
                if comparisons.isMultiple(of: 512) { try Task.checkCancellation() }
                return $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
            }.map(\.key)
            self.comparisons[metric] = result
        }
        try Task.checkCancellation()
    }
}

extension Store {
    public func ratingActivity(
        through end: Date, period: Int, window: OutcomeHistory.Window, previous: Bool,
        now: Date = .now, calendar cal: Calendar = .current
    ) throws -> RatingActivity {
        guard mode == .personal else { throw ModeError.wrongHistory }
        guard (0...3).contains(period) else { throw HistoryError.invalid }
        try Task.checkCancellation()
        return try db.read { db in
            try Task.checkCancellation()
            let routine: Routine = try Self.value(db, "routine", Routine())
            let history = RatingHistory(routine, through: end, period: period, window: window, calendar: cal)
            let rows = previous ? history.prior : history.days
            var samples = [RatingActivity.Sample]()
            for row in rows.reversed() where row.rated {
                guard let day = cal.dateInterval(of: .day, for: row.id), day.end <= now else { continue }
                func clock(_ hour: Int) -> Date? {
                    cal.date(bySettingHour: hour, minute: 0, second: 0, of: row.id)
                }
                let start =
                    switch period {
                    case 2: clock(12)
                    case 3: clock(18)
                    default: Optional(day.start)
                    }
                let stop =
                    switch period {
                    case 1: clock(12)
                    case 2: clock(18)
                    default: Optional(day.end)
                    }
                guard let start, let stop, start < stop, start >= day.start, stop <= day.end else { continue }
                samples.append(.init(span: DateInterval(start: start, end: stop), day: row))
            }
            guard let first = samples.first, let last = samples.last else { return try RatingActivity([]) }
            let range = DateInterval(start: first.span.start, end: last.span.end)
            // Resolve categories once per app. Never read session context or domains.
            let records = try AppInfo.fetchAll(db)
            let categories = WindowsApps(records).selection(records, filter: nil, visibleOnly: true).mapValues(\.category)
            let cursor = try Row.fetchCursor(
                db, sql: "SELECT start, end, app FROM (\(Self.overlapping)) ORDER BY start",
                arguments: Self.bounds(range))
            var current = 0
            var visited = 0
            while current < samples.count, let row = try cursor.next() {
                visited += 1
                if visited.isMultiple(of: 256) { try Task.checkCancellation() }
                guard let category = categories[row[2] as String] else { continue }
                let start: Date = row[0]
                let stop: Date = row[1]
                while current < samples.count, samples[current].span.end <= start { current += 1 }
                var index = current
                while index < samples.count, samples[index].span.start < stop {
                    let span = samples[index].span
                    let duration = min(span.end, stop).timeIntervalSince(max(start, span.start))
                    if duration > 0 {
                        samples[index].values[category, default: 0] += duration
                    }
                    index += 1
                }
            }
            return try RatingActivity(samples)
        }
    }
}
