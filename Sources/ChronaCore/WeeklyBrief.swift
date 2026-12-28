import Foundation

/// Two complete local weeks. No live queries, titles or context are needed for this summary.
public struct WeeklyBrief: Sendable {
    public struct Day: Sendable {
        public let date: Date
        public let total, focus: Double
        public let apps, categories: [String: Double]
        public let hours: [Int: [String: Double]]
        public func value(_ target: String) -> Double {
            switch target {
            case "Total": total
            case "Focus": focus
            default: apps[target] ?? categories[target] ?? 0
            }
        }
    }
    public struct Sequence: Sendable, Identifiable {
        public let apps: [String]
        public let consecutiveDays: Bool
        public let examples: [DateInterval]
        public var id: [String] { apps }
    }
    public struct Change: Sendable {
        public let current, prior: Double
        public let currentDays, priorDays, paired: Int
        public let meanDifference: Double?
        public let strongestDay: Date?
        public let strongestDifference: Double
        public var proposedMinutes: Int? {
            guard paired >= 4, current >= 900, prior >= 900 else { return nil }
            return min(10080, max(5, Int(((current + prior) / 600).rounded()) * 5))
        }
    }
    public let current, prior: DateInterval
    public let days: [Day]
    public let sequences: [Sequence]
    public let apps: [String: AppInfo]

    public init(store: Store, focus: Int, now: Date = .now, calendar cal: Calendar = .current) throws {
        guard store.mode == .personal else { throw ModeError.wrongHistory }
        guard let end = cal.dateInterval(of: .weekOfYear, for: now)?.start,
            let start = cal.date(byAdding: .day, value: -14, to: end),
            let mid = cal.date(byAdding: .day, value: -7, to: end)
        else { throw HistoryError.invalid }
        prior = DateInterval(start: start, end: mid)
        current = DateInterval(start: mid, end: end)
        let raw = try store.dashboard(DateInterval(start: start, end: end))
        let visible = raw.apps.filter { !$0.ignored && $0.id != Confidential.id }
        let lookup = Dictionary(uniqueKeysWithValues: visible.map { ($0.id, $0) })
        apps = lookup
        var result = [Day]()
        var paths = [[String]: [DateInterval]]()
        var leads = [[String]: [DateInterval]]()
        var previous: (String, Date)?
        var offset = 0
        for index in 0..<14 {
            try Task.checkCancellation()
            guard let date = cal.date(byAdding: .day, value: index, to: start),
                let span = cal.dateInterval(of: .day, for: date)
            else { throw HistoryError.invalid }
            var visits = [Session]()
            var chain = [Session]()
            var counted = Set<[String]>()
            while offset < raw.sessions.count {
                let row = raw.sessions[offset]
                guard row.start < span.end else { break }
                if row.end <= span.end { offset += 1 }
                if let part = row.clipped(to: span), lookup[row.app] != nil {
                    visits.append(part)
                    if let last = chain.last, part.start.timeIntervalSince(last.end) > 300 { chain = [] }
                    if chain.last?.app == part.app {
                        chain[chain.count - 1].end = part.end
                    } else {
                        chain.append(part)
                        if chain.count > 3 { chain.removeFirst() }
                        if chain.count == 3 {
                            let key = chain.map(\.app)
                            if Set(key).count == 3, counted.insert(key).inserted {
                                paths[key, default: []].append(DateInterval(start: chain[0].start, end: part.end))
                            }
                        }
                    }
                } else {
                    chain = []
                }
                if row.end > span.end { break }
            }
            let report = Report(
                Archive(apps: visible, sessions: visits), in: span, calendar: cal, focusMinutes: focus)
            result.append(
                Day(
                    date: date, total: report.total, focus: report.focusSeconds, apps: report.apps,
                    categories: report.categories, hours: report.categoryHours))
            let sorted = report.apps.sorted { $0.value > $1.value }
            if let first = sorted.first, first.value >= 600, sorted.dropFirst().first?.value != first.value {
                if let (last, begin) = previous, first.key != last {
                    leads[[last, first.key], default: []].append(DateInterval(start: begin, end: span.end))
                }
                previous = (first.key, date)
            } else {
                previous = nil
            }
        }
        days = result
        func frequent(_ values: [[String]: [DateInterval]], days: Bool) -> [Sequence] {
            let options = values.compactMap { key, examples -> Sequence? in
                guard examples.count >= 2 else { return nil }
                return Sequence(apps: key, consecutiveDays: days, examples: examples)
            }
            let ranked = options.sorted { a, b in
                if a.examples.count == b.examples.count { return a.apps.lexicographicallyPrecedes(b.apps) }
                return a.examples.count > b.examples.count
            }
            return Array(ranked.prefix(4))
        }
        sequences = frequent(paths, days: false) + frequent(leads, days: true)
    }

