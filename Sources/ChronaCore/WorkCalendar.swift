import Foundation

public struct PlannedBlock: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let series: UUID
    public let start: Date
    public let minutes: Int
    public var end: Date { start.addingTimeInterval(Double(minutes) * 60) }
    public init(start: Date, minutes: Int, series: UUID = UUID(), id: UUID = UUID()) {
        self.id = id
        self.series = series
        self.start = start
        self.minutes = minutes
    }
    public var valid: Bool {
        (1...1440).contains(minutes) && start.timeIntervalSince1970 >= 0
            && end.timeIntervalSince1970 < 253_402_300_800
    }
}

extension BusinessBook {
    var scheduleValid: Bool {
        let all = plans.flatMap { $0.blocks ?? [] }
        guard all.count <= 20_000, Set(all.map(\.id)).count == all.count, all.allSatisfy(\.valid) else {
            return false
        }
        let members = Dictionary(grouping: plans) { $0.member ?? StaffMember.local }
        return members.values.allSatisfy { plans in
            let own = plans.flatMap { $0.blocks ?? [] }.sorted { $0.start < $1.start }
            return zip(own, own.dropFirst()).allSatisfy { $0.end <= $1.start }
        }
    }

    /// Materialize a bounded series from its first date. Edits can then move one block independently.
    public mutating func schedule(
        _ plan: String, at start: Date, minutes: Int, replacing id: UUID? = nil,
        repeatEvery rule: WorkPlan.Repeat = .never, times: Int = 1,
        calendar: Calendar = .current
    ) throws {
        guard let index = plans.firstIndex(where: { $0.id == plan && !$0.done }) else { throw WorkError.stale }
        guard (1...52).contains(times), rule != .never || times == 1, id == nil || times == 1,
            PlannedBlock(start: start, minutes: minutes).valid
        else { throw WorkError.invalid }
        var result = self
        var blocks = plans[index].blocks ?? []
        var series = UUID()
        if let id {
            guard let previous = blocks.firstIndex(where: { $0.id == id }) else { throw WorkError.stale }
            series = blocks.remove(at: previous).series
        }
        let component: Calendar.Component =
            switch rule {
            case .never, .daily: .day
            case .weekly: .weekOfYear
            case .monthly: .month
            }
        for n in 0..<times {
            guard let date = calendar.date(byAdding: component, value: n, to: start),
                calendar.component(.hour, from: date) == calendar.component(.hour, from: start),
                calendar.component(.minute, from: date) == calendar.component(.minute, from: start)
            else { throw WorkError.invalid }
            blocks.append(PlannedBlock(start: date, minutes: minutes, series: series, id: id ?? UUID()))
        }
        result.plans[index].blocks = blocks.sorted { $0.start < $1.start }
        guard result.scheduleValid else { throw WorkError.overlap }
        self = result
    }
    public mutating func unschedule(_ plan: String, block id: UUID, following: Bool = false) throws {
        guard let i = plans.firstIndex(where: { $0.id == plan }),
            let block = plans[i].blocks?.first(where: { $0.id == id })
        else { throw WorkError.stale }
        plans[i].blocks?.removeAll {
            $0.id == id || (following && $0.series == block.series && $0.start >= block.start)
        }
    }
}

public struct WorkCalendar: Sendable {
    public struct Slice: Sendable, Identifiable {
        public var id: UUID { block.id }
        public let plan: WorkPlan
        public let block: PlannedBlock
        public let interval: DateInterval

        /// The editor starts with just the selected day's portion, never pre-authorizing billing.
        public func draft() -> WorkEntry {
            WorkEntry(
                title: plan.title, project: plan.project, start: interval.start, end: interval.end,
                billable: false, planID: plan.id, tags: plan.tags, team: plan.team)
        }
    }
    public struct Day: Sendable, Identifiable {
        public let id: Date
        public var planned: Double = 0
        public var logged: Double = 0
        public var blocks: [Slice] = []
        public var entries: [WorkEntry] = []
        public private(set) var assigned: [UUID: Double] = [:]
        public private(set) var scheduledProjects: [String: Double] = [:]
        public private(set) var loggedProjects: [String: Double] = [:]
        fileprivate mutating func add(_ slice: Slice) {
            let seconds = slice.interval.duration
            blocks.append(slice)
            planned += seconds
            assigned[slice.plan.member ?? StaffMember.local, default: 0] += seconds
            scheduledProjects[slice.plan.project, default: 0] += seconds
        }
        fileprivate mutating func add(_ piece: WorkEntry) {
            entries.append(piece)
            logged += piece.seconds
            loggedProjects[piece.project, default: 0] += piece.seconds
        }
    }
    public let range: DateInterval
    public let days: [Day]
    public var planned: Double { days.reduce(0) { $0 + $1.planned } }
    public var logged: Double { days.reduce(0) { $0 + $1.logged } }
    public init(month: Date, plans: [WorkPlan], entries: [WorkEntry], calendar: Calendar = .current) {
        self.init(
            span: calendar.dateInterval(of: .month, for: month)!, plans: plans, entries: entries,
            calendar: calendar)
    }
    public init(week: Date, plans: [WorkPlan], entries: [WorkEntry], calendar: Calendar = .current) {
        self.init(
            span: calendar.dateInterval(of: .weekOfYear, for: week)!, plans: plans, entries: entries,
            calendar: calendar)
    }
    private init(span: DateInterval, plans: [WorkPlan], entries: [WorkEntry], calendar: Calendar) {
        range = span
        var dates = [Date: Day]()
        var day = span.start
        while day < span.end {
            dates[day] = Day(id: day)
            day = calendar.dateInterval(of: .day, for: day)!.end
        }
        func split(_ start: Date, _ end: Date, _ add: (inout Day, DateInterval) -> Void) {
            var cursor = max(start, span.start)
            let stop = min(end, span.end)
            while cursor < stop {
                guard let window = calendar.dateInterval(of: .day, for: cursor), window.end > cursor else {
                    return
                }
                let interval = DateInterval(start: cursor, end: min(stop, window.end))
                add(&dates[window.start, default: Day(id: window.start)], interval)
                cursor = interval.end
            }
        }
        for plan in plans {
            for block in plan.blocks ?? [] {
                split(block.start, block.end) { day, segment in
                    day.add(Slice(plan: plan, block: block, interval: segment))
                }
            }
        }
        for entry in entries {
            split(entry.start, entry.end) { day, segment in
                var piece = entry
                piece.start = segment.start
                piece.end = segment.end
                day.add(piece)
            }
        }
        days = dates.values.sorted { $0.id < $1.id }
    }
}
