import Foundation
import Testing

@testable import ChronaCore

private struct DestinationFixture {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let store: Store
    let plan: WorkPlan
    let source: PlanImport.Source
    let metadata: String
    let token: String
    let confirmation: String
    let host: String

    init(_ source: PlanImport.Source) throws {
        store = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
        var item = WorkPlan("Internal", project: "Internal", due: .now, minutes: 60)
        item.notes = "Internal notes"
        var book = BusinessBook()
        book.plans = [item]
        try store.saveBusiness(book, replacing: BusinessBook())
        plan = try #require(store.business().plans.first)
        self.source = source
        if source == .asana {
            token = "example"
            host = "app.asana.com"
            metadata =
                #"{"data":{"gid":"123","name":"Design","archived":false,"workspace":{"gid":"001","name":"Studio"}}}"#
            confirmation = #"{"data":{"gid":"987","name":"Share","completed":false,"projects":[{"gid":"123"}]}}"#
        } else {
            token = "pk_example"
            host = "api.clickup.com"
            metadata = #"{"id":"123","name":"Design","archived":false,"space":{"id":"001","name":"Studio"}}"#
            confirmation = #"{"id":"987","name":"Share","list":{"id":"123"}}"#
        }
    }

    func finish() { try? FileManager.default.removeItem(at: dir) }
    func destination() throws -> TaskDestination {
        try TaskDestination(source, id: "123", response: Data(metadata.utf8))
    }
}

@Test(arguments: [PlanImport.Source.asana, .clickup])
func taskDestinationRequiresReviewAndLinksOnlyAConfirmedTitle(_ source: PlanImport.Source) async throws {
    let f = try DestinationFixture(source)
    defer { f.finish() }
    let value = try await TaskDestination.check(source, id: "123", plan: f.plan, store: f.store, token: f.token) {
        request in
        #expect(request.httpMethod == "GET" && request.httpBody == nil)
        #expect(request.url?.host == f.host)
        #expect(request.url?.path == (source == .asana ? "/api/1.0/projects/123" : "/api/v2/list/123"))
        return Data(f.metadata.utf8)
    }
    #expect(value.parent == "Studio" && value.name == "Design")
    var methods = [String]()
    let receipt = try await value.create(f.plan, title: " Share ", store: f.store, token: f.token) { request in
        methods.append(request.httpMethod ?? "")
        let expected = source == .asana ? "Bearer " + f.token : f.token
        #expect(request.value(forHTTPHeaderField: "Authorization") == expected)
        #expect(request.url?.host == f.host)
        if request.httpMethod == "GET" {
            await #expect(throws: IssueCreationFailure.changed) {
                try await value.create(f.plan, title: "Again", store: f.store, token: f.token) { _ in
                    Issue.record("Duplicate request")
                    return Data()
                }
            }
            return Data(f.metadata.utf8)
        }
        #expect(request.url?.path == (source == .asana ? "/api/1.0/tasks" : "/api/v2/list/123/task"))
        let body = try #require(request.httpBody)
        let actual = try #require(try JSONSerialization.jsonObject(with: body) as? NSDictionary)
        if source == .asana {
            #expect(actual == ["data": ["projects": ["123"], "name": "Share"]] as NSDictionary)
        } else {
            #expect(actual == ["name": "Share", "check_required_custom_fields": true] as NSDictionary)
        }
        return Data(f.confirmation.utf8)
    }
    #expect(methods == ["GET", "POST"] && receipt.linked && receipt.id == "987")
    let task = try #require(f.store.business().plans.first)
    #expect(task.title == "Internal" && task.notes == "Internal notes")
    #expect(task.sourceKey == PlanImport.key(source, "987"))
}

