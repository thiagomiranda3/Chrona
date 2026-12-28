import Foundation

/// Only the reviewed title and team ID leave the Mac when creating an issue.
public struct LinearIssue: Sendable {
    public struct Team: Decodable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let name: String
        var valid: Bool {
            name.isWorkLabel && name.rangeOfCharacter(from: .controlCharacters) == nil
        }
    }
    public struct Receipt: Sendable {
        public let identifier: String
        public let linked: Bool
    }
    public typealias Failure = IssueCreationFailure

    public let plan: WorkPlan
    public let team: Team
    public let title: String
    public init(_ plan: WorkPlan, team: Team, title: String) throws {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard team.valid, !plan.done, plan.sourceKey == nil, plan.valid, clean.isWorkLabel,
            clean.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw Failure.invalid }
        self.plan = plan
        self.team = team
        self.title = clean
    }

    private struct Response: Decodable {
        struct Problem: Decodable {}
        struct Result: Decodable {
            struct List: Decodable {
                let nodes: [Team]
                let pageInfo: PlanImport.LinearPage.Connection.PageInfo
            }
            struct Creation: Decodable {
                struct Issue: Decodable {
                    let id: UUID
                    let identifier, title: String
                    let team: Team
                }
                let success: Bool
                let issue: Issue?
            }
            let teams: List?
            let team: Team?
            let issueCreate: Creation?
        }
        let errors: [Problem]?
        let data: Result?
        static func read(_ bytes: Data) throws -> Result {
            let value = try JSONDecoder().decode(Self.self, from: bytes)
            guard value.errors?.isEmpty != false, let data = value.data else { throw Failure.invalid }
            return data
        }
    }

    static func request(token: String, query: String, variables: [String: Any]) throws -> URLRequest {
        var request = try PlanConnection.request(.linear, token: token, database: "", cursor: nil)
        request.httpBody = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        return request
    }

    public static func teams(in store: Store, for plan: WorkPlan, token: String) async throws -> [Team] {
        try await teams(in: store, for: plan, token: token) { try await PlanConnection.readOnce($0) }
    }

    static func teams(in store: Store, for plan: WorkPlan, token: String, send: (URLRequest) async throws -> Data)
        async throws -> [Team]
    {
        let query = """
            query ChronaTeams($after: String) {
              teams(first: 50, after: $after, includeArchived: false) {
                nodes { id name }
                pageInfo { hasNextPage endCursor }
              }
            }
            """
        var result = [Team]()
        var known = Set<UUID>()
        var cursor: String?
        var seen = Set<String>()
        for _ in 0..<10 {
            try Task.checkCancellation()
            let request = try Self.request(
                token: token, query: query, variables: cursor.map { ["after": $0] } ?? [:])
            try store.validateIssue(plan, source: .linear, writing: false)
            guard let list = try Response.read(await send(request)).teams, list.nodes.count <= 50 else {
                throw Failure.invalid
            }
            try Task.checkCancellation()
            for team in list.nodes {
                guard team.valid, known.insert(team.id).inserted else { throw Failure.invalid }
                result.append(team)
            }
            if !list.pageInfo.hasNextPage {
                return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }
            guard let next = list.pageInfo.endCursor, (1...2048).contains(next.utf8.count),
                seen.insert(next).inserted
            else { throw Failure.invalid }
            cursor = next
        }
        throw Failure.invalid
    }

    public func create(in store: Store, token: String) async throws -> Receipt {
        try await create(in: store, token: token) { try await PlanConnection.readOnce($0) }
    }

    func create(in store: Store, token: String, send: (URLRequest) async throws -> Data) async throws -> Receipt {
        try await IssueCreation.pending.reserve(plan.id)
        do {
            let receipt = try await submit(in: store, token: token, send: send)
            await IssueCreation.pending.release(plan.id)
            return receipt
        } catch {
            await IssueCreation.pending.release(plan.id)
            throw error
        }
    }

    private func submit(in store: Store, token: String, send: (URLRequest) async throws -> Data) async throws
        -> Receipt
    {
        try Task.checkCancellation()
        let check = try Self.request(
            token: token, query: "query ChronaTeam($id: String!) { team(id: $id) { id name } }",
            variables: ["id": team.id.uuidString.lowercased()])
        let query = """
            mutation ChronaIssue($input: IssueCreateInput!) {
              issueCreate(input: $input) { success issue { id identifier title team { id name } } }
            }
            """
        let post = try Self.request(
            token: token, query: query,
            variables: ["input": ["teamId": team.id.uuidString.lowercased(), "title": title]])
        try store.validateIssue(plan, source: .linear, writing: false)
        guard try Response.read(await send(check)).team == team else { throw Failure.changed }
        try Task.checkCancellation()
        try store.validateIssue(plan, source: .linear, writing: true)
        try Task.checkCancellation()
        let issue: Response.Result.Creation.Issue
        do {
            guard let creation = try Response.read(await send(post)).issueCreate, creation.success,
                let value = creation.issue, value.team == team, value.title == title,
                value.identifier.isWorkLabel, value.identifier.rangeOfCharacter(from: .controlCharacters) == nil
            else { throw Failure.uncertain }
            issue = value
        } catch { throw Failure.uncertain }
        // A successful provider mutation cannot be rolled back if the local history changed.
        var linked = false
        if !Task.isCancelled {
            linked = (try? store.linkIssue(plan, digest: PlanImport.key(.linear, issue.id.uuidString))) == true
        }
        return Receipt(identifier: issue.identifier, linked: linked)
    }
}

