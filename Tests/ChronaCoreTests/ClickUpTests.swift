import Foundation
import Testing

@testable import ChronaCore

private let listResponse = """
    {"tasks":[
     {"id":"1","name":"Review","status":{"type":"open"},"time_estimate":60001,
      "due_date":"1735693200000","list":{"name":"Atlas"},"time_spent":800000,"description":"Private"},
     {"id":"2","name":"Follow up","status":{"type":"custom"},"time_estimate":null},
     {"id":"3","name":"Done","status":{"type":"done"}},
     {"id":"4","name":"Closed","status":{"type":"closed"}},
     {"id":"5","name":"Child","status":{"type":"custom"},"parent":"2"},
     {"id":"6","name":"Closed","status":{"type":"custom"},"date_closed":"1735693200000"},
     {"id":"7","name":"Archived","status":{"type":"open"},"archived":true}
    ],"last_page":false}
    """

@Test func clickUpOpenItemsKeepDatesAndEstimatesSeparateFromTrackedTime() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
    let batch = try PlanImport(data: Data(listResponse.utf8), source: .clickup, calendar: calendar)
    #expect(batch.more && batch.skipped == 5)
    #expect(batch.items.map(\.title) == ["Review", "Follow up"])
    #expect(batch.items.map(\.minutes) == [2, nil])
    let due = try #require(batch.items.first?.due)
    #expect(StaffMember.dayKey(due, calendar: calendar) == "2024-12-31")
    let matches = batch.matchingProjects(in: [Project("ATLAS", client: "", rate: 0)])
    #expect(matches.values.first == "ATLAS" && matches.count == 1)
    let bad = listResponse.replacingOccurrences(of: "1735693200000", with: "invalid")
    #expect(throws: PlanImport.Issue.malformed) { try PlanImport(data: Data(bad.utf8), source: .clickup) }
}

@Test func clickUpReadsAtMostFivePagesFromOnlyTheChosenList() async throws {
    var count = 0
    let token = "pk_" + "fixture"
    let result = try await PlanConnection.fetch(.clickup, token: token, database: "42") { request in
        #expect(request.httpMethod == "GET" && request.url?.host == "api.clickup.com")
        #expect(request.url?.path == "/api/v2/list/42/task" && request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == token)
        let url = try #require(request.url)
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(parts.first(where: { $0.name == "page" })?.value == String(count))
        #expect(parts.contains(URLQueryItem(name: "subtasks", value: "false")))
        count += 1
        return Data((count == 1 ? listResponse : #"{"tasks":[],"last_page":true}"#).utf8)
    }
    #expect(count == 2 && result.items.count == 2 && !result.more)
    count = 0
    let capped = try await PlanConnection.fetch(.clickup, token: token, database: "42") { _ in
        count += 1
        return Data(#"{"tasks":[],"last_page":false}"#.utf8)
    }
    #expect(count == 5 && capped.more)
    for list in ["", "42/1", "1?other", "4a"] {
        #expect(throws: PlanConnection.Issue.invalid) {
            try PlanConnection.request(.clickup, token: token, database: list, cursor: nil)
        }
    }
    #expect(throws: PlanConnection.Issue.invalid) {
        try PlanConnection.request(.clickup, token: "other", database: "42", cursor: nil)
    }
    #expect(throws: PlanConnection.Issue.invalid) {
        try PlanConnection.request(.asana, token: token, database: "42", cursor: nil)
    }
}
