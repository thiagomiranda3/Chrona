import Foundation
import Testing

@testable import ChronaCore

@Test func asanaRequestsOnlyProjectTasksAndFollowsTheOffset() async throws {
    var count = 0
    let result = try await PlanConnection.fetch(.asana, token: "fixture", database: "12345") { request in
        let url = try #require(request.url)
        #expect(
            url.scheme == "https" && url.host == "app.asana.com" && url.path == "/api/1.0/projects/12345/tasks")
        #expect(request.httpMethod == "GET" && request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
        #expect(!url.absoluteString.contains("fixture"))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let fields = try #require(components.queryItems)
        #expect(
            fields.first(where: { $0.name == "opt_fields" })?.value
                == "gid,resource_type,name,completed,due_on,due_at")
        #expect(fields.first(where: { $0.name == "completed_since" })?.value == "now")
        count += 1
        if count == 1 {
            #expect(fields.count == 3)
            return Data(
                #"{"data":[{"gid":"1","name":"First","completed":false}],"next_page":{"offset":"next&x=3","uri":"https://ignore.example.org/"}}"#
                    .utf8)
        }
        #expect(fields.last == URLQueryItem(name: "offset", value: "next&x=3"))
        return Data(#"{"data":[{"gid":"2","name":"Second","completed":false}],"next_page":null}"#.utf8)
    }
    #expect(count == 2 && !result.more && result.items.map(\.title) == ["First", "Second"])
    for invalid in ["", "12/3", "12?3", " 123", "a.b", String(repeating: "3", count: 41)] {
        #expect(throws: PlanConnection.Issue.invalid) {
            try PlanConnection.request(.asana, token: "fixture", database: invalid, cursor: nil)
        }
    }
}

@Test func asanaCalendarDaysAndDueInstantsUseTheIntendedLocalDay() throws {
    let bytes = Data(
        """
        {"data":[
            {"gid":"1","name":"Date","resource_type":"task","completed":false,"due_on":"2026-12-28","notes":"Sensitive"},
            {"gid":"2","name":"Instant","completed":false,"due_at":"2026-12-28T01:00:00.000Z"},
            {"gid":"3","name":"Closed","completed":true},
            {"gid":"4","name":"Unknown"},
            {"gid":"5","name":"Other","completed":false,"resource_type":"project"}],
         "next_page":{"offset":"more"}}
        """.utf8)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
    let batch = try PlanImport(data: bytes, source: .asana, calendar: calendar)
    #expect(batch.more && batch.skipped == 3)
    #expect(batch.items.map(\.title) == ["Date", "Instant"])
    #expect(
        batch.items.compactMap(\.due).map { StaffMember.dayKey($0, calendar: calendar) } == [
            "2026-12-28", "2026-12-27",
        ])
    let other = try PlanImport(data: Data(#"{"results":[{"id":"1","content":"Date"}]}"#.utf8), source: .todoist)
    #expect(other.items.first?.id != batch.items.first?.id)
}

@Test func asanaFeedAddsOnlyNewOpenTasksAndRecordsNoPrivateProjectInformation() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let file = dir.appending(path: "asana.json")
    try Data(#"{"data":[]}"#.utf8).write(to: file)
    let device = UUID()
    let feed = try PlanFeed(file: file, source: .asana, project: "", minutes: 20, device: device)
    try db.configureFeed(feed)
    try Data(#"{"data":[{"gid":"10","name":"Open","completed":false,"assignee":{"name":"Sensitive"}}]}"#.utf8)
        .write(to: file, options: .atomic)
    let update = try #require(try feed.read(device: device))
    #expect(try db.applyFeed(update, device: device) == 1)
    #expect(try db.applyFeed(update, device: device) == 0)
    try db.auditPlanRead(.asana)
    let report = try #require(try db.accesses().first)
    #expect(report.client == "Asana" && report.permissions == ["tasks.read"])
    let book = try db.business()
    #expect(book.plans.map(\.title) == ["Open"])
    #expect(try !String(decoding: JSONEncoder().encode(book), as: UTF8.self).contains("Sensitive"))
    #expect(try db.workEntries().isEmpty)
}
