import Foundation
import Testing

@testable import ChronaCore

@Test func providerRequestsUseFixedReadEndpoints() throws {
    let source = "00000000-0000-0000-0000-000000000001"
    let notion = try PlanConnection.request(.notion, token: "fixture", database: source, cursor: "second")
    #expect(notion.httpMethod == "POST")
    #expect(
        notion.url?.absoluteString
            == "https://api.notion.com/v1/data_sources/00000000000000000000000000000001/query")
    #expect(notion.value(forHTTPHeaderField: "Notion-Version") == "2026-12-01")
    let body = try #require(try JSONSerialization.jsonObject(with: notion.httpBody ?? Data()) as? [String: Any])
    #expect(body["start_cursor"] as? String == "second")
    #expect(body["result_type"] as? String == "page")
    for provider in [PlanImport.Source.todoist, .projects] {
        let request = try PlanConnection.request(provider, token: "fixture", database: "", cursor: "abc&limit=700")
        #expect(request.httpMethod == "GET")
        #expect(request.url?.host == "api.todoist.com")
        #expect(request.url?.path == (provider == .projects ? "/api/v1/projects" : "/api/v1/tasks"))
        #expect(request.url?.absoluteString.contains("fixture") == false)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
        let address = try #require(request.url)
        let query = try #require(
            URLComponents(url: address, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(query.map(\.name) == ["limit", "cursor"])
        #expect(query.last?.value == "abc&limit=700")
    }
    #expect(throws: PlanConnection.Issue.invalid) {
        try PlanConnection.request(.notion, token: "fixture", database: "../foo", cursor: nil)
    }
    for invalid in ["", "ntn_fixture", "secret_fixture", "a\r\nb", " \t "] {
        #expect(throws: PlanConnection.Issue.invalid) {
            try PlanConnection.request(.projects, token: invalid, database: "", cursor: nil)
        }
    }
    #expect(throws: PlanConnection.Issue.invalid) {
        try PlanConnection.request(.tasks, token: "fixture", database: "", cursor: nil)
    }
    #expect(throws: PlanConnection.Issue.denied) { try PlanConnection.check(status: 403) }
    #expect(throws: PlanConnection.Issue.limited) { try PlanConnection.check(status: 429) }
    #expect(throws: PlanConnection.Issue.unavailable) { try PlanConnection.check(status: 302) }
}

@Test func paginatedDraftRequestsPreserveSelectionAndBoundWork() async throws {
    var calls = 0
    let batch = try await PlanConnection.fetch(.todoist, token: "fixture", database: "") { request in
        calls += 1
        if calls == 1 {
            return Data(#"{"results":[{"id":"1","content":"One"}],"next_cursor":"two"}"#.utf8)
        }
        #expect(request.url?.query?.contains("cursor=two") == true)
        return Data(#"{"results":[{"id":"2","content":"Two"}],"next_cursor":null}"#.utf8)
    }
    #expect(batch.items.map(\.title) == ["One", "Two"])
    #expect(calls == 2 && !batch.more)
    await #expect(throws: PlanConnection.Issue.response) {
        try await PlanConnection.fetch(.projects, token: "fixture", database: "") { _ in
            Data(#"{"results":[],"next_cursor":"loop"}"#.utf8)
        }
    }
    var index = 0
    let capped = try await PlanConnection.fetch(.projects, token: "fixture", database: "") { _ in
        index += 1
        return Data("{\"results\":[],\"next_cursor\":\"\(index)\"}".utf8)
    }
    #expect(capped.more && index == 5)
}

@Test func planRequestsAuditTheProviderAndScopeOnly() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let home = try Store(url: folder.appending(path: "home.sqlite"), mode: .personal)
    #expect(throws: HistoryError.disabled) { try home.auditPlanRead(.todoist) }
    #expect(throws: HistoryError.disabled) { try db.auditPlanRead(.tasks) }
    try db.auditPlanRead(.projects)
    let events = try db.accesses()
    #expect(events.count == 1)
    let item = try #require(events.first)
    #expect(item.client == "Todoist" && item.operation == "planning.request")
    #expect(item.permissions == ["projects.read"])
    #expect(try home.accesses().isEmpty)
}
