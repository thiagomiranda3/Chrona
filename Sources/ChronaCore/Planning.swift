import Foundation
import GRDB

public struct WorkPlan: Identifiable, Codable, Sendable, Equatable {
    public enum Repeat: String, Codable, Sendable, CaseIterable { case never, daily, weekly, monthly }
    public let id: String
    public var title: String
    public var project: String
    public var due: Date
    public var minutes: Int
    public var priority = 1
    public var recurrence = Repeat.never
    public var steps = [String]()
    public var checked = Set<Int>()
    public var done = false
    public var blocks: [PlannedBlock]?
    public var fields: [PlanField]?
    public internal(set) var sourceKey: String?
    public var notes: String?
    public var tags: String?
    public var team: String?
    public var member: UUID?
    public init(_ title: String, project: String, due: Date, minutes: Int) {
        id = UUID().uuidString
        self.title = title
        self.project = project
        self.due = due
        self.minutes = minutes
    }
    var valid: Bool {
        let labels = WorkEntry(title: title, project: project, start: due, end: due, tags: tags, team: team)
        return labels.validLabels && PlanField.valid(fields ?? []) && (notes?.utf8.count ?? 0) <= 16384
            && UUID(uuidString: id) != nil && title.isWorkLabel && (1...600000).contains(minutes)
            && (0...2).contains(priority)
            && steps.count <= 100 && steps.allSatisfy(\.isWorkLabel) && checked.isSubset(of: steps.indices)
    }
}

extension WorkPlan {
    public enum Order: Int, Sendable { case priority, due, project, client }

    private func matches(_ term: String, client: String, display: (PlanField) -> String) -> Bool {
        if term.isEmpty { return true }
        let values: [String] = [title, project, client, tags ?? "", team ?? "", notes ?? ""]
        if values.contains(where: { $0.localizedStandardContains(term) }) { return true }
        if steps.contains(where: { $0.localizedStandardContains(term) }) { return true }
        for field in fields ?? [] {
            if field.name.localizedStandardContains(term) || display(field).localizedStandardContains(term) {
                return true
            }
        }
        return false
    }

    public static func search(
        _ plans: [WorkPlan], projects: [Project], completed: Bool, workspace: String?, query: String, order: Order,
        display: (PlanField) -> String = { $0.value }
    ) -> [WorkPlan] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var lookup = [String: Project]()
        for item in projects where lookup[item.id] == nil { lookup[item.id] = item }
        var result = [WorkPlan]()
        for plan in plans where plan.done == completed {
            let item = lookup[plan.project]
            if let workspace, workspace != (item?.workspace ?? "") { continue }
            if plan.matches(term, client: item?.client ?? "", display: display) { result.append(plan) }
        }
        result.sort { a, b in
            switch order {
            case .priority where a.priority != b.priority: return a.priority > b.priority
            case .project:
                let comparison = a.project.localizedStandardCompare(b.project)
                if comparison != .orderedSame { return comparison == .orderedAscending }
            case .client:
                let left = lookup[a.project]?.client ?? ""
                let right = lookup[b.project]?.client ?? ""
                let comparison = left.localizedStandardCompare(right)
                if comparison != .orderedSame { return comparison == .orderedAscending }
            default: break
            }
            return a.due < b.due
        }
        return result
    }
}

