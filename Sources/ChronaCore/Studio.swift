import Foundation

public struct Behavior: Sendable {
    public struct Route: Sendable, Identifiable {
        public var id: String
        public var count = 0
        public var seconds = 0.0
        public var mean: Double { seconds / Double(max(1, count)) }
    }
    public var returns: [Route] = []
    public var preceding: [String: Int] = [:]
    public struct Detour: Identifiable, Sendable {
        public var id: Date { start }
        public let start: Date
        public let end: Date
        public let before: String?
        public let after: String?
        public let apps: [String: Double]
        public let seconds: Double
    }
    public private(set) var longestDetours = [Detour]()
    public var detours = 0
    public var detourSeconds = 0.0
    public var shortVisits = 0
    public var visits = 0
    public var longRuns = 0
    public var night = 0.0
    public var atypicalDays: [Date] = []
    public var fragmented: Double?
    public var peak: Int?
    public var flow = 0.0
    public var continuous = 0.0
    public init(_ report: Report, apps: [String: AppInfo]) {
        self.init(report, apps: apps, check: {})
    }

    public static func analyze(_ report: Report, apps: [String: AppInfo]) async throws -> Behavior {
        try Behavior(report, apps: apps) { try Task.checkCancellation() }
    }

    init(_ report: Report, apps: [String: AppInfo], check: () throws -> Void) rethrows {
        let patterns = try Patterns(report, check: check)
        peak = patterns.focusPeak
        for block in report.focus {
            try check()
            flow += block.duration
        }
        if report.total >= 600 { fragmented = Double(report.interruptions) * 3600 / report.total }
        night = (0..<6).reduce(0) { $0 + report.hourly[$1, default: 0] }
        if report.daily.count >= 7 {
            let mean = patterns.dailyMean
            let variance = report.daily.values.reduce(0) { $0 + pow($1 - mean, 2) } / Double(report.daily.count)
            atypicalDays = report.daily.filter { abs($0.value - mean) > max(1800, 2 * sqrt(variance)) }.keys
                .sorted()
        }
        // Measure departures until the first return. A gap discards all pending departures.
        var open = [String: (Date, String)]()
        var routes = [String: Route]()
        var previous: Session?
        var runStart: Date?
        var visitStart: Date?
        var crossed = false
        var detour: Date?
        var priorApp: String?
        var amounts = [String: Double]()
        var activeSeconds = 0.0
        func closeVisit(_ end: Date) {
            if let visitStart, end.timeIntervalSince(visitStart) < 60 { shortVisits += 1 }
        }
        func closeDetour(_ end: Date, after: String? = nil) {
            guard let start = detour else { return }
            if activeSeconds >= 600 {
                detours += 1
                detourSeconds += activeSeconds
                if longestDetours.count < 20 || activeSeconds >= (longestDetours.last?.seconds ?? 0) {
                    let row = Detour(
                        start: start, end: end, before: priorApp, after: after, apps: amounts,
                        seconds: activeSeconds)
                    let index = longestDetours.firstIndex { $0.seconds <= activeSeconds } ?? longestDetours.count
                    longestDetours.insert(row, at: index)
                    if longestDetours.count > 20 { longestDetours.removeLast() }
                }
            }
            detour = nil
            activeSeconds = 0
            priorApp = nil
            amounts.removeAll(keepingCapacity: true)
        }
        for (index, s) in report.sessions.enumerated() {
            if index.isMultiple(of: 256) { try check() }
            guard let app = apps[s.app], !app.ignored, s.app != Confidential.id else {
                if let p = previous {
                    closeVisit(p.end)
                    closeDetour(p.end)
                }
                previous = nil
                continue
            }
            let distracting = app.rating == "Distracting"
            let adjacent = previous.map { s.start.timeIntervalSince($0.end) < 1 } ?? false
            if let p = previous, adjacent {
                if p.app != s.app {
                    closeVisit(p.end)
                    visitStart = s.start
                    visits += 1
                    if let (left, via) = open.removeValue(forKey: s.app) {
                        var route = routes[via] ?? Route(id: via)
                        route.count += 1
                        route.seconds += s.start.timeIntervalSince(left)
                        routes[via] = route
                    }
                    open[p.app] = (p.end, s.app)
                    if distracting && apps[p.app]?.rating != "Distracting" {
                        preceding[p.app, default: 0] += 1
                    }
                }
            } else {
                if let previous {
                    closeVisit(previous.end)
                    closeDetour(previous.end)
                }
                open.removeAll(keepingCapacity: true)
                runStart = s.start
                visitStart = s.start
                visits += 1
                crossed = false
            }
            if distracting {
                if detour == nil {
                    detour = s.start
                    priorApp = adjacent ? previous?.app : nil
                }
                amounts[s.app, default: 0] += s.seconds
                activeSeconds += s.seconds
            } else if let previous {
                closeDetour(previous.end, after: s.app)
            }
            let length = s.end.timeIntervalSince(runStart ?? s.start)
            continuous = max(continuous, length)
            if length >= 5400 && !crossed {
                crossed = true
                longRuns += 1
            }
            previous = s
        }
        if let previous {
            closeVisit(previous.end)
            closeDetour(previous.end)
        }
        try check()
        returns = routes.values.sorted { $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count }
    }
}