@Test(arguments: [PlanImport.Source.asana, .clickup])
func taskDestinationRejectsChangedArchivedCancelledAndUncertainSubmissions(_ source: PlanImport.Source)
    async throws
{
    let f = try DestinationFixture(source)
    defer { f.finish() }
    let value = try f.destination()
    let personal = try Store(url: f.dir.appending(path: "personal.sqlite"))
    await #expect(throws: ModeError.wrongHistory) {
        try await TaskDestination.check(source, id: "123", plan: f.plan, store: personal, token: f.token) { _ in
            Issue.record("Read from personal")
            return Data()
        }
    }
    let archived = f.metadata.replacingOccurrences(of: "false", with: "true")
    #expect(throws: IssueCreationFailure.changed) {
        try TaskDestination(source, id: "123", response: Data(archived.utf8))
    }
    await #expect(throws: IssueCreationFailure.changed) {
        try await value.create(f.plan, title: "Share", store: f.store, token: f.token) { request in
            #expect(request.httpMethod == "GET")
            return Data(f.metadata.replacingOccurrences(of: "Studio", with: "Another").utf8)
        }
    }
    await #expect(throws: IssueCreationFailure.uncertain) {
        try await value.create(f.plan, title: "Share", store: f.store, token: f.token) { request in
            if request.httpMethod == "GET" { return Data(f.metadata.utf8) }
            return Data(f.confirmation.replacingOccurrences(of: "123", with: "321").utf8)
        }
    }
    let cancelled = Task {
        try await value.create(f.plan, title: "Share", store: f.store, token: f.token) { request in
            #expect(request.httpMethod == "GET")
            withUnsafeCurrentTask { $0?.cancel() }
            return Data(f.metadata.utf8)
        }
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
    #expect(try f.store.business().plans.first?.sourceKey == nil)
}

@Test func todoistCreateChecksSharingAndSendsOnlyTheReviewedContent() async throws {
    let f = try DestinationFixture(.asana)
    defer { f.finish() }
    let project =
        #"{"id":"abc123","is_archived":false,"is_deleted":false,"is_frozen":false,"is_shared":false,"name":"Design","creator_uid":"77"}"#
    let task = #"{"id":"Task01","project_id":"abc123","content":"Review","checked":false,"is_deleted":false}"#
    let destination = try await TaskDestination.check(
        .todoist, id: "abc123", plan: f.plan, store: f.store, token: "example"
    ) { request in
        #expect(request.url?.absoluteString == "https://api.todoist.com/api/v1/projects/abc123")
        #expect(request.httpMethod == "GET" && request.httpBody == nil)
        return Data(project.utf8)
    }
    #expect(destination.shared == false && destination.name == "Design")
    for field in ["is_frozen", "is_archived", "is_deleted"] {
        let blocked = project.replacingOccurrences(of: "\"\(field)\":false", with: "\"\(field)\":true")
        #expect(throws: IssueCreationFailure.changed) {
            try TaskDestination(.todoist, id: "abc123", response: Data(blocked.utf8))
        }
    }
    await #expect(throws: IssueCreationFailure.invalid) {
        try await TaskDestination.check(.todoist, id: "abc/123", plan: f.plan, store: f.store, token: "example") {
            _ in
            Issue.record("Unexpected destination lookup")
            return Data()
        }
    }
    await #expect(throws: IssueCreationFailure.invalid) {
        try await destination.create(f.plan, title: "Review @label", store: f.store, token: "example") { _ in
            Issue.record("Should not interpret labels")
            return Data()
        }
    }
    await #expect(throws: IssueCreationFailure.changed) {
        try await destination.create(f.plan, title: "Review", store: f.store, token: "example") { request in
            #expect(request.httpMethod == "GET")
            return Data(project.replacingOccurrences(of: #""is_shared":false"#, with: #""is_shared":true"#).utf8)
        }
    }
    await #expect(throws: IssueCreationFailure.uncertain) {
        try await destination.create(f.plan, title: "Review", store: f.store, token: "example") { request in
            if request.httpMethod == "GET" { return Data(project.utf8) }
            return Data(task.replacingOccurrences(of: "abc123", with: "unknown").utf8)
        }
    }
    #expect(try f.store.business().plans.first?.sourceKey == nil)
    var posts = 0
    let receipt = try await destination.create(f.plan, title: "Review", store: f.store, token: "example") {
        request in
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer example")
        if request.httpMethod == "GET" { return Data(project.utf8) }
        posts += 1
        #expect(request.url?.absoluteString == "https://api.todoist.com/api/v1/tasks")
        let body = try #require(request.httpBody)
        let decoded = try JSONDecoder().decode([String: String].self, from: body)
        #expect(decoded == ["content": "Review", "project_id": "abc123"])
        return Data(task.utf8)
    }
    #expect(receipt.linked && posts == 1)
    #expect(try f.store.business().plans.first?.sourceKey == PlanImport.key(.todoist, "Task01"))
}