    public func change(_ target: String) -> Change {
        let recent = days.suffix(7)
        let older = days.prefix(7)
        var differences = [(Date, Double)]()
        for (a, b) in zip(recent, older) where a.total > 0 && b.total > 0 {
            differences.append((a.date, a.value(target) - b.value(target)))
        }
        let strongest = differences.max { abs($0.1) < abs($1.1) }
        let mean = differences.count >= 4 ? differences.reduce(0.0) { $0 + $1.1 } / Double(differences.count) : nil
        return Change(
            current: recent.reduce(0) { $0 + $1.value(target) }, prior: older.reduce(0) { $0 + $1.value(target) },
            currentDays: recent.filter { $0.total > 0 }.count, priorDays: older.filter { $0.total > 0 }.count,
            paired: differences.count, meanDifference: mean, strongestDay: strongest?.0,
            strongestDifference: strongest?.1 ?? 0)
    }
}

extension WeeklyBrief {
    /// At most one recurring block per selected weekday. Rotate in priority order,
    /// then rank available slots by recorded category time on matching weekdays.
    public func draft(
        for date: Date, plan: Routine, priorities: [String], weekdays: Set<Int>,
        earliest: Int, latest: Int, duration: Int, calendar cal: Calendar = .current
    ) throws -> [IdealBlock] {
        guard plan.valid, !priorities.isEmpty, priorities.count <= 7,
            priorities.allSatisfy({
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 120
            }),
            !weekdays.isEmpty, weekdays.isSubset(of: Set(1...7)), earliest >= 0, latest <= 1440,
            earliest < latest, (15...240).contains(duration), duration <= latest - earliest,
            let week = cal.dateInterval(of: .weekOfYear, for: date)
        else { throw HistoryError.invalid }
        var blocks = [IdealBlock]()
        for index in 0..<7 {
            try Task.checkCancellation()
            guard let day = cal.date(byAdding: .day, value: index, to: week.start),
                !plan.isResting(on: day, calendar: cal)
            else { continue }
            let weekday = cal.component(.weekday, from: day)
            guard weekdays.contains(weekday) else { continue }
            let category = priorities[blocks.count % priorities.count]
            let occupied = plan.blocks.filter { $0.weekdays.contains(weekday) }
            let comparable = days.filter { cal.component(.weekday, from: $0.date) == weekday }
            var best: IdealBlock?
            var score = -1.0
            for start in stride(from: earliest, through: latest - duration, by: 15) {
                let end = start + duration
                guard !occupied.contains(where: { $0.start < end && $0.end > start }) else { continue }
                let block = IdealBlock(category, category: category, start: start, end: end, weekdays: [weekday])
                guard block.matchesClock(on: day, calendar: cal) else { continue }
                var value = 0.0
                for hour in start / 60...(end - 1) / 60 {
                    let overlap = min(end, (hour + 1) * 60) - max(start, hour * 60)
                    for past in comparable {
                        value += (past.hours[hour]?[category] ?? 0) * Double(overlap) / 60
                    }
                }
                if value > score {
                    best = block
                    score = value
                }
            }
            if let best { blocks.append(best) }
        }
        return blocks
    }
}

extension IdealBlock {
    public func matchesClock(on day: Date, calendar cal: Calendar = .current) -> Bool {
        guard (0..<1440).contains(start), end > start, end <= 1440,
            let span = window(on: day, calendar: cal)
        else { return false }
        return span.duration == Double((end - start) * 60)
            && cal.component(.hour, from: span.start) * 60 + cal.component(.minute, from: span.start) == start
            && cal.component(.hour, from: span.end) * 60 + cal.component(.minute, from: span.end) == end % 1440
    }
}
