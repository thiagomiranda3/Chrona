import Foundation
import GRDB

/// A reviewed time log for one GitLab.com issue. No local text goes into the remote summary.
public struct GitLabTime: Sendable {
    public enum Failure: Error { case invalid, mismatch, duplicate, uncertain }
    public struct Account: Sendable, Decodable, Equatable {
        let id: String
        public let username: String
    }
    public struct Review: Sendable, Equatable {
        public let project: GitLabIssueDraft.Project
        public let account: Account
        public let title: String
        let entry: WorkEntry
        let issueID: Int64
        let number: Int64
        fileprivate var globalID: String { "gid://gitlab/Issue/\(issueID)" }
    }
    public let entry: WorkEntry
    public let project: String
    public let number: String
    public let seconds: Int
    public let start: Date
    public init(_ entry: WorkEntry, project: String, number: String) throws {
        guard entry.valid(at: .now), entry.seconds >= 1, entry.seconds <= 30 * 86400,
            let id = Int64(project), id > 0, project == String(id),
            let issue = Int64(number), issue > 0, number == String(issue)
        else { throw Failure.invalid }
        self.entry = entry
        self.project = project
        self.number = number
        self.seconds = Int(entry.seconds.rounded(.down))
        start = Date(timeIntervalSince1970: entry.start.timeIntervalSince1970.rounded(.down))
    }

    private struct Payload<Value: Decodable>: Decodable {
        struct Problem: Decodable {}
        let data: Value?
        let errors: [Problem]?

        static func read(_ data: Data) throws -> Value {
            let payload = try JSONDecoder().decode(Self.self, from: data)
            guard payload.errors?.isEmpty != false, let result = payload.data else { throw Failure.mismatch }
            return result
        }
    }
    private struct Viewer: Decodable { let currentUser: Account }
    private struct Created: Decodable {
        struct Result: Decodable {
            let errors: [String]
            let timelog: Log
        }
        struct Log: Decodable {
            struct Issue: Decodable { let id: String }
            let id: String
            let issue: Issue
            let user: Account
            let summary: String
            let timeSpent: Int
            let spentAt: String
        }
        let timelogCreate: Result
    }

