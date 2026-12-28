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

extension DraftFixture {
    fileprivate var gitLabProject: String {
        #"{"id":5,"path_with_namespace":"demo/review","archived":false,"visibility":"private","issues_access_level":"enabled"}"#
    }
    fileprivate var gitLabResponse: String {
        #"{"id":87,"iid":3,"project_id":5,"title":"Shared","state":"opened","confidential":false,"issue_type":"issue"}"#
    }
    fileprivate var gitLabToken: String { "glpat-" + UUID().uuidString }
    fileprivate func labDraft() throws -> GitLabIssueDraft {
        let project = try JSONDecoder().decode(GitLabIssueDraft.Project.self, from: Data(gitLabProject.utf8))
        return try GitLabIssueDraft(task, project: project, title: " Shared ")
    }
}

@Test func gitLabChecksProjectAndLinksOnlyOneReviewedTitle() async throws {
    let f = try DraftFixture()
    defer { f.finish() }
    let draft = try f.labDraft()
    let token = f.gitLabToken
    var methods = [String]()
    let receipt = try await draft.create(in: f.store, token: token) { request in
        #expect(request.value(forHTTPHeaderField: "PRIVATE-TOKEN") == token)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        methods.append(request.httpMethod ?? "")
        if request.httpMethod == "GET" {
            #expect(request.url?.absoluteString == "https://gitlab.com/api/v4/projects/5")
            #expect(request.httpBody == nil)
            await #expect(throws: IssueCreationFailure.changed) {
                try await draft.create(in: f.store, token: token) { _ in
                    Issue.record("Concurrent create")
                    return Data()
                }
            }
            return Data(f.gitLabProject.utf8)
        }
        #expect(request.url?.absoluteString == "https://gitlab.com/api/v4/projects/5/issues")
        let payload = try #require(request.httpBody)
        #expect(try JSONDecoder().decode([String: String].self, from: payload) == ["title": "Shared"])
        return Data(f.gitLabResponse.utf8)
    }
    #expect(methods == ["GET", "POST"])
    #expect(receipt.linked && receipt.number == 3)
    let saved = try #require(f.store.business().plans.first)
    #expect(saved.title == f.task.title && saved.notes == f.task.notes)
    #expect(saved.sourceKey == PlanImport.key(.gitlab, "87"))
    await #expect(throws: IssueCreationFailure.changed) {
        try await draft.create(in: f.store, token: token) { _ in
            Issue.record("Repeated submission")
            return Data()
        }
    }
}

@Test func gitLabRejectsStaleProjectsPersonalHistoryAndInvalidDestinations() async throws {
    let f = try DraftFixture()
    defer { f.finish() }
    let draft = try f.labDraft()
    for (from, to) in [
        ("private", "public"), ("review", "other"), ("false", "true"),
        ("enabled", "disabled"), ("enabled", "private"), ("5", "8"),
    ] {
        await #expect(throws: IssueCreationFailure.changed) {
            try await draft.create(in: f.store, token: f.gitLabToken) { req in
                #expect(req.httpMethod == "GET")
                return Data(f.gitLabProject.replacingOccurrences(of: from, with: to).utf8)
            }
        }
    }
    for (id, key) in [
        ("5", f.token), ("5", "glpat-"), ("5", "glpat-abc\ninjected"),
        ("0", f.gitLabToken), ("2/3", f.gitLabToken), ("01", f.gitLabToken),
    ] {
        await #expect(throws: IssueCreationFailure.invalid) {
            try await GitLabIssueDraft.check(id, plan: f.task, store: f.store, token: key) { _ in
                Issue.record("Malformed request")
                return Data()
            }
        }
    }
    let personal = try Store(url: f.dir.appending(path: "home.sqlite"))
    await #expect(throws: ModeError.wrongHistory) {
        try await draft.create(in: personal, token: f.gitLabToken) { _ in
            Issue.record("Personal")
            return Data()
        }
    }
    #expect(throws: IssueCreationFailure.invalid) {
        try GitLabIssueDraft(f.task, project: draft.project, title: "Review\n/close")
    }
}

@Test func gitLabUnconfirmedWritesStayUnlinkedAndAreNeverRetried() async throws {
    let f = try DraftFixture()
    defer { f.finish() }
    let draft = try f.labDraft()
    for reply in [
        "", f.gitLabResponse.replacingOccurrences(of: "5", with: "9"),
        f.gitLabResponse.replacingOccurrences(of: "false", with: "true"),
    ] {
        var posts = 0
        await #expect(throws: IssueCreationFailure.uncertain) {
            try await draft.create(in: f.store, token: f.gitLabToken) { request in
                if request.httpMethod == "GET" { return Data(f.gitLabProject.utf8) }
                posts += 1
                return Data(reply.utf8)
            }
        }
        #expect(posts == 1)
        #expect(try f.store.business().plans.first == f.task)
    }
}
