import Foundation

/// One title for one GitLab.com project. The credential stays outside the review.
public struct GitLabIssueDraft: Sendable {
    public typealias Failure = IssueCreationFailure
    public struct Project: Sendable, Decodable, Equatable {
        public let id: Int64
        public let name: String
        public let visibility: String
        let archived: Bool
        let issues: String
        let deletion: String?

        enum CodingKeys: String, CodingKey {
            case id, visibility, archived
            case name = "path_with_namespace"
            case issues = "issues_access_level"
            case deletion = "marked_for_deletion_on"
        }
        var available: Bool {
            let parts = name.split(separator: "/", omittingEmptySubsequences: false)
            return id > 0 && !archived && deletion == nil
                && ["public", "internal", "private"].contains(visibility)
                && ["enabled", "private"].contains(issues) && name.utf8.count <= 512 && parts.count >= 2
                && parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
                && name.utf8.allSatisfy { (33...126).contains($0) }
        }
    }
    public let plan: WorkPlan
    public let project: Project
    public let title: String

    public init(_ plan: WorkPlan, project: Project, title: String) throws {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard project.available, plan.valid, plan.sourceKey == nil, !plan.done,
            clean.isWorkLabel, clean.count <= 175, clean.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw Failure.invalid }
        self.plan = plan
        self.project = project
        self.title = clean
    }

    private static func request(_ id: String, token: String, title: String? = nil) throws -> URLRequest {
        guard let number = Int64(id), number > 0, String(number) == id,
            token.hasPrefix("glpat-"), (7...4096).contains(token.utf8.count),
            token.utf8.allSatisfy({ (33...126).contains($0) }),
            let url = URL(string: "https://gitlab.com/api/v4/projects/" + id)
        else { throw Failure.invalid }
        var request = URLRequest(url: url)
        request.setValue("Chrona-macOS", forHTTPHeaderField: "User-Agent")
        request.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")
        if let title {
            request.url = url.appendingPathComponent("issues")
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(["title": title])
        }
        return request
    }

    public static func check(_ id: String, plan: WorkPlan, store: Store, token: String) async throws -> Project {
        try await check(id, plan: plan, store: store, token: token) { try await PlanConnection.readOnce($0) }
    }

    static func check(
        _ id: String, plan: WorkPlan, store: Store, token: String, send: (URLRequest) async throws -> Data
    ) async throws -> Project {
        try Task.checkCancellation()
        let request = try request(id, token: token)
        try store.validateIssue(plan, source: .gitlab, writing: false)
        try Task.checkCancellation()
        let response = try await send(request)
        try Task.checkCancellation()
        let project = try JSONDecoder().decode(Project.self, from: response)
        guard project.available, String(project.id) == id else { throw Failure.changed }
        return project
    }

    public func create(in store: Store, token: String) async throws -> (number: Int64, linked: Bool) {
        try await create(in: store, token: token) { request in
            if request.httpMethod == "POST" {
                return try await PlanConnection.createIssue(request, source: .gitlab)
            }
            return try await PlanConnection.readOnce(request)
        }
    }

    func create(in store: Store, token: String, send: (URLRequest) async throws -> Data) async throws
        -> (number: Int64, linked: Bool)
    {
        try await IssueCreation.pending.reserve(plan.id)
        do {
            let id = String(project.id)
            let current = try await Self.check(id, plan: plan, store: store, token: token, send: send)
            guard current == project else { throw Failure.changed }
            let request = try Self.request(id, token: token, title: title)
            try Task.checkCancellation()
            try store.validateIssue(plan, source: .gitlab, writing: true)
            try Task.checkCancellation()
            let issue: PlanImport.GitLabIssue
            do {
                let response = try await send(request)
                issue = try JSONDecoder().decode(PlanImport.GitLabIssue.self, from: response)
                guard issue.project_id == project.id, issue.id > 0, issue.iid > 0, issue.title == title,
                    issue.state == "opened", issue.issue_type == "issue", !issue.confidential
                else { throw Failure.uncertain }
            } catch { throw Failure.uncertain }
            let key = PlanImport.key(.gitlab, String(issue.id))
            let linked = !Task.isCancelled && (try? store.linkIssue(plan, digest: key)) == true
            await IssueCreation.pending.release(plan.id)
            return (issue.iid, linked)
        } catch {
            await IssueCreation.pending.release(plan.id)
            throw error
        }
    }
}
