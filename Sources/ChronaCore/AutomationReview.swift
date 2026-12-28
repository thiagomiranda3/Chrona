import Foundation

/// Only finished, filtered Professional entries. No foreground time or extrapolation.
public struct AutomationReview: Sendable {
    public struct Key: Hashable, Sendable {
        public let title, project, team: String
    }
    public enum Suggestion: Sendable { case reports, schedule, shortcut, recurrence }
    public struct Candidate: Identifiable, Sendable {
        public let id: Key
        public let title: String
        public let team: String
        public let seconds: Double
        public let dates: [Date]
        public let entries: Int
        public let suggestion: Suggestion

        public func netSeconds(percent: Int, setupMinutes: Int) -> Double {
            seconds * Double(min(100, max(0, percent))) / 100 - Double(max(0, setupMinutes)) * 60
        }
    }
    public let candidates: [Candidate]

    private struct Sample {
        let title, team: String
        var dates = Set<Date>()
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
            groups[key]?.dates.insert(calendar.startOfDay(for: row.start))
            groups[key]?.entries += 1
            if row.timed { groups[key]?.timed += 1 }
        }
        var result = [Candidate]()
        for (key, sample) in groups where sample.dates.count >= 3 {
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
            result.append(
                Candidate(
                    id: key, title: sample.title, team: sample.team, seconds: sample.seconds,
                    dates: sample.dates.sorted(), entries: sample.entries, suggestion: action))
        }
        candidates = result.sorted {
            if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
            return ($0.id.project, $0.id.title, $0.id.team) < ($1.id.project, $1.id.title, $1.id.team)
        }
    }
}
