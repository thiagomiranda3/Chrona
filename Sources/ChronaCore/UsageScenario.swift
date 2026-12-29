import Foundation
import GRDB

/// Paired future scenarios use the same observed days, including days with zero use of the target.
public struct UsageScenario: Sendable {
    public let baseline: Projection
    public let lifetime: Double
    public let past: Double
    public let year: Double
    public let comparison: DateInterval
    public let days: [Day]

    public struct Day: Identifiable, Sendable {
        public let id: Date
        public let seconds: Double

        public func excess(minutes: Int) -> Double {
            max(0, seconds - Double(max(0, minutes)) * 60)
        }

        public func saving(reduction: Double) -> Double {
            seconds * min(1, max(0, reduction))
        }
    }

    init(
        observed: [Date: Double], target: [Date: Double], lifetime: Double, past: Double, year: Double,
        comparison: DateInterval
    ) {
        baseline = Projection(target, observed: observed)
        self.lifetime = lifetime
        self.past = past
        self.year = year
        self.comparison = comparison
        days = observed.keys.sorted(by: >).map { Day(id: $0, seconds: target[$0, default: 0]) }
    }

    /// Goal alerts fire at equality, unlike the excess time shown in the simulation.
    public func reached(minutes: Int, rest: Int?, workdays: Set<Int>, calendar: Calendar = .current) -> Int {
        var goal = Goal("Total", minutes: minutes, period: "day", isLimit: true)
        goal.restDayMinutes = rest
        return days.reduce(0) { count, day in
            let target = goal.targetMinutes(on: day.id, workdays: workdays, calendar: calendar)
            return count + (day.seconds >= Double(target) * 60 ? 1 : 0)
        }
    }

    public struct Savings: Sendable {
        public let reduced: Double
        public let capped: Double
        public let daysAbove: Int
    }

    public func savings(days: Int, reduction: Double, minutes: Int) -> Savings {
        var over = 0
        var excess = 0.0
        for day in self.days {
            let delta = day.excess(minutes: minutes)
            guard delta > 0 else { continue }
            over += 1
            excess += delta
        }
        let capped = Double(max(0, days)) * excess / Double(max(1, self.days.count))
        return Savings(
            reduced: baseline.expected(days: days) * min(1, max(0, reduction)), capped: capped, daysAbove: over)
    }
}

/// Compact, screen-local totals. Changing scenarios never reopens the database.
public struct UsageStudy: Sendable {
    public let apps: [AppInfo]
    public let comparison: DateInterval
    let observed: [Date: Double]
    let daily: [String: [Date: Double]]
    let lifetime, past, year: [String: Double]
    let windows: WindowsApps

    public func scenario(target: UsageFilter?) async throws -> UsageScenario {
        try Task.checkCancellation()
        let target = windows.resolved(target)
        var amounts = [Date: Double]()
        var all = 0.0
        var previous = 0.0
        var ytd = 0.0
        for app in apps where target?.matches(app) ?? true {
            try Task.checkCancellation()
            all += lifetime[app.id, default: 0]
            previous += past[app.id, default: 0]
            ytd += year[app.id, default: 0]
            if target != nil {
                for (i, pair) in daily[app.id, default: [:]].enumerated() {
                    if i.isMultiple(of: 256) { try Task.checkCancellation() }
                    amounts[pair.key, default: 0] += pair.value
                }
            }
        }
        try Task.checkCancellation()
        return UsageScenario(
            observed: observed, target: target == nil ? observed : amounts,
            lifetime: all, past: previous, year: ytd, comparison: comparison)
    }

    /// Resolve just the requested day from the dashboard scope without duplicating session history.
    public func breakdown(on day: Date, target: UsageFilter?) async throws -> [String: Double] {
        try Task.checkCancellation()
        let target = windows.resolved(target)
        var result = [String: Double]()
        for (index, app) in choices.enumerated() {
            if index.isMultiple(of: 128) { try Task.checkCancellation() }
            guard let amount = daily[app.id]?[day], amount > 0, target?.matches(app) ?? true else { continue }
            result[app.id] = amount
        }
        return result
    }

    public let choices: [AppInfo]
    public let categories: [String]
    public let tags: [String]
}

extension Store {
    /// Historical totals use the same eligible apps as the selection. No domains, work entries or journal text.
    public func usageStudy(
        report: Report, scope: UsageFilter? = nil,
        now: Date = .now, calendar: Calendar = .current
    ) async throws -> UsageStudy {
        try Task.checkCancellation()
        let records = try await db.read { db in try AppInfo.fetchAll(db) }
        let windows = WindowsApps(records)
        let selected = windows.selection(records, filter: scope, visibleOnly: true)
        let apps = records.filter { selected[$0.id]?.id == $0.id }
        let visible = Set(selected.keys)
        var observed = [Date: Double]()
        var daily = [String: [Date: Double]]()
        var day = DateInterval(start: .distantPast, duration: 0)
        for (i, visit) in report.sessions.enumerated() {
            if i.isMultiple(of: 256) { try Task.checkCancellation() }
            guard visible.contains(visit.app) else { continue }
            var cursor = visit.start
            let end = min(now, visit.end)
            while cursor < end {
                if cursor < day.start || cursor >= day.end {
                    try Task.checkCancellation()
                    guard let span = calendar.dateInterval(of: .day, for: cursor), span.end > cursor else { break }
                    day = span
                }
                let next = min(day.end, end)
                let elapsed = next.timeIntervalSince(cursor)
                observed[day.start, default: 0] += elapsed
                daily[windows.representative(visit.app), default: [:]][day.start, default: 0] += elapsed
                cursor = next
            }
        }
        try Task.checkCancellation()
        let cutoff = calendar.date(byAdding: .month, value: -6, to: calendar.startOfDay(for: now))!
        let earlier = calendar.date(byAdding: .day, value: -observed.count, to: cutoff)!
        let reference = DateInterval(start: earlier, end: cutoff)
        let first = calendar.dateInterval(of: .year, for: now)!.start
        let categories = Dictionary(uniqueKeysWithValues: visible.map { ($0, "") })
        let hasSamples = !observed.isEmpty
        let (lifetime, past, year) = try await db.read {
            db -> ([String: Double], [String: Double], [String: Double]) in
            guard !categories.isEmpty, hasSamples else { return ([:], [:], [:]) }
            func total(_ interval: DateInterval) throws -> [String: Double] {
                var summary = Report(Archive(apps: [], sessions: []))
                try Self.addUsage(
                    db, in: interval, categories: categories, includeProjects: false, project: nil, aliases: windows.aliases, to: &summary)
                return summary.apps
            }
            let all = try total(DateInterval(start: Date(timeIntervalSince1970: 0), end: now))
            let previous = try total(reference)
            return (all, previous, try total(DateInterval(start: first, end: now)))
        }
        try Task.checkCancellation()
        let choices = apps.filter { daily[$0.id] != nil }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        let categoriesList = Set(choices.map(\.category)).sorted()
        let tags = Set(choices.flatMap(\.tagSet)).sorted()
        return UsageStudy(
            apps: apps, comparison: reference, observed: observed, daily: daily, lifetime: lifetime, past: past,
            year: year, windows: windows, choices: choices, categories: categoriesList, tags: tags)
    }
}