public enum IssueCreationFailure: Error { case invalid, changed, uncertain }

/// An open local task may have just one issue creation in flight across all providers.
actor IssueCreation {
    static let pending = IssueCreation()
    private var plans = Set<String>()
    func reserve(_ id: String) throws {
        guard plans.insert(id).inserted else { throw IssueCreationFailure.changed }
    }
    func release(_ id: String) { plans.remove(id) }
}

extension Store {
    func validateIssue(_ plan: WorkPlan, source: PlanImport.Source, writing: Bool) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        try db.write { db in
            let book = try Self.value(db, "business", BusinessBook())
            guard plan.sourceKey == nil, !plan.done, book.plans.contains(plan) else {
                throw IssueCreationFailure.changed
            }
            let client: String
            let read: String
            switch source {
            case .linear: (client, read) = ("Linear", "teams")
            case .github: (client, read) = ("GitHub", "metadata")
            case .gitlab: (client, read) = ("GitLab", "metadata")
            case .notion: (client, read) = ("Notion", "data_sources")
            case .todoist: (client, read) = ("Todoist", "projects")
            case .asana: (client, read) = ("Asana", "projects")
            case .clickup: (client, read) = ("ClickUp", "lists")
            default: throw IssueCreationFailure.invalid
            }
            let task = source == .asana || source == .clickup || source == .todoist
            let operation = source == .notion ? "page.create" : (task ? "task.create" : "issue.create")
            let permission = source == .notion ? "pages.create" : (task ? "tasks.create" : "issues.create")
            try Self.recordAccess(db, client: client, operation: writing ? operation : read + ".check",
                permissions: writing ? [permission] : [read + ".read"], now: Date())
        }
    }

    func linkIssue(_ plan: WorkPlan, digest: String) throws -> Bool {
        guard mode == .professional else { throw ModeError.wrongHistory }
        return try db.write { db in
            var book = try Self.value(db, "business", BusinessBook())
            guard let index = book.plans.firstIndex(of: plan), plan.sourceKey == nil,
                !book.plans.contains(where: { $0.sourceKey == digest })
            else { return false }
            book.plans[index].sourceKey = digest
            try Self.put(db, "business", JSONEncoder().encode(book))
            return true
        }
    }
}