public struct MemoryBook: Sendable {
    public struct Era: Identifiable, Sendable {
        public var id: Date
        public var end: Date
        public var category: String
        public var seconds: Double
    }
    public struct Year: Identifiable, Sendable {
        public let id: Int
        public var categories = [String: Double]()
        public var habits = [String: Int]()
        public var days = 0
        public var seconds: Double { categories.values.reduce(0, +) }
    }
    public private(set) var years = [Year]()
    public var eras = [Era]()
    public var anniversaries = [Date: [String: Double]]()
    public var dormant = [String]()
    public var rediscovered = [String: Date]()
    public struct ReturningInterest: Sendable, Identifiable {
        public let category: String
        public let date: Date
        public let gap: Int
        public var id: String { category }
    }
    public private(set) var interests: [ReturningInterest] = []
    public private(set) var hasDismissals = false

    private mutating func findReturns(_ plan: Routine?, calendar: Calendar, check: () throws -> Void) rethrows {
        var prior = [String: Date]()
        var seen = [String: Int]()
        var candidates = [String: ReturningInterest]()
        hasDismissals = plan?.dismissedReturns?.isEmpty == false
        for day in dailyCategory.keys.sorted() {
            try check()
            for (category, seconds) in dailyCategory[day] ?? [:] where seconds >= 900 {
                guard !["System", "Utilities", "Private", "Uncategorized"].contains(category) else { continue }
                if let previous = prior[category], seen[category, default: 0] >= 2 {
                    let delta = calendar.dateComponents([.day], from: previous, to: day).day ?? 0
                    if delta > 30 {
                        candidates[category] = ReturningInterest(category: category, date: day, gap: delta - 1)
                    }
                }
                prior[category] = day
                seen[category, default: 0] += 1
            }
        }
        interests = candidates.values.filter { plan?.dismissedReturns?[$0.category] != $0.date }
            .sorted { a, b in a.date == b.date ? a.category < b.category : a.date > b.date }
    }
    public var records = [String: Date]()
    public var first = [String: Date]()
    public var milestones = [String: Date]()
    public var variety = [Date: Int]()
    public var dailyCategory = [Date: [String: Double]]()
    public var longStreak = 0
    public var currentStreak = 0
    public var longestFocus: DateInterval?
    public var topDay: Date?
    public private(set) var daily = [Date: Double]()
    public private(set) var distracted = [Date: Double]()
    public private(set) var appSeconds = [String: Double]()
    public private(set) var lastUse = [String: Date]()

    public init(_ report: Report, now: Date = .now, calendar cal: Calendar = .current, plan: Routine? = nil) {
        var iterator = report.sessions.makeIterator()
        self.init(
            now: now, calendar: cal, plan: plan, categories: report.appCategories,
            groups: [:], distracting: [], focusMinutes: 0,
            next: {
                guard let row = iterator.next() else { return nil }
                return MemoryVisit(app: row.app, start: row.start, end: row.end)
            }, check: {})
        longestFocus = report.focus.max { $0.duration < $1.duration }
    }