    private func graph(_ token: String, review: Review? = nil) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "https://gitlab.com/api/graphql")!)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("Chrona-macOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let review {
            let mutation = """
                mutation LogTime($input: TimelogCreateInput!) {
                  timelogCreate(input: $input) {
                    errors timelog { id issue { id } user { id username } summary spentAt timeSpent }
                  }
                }
                """
            let input = [
                "issuableId": review.globalID, "spentAt": start.ISO8601Format(),
                "timeSpent": "\(seconds)s", "summary": "Chrona",
            ]
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "query": mutation, "variables": ["input": input],
            ])
        } else {
            request.httpBody = try JSONEncoder().encode(["query": "query Viewer { currentUser { id username } }"])
        }
        return request
    }

    // Reserve in the same transaction as the final stale-entry check. A transport interruption
    // can happen after GitLab commits, so even an unconfirmed attempt blocks automatic retries.
    private func validate(_ store: Store, issue: Int64? = nil, writing: Bool = false) throws {
        guard store.mode == .professional else { throw ModeError.wrongHistory }
        try store.db.write { db in
            try Task.checkCancellation()
            guard try WorkEntry.fetchOne(db, key: entry.id) == entry else { throw WorkError.stale }
            if let id = entry.planID {
                let book = try Store.value(db, "business", BusinessBook())
                guard let plan = book.plans.first(where: { $0.id == id }) else { throw WorkError.stale }
                if let source = plan.sourceKey, let issue,
                    source != PlanImport.key(.gitlab, String(issue))
                {
                    throw Failure.mismatch
                }
            }
            let key = "gitLabTime.v1"
            var attempts = try Store.value(db, key, [String]())
            let digest = PlanImport.key(.gitlab, "time/" + entry.id)
            guard !attempts.contains(digest) else { throw Failure.duplicate }
            if writing {
                attempts.append(digest)
                try Store.put(db, key, JSONEncoder().encode(Array(attempts.suffix(1000))))
            }
            if issue == nil || writing {
                try Store.recordAccess(
                    db, client: "GitLab", operation: writing ? "time.create" : "time.check",
                    permissions: writing ? ["time.create"] : ["issues.read", "profile.read"], now: .now)
            }
        }
    }

    public func review(in store: Store, token: String) async throws -> Review {
        try await review(in: store, token: token) { try await PlanConnection.readOnce($0) }
    }

    func review(in store: Store, token: String, send: (URLRequest) async throws -> Data) async throws -> Review {
        try Task.checkCancellation()
        var request = try GitLabIssueDraft.request(project, token: token)
        try validate(store)
        try Task.checkCancellation()
        let target = try JSONDecoder().decode(GitLabIssueDraft.Project.self, from: try await send(request))
        try Task.checkCancellation()
        guard target.available, String(target.id) == project, let url = request.url else { throw Failure.mismatch }
        request.url = url.appendingPathComponent("issues").appendingPathComponent(number)
        let issue = try JSONDecoder().decode(PlanImport.GitLabIssue.self, from: try await send(request))
        try Task.checkCancellation()
        guard issue.id > 0, String(issue.iid) == number, issue.project_id == target.id,
            issue.state == "opened", issue.issue_type == "issue", !issue.confidential,
            issue.title.isWorkLabel, issue.title.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw Failure.mismatch }
        try validate(store, issue: issue.id)
        let account = try Payload<Viewer>.read(try await send(graph(token))).currentUser
        try Task.checkCancellation()
        guard account.id.wholeMatch(of: /gid:\/\/gitlab\/User\/[1-9][0-9]*/) != nil,
            account.username.wholeMatch(of: /[a-zA-Z0-9_.-]{1,255}/) != nil
        else { throw Failure.mismatch }
        return Review(
            project: target, account: account, title: issue.title, entry: entry, issueID: issue.id,
            number: issue.iid)
    }

    public func create(in store: Store, token: String, confirmed: Review) async throws {
        try await create(in: store, token: token, confirmed: confirmed) { try await PlanConnection.readOnce($0) }
    }

    func create(in store: Store, token: String, confirmed: Review, send: (URLRequest) async throws -> Data)
        async throws
    {
        guard try await review(in: store, token: token, send: send) == confirmed else { throw Failure.mismatch }
        let post = try graph(token, review: confirmed)
        try validate(store, issue: confirmed.issueID, writing: true)
        do {
            try Task.checkCancellation()
            let result = try Payload<Created>.read(try await send(post)).timelogCreate
            let log = result.timelog
            let date = Self.receiptDate(log.spentAt)
            guard result.errors.isEmpty, log.issue.id == confirmed.globalID,
                log.id.wholeMatch(of: /(?:gid:\/\/gitlab\/Timelog\/)?[1-9][0-9]*/) != nil,
                log.user == confirmed.account, log.summary == "Chrona", log.timeSpent == seconds, date == start
            else { throw Failure.uncertain }
        } catch { throw Failure.uncertain }
    }

    /// GitLab returns complete ISO timestamps. Require a zone and the same whole-second precision we sent.
    static func receiptDate(_ text: String) -> Date? {
        guard text.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.0{1,9})?(?:Z|[+-][0-9]{2}:[0-9]{2})/) != nil
        else { return nil }
        let stamp = text.split(separator: ".", maxSplits: 1)
        let seconds = stamp.count == 2 ? String(stamp[0]) + String(stamp[1].drop(while: { $0 == "0" })) : text
        return try? Date(seconds, strategy: Date.ISO8601FormatStyle())
    }

    #if DEBUG
        public var preview: Review {
            let target = GitLabIssueDraft.Project(
                id: 42, name: "studio/design", visibility: "public",
                archived: false, issues: "enabled", deletion: nil)
            let account = Account(id: "gid://gitlab/User/1", username: "designer")
            return Review(
                project: target, account: account, title: "Accessibility review", entry: entry,
                issueID: 123, number: 17)
        }
    #endif
}
