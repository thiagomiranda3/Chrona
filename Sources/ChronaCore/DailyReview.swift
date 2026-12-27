import Foundation

/// Compare only active occurrences of the same weekday, using the same local cutoff on an unfinished day.
public struct DailyReview: Sendable {
    public let dates: [Date]
    public let average: Double?
    public struct Change: Identifiable, Sendable {
        public let id: String
        public let seconds: Double
        public let usual: Double
        public var difference: Double { seconds - usual }
    }
    public let changes: [Change]
    public let checks: [ReviewItem]
    public let cutoff: Date?

    public init(
        store: Store, day: Date, report: Report, active: String?, now: Date = .now,
        calendar cal: Calendar = .current
    ) throws {
        guard let range = cal.dateInterval(of: .day, for: day), range.start <= now else {
            throw HistoryError.invalid
        }
        let partial = now < range.end
        cutoff = partial ? now : nil
        var samples = [Date]()
        var total = 0.0
        var sums = [String: Double]()
        for week in 1...4 {
            try Task.checkCancellation()
            guard let start = cal.date(byAdding: .day, value: -7 * week, to: range.start),
                let prior = cal.dateInterval(of: .day, for: start)
            else { continue }
            var end = prior.end
            if partial {
                guard let sameTime = cal.date(byAdding: .day, value: -7 * week, to: now),
                    cal.component(.hour, from: sameTime) == cal.component(.hour, from: now),
                    sameTime > prior.start && sameTime <= prior.end
                else { continue }
                end = sameTime
            }
            let summary = try store.comparison(in: DateInterval(start: prior.start, end: end))
            guard summary.total > 0 else { continue }
            samples.append(prior.start)
            total += summary.total
            for (id, seconds) in summary.apps { sums[id, default: 0] += seconds }
        }
        dates = samples
        checks = try store.review(in: range, excluding: active)
        guard samples.count >= 2, report.total > 0 else {
            average = nil
            changes = []
            return
        }
        average = total / Double(samples.count)
        var ranked = [Change]()
        for id in Set(sums.keys).union(report.apps.keys) where id != Confidential.id {
            let row = Change(
                id: id, seconds: report.apps[id, default: 0], usual: sums[id, default: 0] / Double(samples.count))
            if abs(row.difference) >= 60 { ranked.append(row) }
        }
        changes = Array(
            ranked.sorted {
                let a = abs($0.difference)
                let b = abs($1.difference)
                return a == b ? $0.id < $1.id : a > b
            }.prefix(3))
    }
}
