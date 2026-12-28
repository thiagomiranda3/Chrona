import Foundation
import Testing

@testable import ChronaCore

private let linearKey = "lin_api_" + "fixture"
private let issueNode = """
    {"id":"a510e764-180a-44bd-a95e-1de92d3fd33a","identifier":"EX-42","title":"Read",
    "dueDate":"2026-12-28","state":{"type":"started"},"description":"Private text"}
    """
private let projectNode = """
    {"id":"a510e764-180a-44bd-a95e-1de92d3fd33a","name":"Example","status":{"type":"planned"}}
    """
private func linearPage(_ nodes: String, projects: Bool = false, more: Bool = false, errors: Bool = false) -> Data
{
    let connection = """
        {"nodes":[\(nodes)],"pageInfo":{"hasNextPage":\(more),"endCursor":"next"}}
        """
    let response = projects ? "\"projects\":\(connection)" : "\"viewer\":{\"assignedIssues\":\(connection)}"
    let extra = errors ? ",\"errors\":[{\"message\":\"Partial\"}]" : ""
    return Data("{\"data\":{\(response)}\(extra)}".utf8)
}

@Test func linearRequestsReadOnlyAssignedIssuesOrVisibleProjects() async throws {
    for source: PlanImport.Source in [.linear, .linearProjects] {
        var calls = 0
        let result = try await PlanConnection.fetch(source, token: linearKey, database: "") { request in
            calls += 1
            #expect(request.url?.absoluteString == "https://api.linear.app/graphql")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization") == linearKey)
            let data = try #require(request.httpBody)
            let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            let query = try #require(body["query"] as? String)
            #expect(query.contains(source.importsProjects ? "projects(" : "assignedIssues("))
            #expect(!query.contains("mutation") && !query.contains("description") && !query.contains("comments"))
            let fields = try #require(body["variables"] as? [String: String])
            #expect(fields["after"] == (calls == 1 ? nil : "next"))
            return linearPage(
                calls == 1 ? (source.importsProjects ? projectNode : issueNode) : "",
                projects: source.importsProjects, more: calls == 1)
        }
        #expect(calls == 2 && result.items.count == 1 && !result.more)
    }
    #expect(throws: PlanConnection.Issue.invalid) {
        try PlanConnection.request(.linear, token: "other", database: "", cursor: nil)
    }
    #expect(throws: PlanConnection.Issue.invalid) {
        try PlanConnection.request(.todoist, token: linearKey, database: "", cursor: nil)
    }
    await #expect(throws: PlanConnection.Issue.response) {
        try await PlanConnection.fetch(.linear, token: linearKey, database: "") { _ in linearPage("", more: true) }
    }
}

@Test func linearRejectsPartialDuplicateAndUnusableData() throws {
    #expect(throws: PlanImport.Issue.malformed) {
        try PlanImport(data: linearPage(issueNode, errors: true), source: .linear)
    }
    #expect(throws: PlanImport.Issue.duplicate) {
        try PlanImport(data: linearPage(issueNode + "," + issueNode), source: .linear)
    }
    #expect(throws: PlanImport.Issue.malformed) {
        try PlanImport(data: linearPage(issueNode), source: .linearProjects)
    }
    let closed = issueNode.replacingOccurrences(of: "started", with: "completed")
    let data = linearPage(issueNode + "," + closed)
    let batch = try PlanImport(data: data, source: .linear)
    #expect(batch.items.map(\.title) == ["EX-42 Read"] && batch.skipped == 1)
    let date = try #require(batch.items.first?.due)
    #expect(StaffMember.dayKey(date, calendar: .current) == "2026-12-28")
}

@Test func linearPlanFeedAndSelectionsRemainProfessional() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let personal = try Store(url: dir.appending(path: "personal.sqlite"))
    let file = dir.appending(path: "projects.json")
    try linearPage("", projects: true).write(to: file)
    let device = UUID()
    let feed = try PlanFeed(file: file, source: .linearProjects, project: "Ignored", minutes: 15, device: device)
    #expect(feed.project.isEmpty)
    try db.configureFeed(feed)
    try linearPage(projectNode, projects: true).write(to: file, options: .atomic)
    let update = try #require(try feed.read(device: device))
    #expect(try db.applyFeed(update, device: device) == 1)
    #expect(try db.applyFeed(update, device: device) == 0)
    let projects = try db.get("projects", [Project]())
    #expect(projects.map(\.id) == ["Example"] && projects.first?.rate == 0)
    let issues = try PlanImport(data: linearPage(issueNode), source: .linear)
    let selected = Set(issues.items.map(\.id))
    func add(_ store: Store) throws {
        try store.importPlans(
            issues, selection: selected, project: "Example", due: Date(), minutes: 30, expectedProjects: projects)
    }
    #expect(throws: ModeError.wrongHistory) { try add(personal) }
    try add(db)
    #expect(throws: PlanImport.Issue.stale) { try add(db) }
    let book = try db.business()
    #expect(book.plans.map(\.project) == ["Example"])
    #expect(try !String(decoding: JSONEncoder().encode(book), as: UTF8.self).contains("Private text"))
    #expect(try db.workEntries().isEmpty)
    try db.auditPlanRead(.linear)
    let log = try #require(try db.accesses().first)
    #expect(log.client == "Linear" && log.permissions == ["issues.read"])
}
