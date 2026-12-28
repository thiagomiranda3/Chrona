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
    public let peaks: [VisitBurst]
    public let evening: DateInterval?
    public let eveningSeconds: Double?
    public let plan: Routine?
    public let reviewedDay: Date

    public init(
        store: Store, day: Date, report: Report, active: String?, now: Date = .now,
        calendar cal: Calendar = .current, bedtime: Int = -1
    ) throws {
        guard let range = cal.dateInterval(of: .day, for: day), range.start <= now else {
            throw HistoryError.invalid
        }
        reviewedDay = range.start
        if store.mode == .personal {
            plan = try store.routine()
            let hidden = Set(try store.apps().filter(\.ignored).map(\.id))
            peaks = VisitBurst.peaks(report.sessions, excluding: hidden)
            evening = WindDown.window(evening: day, bedtime: bedtime, calendar: cal)
            if let evening, evening.start < now {
                let interval = DateInterval(start: evening.start, end: min(now, evening.end))
                let raw = try store.history(interval)
                let visible = raw.apps.filter { !$0.ignored && $0.id != Confidential.id }
                eveningSeconds =
                    Report(Archive(apps: visible, sessions: raw.sessions), in: interval, calendar: cal).total
            } else {
                eveningSeconds = nil
            }
        } else {
            plan = nil
            peaks = []
            evening = nil
            eveningSeconds = nil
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

/// Three distinct short foreground visits in a rolling ten-minute interval.
/// Adjacent session splits are one visit even when a domain or project changes.
public struct VisitBurst: Identifiable, Sendable, Equatable {
    public let id: String
    public let start: Date
    public let end: Date
    public let count: Int

    public static func peaks(_ rows: [Session], excluding hidden: Set<String> = []) -> [Self] {
        var previous: Session?
        var times = [String: [Date]]()
        var peaks = [String: Self]()
        func finish(_ visit: Session) {
            guard !hidden.contains(visit.app), visit.app != Confidential.id, visit.seconds > 0 else { return }
            if visit.seconds > 60 {
                times[visit.app] = nil
                return
            }
            var starts = times.removeValue(forKey: visit.app) ?? []
            starts.removeAll { visit.end.timeIntervalSince($0) > 600 }
            starts.append(visit.start)
            times[visit.app] = starts
            if let start = starts.first, starts.count >= 3, starts.count > (peaks[visit.app]?.count ?? 0) {
                peaks[visit.app] = Self(id: visit.app, start: start, end: visit.end, count: starts.count)
            }
        }
        for row in rows {
            if var current = previous {
                if current.app == row.app && row.start.timeIntervalSince(current.end) < 1 {
                    current.end = max(current.end, row.end)
                    previous = current
                    continue
                }
                finish(current)
            }
            previous = row
        }
        if let previous { finish(previous) }
        return peaks.values.sorted { $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count }
    }
}

/// A local bedtime is the end of a wind-down period. A bedtime just after
/// midnight belongs to the selected evening and ends on the next date.
public enum WindDown {
    public static func window(evening: Date, bedtime: Int, calendar cal: Calendar = .current) -> DateInterval? {
        guard (0..<1440).contains(bedtime),
            let date = cal.date(byAdding: .day, value: bedtime < 360 ? 1 : 0, to: cal.startOfDay(for: evening)),
            let end = cal.date(bySettingHour: bedtime / 60, minute: bedtime % 60, second: 0, of: date),
            cal.isDate(end, inSameDayAs: date)
        else { return nil }
        return DateInterval(start: end.addingTimeInterval(-3600), end: end)
    }

    public static func reminder(at now: Date, bedtime: Int, last: Date?, calendar cal: Calendar = .current)
        -> Date?
    {
        for offset in [-1, 0] {
            guard let day = cal.date(byAdding: .day, value: offset, to: now),
                let end = window(evening: day, bedtime: bedtime, calendar: cal)?.end
            else { continue }
            let until = end.timeIntervalSince(now)
            if until > 0 && until <= 900 && last != end { return end }
        }
        return nil
    }
}

public struct Reflection: Codable, Sendable, Equatable {
    public var quality = 0
    public var mood = 0
    public var energy = 0
    public init() {}
    public var valid: Bool { [quality, mood, energy].allSatisfy { (0...5).contains($0) } }
}