extension String {
    var isWorkLabel: Bool { count <= 200 && !trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

public struct Expense: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public let date: Date
    public let project: String
    public let title: String
    public let amount: Decimal
    public init(_ title: String, project: String, date: Date, amount: Decimal) {
        id = UUID()
        self.title = title
        self.project = project
        self.date = date
        self.amount = amount
    }
}

public enum BillingError: Error { case locked, invalid, stale }

public struct BusinessBook: Codable, Sendable, Equatable {
    public internal(set) var fixedFees: [FixedFee]?
    public internal(set) var staffing: [StaffMember]?
    public var plans = [WorkPlan]()
    public var expenses = [Expense]()
    public private(set) var invoices = [Invoice]()
    public init() {}
    public var billed: Set<String> { Set(invoices.flatMap { $0.lines.flatMap(\.entries) }) }
    var valid: Bool {
        let ids = invoices.flatMap { $0.lines.flatMap(\.entries) }
        return uniqueMatches && feesValid && staffingValid && scheduleValid && Set(plans.map(\.id)).count == plans.count
            && plans.allSatisfy(\.valid)
            && Set(expenses.map(\.id)).count == expenses.count
            && expenses.allSatisfy {
                $0.title.isWorkLabel && !$0.project.isEmpty && $0.amount > 0 && $0.amount <= 1_000_000_000_000
            }
            && Set(invoices.map(\.id)).count == invoices.count && invoices.allSatisfy(\.valid)
            && Set(ids).count == ids.count
    }

    public mutating func finish(_ id: String, calendar: Calendar = .current) throws {
        guard
            let index = plans.firstIndex(where: { $0.id == id && !$0.done && $0.steps.count == $0.checked.count })
        else { throw WorkError.stale }
        let plan = plans[index]
        plans[index].done = true
        let unit: Calendar.Component
        switch plan.recurrence {
        case .never: return
        case .daily: unit = .day
        case .weekly: unit = .weekOfYear
        case .monthly: unit = .month
        }
        guard let due = calendar.date(byAdding: unit, value: 1, to: plan.due) else { throw WorkError.invalid }
        var next = WorkPlan(plan.title, project: plan.project, due: due, minutes: plan.minutes)
        next.fields = plan.fields
        next.notes = plan.notes
        next.tags = plan.tags
        next.team = plan.team
        next.member = plan.member
        next.steps = plan.steps
        next.priority = plan.priority
        next.recurrence = plan.recurrence
        plans.append(next)
    }

    public mutating func markPaid(_ id: UUID) {
        guard let invoice = invoices.first(where: { $0.id == id }), !invoice.paid else { return }
        try? recordPayment(id, amount: invoice.outstanding)
    }

    public mutating func recordPayment(_ id: UUID, amount: Decimal, date: Date = .now) throws {
        try appendPayment(id, amount: amount, date: date, match: nil)
    }

    mutating func appendPayment(_ id: UUID, amount: Decimal, date: Date, match: String?) throws {
        guard let i = invoices.firstIndex(where: { $0.id == id }) else { throw BillingError.stale }
        guard !invoices[i].paid, Invoice.accepts(amount), amount <= invoices[i].outstanding,
            date <= Date(), date.timeIntervalSince1970.isFinite
        else { throw BillingError.invalid }
        let completes = amount == invoices[i].outstanding
        let payment = Invoice.Payment(id: UUID(), date: date, amount: amount, match: match)
        invoices[i].payments = (invoices[i].payments ?? []) + [payment]
        invoices[i].paid = completes
    }

