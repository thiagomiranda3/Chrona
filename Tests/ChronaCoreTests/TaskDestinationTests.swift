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
