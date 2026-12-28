import Foundation
import Testing

@testable import ChronaCore

private struct LinearFixture {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let db: Store
    let plan: WorkPlan
    let team = LinearIssue.Team(id: UUID(), name: "Studio")
    let issue = UUID()
    let key = "lin_api_example"

    init() throws {
        db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
        var item = WorkPlan("Sensitive title", project: "Private", due: .now, minutes: 10)
        item.notes = "Sensitive note"
        item.steps = ["Sensitive details"]
        var book = BusinessBook()
        book.plans = [item]
        try db.saveBusiness(book, replacing: BusinessBook())
        plan = try #require(db.business().plans.first)
    }
    func finish() { try? FileManager.default.removeItem(at: dir) }

    var destination: String { #"{"id":"\#(team.id)","name":"Studio"}"# }
    var checked: Data { Data(#"{"data":{"team":\#(destination)}}"#.utf8) }
    var created: Data {
        Data(
            #"{"data":{"issueCreate":{"success":true,"issue":{"id":"\#(issue)","identifier":"STU-13","title":"Shared","team":\#(destination)}}}}"#
                .utf8)
    }
    func payload(_ request: URLRequest) throws -> [String: Any] {
        #expect(request.url?.absoluteString == "https://api.linear.app/graphql")
        #expect(request.value(forHTTPHeaderField: "Authorization") == key)
        #expect(request.httpMethod == "POST")
        let data = try #require(request.httpBody)
        let raw = String(decoding: data, as: UTF8.self)
        #expect(!raw.contains("Sensitive") && !raw.contains("Private") && !raw.contains(plan.id))
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}

@Test func linearSelectsTeamAndCreatesOnlyTheReviewedTitle() async throws {
    let f = try LinearFixture()
    defer { f.finish() }
    var calls = 0
    let teams = try await LinearIssue.teams(in: f.db, for: f.plan, token: f.key) { request in
        let data = try f.payload(request)
        let variables = try #require(data["variables"] as? [String: String])
        calls += 1
        if calls == 1 {
            #expect(variables.isEmpty)
            return Data(
                #"{"data":{"teams":{"nodes":[],"pageInfo":{"hasNextPage":true,"endCursor":"more"}}}}"#.utf8)
        }
        #expect(variables == ["after": "more"])
        return Data(#"{"data":{"teams":{"nodes":[\#(f.destination)],"pageInfo":{"hasNextPage":false}}}}"#.utf8)
    }
    #expect(calls == 2 && teams == [f.team])
    let draft = try LinearIssue(f.plan, team: f.team, title: "  Shared ")
    let receipt = try await draft.create(in: f.db, token: f.key) { request in
        let data = try f.payload(request)
        let query = try #require(data["query"] as? String)
        let variables = try #require(data["variables"] as? [String: Any])
        calls += 1
        if calls == 3 {
            #expect(query.hasPrefix("query ") && variables["id"] as? String == f.team.id.uuidString.lowercased())
            return f.checked
        }
        #expect(query.hasPrefix("mutation ") && variables.count == 1)
        let input = try #require(variables["input"] as? [String: String])
        #expect(input == ["teamId": f.team.id.uuidString.lowercased(), "title": "Shared"])
        return f.created
    }
    #expect(calls == 4 && receipt.linked && receipt.identifier == "STU-13")
    var expected = f.plan
    expected.sourceKey = PlanImport.key(.linear, f.issue.uuidString)
    #expect(try f.db.business().plans == [expected])
    #expect(try f.db.accesses().map(\.operation) == ["issue.create", "teams.check", "teams.check", "teams.check"])
    await #expect(throws: LinearIssue.Failure.changed) {
        try await draft.create(in: f.db, token: f.key) { _ in
            Issue.record("A linked plan must not be submitted twice")
            return f.created
        }
    }
}

@Test func linearRejectsStaleTeamAndAmbiguousReceipt() async throws {
    let f = try LinearFixture()
    defer { f.finish() }
    let draft = try LinearIssue(f.plan, team: f.team, title: "Shared")
    let personal = try Store(url: f.dir.appending(path: "private.sqlite"))
    await #expect(throws: ModeError.wrongHistory) {
        try await draft.create(in: personal, token: f.key) { _ in
            Issue.record("Unexpected read")
            return f.checked
        }
    }
    await #expect(throws: LinearIssue.Failure.changed) {
        try await draft.create(in: f.db, token: f.key) { request in
            let query = try f.payload(request)["query"] as? String
            #expect(query?.hasPrefix("query ") == true)
            return Data(#"{"data":{"team":{"id":"\#(f.team.id)","name":"Renamed"}}}"#.utf8)
        }
    }
    var writes = 0
    await #expect(throws: LinearIssue.Failure.uncertain) {
        try await draft.create(in: f.db, token: f.key) { request in
            if try (f.payload(request)["query"] as? String)?.hasPrefix("query ") == true { return f.checked }
            writes += 1
            return Data(#"{"errors":[{}],"data":{"issueCreate":{"success":true}}}"#.utf8)
        }
    }
    #expect(writes == 1)
    #expect(try f.db.business().plans == [f.plan])
    #expect(throws: LinearIssue.Failure.invalid) { try LinearIssue(f.plan, team: f.team, title: "foo\nbar") }
}

@Test func linearDoesNotOverwriteChangedLocalPlansAfterRemoteSuccess() async throws {
    let f = try LinearFixture()
    defer { f.finish() }
    let draft = try LinearIssue(f.plan, team: f.team, title: "Shared")
    let receipt = try await draft.create(in: f.db, token: f.key) { request in
        if try (f.payload(request)["query"] as? String)?.hasPrefix("query ") == true { return f.checked }
        let current = try f.db.business()
        var changed = current
        changed.plans[0].title = "Local edit"
        try f.db.saveBusiness(changed, replacing: current)
        return f.created
    }
    #expect(!receipt.linked && receipt.identifier == "STU-13")
    let updated = try f.db.business().plans[0]
    #expect(updated.sourceKey == nil && updated.title == "Local edit")
}

@Test func linearRechecksPlanAfterLookingUpTheTeamAndGuardsInFlightSubmissions() async throws {
    let f = try LinearFixture()
    defer { f.finish() }
    let draft = try LinearIssue(f.plan, team: f.team, title: "Shared")
    var count = 0
    do {
        _ = try await draft.create(in: f.db, token: f.key) { request in
            count += 1
            let query = try f.payload(request)["query"] as? String
            #expect(query?.hasPrefix("query ") == true)
            await #expect(throws: LinearIssue.Failure.changed) {
                try await draft.create(in: f.db, token: f.key) { _ in
                    Issue.record("Overlapping creation")
                    return f.checked
                }
            }
            let current = try f.db.business()
            var changed = current
            changed.plans[0].done = true
            try f.db.saveBusiness(changed, replacing: current)
            return f.checked
        }
        Issue.record("Completed plan sent")
    } catch LinearIssue.Failure.changed {}
    #expect(count == 1)
    #expect(try f.db.accesses().allSatisfy { $0.operation == "teams.check" })
}
