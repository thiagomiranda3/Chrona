import Foundation
import Testing

@testable import ChronaCore

private struct TimeFixture {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let db: Store
    let row: WorkEntry
    let draft: GitLabTime
    let key = "glpat-" + UUID().uuidString
    let project =
        #"{"id":42,"path_with_namespace":"studio/design","visibility":"public","archived":false,"issues_access_level":"enabled"}"#
    let issue =
        #"{"id":123,"iid":17,"project_id":42,"title":"Review","state":"opened","confidential":false,"issue_type":"issue"}"#
    let account = #"{"data":{"currentUser":{"username":"designer","id":"gid://gitlab/User/19"}}}"#
    let receipt =
        #"{"data":{"timelogCreate":{"errors":[],"timelog":{"id":"gid://gitlab/Timelog/32","issue":{"id":"gid://gitlab/Issue/123"},"user":{"username":"designer","id":"gid://gitlab/User/19"},"summary":"Chrona","timeSpent":600,"spentAt":"2023-11-14T22:13:20.000Z"}}}}"#

    init(source: String? = nil) throws {
        db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
        let start = Date(timeIntervalSince1970: 1_700_000_000.125)
        var entry = WorkEntry(
            title: "Private title", project: "Hidden client", start: start,
            end: start.addingTimeInterval(600.875), billable: true, tags: "Sensitive")
        if let source {
            var plan = WorkPlan("Hidden plan", project: entry.project, due: start, minutes: 10)
            plan.sourceKey = PlanImport.key(.gitlab, source)
            var book = BusinessBook()
            book.plans = [plan]
            try db.saveBusiness(book, replacing: BusinessBook())
            entry.planID = plan.id
        }
        row = try db.saveWork(entry)
        draft = try GitLabTime(row, project: "42", number: "17")
    }
    func finish() { try? FileManager.default.removeItem(at: dir) }

    func reply(_ request: URLRequest) throws -> Data {
        let url = try #require(request.url)
        #expect(url.host == "gitlab.com")
        #expect(url.scheme == "https")
        #expect(url.query == nil)
        if url.path == "/api/graphql" {
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + key)
            #expect(request.value(forHTTPHeaderField: "PRIVATE-TOKEN") == nil)
            #expect(request.httpMethod == "POST")
            let bytes = try #require(request.httpBody)
            let text = String(decoding: bytes, as: UTF8.self)
            for local in [row.title, row.project, "Sensitive", key, "billable", row.id] {
                #expect(!text.contains(local))
            }
            if text.contains("timelogCreate") {
                let payload = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
                let vars = try #require(payload["variables"] as? [String: [String: String]])
                #expect(
                    vars["input"] == [
                        "issuableId": "gid://gitlab/Issue/123", "spentAt": "2023-11-14T22:13:20Z",
                        "timeSpent": "600s", "summary": "Chrona",
                    ])
                return Data(receipt.utf8)
            }
            #expect(text.contains("currentUser"))
            #expect(!text.contains("variables"))
            return Data(account.utf8)
        }
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "PRIVATE-TOKEN") == key)
        #expect(request.httpBody == nil)
        if url.path == "/api/v4/projects/42" { return Data(project.utf8) }
        #expect(url.path == "/api/v4/projects/42/issues/17")
        return Data(issue.utf8)
    }
}

@Test func gitLabTimeVerifiesBothReviewsAndRemembersAttemptsLocally() async throws {
    let f = try TimeFixture(source: "123")
    defer { f.finish() }
    let target = try await f.draft.review(in: f.db, token: f.key, send: f.reply)
    #expect(target.account.username == "designer")
    #expect(target.project.visibility == "public")
    #expect(target.title == "Review")
    var requests = 0
    try await f.draft.create(in: f.db, token: f.key, confirmed: target) { request in
        requests += 1
        return try f.reply(request)
    }
    #expect(requests == 4)
    let events = try f.db.accesses()
    #expect(events.filter { $0.operation == "time.create" }.count == 1)
    #expect(events.filter { $0.operation == "time.check" }.count == 2)
    let reopened = try Store(url: f.dir.appending(path: "work.sqlite"), mode: .professional)
    await #expect(throws: GitLabTime.Failure.duplicate) {
        try await f.draft.review(in: reopened, token: f.key) { _ in
            Issue.record("Duplicate")
            return Data()
        }
    }
    let receipts = try reopened.get("gitLabTime.v1", [String]())
    #expect(receipts.count == 1)
    #expect(!receipts.contains(f.row.id))
    try reopened.clearHistory()
    #expect(try reopened.get("gitLabTime.v1", [String]()).isEmpty)
}

@Test func gitLabTimeRejectsChangesBeforeSubmitting() async throws {
    let f = try TimeFixture()
    defer { f.finish() }
    let target = try await f.draft.review(in: f.db, token: f.key, send: f.reply)
    for (from, to) in [
        ("public", "private"), ("studio/design", "studio/art"), ("Review", "Other"), ("designer", "manager"),
        ("User/19", "User/20"), ("opened", "closed"), ("123", "124"), ("false", "true"),
    ] {
        await #expect(throws: GitLabTime.Failure.mismatch) {
            try await f.draft.create(in: f.db, token: f.key, confirmed: target) { request in
                let bytes = try f.reply(request)
                #expect(bytes != Data(f.receipt.utf8))
                return Data(String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: from, with: to).utf8)
            }
        }
    }
    var updated = f.row
    updated.end = f.row.end.addingTimeInterval(100)
    try f.db.saveWork(updated, replacing: f.row)
    await #expect(throws: WorkError.stale) {
        try await f.draft.create(in: f.db, token: f.key, confirmed: target) { _ in
            Issue.record("Stale")
            return Data()
        }
    }
    let revised = try GitLabTime(updated, project: "42", number: "17")
    await #expect(throws: GitLabTime.Failure.mismatch) {
        try await revised.create(in: f.db, token: f.key, confirmed: target, send: f.reply)
    }
    #expect(try f.db.get("gitLabTime.v1", [String]()).isEmpty)
}

