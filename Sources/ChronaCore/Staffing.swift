import Foundation
import GRDB

/// The local slot always means this Mac. File totals never enter the work ledger.
public struct StaffMember: Codable, Sendable, Identifiable, Equatable {
    public static let local = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    public let id: UUID
    public var name: String
    public internal(set) var directoryKey: String?
    public var role: String
    public var hourlyCost: Decimal?
    public var billingRate: Decimal?
    public var minutes: Int
    public var weekdays: Set<Int>
    public var daysOff: Set<String> = []
    public private(set) var reported: [SheetReview.Day] = []
    public var isLocal: Bool { id == Self.local }
    public init(
        name: String, role: String = "", minutes: Int = 480, weekdays: Set<Int> = [2, 3, 4, 5, 6],
        id: UUID = UUID()
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.minutes = minutes
        self.weekdays = weekdays
    }

    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = calendar.timeZone
        let day = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }
    public func capacity(on date: Date, calendar: Calendar = .current) -> Double {
        guard weekdays.contains(calendar.component(.weekday, from: date)),
            !daysOff.contains(Self.dayKey(date, calendar: calendar))
        else { return 0 }
        return Double(minutes) * 60
    }
    private static func validDay(_ key: String) -> Bool {
        guard key.utf8.count == 10 else { return false }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return false }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return false
        }
        return dayKey(date, calendar: cal) == key
    }
    var valid: Bool {
        guard !isLocal || (billingRate == nil && directoryKey == nil),
            directoryKey.map({ $0.utf8.count == 44 && Data(base64Encoded: $0)?.count == 32 }) ?? true,
            [hourlyCost, billingRate].compactMap({ $0 }).allSatisfy({
                $0 == 0 || (Invoice.accepts($0) && $0 <= 1_000_000_000)
            }),
            isLocal || name.isWorkLabel, name.count <= 80, role.count <= 80,
            (name + role).rangeOfCharacter(from: .controlCharacters) == nil,
            (0...1440).contains(minutes), weekdays.isSubset(of: Set(1...7)),
            daysOff.count <= 730, daysOff.allSatisfy(Self.validDay),
            !isLocal || reported.isEmpty, reported.count <= 3660,
            zip(reported, reported.dropFirst()).allSatisfy({ $0.date < $1.date })
        else { return false }
        return reported.allSatisfy { day in
            Self.validDay(day.date) && (1...172_800_000).contains(day.milliseconds)
                && (0...day.milliseconds).contains(day.billable)
        }
    }
    fileprivate mutating func clearTotals(before limit: String?) -> Int {
        let before = reported.count
        if let limit { reported.removeAll { $0.date < limit } } else { reported.removeAll() }
        return before - reported.count
    }
    public mutating func replaceTotals(with file: SheetReview?) throws {
        guard !isLocal else { throw WorkError.invalid }
        if let file {
            guard file.decision == .approved else { throw WorkError.invalid }
            var next = self
            next.reported = file.days
            guard next.valid else { throw WorkError.invalid }
            self = next
        } else {
            reported = []
        }
    }
}

extension BusinessBook {
    public var roster: [StaffMember] { staffing ?? [StaffMember(name: "", id: StaffMember.local)] }
    var staffingValid: Bool {
        let team = roster
        let ids = Set(team.map(\.id))
        let keys = team.compactMap(\.directoryKey)
        return Set(keys).count == keys.count && team.first?.isLocal == true && team.count <= 100 && ids.count == team.count
            && team.allSatisfy(\.valid)
            && plans.allSatisfy { plan in
                guard let member = plan.member else { return true }
                return member != StaffMember.local && ids.contains(member)
            }
    }
    public mutating func configure(_ member: StaffMember, removing: Bool = false) throws {
        var team = roster
        if removing {
            guard !member.isLocal, team.contains(member), !plans.contains(where: { $0.member == member.id }) else {
                throw WorkError.stale
            }
            team.removeAll { $0.id == member.id }
        } else if let index = team.firstIndex(where: { $0.id == member.id }) {
            team[index] = member
        } else {
            team.append(member)
        }
        var next = self
        next.staffing = team
        guard next.staffingValid else { throw WorkError.invalid }
        self = next
    }
}

