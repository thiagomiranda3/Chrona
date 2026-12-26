import Foundation

/// Observations over recorded intervals. A day without data is never a zero-hour workday.
public struct Patterns: Sendable {
    public struct Cell: Identifiable, Sendable {
        public let weekday: Int
        public let hour: Int
        public let seconds: Double
        public let samples: Int
        public var id: Int { weekday * 24 + hour }
        public var mean: Double { samples == 0 ? 0 : seconds / Double(samples) }
    }
    public let cells: [Cell]
    public let focused: [Int: Double]
    public let distracting: Double
    public let activeDays: Int
    public let dailyMean: Double
    public let peak: Cell?
    public let focusPeak: Int?
    public let returnsPerHour: Double?
    public init(_ report: Report, calendar cal: Calendar = .current) {
        var weekdays = [Int: Int]()
        var times = [Int: Double]()
        for (date, hours) in report.heat {
            let weekday = cal.component(.weekday, from: date)
            weekdays[weekday, default: 0] += 1
            for (hour, seconds) in hours { times[weekday * 24 + hour, default: 0] += seconds }
        }
        var values = [Cell]()
        for offset in 0..<7 {
            let weekday = (cal.firstWeekday + offset - 1) % 7 + 1
            for hour in 0..<24 {
                values.append(
                    Cell(
                        weekday: weekday, hour: hour, seconds: times[weekday * 24 + hour, default: 0],
                        samples: weekdays[weekday, default: 0]))
            }
        }
        cells = values
        peak = values.filter { $0.mean > 0 }.max { $0.mean < $1.mean }
        activeDays = report.daily.count
        dailyMean = report.total / Double(max(1, report.daily.count))
        distracting = report.ratings["Distracting", default: 0]
        returnsPerHour = report.total >= 3600 ? Double(report.quickReturns) * 3600 / report.total : nil
        var histogram = [Int: Double]()
        for block in report.focus {
            var cursor = block.start
            while cursor < block.end {
                guard let edge = cal.dateInterval(of: .hour, for: cursor)?.end, edge > cursor else { break }
                let end = min(edge, block.end)
                histogram[cal.component(.hour, from: cursor), default: 0] += end.timeIntervalSince(cursor)
                cursor = end
            }
        }
        focused = histogram
        focusPeak = histogram.keys.sorted().max { histogram[$0, default: 0] < histogram[$1, default: 0] }
    }
}

public struct RoutineBaseline: Sendable {
    public let samples: Int
    public let mean: Double?
    public let dates: DateInterval
    public let comparableMean: Double?
    public let matchedDays: Int
    /// Compare each active day with the previous four occurrences of its weekday before the selected period.
    public init(current: Report, history: Report, dates: DateInterval, calendar cal: Calendar = .current) {
        self.dates = dates
        var sums = [Int: Double]()
        var counts = [Int: Int]()
        for (day, seconds) in history.daily where day >= dates.start && day < dates.end && seconds > 0 {
            let w = cal.component(.weekday, from: day)
            sums[w, default: 0] += seconds
            counts[w, default: 0] += 1
        }
        var before = 0.0
        var after = 0.0
        var matched = 0
        var used = Set<Int>()
        for (day, seconds) in current.daily where seconds > 0 {
            let w = cal.component(.weekday, from: day)
            guard let count = counts[w], count > 0 else { continue }
            used.insert(w)
            before += sums[w, default: 0] / Double(count)
            after += seconds
            matched += 1
        }
        mean = matched > 0 ? before / Double(matched) : nil
        comparableMean = matched > 0 ? after / Double(matched) : nil
        samples = used.reduce(0) { $0 + counts[$1, default: 0] }
        matchedDays = matched
    }
}

public struct Recap: Sendable {
    public let seconds: Double
    public let focus: Double
    public let activeDays: Int
    public let distinctApps: Int
    public let leadingApp: String?
    public let longestStreak: Int
    public let busiest: Date?
    public let mostFrequent: String?
    public init(_ report: Report, calendar cal: Calendar = .current) {
        seconds = report.total
        focus = report.focusSeconds
        activeDays = report.daily.count
        distinctApps = report.apps.count
        leadingApp = report.apps.keys.sorted().max { report.apps[$0, default: 0] < report.apps[$1, default: 0] }
        mostFrequent = report.journeys.keys.sorted().max {
            (report.journeys[$0]?.days ?? 0) < (report.journeys[$1]?.days ?? 0)
        }
        let days = report.daily.keys.sorted()
        busiest = days.max { report.daily[$0, default: 0] < report.daily[$1, default: 0] }
        var best = 0
        var run = 0
        var last: Date?
        for day in days {
            if let last, cal.dateComponents([.day], from: last, to: day).day == 1 { run += 1 } else { run = 1 }
            best = max(best, run)
            last = day
        }
        longestStreak = best
    }
}