    init(
        now: Date, calendar cal: Calendar, plan: Routine?, categories: [String: String],
        groups: [String: String], distracting: Set<String>, focusMinutes: Int,
        next: () -> MemoryVisit?, check: () throws -> Void
    ) rethrows {
        try check()
        var totals = [String: Double]()
        var seen = [String: Date]()
        var daysPerApp = [String: Int]()
        var months = [Date: [String: Double]]()
        let today = cal.startOfDay(for: now)
        let anniversary = cal.dateComponents([.day, .month], from: today)
        var yearly = [Int: Year]()
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = cal.timeZone
        let todayKey = Habit.key(now, cal)
        for habit in plan?.habits ?? [] {
            try check()
            for (key, minutes) in habit.minutes where key <= todayKey {
                let year = key / 10000
                yearly[year, default: Year(id: year)].habits[habit.name, default: 0] += minutes
            }
        }
        defer { years = yearly.values.sorted { $0.id > $1.id } }
        var boundary: DateInterval?
        var monthKey: Date?
        var isAnniversary = false
        var year = 0
        var count = 0
        var block: DateInterval?
        var previousGroup: String?
        while let row = next() {
            if count.isMultiple(of: 256) { try check() }
            count += 1
            guard row.end > row.start else { continue }
            let category = categories[row.app] ?? "Other"
            appSeconds[row.app, default: 0] += row.seconds
            if focusMinutes > 0 {
                let group = groups[row.app] ?? row.app
                if let old = block, previousGroup == group, row.start.timeIntervalSince(old.end) < 1 {
                    block = DateInterval(start: old.start, end: row.end)
                } else {
                    block = DateInterval(start: row.start, end: row.end)
                }
                if let block, block.duration >= Double(focusMinutes) * 60,
                    block.duration > (longestFocus?.duration ?? 0)
                {
                    longestFocus = block
                }
                previousGroup = group
            }
            let accumulated = totals[category, default: 0]
            totals[category] = accumulated + row.seconds
            for target in [10, 100, 500, 1000, 5000] {
                let threshold = Double(target) * 3600
                if accumulated < threshold && accumulated + row.seconds >= threshold {
                    milestones["\(category) · \(target) h"] = row.start.addingTimeInterval(threshold - accumulated)
                }
            }
            if first[row.app] == nil { first[row.app] = row.start }
            if let last = lastUse[row.app], row.start.timeIntervalSince(last) >= 30 * 86400 {
                rediscovered[row.app] = row.start
            }
            lastUse[row.app] = row.end
            var cursor = row.start
            while cursor < row.end {
                if boundary.map({ cursor < $0.start || cursor >= $0.end }) ?? true {
                    try check()
                    guard let span = cal.dateInterval(of: .day, for: cursor), span.end > cursor else { break }
                    boundary = span
                    monthKey = cal.dateInterval(of: .month, for: span.start)?.start
                    year = gregorian.component(.year, from: span.start)
                    isAnniversary =
                        span.start < today && cal.dateComponents([.day, .month], from: span.start) == anniversary
                }
                guard let interval = boundary else { break }
                let day = interval.start
                let stop = min(row.end, interval.end)
                let seconds = stop.timeIntervalSince(cursor)
                if seen[row.app] != day {
                    variety[day, default: 0] += 1
                    seen[row.app] = day
                    daysPerApp[row.app, default: 0] += 1
                    if daysPerApp[row.app] == 100 { records[row.app] = day }
                }
                if isAnniversary {
                    anniversaries[day, default: [:]][row.app, default: 0] += seconds
                }
                daily[day, default: 0] += seconds
                if distracting.contains(row.app) { distracted[day, default: 0] += seconds }
                if dailyCategory[day] == nil { yearly[year, default: Year(id: year)].days += 1 }
                yearly[year, default: Year(id: year)].categories[category, default: 0] += seconds
                dailyCategory[day, default: [:]][category, default: 0] += seconds
                if let month = monthKey {
                    months[month, default: [:]][category, default: 0] += seconds
                }
                cursor = stop
            }
        }
        try findReturns(plan, calendar: cal, check: check)
        for month in months.keys.sorted() {
            try check()
            guard let values = months[month],
                let leader = values.keys.sorted().max(by: { values[$0]! < values[$1]! }),
                let end = cal.dateInterval(of: .month, for: month)?.end
            else { continue }
            if let last = eras.last, last.end == month, last.category == leader {
                eras[eras.count - 1].end = end
                eras[eras.count - 1].seconds += values[leader]!
            } else {
                eras.append(Era(id: month, end: end, category: leader, seconds: values[leader]!))
            }
        }
        dormant = lastUse.filter { now.timeIntervalSince($0.value) >= 30 * 86400 }.keys.sorted {
            appSeconds[$0, default: 0] > appSeconds[$1, default: 0]
        }
        topDay = daily.max { $0.value < $1.value }?.key
        var last: Date?
        for day in daily.keys.sorted() {
            try check()
            if let last, cal.dateComponents([.day], from: last, to: day).day != 1 { currentStreak = 0 }
            currentStreak += 1
            longStreak = max(longStreak, currentStreak)
            last = day
        }
        if let last, cal.dateComponents([.day], from: last, to: today).day ?? 0 > 1 { currentStreak = 0 }
    }
}

