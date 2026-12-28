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
    public private(set) var intention: String?
    public private(set) var completed: Bool?
    public var rated: Bool { quality > 0 || mood > 0 || energy > 0 }
    public mutating func outcome(_ text: String, done: Bool) throws {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count <= 180, name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw HistoryError.invalid
        }
        intention = name.isEmpty ? nil : name
        completed = name.isEmpty ? nil : done
    }
    public init() {}
    public var valid: Bool {
        guard [quality, mood, energy].allSatisfy({ (0...5).contains($0) }) else { return false }
        if let intention {
            return intention.isWorkLabel && intention.count <= 180 && completed != nil
                && intention.rangeOfCharacter(from: .controlCharacters) == nil
        }
        return completed == nil
    }
}

/// Only date intervals from the explicitly selected calendars reach the coaching policy.
public enum MeetingMoment: Equatable, Sendable {
    case none, busy, wrapUp

    public init(_ intervals: [DateInterval], now: Date) {
        if intervals.contains(where: { $0.start <= now.addingTimeInterval(300) && $0.end > now }) {
            self = .busy
        } else if intervals.contains(where: {
            $0.duration >= 300 && $0.end <= now && now.timeIntervalSince($0.end) <= 900
        }) {
            self = .wrapUp
        } else {
            self = .none
        }
    }
}

public struct CoachDelivery: Sendable, Codable {
    public enum Prompt: String, CaseIterable, Codable, Sendable {
        case intention, pause, returnToGoal, reflect, progress, meeting
    }
    public private(set) var sent: Set<Prompt> = []
    public private(set) var last: Date?
    public init() {}
    public func available(at now: Date, limit: Int, calendar: Calendar = .current) -> Bool {
        guard (1...4).contains(limit) else { return false }
        guard let last else { return true }
        guard now.timeIntervalSince(last) >= 3600 else { return false }
        return !calendar.isDate(last, inSameDayAs: now) || sent.count < limit
    }
    public mutating func record(_ prompt: Prompt, at now: Date, calendar: Calendar = .current) {
        if let last, !calendar.isDate(last, inSameDayAs: now) { sent.removeAll() }
        sent.insert(prompt)
        last = now
    }
    public func next(
        at now: Date, limit: Int, routine: Routine, run: Double, focus: Double,
        distraction: Double, allowed: Set<Prompt>, meeting: MeetingMoment = .none, calendar: Calendar = .current
    ) -> Prompt? {
        guard meeting != .busy, available(at: now, limit: limit, calendar: calendar),
            routine.breaks?.contains(where: { $0.contains(now, calendar: calendar) }) != true
        else { return nil }
        let hour = calendar.component(.hour, from: now)
        guard (7..<21).contains(hour) else { return nil }
        let today = routine.reflection(on: now, period: 0, calendar: calendar)
        let already = last.map { calendar.isDate($0, inSameDayAs: now) } == true ? sent : []
        let possible = allowed.subtracting(already)
        if meeting == .wrapUp && possible.contains(.meeting) { return .meeting }
        let period = hour < 12 ? 1 : hour < 18 ? 2 : 3
        let current = routine.reflection(on: now, period: period, calendar: calendar)
        let energy = current.energy > 0 ? current.energy : today.energy
        if possible.contains(.pause), run >= ((1...2).contains(energy) ? 2700 : 5400) { return .pause }
        if hour < 12, possible.contains(.intention), today.intention == nil { return .intention }
        if possible.contains(.returnToGoal), today.completed == false, distraction >= 300 { return .returnToGoal }
        if possible.contains(.progress), today.completed == true || focus >= 1800 { return .progress }
        if hour >= 14, possible.contains(.reflect), !today.rated, !current.rated { return .reflect }
        return nil
    }
}

/// Prior calendar days only. Ratings without a written outcome are not failed outcomes.
public struct OutcomeHistory: Sendable {
    public enum Window: Int, CaseIterable, Sendable { case week = 7, month = 30, quarter = 90 }
    public struct Entry: Identifiable, Sendable, Equatable {
        public let id: Date
        public let text: String
        public let completed: Bool
    }

    public let entries: [Entry]
    public let completed: Int
    public var open: Int { entries.count - completed }
    public var completion: Double? {
        entries.isEmpty ? nil : Double(completed) / Double(entries.count)
    }

    public init(_ plan: Routine, before day: Date, window: Window, calendar: Calendar = .current) {
        var saved = [Entry]()
        var cursor = calendar.startOfDay(for: day)
        for _ in 0..<window.rawValue {
            guard let previous = calendar.dateInterval(of: .day, for: cursor.addingTimeInterval(-1)) else { break }
            cursor = previous.start
            let value = plan.reflection(on: cursor, period: 0, calendar: calendar)
            guard let text = value.intention, let done = value.completed else { continue }
            saved.append(Entry(id: cursor, text: text, completed: done))
        }
        entries = saved
        completed = saved.filter(\.completed).count
    }
}

/// A personal rating belongs only to its period. Empty scores and outcome text never enter a mean.
public struct RatingHistory: Sendable {
    public enum Metric: CaseIterable, Sendable { case quality, mood, energy }
    public struct Day: Identifiable, Sendable {
        public let id: Date
        private let quality: Int
        private let mood: Int
        private let energy: Int

        fileprivate init(date: Date, value: Reflection) {
            id = date
            quality = value.quality
            mood = value.mood
            energy = value.energy
        }

        public subscript(_ metric: Metric) -> Int? {
            let score = switch metric {
            case .quality: quality
            case .mood: mood
            case .energy: energy
            }
            return (1...5).contains(score) ? score : nil
        }
        public var rated: Bool { quality > 0 || mood > 0 || energy > 0 }
    }

    public struct Summary: Sendable {
        public let count: Int
        public let average: Double?
        fileprivate init(_ rows: [Day], _ metric: Metric) {
            let scores = rows.compactMap { $0[metric] }
            count = scores.count
            average = scores.isEmpty ? nil : Double(scores.reduce(0, +)) / Double(scores.count)
        }
    }

    /// Newest first, including unscored dates so calendar gaps stay visible.
    public let days: [Day]
    public let prior: [Day]
    public func summary(_ metric: Metric, previous: Bool = false) -> Summary {
        Summary(previous ? prior : days, metric)
    }

    public init(
        _ plan: Routine, through end: Date, period: Int, window: OutcomeHistory.Window, calendar: Calendar = .current
    ) {
        var dates = [Day]()
        var date = calendar.startOfDay(for: end)
        for _ in 0..<(2 * window.rawValue) {
            let entry = plan.reflection(on: date, period: period, calendar: calendar)
            dates.append(Day(date: date, value: entry))
            guard let previous = calendar.dateInterval(of: .day, for: date.addingTimeInterval(-1)) else { break }
            date = previous.start
        }
        days = Array(dates.prefix(window.rawValue))
        prior = Array(dates.dropFirst(window.rawValue))
    }
}
