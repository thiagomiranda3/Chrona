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
        self.init(report, calendar: cal, check: {})
    }

    public init(_ report: Report, calendar cal: Calendar = .current, check: () throws -> Void) rethrows {
        try check()
        var weekdays = [Int: Int]()
        var times = [Int: Double]()
        for (date, hours) in report.heat {
            try check()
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
            try check()
            var cursor = block.start
            while cursor < block.end {
                try check()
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
    /// End at the last available local day. A bar always opens a complete day or range of days.
    public static func activity(
        _ data: Report, in range: DateInterval, now: Date, calendar cal: Calendar = .current,
        checking check: () throws -> Void = {}
    ) rethrows -> [TimeBin] {
        try check()
        guard let today = cal.dateInterval(of: .day, for: now) else { return [] }
        let end = min(range.end, today.end)
        guard range.start < end else { return [] }
        return try TimeBin.series(
            data, interval: DateInterval(start: range.start, end: end),
            isDay: false, calendar: cal, checking: check)
    }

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

/// Pair full local days exactly one calendar week apart. No samples means unknown use,
/// while a missing category on a day with observations has a recorded duration of zero.
public struct WeekdayPairs: Sendable {
    public struct Row: Identifiable, Sendable {
        public let day: DateInterval
        public let previous: DateInterval
        public let currentValue: Double?
        public let previousValue: Double?
        public var id: Date { day.start }
        public var difference: Double? {
            guard let currentValue, let previousValue else { return nil }
            return currentValue - previousValue
        }
    }
    public let rows: [Row]
    public let matched: Int
    public let meanDifference: Double?
    public let maximum: Double

    public init(current: [TimeBin], prior: [TimeBin], category: String?, calendar cal: Calendar = .current) {
        let priorDays = Dictionary(prior.map { ($0.start, $0) }, uniquingKeysWith: { first, _ in first })
        func value(_ bin: TimeBin?) -> Double? {
            guard let bin, bin.total > 0 else { return nil }
            return bin.duration(in: category)
        }
        var pairs = [Row]()
        for bin in current {
            guard let day = cal.dateInterval(of: .day, for: bin.start),
                day.start == bin.start, day.end == bin.end,
                let earlier = cal.date(byAdding: .day, value: -7, to: bin.start),
                let previous = cal.dateInterval(of: .day, for: earlier)
            else { continue }
            let old = priorDays[previous.start]
            pairs.append(
                Row(
                    day: day, previous: previous, currentValue: value(bin),
                    previousValue: old?.end == previous.end ? value(old) : nil))
        }
        rows = pairs
        let changes = pairs.compactMap(\.difference)
        matched = changes.count
        meanDifference = changes.count >= 4 ? changes.reduce(0, +) / Double(changes.count) : nil
        maximum = pairs.reduce(0) { max($0, $1.currentValue ?? 0, $1.previousValue ?? 0) }
    }
}

public enum RecapPeriod: Int, Sendable, CaseIterable {
    case week, month, quarter, year

    public func window(containing date: Date, calendar cal: Calendar = .current) -> DateInterval {
        switch self {
        case .week: return cal.dateInterval(of: .weekOfYear, for: date)!
        case .month: return cal.dateInterval(of: .month, for: date)!
        case .quarter:
            let year = cal.dateInterval(of: .year, for: date)!.start
            let offset = ((cal.component(.month, from: date) - 1) / 3) * 3
            let start = cal.date(byAdding: .month, value: offset, to: year)!
            let end = min(
                cal.date(byAdding: .month, value: 3, to: start)!, cal.dateInterval(of: .year, for: date)!.end)
            return DateInterval(start: start, end: end)
        case .year: return cal.dateInterval(of: .year, for: date)!
        }
    }

    public func priorYear(_ selected: DateInterval, now: Date, calendar cal: Calendar = .current) -> DateInterval?
    {
        let base =
            self == .week
            ? cal.date(byAdding: .weekOfYear, value: -52, to: selected.start)
            : cal.date(byAdding: .year, value: -1, to: selected.start)
        guard let base, selected.start < now else { return nil }
        let prior = window(containing: base, calendar: cal)
        if selected.end <= now { return prior }
        let end =
            self == .week
            ? cal.date(byAdding: .weekOfYear, value: -52, to: now) : cal.date(byAdding: .year, value: -1, to: now)
        guard let cutoff = end, cutoff > prior.start else { return nil }
        return DateInterval(start: prior.start, end: min(prior.end, cutoff))
    }
}

public struct Retrospective: Sendable {
    public struct HabitChange: Identifiable, Sendable {
        public let id: UUID
        public let name: String
        public let current, previous: Int?
    }
    public let entered, left: [String]
    public let shifts: [String: Double]
    public let habits: [HabitChange]
    public let currentDays, priorDays: Int
    public let longest: DateInterval?

    public init(
        current: Report, prior: Report, range: DateInterval, comparison: DateInterval?, plan: Routine?,
        now: Date, calendar cal: Calendar = .current
    ) {
        func covered(_ period: DateInterval?) -> Int {
            guard let period, period.start < now else { return 0 }
            let final = min(period.end, now).addingTimeInterval(-0.001)
            return 1 + (cal.dateComponents([.day], from: period.start, to: cal.startOfDay(for: final)).day ?? 0)
        }
        currentDays = covered(range)
        priorDays = covered(comparison)
        longest = current.focus.max { $0.duration < $1.duration }
        func only(_ a: Report, _ b: Report) -> [String] {
            guard a.total > 0 && b.total > 0 else { return [] }
            return a.apps.keys.filter { b.apps[$0] == nil }.sorted {
                let lhs = a.apps[$0] ?? 0
                let rhs = a.apps[$1] ?? 0
                return lhs == rhs ? $0 < $1 : lhs > rhs
            }
        }
        entered = only(current, prior)
        left = only(prior, current)
        var shifts = [String: Double]()
        if current.total > 0 && prior.total > 0 {
            for key in Set(current.categories.keys).union(prior.categories.keys) {
                shifts[key] =
                    current.categories[key, default: 0] / current.total - prior.categories[key, default: 0]
                    / prior.total
            }
        }
        self.shifts = shifts
        func rate(_ habit: Habit, _ interval: DateInterval?) -> Int? {
            guard let interval else { return nil }
            var count = 0
            var done = 0
            var date = interval.start
            let end = cal.startOfDay(for: min(interval.end, now))
            while date < end {
                let state = habit.mark(on: date, now: now, calendar: cal)
                if state == .done { done += 1 }
                if state != .inactive && state != .rest { count += 1 }
                guard let next = cal.date(byAdding: .day, value: 1, to: date), next > date else { break }
                date = next
            }
            return count == 0 ? nil : (done * 100 + count / 2) / count
        }
        habits = (plan?.habits ?? []).compactMap { habit in
            let a = rate(habit, range)
            let b = rate(habit, comparison)
            guard a != nil || b != nil else { return nil }
            return HabitChange(id: habit.id, name: habit.name, current: a, previous: b)
        }
    }
}