public struct Projection: Sendable {
    public let samples: Int
    public let mean: Double
    public let spread: Double
    public let activeShare: Double
    public init(_ daily: [Date: Double], observed: [Date: Double]) {
        let values = observed.keys.map { daily[$0] ?? 0 }
        samples = values.count
        let average = values.reduce(0, +) / Double(max(1, values.count))
        mean = average
        spread = sqrt(values.reduce(0) { $0 + pow($1 - average, 2) } / Double(max(1, values.count - 1)))
        activeShare = Double(values.filter { $0 > 0 }.count) / Double(max(1, values.count))
    }
    public func expected(days: Int) -> Double { Double(max(0, days)) * mean }
    public func band(days: Int) -> ClosedRange<Double> {
        let delta = spread * sqrt(Double(max(0, days)))
        return max(0, expected(days: days) - delta)...(expected(days: days) + delta)
    }
    public func daysUntil(seconds: Double) -> Int? {
        guard seconds > 0 else { return 0 }
        guard mean > 0, seconds / mean < Double(Int.max) else { return nil }
        return Int(ceil(seconds / mean))
    }
}
public struct Experiment: Codable, Sendable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    public var app: String
    public var start: Date
    public var days: Int
    public var hour: Int
    public var limit: Int
    public init(_ name: String, app: String, start: Date, days: Int, hour: Int, limit: Int) {
        self.name = name
        self.app = app
        self.start = start
        self.days = days
        self.hour = hour
        self.limit = limit
    }
    public func intervals(now: Date, calendar cal: Calendar = .current) -> (DateInterval, DateInterval)? {
        guard (1...365).contains(days), (1...24).contains(hour), limit >= 0 else { return nil }
        let a = cal.startOfDay(for: start)
        guard now > a, let b = cal.date(byAdding: .day, value: days, to: a),
            let before = cal.date(byAdding: .day, value: -days, to: a),
            let beforeEnd = cal.date(byAdding: .day, value: -days, to: min(now, b)), beforeEnd > before
        else { return nil }
        return (DateInterval(start: before, end: beforeEnd), DateInterval(start: a, end: min(now, b)))
    }
    public func adherence(_ report: Report, through: Date, calendar cal: Calendar = .current) -> (Int, Int) {
        score(report, through: through, calendar: cal) {}
    }
}
public struct LicenseCost: Codable, Identifiable, Sendable, Equatable {
    public enum Cycle: String, Codable, Sendable, CaseIterable { case monthly, yearly, lifetime }
    public var id: String
    public var amount: Double
    public var cycle: Cycle
    public var changes: [Change]?
    public var usefulness: Int?
    public var start: Date
    public init(app: String, amount: Double, cycle: Cycle, start: Date) {
        id = app
        self.amount = amount
        self.cycle = cycle
        self.start = start
    }
    public var annual: Double { annual(at: .now) }
    public func period(now: Date, calendar cal: Calendar = .current) -> DateInterval? {
        guard start <= now else { return nil }
        if cycle == .lifetime { return DateInterval(start: start, end: now) }
        let unit: Calendar.Component = cycle == .monthly ? .month : .year
        var n = max(0, cal.dateComponents([unit], from: start, to: now).value(for: unit) ?? 0)
        while let next = cal.date(byAdding: unit, value: n + 1, to: start), next <= now { n += 1 }
        guard let a = cal.date(byAdding: unit, value: n, to: start),
            let b = cal.date(byAdding: unit, value: n + 1, to: start), a <= now, b > now
        else { return nil }
        return DateInterval(start: a, end: b)
    }
    public func hourly(seconds: Double) -> Double? { seconds > 0 ? currentRate * 3600 / seconds : nil }
}
extension Report {
    public func redacted() -> Report {
        let ids = Dictionary(uniqueKeysWithValues: apps.keys.sorted().enumerated().map { ($1, "App \($0+1)") })
        let rows = sessions.compactMap { row -> Session? in
            guard let alias = ids[row.app] else { return nil }
            return Session(alias, row.start, row.end, reason: "redacted")
        }
        return Report(Archive(apps: ids.values.map { AppInfo($0, $0, category: "Other") }, sessions: rows))
    }
}

extension Report {
    public func summary(mode: TrackingMode, now: Date = .now, calendar: Calendar = .current) -> Portable {
        let days = daily.keys.sorted().map { date in
            let components = calendar.dateComponents([.year, .month, .day], from: date)
            let key = String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!)
            return Portable.Day(key, Int(daily[date, default: 0].rounded()))
        }
        return Portable(
            mode: mode.rawValue, generated: now, days: days, focus: Int(focusSeconds.rounded()), switches: switches
        )
    }
}