@Test func gitLabTimeVerifiesSourceModeAndInputs() async throws {
    let f = try TimeFixture(source: "999")
    defer { f.finish() }
    let personal = try Store(url: f.dir.appending(path: "personal.sqlite"))
    await #expect(throws: ModeError.wrongHistory) {
        try await f.draft.review(in: personal, token: f.key) { _ in
            Issue.record("Personal")
            return Data()
        }
    }
    await #expect(throws: GitLabTime.Failure.mismatch) {
        try await f.draft.review(in: f.db, token: f.key, send: f.reply)
    }
    for input in ["0", "01", "-5", "3/4", "+10", "1?", "", " 1"] {
        #expect(throws: GitLabTime.Failure.invalid) { try GitLabTime(f.row, project: input, number: "17") }
        #expect(throws: GitLabTime.Failure.invalid) { try GitLabTime(f.row, project: "42", number: input) }
    }
    for length in [0.5, 31.0 * 86400] {
        var row = f.row
        row.end = row.start.addingTimeInterval(length)
        #expect(throws: GitLabTime.Failure.invalid) { try GitLabTime(row, project: "42", number: "17") }
    }
    for key in ["", "bad", f.key + "\n"] {
        await #expect(throws: IssueCreationFailure.invalid) {
            try await f.draft.review(in: f.db, token: key) { _ in
                Issue.record("Invalid")
                return Data()
            }
        }
    }
}

@Test func gitLabTimeKeepsAmbiguousWritesFromRepeating() async throws {
    for (from, to) in [
        ("600", "500"), ("19", "20"), ("Timelog/32", "Timelog/0"),
        ("Issue/123", "Issue/9"), ("22:13", "22:14"), ("Chrona", "Other"), ("[]", "[\"Denied\"]"), ("", ""),
    ] {
        let f = try TimeFixture()
        defer { f.finish() }
        let target = try await f.draft.review(in: f.db, token: f.key, send: f.reply)
        await #expect(throws: GitLabTime.Failure.uncertain) {
            try await f.draft.create(in: f.db, token: f.key, confirmed: target) { request in
                let data = try f.reply(request)
                guard data == Data(f.receipt.utf8) else { return data }
                if from.isEmpty { throw URLError(.timedOut) }
                return Data(f.receipt.replacingOccurrences(of: from, with: to).utf8)
            }
        }
        await #expect(throws: GitLabTime.Failure.duplicate) {
            try await f.draft.create(in: f.db, token: f.key, confirmed: target) { _ in
                Issue.record("Retry")
                return Data()
            }
        }
    }
}

@Test func gitLabTimeSerializesRequestsAndRechecksTheEntryAfterAccountLookup() async throws {
    let f = try TimeFixture()
    defer { f.finish() }
    let target = try await f.draft.review(in: f.db, token: f.key, send: f.reply)
    var duplicate = false
    try await f.draft.create(in: f.db, token: f.key, confirmed: target) { request in
        let reply = try f.reply(request)
        if reply == Data(f.receipt.utf8) {
            do {
                try await f.draft.create(in: f.db, token: f.key, confirmed: target, send: f.reply)
            } catch GitLabTime.Failure.duplicate {
                duplicate = true
            }
        }
        return reply
    }
    #expect(duplicate)

    let changed = try TimeFixture()
    defer { changed.finish() }
    let confirmed = try await changed.draft.review(in: changed.db, token: changed.key, send: changed.reply)
    await #expect(throws: WorkError.stale) {
        try await changed.draft.create(in: changed.db, token: changed.key, confirmed: confirmed) { request in
            let bytes = try changed.reply(request)
            if bytes == Data(changed.account.utf8) { try changed.db.deleteWork(changed.row) }
            #expect(bytes != Data(changed.receipt.utf8))
            return bytes
        }
    }
}

@Test func gitLabTimeCancellationDuringReviewDoesNotReserveTheEntry() async throws {
    let f = try TimeFixture()
    defer { f.finish() }
    let target = try await f.draft.review(in: f.db, token: f.key, send: f.reply)
    let task = Task.detached {
        try await f.draft.create(in: f.db, token: f.key, confirmed: target) { request in
            let bytes = try f.reply(request)
            if bytes == Data(f.account.utf8) { withUnsafeCurrentTask { $0?.cancel() } }
            #expect(bytes != Data(f.receipt.utf8))
            return bytes
        }
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(try f.db.get("gitLabTime.v1", [String]()).isEmpty)
}

@Test func gitLabTimeParsesCompleteZonedTimestampsAcrossFoundationVersions() {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    for stamp in ["2023-11-14T22:13:20.000Z", "2023-11-14T22:13:20Z",
                  "2023-11-14T19:13:20.000000-03:00", "2023-11-14T23:13:20+01:00"] {
        #expect(GitLabTime.receiptDate(stamp) == date)
    }
    for stamp in ["22:13:20.000Z", "2023-11-14T22:13:20", "2023-11-14T22:13:20.0000001Z",
                  "2023-11-14T22:13:20.Z", "2023-11-14T22:13:20Zjunk"] {
        #expect(GitLabTime.receiptDate(stamp) == nil)
    }
}