@Test func notionCreationReviewsTheTitleSchemaAndConfirmsTheParent() async throws {
    let fixture = try DestinationFixture(.asana)
    defer { fixture.finish() }
    let table = UUID().uuidString.lowercased()
    let database = UUID().uuidString.lowercased()
    let page = UUID().uuidString.lowercased()
    let schema = """
        {"object":"data_source","id":"\(table)","in_trash":false,"parent":{"type":"database_id","database_id":"\(database)"},
        "title":[{"plain_text":"Design"}],"properties":{"Tarefa":{"type":"title","id":"title","title":{}},"Status":{"id":"test","type":"status"}}}
        """
    let response = """
        {"object":"page","id":"\(page)","in_trash":false,"parent":{"type":"data_source_id","data_source_id":"\(table)","database_id":"\(database)"},
        "properties":{"Tarefa":{"type":"title","id":"title","title":[{"plain_text":"Revi"},{"plain_text":"são"}]}}}
        """
    let plan = fixture.plan
    let value = try await TaskDestination.check(
        .notion, id: table, plan: plan, store: fixture.store, token: "ntn_example"
    ) { request in
        #expect(request.url?.absoluteString == "https://api.notion.com/v1/data_sources/" + table)
        #expect(request.httpMethod == "GET" && request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Notion-Version") == "2026-12-01")
        return Data(schema.utf8)
    }
    #expect(value.titleColumn == "Tarefa" && value.name == "Design" && value.parentID == database)
    #expect(throws: IssueCreationFailure.changed) {
        try TaskDestination(
            .notion, id: table, response: Data(schema.replacingOccurrences(of: "false", with: "true").utf8))
    }
    await #expect(throws: IssueCreationFailure.changed) {
        try await value.create(plan, title: "Revisão", store: fixture.store, token: "ntn_example") { request in
            #expect(request.httpMethod == "GET")
            return Data(schema.replacingOccurrences(of: "Tarefa", with: "New name").utf8)
        }
    }
    await #expect(throws: IssueCreationFailure.uncertain) {
        try await value.create(plan, title: "Revisão", store: fixture.store, token: "ntn_example") { request in
            if request.httpMethod == "GET" { return Data(schema.utf8) }
            return Data(response.replacingOccurrences(of: table, with: database).utf8)
        }
    }
    #expect(try fixture.store.business().plans.first?.sourceKey == nil)
    let receipt = try await value.create(plan, title: "Revisão", store: fixture.store, token: "ntn_example") {
        request in
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer ntn_example")
        if request.httpMethod == "GET" { return Data(schema.utf8) }
        #expect(request.url?.absoluteString == "https://api.notion.com/v1/pages")
        let body = try #require(request.httpBody)
        let expected = """
            {"parent":{"type":"data_source_id","data_source_id":"\(table)"},
            "properties":{"Tarefa":{"title":[{"type":"text","text":{"content":"Revisão"}}]}}}
            """
        let object = try #require(JSONSerialization.jsonObject(with: body) as? NSDictionary)
        let wanted = try #require(JSONSerialization.jsonObject(with: Data(expected.utf8)) as? NSDictionary)
        #expect(object == wanted)
        return Data(response.utf8)
    }
    #expect(receipt.id == page && receipt.linked)
    #expect(try fixture.store.business().plans.first?.sourceKey == PlanImport.key(.notion, page))
}
