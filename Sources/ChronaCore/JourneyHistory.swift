import Foundation

/// Consecutive local calendar days within the selected report. Keep the earliest tie.
public struct JourneyPattern: Sendable {
    public struct Streak: Sendable, Equatable {
        public fileprivate(set) var start: Date
        public fileprivate(set) var last: Date
        public fileprivate(set) var days: Int = 1

        public func interval(calendar: Calendar = .current) -> DateInterval? {
            guard let end = calendar.dateInterval(of: .day, for: last)?.end else { return nil }
            return DateInterval(start: start, end: end)
        }
    }
    public private(set) var best: Streak
    public private(set) var latest: Streak
    public private(set) var skipped: [Date: Int] = [:]

    init(day: Date) {
        best = Streak(start: day, last: day)
        latest = best
    }

    mutating func record(day: Date, at instant: Date, distance: Int) {
        guard distance > 0 else { return }
        if distance == 1 {
            latest.last = day
            latest.days += 1
        } else {
            skipped[instant] = distance - 1
            latest = Streak(start: day, last: day)
        }
        if latest.days > best.days { best = latest }
    }
}

extension Report {
    public enum JourneyOrder: String, CaseIterable, Sendable {
        case duration, first, recent, activeDays, returns, absence, streak
    }

    public func journeyIDs(
        order: JourneyOrder, query: String, apps: [String: AppInfo], categoryLabel: (String) -> String = { $0 }
    ) -> [String] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let rows = journeys.filter { id, _ in
            guard !terms.isEmpty else { return true }
            let app = apps[id]
            let category = app?.category ?? ""
            let text = [id, app?.name ?? "", category, categoryLabel(category), app?.tags ?? ""].joined(
                separator: " ")
            return terms.allSatisfy { text.localizedStandardContains($0) }
        }
        return rows.sorted { lhs, rhs in
            let a = lhs.value
            let b = rhs.value
            switch order {
            case .first where a.first != b.first: return a.first < b.first
            case .recent where a.last != b.last: return a.last > b.last
            case .activeDays where a.days != b.days: return a.days > b.days
            case .streak:
                let left = journeyPatterns[lhs.key]?.best.days ?? 1
                let right = journeyPatterns[rhs.key]?.best.days ?? 1
                if left != right { return left > right }
                return a.seconds == b.seconds ? lhs.key < rhs.key : a.seconds > b.seconds
            case .returns where a.gaps.count != b.gaps.count: return a.gaps.count > b.gaps.count
            case .absence where a.longestAbsence != b.longestAbsence: return a.longestAbsence > b.longestAbsence
            default: return a.seconds == b.seconds ? lhs.key < rhs.key : a.seconds > b.seconds
            }
        }.map(\.key)
    }
}

extension TimeBin {
    /// Build one shared time axis for all apps in the filtered report.
    public static func journey(_ data: Report, interval: DateInterval?, calendar: Calendar = .current) -> [TimeBin]
    {
        journey(data, interval: interval, calendar: calendar, checking: {})
    }

    public static func journey(
        _ data: Report, interval: DateInterval?, calendar: Calendar = .current, checking check: () throws -> Void
    ) rethrows -> [TimeBin] {
        try series(data.sessions, interval: interval, isDay: false, calendar: calendar, checking: check) {
            ($0.start, $0.end, $0.app)
        }
    }

    /// Materialize a single app only when its card is visible.
    public func journeyValue(for id: String, category: String) -> Self {
        let slice = values[id].map { [category: $0] } ?? [:]
        return TimeBin(start: start, end: end, values: slice)
    }
}
