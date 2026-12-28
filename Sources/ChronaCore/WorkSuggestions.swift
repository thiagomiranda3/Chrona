import Foundation
import GRDB

/// No domains, titles of windows, notes or URLs are carried into the work ledger.
public struct WorkSuggestion: Identifiable, Sendable, Equatable {
    public enum Evidence: Sendable, Equatable {
        case recorded, scheduled, assigned, history, unknown
    }
    public var id: Date { start }
    public let start: Date
    public fileprivate(set) var end: Date
    public let app: String
    public let source: String
    public let project: String
    public let evidence: Evidence
    public let task: String?
    public let planID: String?
    public let tags: String?
    public let team: String?
    public var seconds: Double { end.timeIntervalSince(start) }

    public func draft() -> WorkEntry {
        WorkEntry(
            title: task ?? project, project: project, start: start, end: end, billable: false,
            planID: planID, tags: tags, team: team)
    }

    fileprivate func continues(_ prior: Self) -> Bool {
        start == prior.end && app == prior.app && project == prior.project && planID == prior.planID
            && evidence == prior.evidence
    }
}

public struct WorkSuggestions: Sendable {
    public let interval: DateInterval
    public let rows: [WorkSuggestion]
    public let projects: [Project]
    public let plans: [WorkPlan]
    fileprivate let calendar: Calendar

    fileprivate init(
        source: Archive, counts: [String: [String: Int]], plans: [WorkPlan], entries: [WorkEntry],
        range: DateInterval, calendar: Calendar
    ) {
        self.calendar = calendar
        self.interval = range
        self.plans = plans
        projects = source.projects
        let projects = Set(source.projects.map(\.id).filter { !$0.isEmpty })
        let apps = Dictionary(
            uniqueKeysWithValues: source.apps.filter { !$0.ignored && $0.id != Confidential.id }.map {
                ($0.id, $0)
            })
        var schedule = [(plan: WorkPlan, block: PlannedBlock)]()
        for plan in plans where plan.member == nil {
            for block in plan.blocks ?? [] where block.start < range.end && block.end > range.start {
                schedule.append((plan, block))
            }
        }
        schedule.sort { $0.block.start < $1.block.start }
        var result = [WorkSuggestion]()
        var busy = 0
        var scheduled = 0
        var cursor = range.start
        for row in source.sessions {
            guard let app = apps[row.app] else { continue }
            cursor = max(cursor, row.start)
            let end = min(row.end, range.end)
            guard cursor < end else { continue }
            let votes = counts[row.app] ?? [:]
            let total = votes.values.reduce(0, +)
            let likely = votes.first { $0.value >= 3 && $0.value * 5 >= total * 4 }?.key
            while cursor < end {
                while busy < entries.count && entries[busy].end <= cursor { busy += 1 }
                var stop = end
                if busy < entries.count {
                    if entries[busy].start <= cursor {
                        cursor = entries[busy].end
                        continue
                    }
                    stop = min(stop, entries[busy].start)
                }
                while scheduled < schedule.count && schedule[scheduled].block.end <= cursor { scheduled += 1 }
                var plan: WorkPlan?
                if scheduled < schedule.count {
                    let item = schedule[scheduled]
                    if item.block.start <= cursor {
                        plan = item.plan
                        stop = min(stop, item.block.end)
                    } else {
                        stop = min(stop, item.block.start)
                    }
                }
                let day = calendar.dateInterval(of: .day, for: cursor)
                stop = min(stop, day?.end ?? stop)
                guard stop > cursor else { break }
                let project: String
                let evidence: WorkSuggestion.Evidence
                if !row.project.isEmpty {
                    project = projects.contains(row.project) ? row.project : ""
                    evidence = project.isEmpty ? .unknown : .recorded
                } else if let plan, projects.contains(plan.project) {
                    project = plan.project
                    evidence = .scheduled
                } else if projects.contains(app.project) {
                    project = app.project
                    evidence = .assigned
                } else if let likely {
                    project = likely
                    evidence = .history
                } else {
                    project = ""
                    evidence = .unknown
                }
                if project.isEmpty || plan?.project != project { plan = nil }
                let candidate = WorkSuggestion(
                    start: cursor, end: stop, app: row.app, source: app.name,
                    project: project, evidence: evidence, task: plan?.title, planID: plan?.id,
                    tags: plan?.tags, team: plan?.team)
                if let prior = result.last, day?.start != cursor, candidate.continues(prior) {
                    result[result.count - 1].end = stop
                } else if candidate.seconds >= 0.001 {
                    result.append(candidate)
                }
                cursor = stop
            }
        }
        rows = result
    }
}

extension Store {
    private func suggestions(_ db: Database, range: DateInterval, calendar: Calendar) throws -> WorkSuggestions {
        guard range.duration > 0, range.duration <= 8 * 86400,
            let start = calendar.date(byAdding: .day, value: -28, to: range.start)
        else { throw WorkError.invalid }
        let source = try records(db, interval: range)
        let projects = Set(source.projects.map(\.id))
        var counts = [String: [String: Int]]()
        let votes = try Row.fetchCursor(
            db,
            sql: """
                SELECT app, project, COUNT(*) AS visits FROM sessions
                WHERE "end" > ? AND "end" <= ? AND project != ''
                GROUP BY app, project
                """, arguments: [start, range.start])
        while let row = try votes.next() {
            let project: String = row["project"]
            let app: String = row["app"]
            if projects.contains(project) { counts[app, default: [:]][project] = row["visits"] }
        }
        let book = try Self.value(db, "business", BusinessBook())
        let entries = try WorkEntry.filter(Column("start") < range.end && Column("end") > range.start)
            .order(Column("start")).fetchAll(db)
        return WorkSuggestions(
            source: source, counts: counts, plans: book.plans, entries: entries, range: range, calendar: calendar)
    }

    public func suggestions(in range: DateInterval, calendar: Calendar = .current) throws -> WorkSuggestions {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try db.read { try suggestions($0, range: range, calendar: calendar) }
    }

    /// Refresh the evidence and conflicts in the same transaction as the insertions.
    public func accept(_ selection: Set<Date>, from preview: WorkSuggestions, before cutoff: Date = .now) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard (1...200).contains(selection.count) else { throw WorkError.invalid }
        let allowed = min(cutoff, Date())
        try db.write { db in
            let active = try suggestions(db, range: preview.interval, calendar: preview.calendar)
            let selected = preview.rows.filter { selection.contains($0.id) }
            guard selected.count == selection.count, active.projects == preview.projects,
                selected == active.rows.filter({ selection.contains($0.id) })
            else { throw WorkError.stale }
            for row in selected {
                var entry = row.draft()
                entry.cleanLabels()
                guard !row.project.isEmpty, entry.valid(at: allowed) else { throw WorkError.invalid }
                try entry.insert(db)
            }
        }
    }
}