    public mutating func removePayment(_ payment: UUID, from invoice: UUID) throws {
        guard let i = invoices.firstIndex(where: { $0.id == invoice }),
            var rows = invoices[i].payments, let index = rows.firstIndex(where: { $0.id == payment })
        else { throw BillingError.stale }
        rows.remove(at: index)
        invoices[i].payments = rows.isEmpty ? nil : rows
        invoices[i].paid = false
    }
    public mutating func voidInvoice(_ id: UUID) { invoices.removeAll { $0.id == id } }
    public mutating func issue(_ invoice: Invoice) throws {
        guard invoice.valid, billed.isDisjoint(with: invoice.lines.flatMap(\.entries)) else {
            throw BillingError.invalid
        }
        invoices.append(invoice)
    }
}

extension Store {
    public func business() throws -> BusinessBook {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try get("business", BusinessBook())
    }
    static func checkUnbilled(_ db: Database, _ id: String) throws {
        guard try !value(db, "business", BusinessBook()).billed.contains(id) else { throw BillingError.locked }
    }
    public func saveBusiness(_ book: BusinessBook, replacing old: BusinessBook, fileEdit: PlanFileEdit? = nil) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard book.valid else { throw BillingError.invalid }
        try db.write { db in
            guard try Self.value(db, "business", BusinessBook()) == old else { throw BillingError.stale }
            for invoice in book.invoices where !old.invoices.contains(where: { $0.id == invoice.id }) {
                let projects: [Project] = try Self.value(db, "projects", [])
                let entries = try WorkEntry.fetchAll(db, keys: invoice.lines.flatMap(\.entries))
                let current = try Invoice(entries: entries, projects: projects, currency: invoice.currency)
                guard current.lines == invoice.lines, current.client == invoice.client,
                    current.workspace == invoice.workspace
                else { throw BillingError.stale }
            }
            try Self.updatePlanFiles(db, old: old, new: book, edit: fileEdit)
            try Self.put(db, "business", JSONEncoder().encode(book))
        }
    }
    public func plannedSeconds(excluding running: String?) throws -> [String: Double] {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try db.read { db in try Self.plannedSeconds(db, excluding: running) }
    }

    public func planningSnapshot(excluding running: String?) async throws
        -> (book: BusinessBook, seconds: [String: Double])
    {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try Task.checkCancellation()
        let snapshot = try await db.read { db in
            let book = try Self.value(db, "business", BusinessBook())
            try Task.checkCancellation()
            return (book, try Self.plannedSeconds(db, excluding: running))
        }
        try Task.checkCancellation()
        return snapshot
    }

    private static func plannedSeconds(_ db: Database, excluding running: String?) throws -> [String: Double] {
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT planID, SUM(ROUND((julianday(end)-julianday(start))*86400000))/1000.0 AS duration
                FROM workEntries WHERE planID IS NOT NULL AND id IS NOT ? GROUP BY planID
                """, arguments: [running])
        return Dictionary(uniqueKeysWithValues: rows.map { ($0["planID"], $0["duration"]) })
    }
}

/// One workspace-filtered group. Untracked completions have no measured estimate error.
public struct PlanEstimate: Identifiable, Sendable {
    public let id: String
    public let tasks: [WorkPlan]
    public private(set) var estimated = 0.0
    public private(set) var logged = 0.0
    public private(set) var overrun = 0.0
    public private(set) var remaining = 0.0
    public private(set) var over = 0
    public private(set) var missing = 0
    public var absoluteError: Double { overrun + remaining }

    private init(id: String, tasks: [WorkPlan], seconds: [String: Double]) {
        self.id = id
        self.tasks = tasks
        for task in tasks {
            let actual = seconds[task.id] ?? 0
            if actual <= 0 {
                missing += 1
                if task.done { continue }
            }
            let plan = Double(task.minutes) * 60
            estimated += plan
            logged += actual
            if actual > plan {
                overrun += actual - plan
                over += 1
            } else {
                remaining += plan - actual
            }
        }
    }

    public static func groups(_ plans: [WorkPlan], projects: [Project], seconds: [String: Double], byClient: Bool)
        -> [Self]
    {
        let lookup = Dictionary(projects.map { ($0.id, $0.client) }, uniquingKeysWith: { a, _ in a })
        let local = plans.filter { $0.member == nil }
        let grouped = Dictionary(grouping: local) { plan in
            byClient ? lookup[plan.project] ?? "" : plan.project
        }
        return grouped.map { Self(id: $0.key, tasks: $0.value, seconds: seconds) }.sorted {
            if $0.overrun != $1.overrun { return $0.overrun > $1.overrun }
            if $0.logged != $1.logged { return $0.logged > $1.logged }
            return $0.id.localizedStandardCompare($1.id) == .orderedAscending
        }
    }
}
