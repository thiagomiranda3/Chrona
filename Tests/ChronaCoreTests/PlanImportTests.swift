import Foundation
import Testing

@testable import ChronaCore

@Test func notionUsesOnlyTitleAndUnambiguousCalendarDay() throws {
    let data = Data(
        """
        {"has_more":true,"results":[
         {"object":"page","id":"one","properties":{
           "Nome":{"type":"title","title":[{"plain_text":"Review "},{"plain_text":"copy"}]},
           "Prazo":{"type":"date","date":{"start":"2028-02-29T23:15:00-08:00"}},
           "Private":{"type":"rich_text","rich_text":[{"plain_text":"Secret"}]}}},
         {"object":"page","id":"two","in_trash":true},
         {"object":"page","id":"three","properties":{
           "Name":{"type":"title","title":[{"plain_text":"Test"}]},
           "From":{"type":"date","date":{"start":"2028-01-01"}},
           "To":{"type":"date","date":{"start":"2028-01-03"}}}}]}
        """.utf8)
    let batch = try PlanImport(data: data, source: .notion)
    #expect(batch.items.map(\.title) == ["Review copy", "Test"])
    #expect(batch.skipped == 1 && batch.more)
    let due = try #require(batch.items[0].due)
    #expect(StaffMember.dayKey(due) == "2028-02-29")
    #expect(batch.items[1].due == nil)
}

@Test func importedTasksAreIndependentSelectiveAndIdempotent() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let home = try Store(url: folder.appending(path: "home.sqlite"), mode: .personal)
    let data = Data(
        """
        {"results":[{"id":"one","name":"Studio"},{"id":"two","name":"studio"},
        {"id":"three","name":"Other","is_archived":true}]}
        """.utf8)
    let projects = try PlanImport(data: data, source: .projects)
    let selected = Set(projects.available(book: BusinessBook(), projects: []).map(\.id))
    #expect(selected.count == 1)
    try db.importPlans(projects, selection: selected, project: "", due: .now, minutes: 30, expectedProjects: [])
    let list = try db.get("projects", [Project]())
    #expect(list == [Project("Studio", client: "", rate: 0)])
    #expect(projects.available(book: BusinessBook(), projects: list).isEmpty)
    let file = folder.appending(path: "batch.json")
    try Data(
        """
        {"results":[
         {"id":"one","content":"Review","checked":false,"due":{"date":"2027-02-16"},"duration":{"unit":"minute","amount":25}},
         {"id":"two","content":"Design"},
         {"id":"tmp-3","content":"Temporary"},
         {"id":"4","content":"Gone","is_deleted":true},
         {"id":"5","content":"Done","checked":true}]}
        """.utf8
    ).write(to: file)
    let link = folder.appending(path: "link.json")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    #expect(throws: PlanImport.Issue.malformed) { try PlanImport.read(link, source: .todoist) }
    let batch = try PlanImport.read(file, source: .todoist)
    #expect(batch.items.count == 2 && batch.skipped == 3)
    let id = try #require(batch.items.first?.id)
    func save(_ store: Store, _ selection: Set<String>) throws {
        try store.importPlans(
            batch, selection: selection, project: "Studio", due: .now, minutes: 30, expectedProjects: list)
    }
    #expect(throws: ModeError.wrongHistory) { try save(home, [id]) }
    try save(db, [id])
    #expect(throws: PlanImport.Issue.stale) { try save(db, Set(batch.items.map(\.id))) }
    let book = try db.business()
    #expect(book.plans.count == 1)
    let plan = try #require(book.plans.first)
    #expect(plan.title == "Review" && plan.minutes == 25 && plan.project == "Studio")
    #expect(StaffMember.dayKey(plan.due) == "2027-02-16")
    #expect(batch.available(book: book, projects: list).map(\.title) == ["Design"])
    #expect(try db.workEntries().isEmpty)
}

@Test func planDraftFilesHaveBoundsAndUniqueIdentifiers() throws {
    let item = #"{"id":"example","title":"Review","minutes":10}"#
    let batch = try PlanImport(data: Data("{\"results\":[\(item)]}".utf8), source: .tasks)
    #expect(batch.items.first?.minutes == 10)
    #expect(throws: PlanImport.Issue.duplicate) {
        try PlanImport(data: Data("{\"results\":[\(item),\(item)]}".utf8), source: .tasks)
    }
    #expect(throws: PlanImport.Issue.large) {
        try PlanImport(data: Data(count: PlanImport.limit + 1), source: .tasks)
    }
    #expect(throws: PlanImport.Issue.malformed) {
        try PlanImport(
            data: Data(#"{"results":[{"id":"x","title":"Test","day":"2025-02-29"}]}"#.utf8), source: .tasks)
    }
}
