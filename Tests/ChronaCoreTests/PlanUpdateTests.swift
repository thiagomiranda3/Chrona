import Foundation
import Testing

@testable import ChronaCore

extension PlanUpdates {
    fileprivate func apply(_ fields: Set<Key>, to store: Store) throws {
        try store.importPlans(
            batch, selection: [], project: "", due: Date(), minutes: 5,
            expectedProjects: [], updates: self, fields: fields)
    }
}

@Test func reviewOnlySelectedTaskFieldsAndRefuseStaleCopies() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let personal = try Store(url: dir.appending(path: "personal.sqlite"))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let original = try #require(cal.date(from: DateComponents(year: 2024, month: 3, day: 9, hour: 15)))
    let start = Data(#"{"results":[{"id":"x","title":"Old"}]}"#.utf8)
    let batch = try PlanImport(data: start, source: .tasks)
    try db.importPlans(
        batch, selection: Set(batch.items.map(\.id)), project: "", due: original,
        minutes: 20, expectedProjects: [])
    let first = try db.business()
    var book = first
    book.plans[0].notes = "Keep my note"
    book.plans[0].tags = "Design"
    try book.schedule(book.plans[0].id, at: original, minutes: 15)
    try db.saveBusiness(book, replacing: first)
    let updated = Data(
        #"{"results":[{"id":"x","title":"New","minutes":60,"day":"2024-03-11"},{"id":"y","title":"New"}]}"#.utf8)
    let incoming = try PlanImport(data: updated, source: .tasks, calendar: cal)
    let changes = PlanUpdates(incoming, book: book, calendar: cal)
    let row = try #require(changes.rows.first)
    #expect(changes.rows.count == 1 && row.changes.count == 3)
    #expect(cal.component(.hour, from: row.after.due) == 15 && cal.component(.day, from: row.after.due) == 11)
    let selection = Set(row.changes.filter { $0.field != .title })
    #expect(throws: ModeError.wrongHistory) { try changes.apply(selection, to: personal) }
    #expect(throws: PlanImport.Issue.malformed) { try changes.apply([], to: db) }
    try changes.apply(selection, to: db)
    var expected = book
    expected.plans[0].minutes = 60
    expected.plans[0].due = row.after.due
    #expect(try db.business() == expected)
    #expect(try db.workEntries(in: nil).isEmpty)
    #expect(throws: BillingError.stale) { try changes.apply(Set(row.changes), to: db) }
    let next = PlanUpdates(incoming, book: expected, calendar: cal)
    #expect(next.rows.first?.changes.map(\.field) == [.title])
    try next.apply(Set(next.rows.flatMap(\.changes)), to: db)
    #expect(try db.business().plans.first == row.after)
    #expect(try PlanUpdates(incoming, book: db.business(), calendar: cal).rows.isEmpty)
}

@Test func taskUpdatesRequireUniqueOpenMatchesAndExplicitValues() throws {
    let batch = try PlanImport(data: Data(#"{"results":[{"id":"a","title":"Updated"}]}"#.utf8), source: .tasks)
    var task = WorkPlan("Local", project: "P", due: .now, minutes: 45)
    task.sourceKey = PlanImport.key(.notion, "a")
    var book = BusinessBook()
    book.plans = [task]
    #expect(PlanUpdates(batch, book: book).rows.isEmpty)
    task.sourceKey = batch.items[0].id
    task.done = true
    book.plans = [task]
    #expect(PlanUpdates(batch, book: book).rows.isEmpty)
    task.done = false
    var other = WorkPlan("Second", project: "", due: .now, minutes: 5)
    other.sourceKey = task.sourceKey
    book.plans = [task, other]
    #expect(PlanUpdates(batch, book: book).rows.isEmpty)
    book.plans = [task]
    let row = try #require(PlanUpdates(batch, book: book).rows.first)
    #expect(row.changes.map(\.field) == [.title])
    #expect(row.after.minutes == 45 && row.after.due == task.due && row.after.project == "P")
}

@Test func importedAddsAndEditsCommitOrRollBackTogether() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    func page(_ text: String) throws -> PlanImport { try PlanImport(data: Data(text.utf8), source: .tasks) }
    let base = try page(#"{"results":[{"id":"a","title":"Old"}]}"#)
    try db.importPlans(
        base, selection: [base.items[0].id], project: "", due: .now, minutes: 10, expectedProjects: [])
    let book = try db.business()
    let next = try page(#"{"results":[{"id":"a","title":"Updated"},{"id":"b","title":"Added"}]}"#)
    let changes = PlanUpdates(next, book: book)
    let keys = Set(changes.rows.flatMap(\.changes))
    func save(_ source: PlanImport, _ id: String) throws {
        try db.importPlans(
            source, selection: [id], project: "", due: .now, minutes: 5,
            expectedProjects: [], updates: changes, fields: keys)
    }
    #expect(throws: PlanImport.Issue.stale) { try save(base, next.items[1].id) }
    #expect(throws: PlanImport.Issue.stale) { try save(next, "invalid") }
    #expect(try db.business() == book)
    try save(next, next.items[1].id)
    #expect(try db.business().plans.map(\.title) == ["Updated", "Added"])
}

@Test func planningReviewSearchKeepsScopeAndSelectionAcrossQueries() throws {
    let json = """
        {"results":[{"id":"a","title":"Próxima revisão","projectName":"Órbita"},
                    {"id":"b","title":"Planejar a entrega","projectName":"Órbita"},
                    {"id":"c","title":"Planejar a revisão"}]}
        """
    let incoming = try PlanImport(data: Data(json.utf8), source: .tasks)
    var task = WorkPlan("Título antigo", project: "Atlas", due: .now, minutes: 45)
    task.notes = "confidential"
    task.sourceKey = incoming.items[0].id
    var book = BusinessBook()
    book.plans = [task]
    let changes = PlanUpdates(incoming, book: book)
    let available = incoming.available(book: book, projects: [])
    let filtered = PlanImport.ReviewFilter("  ORBITA  planejar ")
    #expect(filtered.visible(available) == [incoming.items[1]])
    let selected = Set(available.map(\.id))
    let fields = Set(changes.rows.flatMap(\.changes))
    #expect(filtered.hidden(selected, among: filtered.visible(available)) == 1)
    #expect(filtered.hidden(fields, among: filtered.visible(changes.rows)) == 1)
    let all = PlanImport.ReviewFilter("")
    #expect(all.hidden(selected, among: all.visible(available)) == 0)
    #expect(all.hidden(fields, among: all.visible(changes.rows)) == 0)
    #expect(PlanImport.ReviewFilter("proxima").visible(available).isEmpty)
    #expect(PlanImport.ReviewFilter("  \n").visible(available) == available)
    #expect(PlanImport.ReviewFilter("REVISAO  Atlas antigo").visible(changes.rows).count == 1)
    #expect(PlanImport.ReviewFilter("confidential").visible(changes.rows).isEmpty)
    #expect(PlanImport.ReviewFilter("orbita").visible(changes.rows).isEmpty)
}
