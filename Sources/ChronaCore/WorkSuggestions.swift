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

    /// Build one newest-first view per request. Keep the original order for acceptance.
    public func visibleRows(workspace: String?, client: String?, project: String?) throws -> [WorkSuggestion] {
        try Task.checkCancellation()
        let unfiltered = workspace == nil && client == nil && project == nil
        let valid = Set(
            projects.lazy.filter { item in
                (workspace == nil || (item.workspace ?? "") == workspace)
                    && (client == nil || item.client == client)
                    && (project == nil || item.id == project)
            }.map(\.id))
        var visible = [WorkSuggestion]()
        if unfiltered { visible.reserveCapacity(rows.count) }
        for (index, row) in rows.reversed().enumerated() {
            if index.isMultiple(of: 256) { try Task.checkCancellation() }
            if unfiltered || (!row.project.isEmpty && valid.contains(row.project)) { visible.append(row) }
        }
        return visible
    }

    fileprivate init(
        db: Database, projects: [Project], apps: [String: AppInfo], likelyProjects: [String: String],
        plans: [WorkPlan], range: DateInterval, calendar: Calendar
    ) throws {
        self.calendar = calendar
        self.interval = range
        self.plans = plans
        self.projects = projects
        let projects = Set(projects.map(\.id).filter { !$0.isEmpty })
        // Only interval boundaries affect overlap detection. Do not decode work titles or tags.
        let booked = try Row.fetchCursor(
            db, sql: "SELECT start, end FROM workEntries WHERE start < ? AND end > ? ORDER BY start",
            arguments: [range.end, range.start])
        var entries = [(start: Date, end: Date)]()
        while let row = try booked.next() {
            if entries.count.isMultiple(of: 256) { try Task.checkCancellation() }
            entries.append((try row.decode(forColumn: "start"), try row.decode(forColumn: "end")))
        }
        var schedule = [(plan: WorkPlan, block: PlannedBlock)]()
        for plan in plans where plan.member == nil {
            try Task.checkCancellation()
            for block in plan.blocks ?? [] where block.start < range.end && block.end > range.start {
                schedule.append((plan, block))
            }
        }
        schedule.sort { $0.block.start < $1.block.start }
        var result = [WorkSuggestion]()
        var busy = 0
        var scheduled = 0
        var cursor = range.start
        let visits = try Row.fetchCursor(
            db, sql: "SELECT app, start, end, project FROM (\(Store.overlapping)) ORDER BY start",
            arguments: Store.bounds(range))
        var index = 0
        var day: DateInterval?
        while let row = try visits.next() {
            if index.isMultiple(of: 256) { try Task.checkCancellation() }
            index += 1
            guard let app = apps[try row.decode(String.self, forColumn: "app")] else { continue }
            cursor = max(cursor, try row.decode(Date.self, forColumn: "start"))
            let end = min(try row.decode(Date.self, forColumn: "end"), range.end)
            guard cursor < end else { continue }
            let recorded: String = try row.decode(forColumn: "project")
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
                if cursor >= (day?.end ?? .distantPast) {
                    day = calendar.dateInterval(of: .day, for: cursor)
                }
                stop = min(stop, day?.end ?? stop)
                guard stop > cursor else { break }
                let project: String
                let evidence: WorkSuggestion.Evidence
                if !recorded.isEmpty {
                    project = projects.contains(recorded) ? recorded : ""
                    evidence = project.isEmpty ? .unknown : .recorded
                } else if let plan, projects.contains(plan.project) {
                    project = plan.project
                    evidence = .scheduled
                } else if projects.contains(app.project) {
                    project = app.project
                    evidence = .assigned
                } else if let likely = likelyProjects[app.id] {
                    project = likely
                    evidence = .history
                } else {
                    project = ""
                    evidence = .unknown
                }
                if project.isEmpty || plan?.project != project { plan = nil }
                let candidate = WorkSuggestion(
                    start: cursor, end: stop, app: app.id, source: app.name,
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
        try Task.checkCancellation()
        rows = result
    }
}

extension Store {
    private func suggestions(_ db: Database, range: DateInterval, calendar: Calendar) throws -> WorkSuggestions {
        guard range.duration > 0, range.duration <= 8 * 86400,
            let start = calendar.date(byAdding: .day, value: -28, to: range.start)
        else { throw WorkError.invalid }
        try Task.checkCancellation()
        let records = try AppInfo.fetchAll(db)
        let windows = WindowsApps(records)
        let apps = windows.selection(records, filter: nil, visibleOnly: true)
        let projects = try Self.value(db, "projects", [Project]())
        let valid = Set(projects.map(\.id).filter { !$0.isEmpty })
        var counts = [String: [String: Int]]()
        let votes = try Row.fetchCursor(
            db,
            sql: """
                SELECT app, project, COUNT(*) AS visits FROM sessions
                WHERE "end" > ? AND "end" <= ? AND project != ''
                GROUP BY app, project
                """, arguments: [start, range.start])
        while let row = try votes.next() {
            try Task.checkCancellation()
            let project: String = try row.decode(forColumn: "project")
            guard valid.contains(project), let app = apps[try row.decode(String.self, forColumn: "app")] else {
                continue
            }
            counts[app.id, default: [:]][project, default: 0] += try row.decode(Int.self, forColumn: "visits")
        }
        let likely = counts.compactMapValues { projects -> String? in
            let total = projects.values.reduce(0, +)
            return projects.first { $0.value >= 3 && $0.value * 5 >= total * 4 }?.key
        }
        try Task.checkCancellation()
        let plans = try Self.value(db, "business", BusinessBook()).plans
        return try WorkSuggestions(
            db: db, projects: projects, apps: apps, likelyProjects: likely, plans: plans, range: range,
            calendar: calendar)
    }

    public func suggestions(in range: DateInterval, calendar: Calendar = .current) throws -> WorkSuggestions {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try Task.checkCancellation()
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