public struct StaffForecast: Sendable {
    public struct Day: Identifiable, Sendable {
        public let id: Date
        public let capacity: Double
        public var logged: Double?
        public var remaining = 0.0
        public var expected: Double { (logged ?? 0) + remaining }
        public var over: Bool { expected > capacity }
    }

    public struct Load: Identifiable, Sendable {
        public var days = [Day]()
        public let member: StaffMember
        public var id: UUID { member.id }
        public var capacity = 0.0
        public var logged = 0.0
        public var billable = 0.0
        public var scheduled = 0.0
        public var remaining = 0.0
        public var reportedDays = 0
        public var expected: Double { logged + remaining }
        public var free: Double { capacity - expected }
        public var utilization: Double? { capacity > 0 ? billable / capacity : nil }
    }
    public enum Period: Sendable {
        case week, month
        public var component: Calendar.Component { self == .week ? .weekOfYear : .month }
    }

    public let period: Period
    public let range: DateInterval
    @available(*, deprecated, renamed: "range")
    public var week: DateInterval { range }
    public let loads: [Load]
    public init(
        book: BusinessBook, entries: [WorkEntry], weekOf anchor: Date, now: Date = .now,
        calendar: Calendar = .current
    ) {
        self.init(
            book: book, entries: entries, anchor: anchor, period: .week, now: now, calendar: calendar, check: {})
    }

    init(
        book: BusinessBook, entries: [WorkEntry], anchor: Date, period: Period, now: Date,
        calendar: Calendar, check: () throws -> Void
    ) rethrows {
        try check()
        self.period = period
        let range = calendar.dateInterval(of: period.component, for: anchor)!
        self.range = range
        var days = [(String, Date)]()
        var date = range.start
        while date < range.end {
            days.append((StaffMember.dayKey(date, calendar: calendar), date))
            date = calendar.dateInterval(of: .day, for: date)!.end
        }
        var groups = [UUID: [WorkPlan]]()
        for (i, plan) in book.plans.enumerated() {
            if i.isMultiple(of: 256) { try check() }
            groups[plan.member ?? StaffMember.local, default: []].append(plan)
        }
        let indices = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($0.element.0, $0.offset) })
        // Locate the first day once and split by real midnight boundaries (including DST).
        func distribute(_ from: Date, _ to: Date, _ add: (Int, Double) -> Void) {
            guard from < to else { return }
            var lo = 0
            var hi = days.count
            while lo < hi {
                let middle = (lo + hi) / 2
                if days[middle].1 <= from { lo = middle + 1 } else { hi = middle }
            }
            var i = max(0, lo - 1)
            while i < days.count && days[i].1 < to {
                let end = i + 1 < days.count ? days[i + 1].1 : range.end
                add(i, min(to, end).timeIntervalSince(max(days[i].1, from)))
                i += 1
            }
        }
        loads = try book.roster.map { member -> Load in
            try check()
            var load = Load(member: member)
            for (_, date) in days {
                let capacity = member.capacity(on: date, calendar: calendar)
                load.capacity += capacity
                load.days.append(Day(id: date, capacity: capacity, logged: member.isLocal && date <= now ? 0 : nil))
            }
            if member.isLocal {
                for (i, entry) in entries.enumerated() {
                    if i.isMultiple(of: 256) { try check() }
                    let span = min(now, range.end, entry.end).timeIntervalSince(max(range.start, entry.start))
                    if span > 0 {
                        distribute(max(range.start, entry.start), min(now, range.end, entry.end)) { i, duration in
                            load.days[i].logged = (load.days[i].logged ?? 0) + duration
                        }
                        load.logged += span
                        if entry.billable == true { load.billable += span }
                    }
                }
            } else {
                for row in member.reported {
                    guard let index = indices[row.date], days[index].1 <= now else { continue }
                    load.days[index].logged = Double(row.milliseconds) / 1000
                    load.logged += Double(row.milliseconds) / 1000
                    load.billable += Double(row.billable) / 1000
                    load.reportedDays += 1
                }
            }
            var scanned = 0
            for plan in groups[member.id] ?? [] {
                for block in plan.blocks ?? [] {
                    scanned += 1
                    if scanned.isMultiple(of: 256) { try check() }
                    guard block.start < range.end, block.end > range.start else { continue }
                    let end = min(range.end, block.end)
                    let start = max(range.start, block.start)
                    load.scheduled += end.timeIntervalSince(start)
                    if !plan.done {
                        distribute(max(now, start), end) { i, duration in
                            load.days[i].remaining += duration
                            load.remaining += duration
                        }
                    }
                }
            }
            return load
        }
        try check()
    }
}

