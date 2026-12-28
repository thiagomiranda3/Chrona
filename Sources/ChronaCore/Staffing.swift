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
    public struct Load: Identifiable, Sendable {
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
    public let week: DateInterval
    public let loads: [Load]
    public init(
        book: BusinessBook, entries: [WorkEntry], weekOf anchor: Date, now: Date = .now,
        calendar: Calendar = .current
    ) {
        let week = calendar.dateInterval(of: .weekOfYear, for: anchor)!
        self.week = week
        var days = [(String, Date)]()
        var date = week.start
        while date < week.end {
            days.append((StaffMember.dayKey(date, calendar: calendar), date))
            date = calendar.dateInterval(of: .day, for: date)!.end
        }
        let groups = Dictionary(grouping: book.plans) { $0.member ?? StaffMember.local }
        let keys = Set(days.filter { $0.1 <= now }.map { $0.0 })
        loads = book.roster.map { member -> Load in
            var load = Load(member: member)
            for (_, date) in days {
                load.capacity += member.capacity(on: date, calendar: calendar)
            }
            if member.isLocal {
                for entry in entries {
                    let span = min(now, week.end, entry.end).timeIntervalSince(max(week.start, entry.start))
                    if span > 0 {
                        load.logged += span
                        if entry.billable == true { load.billable += span }
                    }
                }
            } else {
                for row in member.reported where keys.contains(row.date) {
                    load.logged += Double(row.milliseconds) / 1000
                    load.billable += Double(row.billable) / 1000
                    load.reportedDays += 1
                }
            }
            for plan in groups[member.id] ?? [] {
                for block in plan.blocks ?? [] where block.start < week.end && block.end > week.start {
                    let end = min(week.end, block.end)
                    let start = max(week.start, block.start)
                    load.scheduled += end.timeIntervalSince(start)
                    if !plan.done { load.remaining += max(0, end.timeIntervalSince(max(now, start))) }
                }
            }
            return load
        }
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
