import Foundation
import Testing

@testable import ChronaCore

private struct DraftFixture {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let store: Store
    let task: WorkPlan
    let token = "github_pat_example"
    let name = "demo/review"
    let metadata =
        #"{"id":5,"full_name":"demo/review","archived":false,"disabled":false,"visibility":"private","has_issues":true}"#
    let result =
        #"{"id":12,"number":7,"state":"open","title":"Shared","repository_url":"https://api.github.com/repos/demo/review"}"#

    init() throws {
        store = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
        var plan = WorkPlan("Local", project: "Internal", due: .now, minutes: 10)
        plan.notes = "Not shared"
        var book = BusinessBook()
        book.plans = [plan]
        try store.saveBusiness(book, replacing: BusinessBook())
        task = try #require(store.business().plans.first)
    }

    func draft() throws -> GitHubIssueDraft {
        let repo = try JSONDecoder().decode(GitHubIssueDraft.Repository.self, from: Data(metadata.utf8))
        return try GitHubIssueDraft(task, repo: repo, title: "  Shared  ")
    }
    func finish() { try? FileManager.default.removeItem(at: dir) }
}

@Test func gitHubIssueChecksDestinationAndCreatesJustOneTitle() async throws {
    let f = try DraftFixture()
    defer { f.finish() }
    let repo = try await GitHubIssueDraft.check(f.name, plan: f.task, store: f.store, token: f.token) { request in
        #expect(request.httpMethod == "GET" && request.httpBody == nil)
        #expect(request.url?.absoluteString == "https://api.github.com/repos/demo/review")
        return Data(f.metadata.utf8)
    }
    let draft = try f.draft()
    #expect(draft.repo == repo)
    var methods = [String]()
    let receipt = try await draft.create(in: f.store, token: f.token) { request in
        methods.append(request.httpMethod ?? "")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + f.token)
        if request.httpMethod == "GET" {
            await #expect(throws: GitHubIssueDraft.Failure.changed) {
                try await draft.create(in: f.store, token: f.token) { _ in
                    Issue.record("Duplicate")
                    return Data()
                }
            }
            let other = try LinearIssue(f.task, team: .init(id: UUID(), name: "Design"), title: "Shared")
            await #expect(throws: IssueCreationFailure.changed) {
                try await other.create(in: f.store, token: "lin_api_example") { _ in
                    Issue.record("Concurrent Linear request")
                    return Data()
                }
            }
            return Data(f.metadata.utf8)
        }
        #expect(request.url?.absoluteString == "https://api.github.com/repos/demo/review/issues")
        let data = try #require(request.httpBody)
        #expect(try JSONDecoder().decode([String: String].self, from: data) == ["title": "Shared"])
        return Data(f.result.utf8)
    }
    #expect(receipt.linked && receipt.number == 7 && methods == ["GET", "POST"])
    let saved = try #require(f.store.business().plans.first)
    #expect(saved.title == f.task.title && saved.notes == f.task.notes)
    #expect(saved.sourceKey == PlanImport.key(.github, "12"))
    let log = try f.store.accesses()
    #expect(log.count == 3 && log.contains { $0.permissions == ["issues.create"] && $0.client == "GitHub" })
    #expect(!String(describing: log).contains(f.name) && !String(describing: log).contains(f.token))
    await #expect(throws: GitHubIssueDraft.Failure.changed) {
        try await draft.create(in: f.store, token: f.token) { _ in
            Issue.record("Already linked")
            return Data()
        }
    }
    try PlanConnection.check(status: 201, expected: 201)
    #expect(throws: PlanConnection.Issue.unavailable) { try PlanConnection.check(status: 200, expected: 201) }
    #expect(throws: PlanConnection.Issue.unavailable) { try PlanConnection.check(status: 201) }
}

@Test func gitHubIssueStopsOnDestinationChangesOrStalePlans() async throws {
    let f = try DraftFixture()
    defer { f.finish() }
    let draft = try f.draft()
    for (key, value) in [("private", "public"), ("demo/review", "another/repo"), ("5", "7"), ("false", "true")] {
        let changed = f.metadata.replacingOccurrences(of: key, with: value)
        await #expect(throws: GitHubIssueDraft.Failure.changed) {
            try await draft.create(in: f.store, token: f.token) { request in
                #expect(request.httpMethod == "GET")
                return Data(changed.utf8)
            }
        }
    }
    for token in ["", "github_pat_", "lin_api_example", "ghp_example"] {
        await #expect(throws: GitHubIssueDraft.Failure.invalid) {
            try await draft.create(in: f.store, token: token) { _ in
                Issue.record("Invalid input")
                return Data()
            }
        }
    }
    let personal = try Store(url: f.dir.appending(path: "home.sqlite"))
    await #expect(throws: ModeError.wrongHistory) {
        try await draft.create(in: personal, token: f.token) { _ in
            Issue.record("Wrong mode")
            return Data()
        }
    }
    await #expect(throws: GitHubIssueDraft.Failure.changed) {
        try await draft.create(in: f.store, token: f.token) { request in
            #expect(request.httpMethod == "GET")
            let old = try f.store.business()
            var changed = old
            changed.plans[0].title = "Edited"
            try f.store.saveBusiness(changed, replacing: old)
            return Data(f.metadata.utf8)
        }
    }
}

@Test func gitHubUncertainCreationDoesNotRetryOrAttach() async throws {
    let f = try DraftFixture()
    defer { f.finish() }
    let draft = try f.draft()
    var posts = 0
    for result in [
        "{}", f.result.replacingOccurrences(of: "demo/review", with: "other/repo"),
        f.result.replacingOccurrences(of: "Shared", with: "Other"),
    ] {
        await #expect(throws: GitHubIssueDraft.Failure.uncertain) {
            try await draft.create(in: f.store, token: f.token) { request in
                if request.httpMethod == "GET" { return Data(f.metadata.utf8) }
                posts += 1
                return Data(result.utf8)
            }
        }
    }
    #expect(posts == 3)
    #expect(try f.store.business().plans == [f.task])
}

@Test func githubIssueCanceledBeforeConfirmationDoesNotPost() async throws {
    let f = try DraftFixture()
    defer { f.finish() }
    let draft = try f.draft()
    let canceled = Task {
        try await draft.create(in: f.store, token: f.token) { request in
            #expect(request.httpMethod == "GET")
            withUnsafeCurrentTask { $0?.cancel() }
            return Data(f.metadata.utf8)
        }
    }
    await #expect(throws: CancellationError.self) { try await canceled.value }
    #expect(try f.store.business().plans == [f.task])
    #expect(try f.store.accesses().count == 1)
}