extension Store {
    public func capacityForecast(
        book: BusinessBook, anchor: Date, period: StaffForecast.Period, running: String?, now: Date = .now,
        calendar: Calendar = .current
    ) async throws -> StaffForecast {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try Task.checkCancellation()
        guard let interval = calendar.dateInterval(of: period.component, for: anchor) else {
            throw WorkError.invalid
        }
        let entries = try await db.read { db in
            try Self.workRows(in: interval, excluding: running).fetchAll(db)
        }
        return try StaffForecast(
            book: book, entries: entries, anchor: anchor, period: period, now: now, calendar: calendar
        ) { try Task.checkCancellation() }
    }
}

extension Store {
    @discardableResult
    static func clearReported(_ db: Database, before limit: String? = nil, apply: Bool = true) throws -> Int {
        var book = try value(db, "business", BusinessBook())
        guard var members = book.staffing else { return 0 }
        var count = 0
        for i in members.indices { count += members[i].clearTotals(before: limit) }
        if count > 0 && apply {
            book.staffing = members
            try put(db, "business", JSONEncoder().encode(book))
        }
        return count
    }
}

/// Staged day-level changes for one person. Missing days are preserved unless
/// the user explicitly requests replacement of the entire report.
public struct StaffReview: Identifiable, Sendable {
    public enum Policy: Sendable { case keep, update, replace }
    public let id = UUID()
    public let person: StaffMember
    public let sheet: SheetReview
    public let contributor: ReviewContact?
    let signature: SignedReview?
    public let additions: Int
    public let conflicts: Int
    public let removedByReplacement: [SheetReview.Day]
    public var absent: Int { removedByReplacement.count }
    public let prior: [String: SheetReview.Day]

    init(person: StaffMember, sheet: SheetReview, signature: SignedReview?, contributor: ReviewContact?) throws {
        guard !person.isLocal, person.valid, sheet.decision == .approved else { throw WorkError.invalid }
        try sheet.validate()
        self.person = person
        self.sheet = sheet
        self.signature = signature
        self.contributor = contributor
        let index = Dictionary(uniqueKeysWithValues: person.reported.map { ($0.date, $0) })
        prior = index
        additions = sheet.days.filter { index[$0.date] == nil }.count
        conflicts = sheet.days.filter { index[$0.date] != nil && index[$0.date] != $0 }.count
        let provided = Set(sheet.days.map(\.date))
        removedByReplacement = person.reported.filter { !provided.contains($0.date) }
    }

    public func merged(_ policy: Policy) throws -> StaffMember {
        var updated = person
        if policy == .replace {
            try updated.replaceTotals(with: sheet)
        } else {
            let incoming = Dictionary(uniqueKeysWithValues: sheet.days.map { ($0.date, $0) })
            let combined = prior.merging(incoming) { old, new in policy == .keep ? old : new }
            try updated.setReported(combined.values.sorted { $0.date < $1.date })
        }
        return updated
    }
}

extension StaffMember {
    fileprivate mutating func setReported(_ days: [SheetReview.Day]) throws {
        self.reported = days
        guard !isLocal, valid else { throw WorkError.invalid }
    }
}
