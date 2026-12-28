import Foundation

/// Explicit, field-by-field changes to open tasks with a unique source key.
public struct PlanUpdates: Sendable {
    let batch: PlanImport
    public enum Field: Sendable, Hashable { case title, due, minutes }
    public struct Key: Hashable, Sendable {
        public let planID: String
        public let field: Field
    }
    public struct Row: Identifiable, Sendable {
        public var id: String { before.id }
        public let before: WorkPlan
        public let after: WorkPlan
        public let changes: [Key]
    }
    public let rows: [Row]
    private let book: BusinessBook

    public init(_ batch: PlanImport, book: BusinessBook, calendar: Calendar = .current) {
        self.batch = batch
        self.book = book
        guard !batch.source.importsProjects, Set(book.plans.map(\.id)).count == book.plans.count else {
            rows = []
            return
        }
        let groups = Dictionary(grouping: book.plans.filter { $0.sourceKey != nil }, by: { $0.sourceKey })
        rows = batch.items.compactMap { item in
            guard let matches = groups[item.id], matches.count == 1, let plan = matches.first, !plan.done
            else { return nil }
            var changes = [Key]()
            var after = plan
            if plan.title != item.title {
                changes.append(Key(planID: plan.id, field: .title))
                after.title = item.title
            }
            if let day = item.due, !calendar.isDate(day, inSameDayAs: plan.due) {
                let old = calendar.startOfDay(for: plan.due)
                let new = calendar.startOfDay(for: day)
                if let distance = calendar.dateComponents([.day], from: old, to: new).day,
                    let due = calendar.date(byAdding: .day, value: distance, to: plan.due),
                    calendar.isDate(due, inSameDayAs: day)
                {
                    changes.append(Key(planID: plan.id, field: .due))
                    after.due = due
                }
            }
            if let minutes = item.minutes, plan.minutes != minutes {
                changes.append(Key(planID: plan.id, field: .minutes))
                after.minutes = minutes
            }
            return changes.isEmpty ? nil : Row(before: plan, after: after, changes: changes)
        }
    }

    func merging(_ selected: Set<Key>, with current: BusinessBook) throws -> BusinessBook {
        guard current == book else { throw BillingError.stale }
        guard !selected.isEmpty, selected.isSubset(of: Set(rows.flatMap(\.changes))) else {
            throw PlanImport.Issue.stale
        }
        var next = book
        let index = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        for i in next.plans.indices {
            guard let row = index[next.plans[i].id] else { continue }
            for key in row.changes where selected.contains(key) {
                switch key.field {
                case .title: next.plans[i].title = row.after.title
                case .due: next.plans[i].due = row.after.due
                case .minutes: next.plans[i].minutes = row.after.minutes
                }
            }
        }
        return next
    }
}
