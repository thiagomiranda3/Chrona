import Foundation

/// Keep just the metrics displayed by each experiment card.
public struct ExperimentComparison: Sendable {
    public struct Sample: Sendable {
        public let days: Int
        public let focus: Double
        public let interruptions: Int
        public let productive: Double

        init(_ report: Report) {
            days = report.daily.count
            focus = report.focusSeconds
            interruptions = report.interruptions
            productive = report.ratings["Productive", default: 0]
        }
    }
    public let before: Sample
    public let current: Sample
    public let score: (Int, Int)

    public init?(
        store: Store, experiment: Experiment, focus: Int, now: Date = .now,
        calendar: Calendar = .current
    ) throws {
        guard store.mode == .personal else { throw ModeError.wrongHistory }
        guard let (a, b) = experiment.intervals(now: now, calendar: calendar) else { return nil }
        func report(_ interval: DateInterval) throws -> Report {
            try Task.checkCancellation()
            let archive = try store.dashboard(interval)
            try Task.checkCancellation()
            return Report(archive, in: interval, calendar: calendar, focusMinutes: focus, asOf: now)
        }
        before = Sample(try report(a))
        let latest = try report(b)
        try Task.checkCancellation()
        current = Sample(latest)
        score = try experiment.score(latest, through: b.end, calendar: calendar) { try Task.checkCancellation() }
    }
}

extension Experiment {
    /// Walk each matching session once and split only where it crosses a day window.
    func score(_ report: Report, through: Date, calendar cal: Calendar, check: () throws -> Void) rethrows -> (
        Int, Int
    ) {
        var windows = [DateInterval]()
        for day in report.daily.keys.sorted() {
            try check()
            guard let end = cal.date(byAdding: .day, value: 1, to: day),
                let edge = hour == 24 ? end : cal.date(bySettingHour: hour, minute: 0, second: 0, of: day),
                edge <= through
            else { continue }
            windows.append(DateInterval(start: day, end: edge))
        }
        guard !windows.isEmpty else { return (0, 0) }
        var totals = [Double](repeating: 0, count: windows.count)
        var first = 0
        var last = Date.distantPast
        for (index, session) in report.sessions.enumerated() {
            if index.isMultiple(of: 256) { try check() }
            guard session.app == app else { continue }
            if session.start < last { first = 0 }
            last = session.start
            while first < windows.count && windows[first].end <= session.start { first += 1 }
            var i = first
            while i < windows.count && windows[i].start < session.end {
                totals[i] += session.clipped(to: windows[i])?.seconds ?? 0
                i += 1
            }
        }
        try check()
        let cap = Double(limit) * 60
        return (totals.lazy.filter { $0 <= cap }.count, windows.count)
    }
}
