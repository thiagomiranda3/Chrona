import Foundation
import Testing

@testable import ChronaCore

private struct ClickUpFixture {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let db: Store
    let entry: WorkEntry
    let share: ClickUpTime
    let target = Data(#"{"id":"abc123","name":"Review","team_id":"234","archived":false}"#.utf8)
    let empty = Data(#"{"data":[]}"#.utf8)
    let created = Data(
        #"{"data":{"id":"9001","task":{"id":"abc123"},"billable":true,"start":"1700000000000","duration":"600000"}}"#
            .utf8)
    init(source: String? = nil) throws {
        db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var row = WorkEntry(
            title: "Sensitive", project: "Local", start: start, end: start.addingTimeInterval(600), billable: true,
            tags: "Private")
        if let source {
            var plan = WorkPlan("Private", project: "Local", due: start, minutes: 10)
            plan.sourceKey = PlanImport.key(.clickup, source)
            var book = BusinessBook()
            book.plans = [plan]
            try db.saveBusiness(book, replacing: BusinessBook())
            row.planID = plan.id
        }
        entry = try db.saveWork(row)
        share = try ClickUpTime(entry, workspace: "234", task: "abc123")
    }
    func finish() { try? FileManager.default.removeItem(at: dir) }
}

@Test func clickUpReviewsAgainAndSendsOnlyTheConfirmedPeriod() async throws {
    let f = try ClickUpFixture(source: "abc123")
    defer { f.finish() }
    var requests = [URLRequest]()
    func respond(_ request: URLRequest) throws -> Data {
        requests.append(request)
        #expect(request.url?.host == "api.clickup.com")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "pk_example")
        if request.httpMethod == "POST" {
            #expect(request.url?.absoluteString == "https://api.clickup.com/api/v2/team/234/time_entries")
            let body = try #require(request.httpBody)
            let fields = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(Set(fields.keys) == ["start", "duration", "tid", "billable"])
            #expect(fields["tid"] as? String == "abc123")
            #expect(fields["duration"] as? Int == 600000)
            #expect(fields["start"] as? Int == 1_700_000_000_000)
            #expect(fields["billable"] as? Bool == true)
            return f.created
        }
        if request.url?.path == "/api/v2/task/abc123" { return f.target }
        #expect(request.url?.query == "start_date=1699913600000&end_date=1700087000000")
        return Data(
            #"{"data":[{"id":"4","start":"1699999999999","duration":"1"},{"id":"5","start":"1700000600000","duration":"1"}]}"#
                .utf8)
    }
    let name = try await f.share.review(in: f.db, token: "pk_example", send: respond)
    #expect(name == "Review" && requests.count == 2)
    let id = try await f.share.create(in: f.db, token: "pk_example", confirmedName: name, send: respond)
    #expect(requests.map(\.httpMethod) == ["GET", "GET", "GET", "GET", "POST"])
    #expect(id == "9001")
    #expect(try f.db.accesses().map(\.operation) == ["time.create", "time.check", "time.check"])
    #expect(try f.db.workEntries(in: nil) == [f.entry])
}

@Test func clickUpNeverWritesWhenChecksFail() async throws {
    let f = try ClickUpFixture()
    defer { f.finish() }
    for (workspace, task) in [("0", "a"), ("1", "a/b"), ("123", ""), ("1?", "a"), ("123", "ä")] {
        #expect(throws: ClickUpTime.Failure.invalid) { try ClickUpTime(f.entry, workspace: workspace, task: task) }
    }
    let personal = try Store(url: f.dir.appending(path: "personal.sqlite"))
    for store in [personal, f.db] {
        await #expect(throws: (any Error).self) {
            try await f.share.review(in: store, token: store.mode == .professional ? "invalid" : "pk_example") {
                _ in
                Issue.record("Unexpected read")
                return f.target
            }
        }
    }
    for value in ["1", "-1", "0", "bogus", "9223372036854775807"] {
        await #expect(throws: ClickUpTime.Failure.busy) {
            try await f.share.create(in: f.db, token: "pk_example", confirmedName: "Review") { request in
                #expect(request.httpMethod == "GET")
                if request.url?.query == nil { return f.target }
                return Data(#"{"data":[{"id":"2","start":"1700000000000","duration":"\#(value)"}]}"#.utf8)
            }
        }
    }
    await #expect(throws: ClickUpTime.Failure.mismatch) {
        try await f.share.create(in: f.db, token: "pk_example", confirmedName: "Old") { request in
            #expect(request.httpMethod == "GET")
            return request.url?.query == nil ? f.target : f.empty
        }
    }
    await #expect(throws: WorkError.stale) {
        try await f.share.create(in: f.db, token: "pk_example", confirmedName: "Review") { request in
            #expect(request.httpMethod == "GET")
            if request.url?.query == nil { return f.target }
            try f.db.deleteWork(f.entry)
            return f.empty
        }
    }
}

@Test func clickUpRejectsWrongSourceAndTreatsAmbiguousResponsesConservatively() async throws {
    let other = try ClickUpFixture(source: "another")
    defer { other.finish() }
    await #expect(throws: ClickUpTime.Failure.mismatch) {
        try await other.share.review(in: other.db, token: "pk_example") { _ in
            Issue.record("Unexpected read")
            return other.target
        }
    }
    let f = try ClickUpFixture()
    defer { f.finish() }
    var writes = 0
    await #expect(throws: ClickUpTime.Failure.uncertain) {
        try await f.share.create(in: f.db, token: "pk_example", confirmedName: "Review") { request in
            if request.httpMethod == "POST" {
                writes += 1
                throw URLError(.timedOut)
            }
            return request.url?.query == nil ? f.target : f.empty
        }
    }
    #expect(writes == 1)
}

@Test func clickUpChecksWorkspaceAndStopsOnCancellationBeforeWriting() async throws {
    let f = try ClickUpFixture()
    defer { f.finish() }
    await #expect(throws: ClickUpTime.Failure.mismatch) {
        try await f.share.review(in: f.db, token: "pk_example") { request in
            #expect(request.url?.path == "/api/v2/task/abc123")
            return Data(#"{"id":"abc123","name":"Review","team_id":"123","archived":false}"#.utf8)
        }
    }
    let job = Task {
        try await f.share.create(in: f.db, token: "pk_example", confirmedName: "Review") { request in
            #expect(request.httpMethod == "GET")
            if request.url?.query == nil { return f.target }
            withUnsafeCurrentTask { $0?.cancel() }
            return f.empty
        }
    }
    await #expect(throws: CancellationError.self) { try await job.value }
    #expect(try f.db.accesses().allSatisfy { $0.operation == "time.check" })
    await #expect(throws: ClickUpTime.Failure.uncertain) {
        try await f.share.create(in: f.db, token: "pk_example", confirmedName: "Review") { request in
            if request.httpMethod == "POST" {
                return Data(
                    #"{"data":{"id":"13","task":{"id":"abc123"},"billable":true,"start":"1700000000000","duration":"60"}}"#
                        .utf8)
            }
            return request.url?.query == nil ? f.target : f.empty
        }
    }
}
