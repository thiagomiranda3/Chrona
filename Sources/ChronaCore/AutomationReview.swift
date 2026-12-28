import Foundation

/// Only finished, filtered Professional entries. No foreground time or extrapolation.
public struct AutomationReview: Sendable {
    public struct Key: Hashable, Sendable {
        public let title, project, team: String
    }
    public enum Suggestion: Sendable { case reports, schedule, shortcut, recurrence }
    public struct Segment: Equatable, Sendable {
        public let seconds: Double
        public let entries: Int
        public let days: Int
        public var perEntry: Double { seconds / Double(entries) }
    }
    public struct Comparison: Sendable {
        public let before, after: Segment
        public var reduction: Double { (before.perEntry - after.perEntry) / before.perEntry }
        /// Hold the later volume fixed. A shorter average can coexist with more total time.
        public func difference(setupMinutes: Int) -> Double {
            (before.perEntry - after.perEntry) * Double(after.entries) - Double(max(0, setupMinutes)) * 60
        }
    }
    public struct Candidate: Identifiable, Equatable, Sendable {
        public let id: Key
        public let title: String
        public let team: String
        public let seconds: Double
        public let dates: [Date]
        public let entries: Int
        public let suggestion: Suggestion
        fileprivate let cumulative: [Segment]

        /// Each side must have at least two recorded dates. Assign clipped entries by start day.
        public func compare(firstAfter index: Int) -> Comparison? {
            guard index >= 2, index <= dates.count - 2 else { return nil }
            let before = cumulative[index - 1]
            let after = Segment(
                seconds: max(0, seconds - before.seconds), entries: entries - before.entries,
                days: dates.count - before.days)
            return Comparison(before: before, after: after)
        }

        public func netSeconds(percent: Int, setupMinutes: Int) -> Double {
            seconds * Double(min(100, max(0, percent))) / 100 - Double(max(0, setupMinutes)) * 60
        }
    }
    public let candidates: [Candidate]

    private struct Sample {
        let title, team: String
        var days = [Date: (seconds: Double, entries: Int)]()
        var seconds = 0.0
        var entries = 0
        var timed = 0
    }

    public init(sheet: Timesheet, calendar: Calendar = .current) throws {
        var groups = [Key: Sample]()
        for row in sheet.rows where row.seconds > 0 {
            try Task.checkCancellation()
            let title = row.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let text = title.lowercased()
            guard !text.isEmpty, text != "untitled task", text != "tarefa sem título" else { continue }
            let team = (row.team ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let key = Key(title: text, project: row.project, team: team.lowercased())
            if groups[key] == nil { groups[key] = Sample(title: title, team: team) }
            groups[key]?.seconds += row.seconds
            let day = calendar.startOfDay(for: row.start)
            groups[key]?.days[day, default: (0, 0)].seconds += row.seconds
            groups[key]?.days[day, default: (0, 0)].entries += 1
            groups[key]?.entries += 1
            if row.timed { groups[key]?.timed += 1 }
        }
        var result = [Candidate]()
        for (key, sample) in groups where sample.days.count >= 3 {
            try Task.checkCancellation()
            let words = Set(key.title.split(whereSeparator: { !$0.isLetter }).map(String.init))
            let action: Suggestion
            if !words.isDisjoint(with: ["report", "reports", "relatório", "relatórios", "csv"]) {
                action = .reports
            } else if !words.isDisjoint(with: ["meeting", "meetings", "reunião", "reuniões", "standup"]) {
                action = .schedule
            } else {
                action = sample.timed * 2 >= sample.entries ? .shortcut : .recurrence
            }
            let dates = sample.days.keys.sorted()
            var cumulative = [Segment]()
            for (index, date) in dates.enumerated() {
                if index.isMultiple(of: 128) { try Task.checkCancellation() }
                let day = sample.days[date]!
                let prior = cumulative.last
                cumulative.append(
                    Segment(
                        seconds: (prior?.seconds ?? 0) + day.seconds,
                        entries: (prior?.entries ?? 0) + day.entries, days: index + 1))
            }
            result.append(
                Candidate(
                    id: key, title: sample.title, team: sample.team, seconds: sample.seconds,
                    dates: dates, entries: sample.entries, suggestion: action, cumulative: cumulative))
        }
        candidates = result.sorted {
            if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
            return ($0.id.project, $0.id.title, $0.id.team) < ($1.id.project, $1.id.title, $1.id.team)
        }
    }
}
