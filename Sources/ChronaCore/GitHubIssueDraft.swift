import Foundation

/// One reviewed title. A repository ID and its current visibility are checked again before posting.
public struct GitHubIssueDraft: Sendable {
    public typealias Failure = IssueCreationFailure
    public struct Repository: Decodable, Sendable, Equatable {
        public let id: Int64
        public let name: String
        public let visibility: String
        let archived, disabled, hasIssues: Bool
        enum CodingKeys: String, CodingKey {
            case id, visibility, archived, disabled
            case name = "full_name"
            case hasIssues = "has_issues"
        }
        var available: Bool {
            id > 0 && !archived && !disabled && hasIssues
                && ["public", "internal", "private"].contains(visibility)
        }
    }
    public struct Receipt: Sendable {
        public let number: Int
        public let linked: Bool
    }
    public let plan: WorkPlan
    public let repo: Repository
    public let title: String

    public init(_ plan: WorkPlan, repo: Repository, title: String) throws {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard repo.available, plan.valid, plan.sourceKey == nil, !plan.done,
            clean.isWorkLabel, clean.count <= 175, clean.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw Failure.invalid }
        self.plan = plan
        self.repo = repo
        self.title = clean
    }

    private static func request(_ name: String, token: String, title: String? = nil) throws -> URLRequest {
        guard token.hasPrefix("github_pat_"), token.count > "github_pat_".count else { throw Failure.invalid }
        var request = try PlanConnection.request(.github, token: token, database: name, cursor: nil)
        guard let url = request.url, var path = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw Failure.invalid
        }
        path.queryItems = nil
        if let title {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(["title": title])
        } else {
            path.path = "/repos/" + name
        }
        guard let destination = path.url else { throw Failure.invalid }
        request.url = destination
        return request
    }

    public static func check(_ name: String, plan: WorkPlan, store: Store, token: String) async throws
        -> Repository
    {
        try await check(name, plan: plan, store: store, token: token) { try await PlanConnection.readOnce($0) }
    }

    static func check(
        _ name: String, plan: WorkPlan, store: Store, token: String, send: (URLRequest) async throws -> Data
    ) async throws -> Repository {
        try Task.checkCancellation()
        let request = try request(name, token: token)
        try store.validateIssue(plan, source: .github, writing: false)
        try Task.checkCancellation()
        let response = try await send(request)
        try Task.checkCancellation()
        let repository = try JSONDecoder().decode(Repository.self, from: response)
        guard repository.available, repository.name.utf8.allSatisfy({ $0 < 128 }),
            name.lowercased() == repository.name.lowercased()
        else { throw Failure.changed }
        return repository
    }

    public func create(in store: Store, token: String) async throws -> Receipt {
        try await create(in: store, token: token) { request in
            if request.httpMethod == "POST" { return try await PlanConnection.createIssue(request, source: .github) }
            return try await PlanConnection.readOnce(request)
        }
    }

    func create(in store: Store, token: String, send: (URLRequest) async throws -> Data) async throws -> Receipt {
        try await IssueCreation.pending.reserve(plan.id)
        do {
            let checked = try await Self.check(repo.name, plan: plan, store: store, token: token, send: send)
            guard checked == repo else { throw Failure.changed }
            let post = try Self.request(repo.name, token: token, title: title)
            try Task.checkCancellation()
            try store.validateIssue(plan, source: .github, writing: true)
            try Task.checkCancellation()
            let receipt = try await submit(post, store: store, send: send)
            await IssueCreation.pending.release(plan.id)
            return receipt
        } catch {
            await IssueCreation.pending.release(plan.id)
            throw error
        }
    }

    private func submit(_ request: URLRequest, store: Store, send: (URLRequest) async throws -> Data) async throws
        -> Receipt
    {
        struct Confirmation: Decodable {
            let repository_url: String
        }
        let issue: PlanImport.GitHubIssue
        do {
            let data = try await send(request)
            let source = try JSONDecoder().decode(Confirmation.self, from: data)
            issue = try JSONDecoder().decode(PlanImport.GitHubIssue.self, from: data)
            guard source.repository_url == "https://api.github.com/repos/" + repo.name,
                issue.id > 0, issue.number > 0, issue.title == title,
                issue.state == "open", issue.pull_request == nil
            else { throw Failure.uncertain }
        } catch { throw Failure.uncertain }
        let digest = PlanImport.key(.github, String(issue.id))
        let linked = !Task.isCancelled && (try? store.linkIssue(plan, digest: digest)) == true
        return Receipt(number: issue.number, linked: linked)
    }
}
