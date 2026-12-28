import Foundation
import GRDB

/// A single complete, saved Professional entry. Never send local task names, notes or labels.
public struct ClickUpTime: Sendable {
    public enum Failure: Error { case invalid, mismatch, busy, uncertain }
    public let entry: WorkEntry
    public let workspace: String
    public let task: String
    public let start: Int64
    public let duration: Int64

    public init(_ entry: WorkEntry, workspace: String, task: String) throws {
        guard entry.valid(at: .now), entry.seconds <= 30 * 86400,
            (1...40).contains(workspace.utf8.count), workspace.first != "0",
            workspace.utf8.allSatisfy({ (48...57).contains($0) }),
            (1...64).contains(task.utf8.count), task.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
        else { throw Failure.invalid }
        self.entry = entry
        self.workspace = workspace
        self.task = task
        start = Int64((entry.start.timeIntervalSince1970 * 1000).rounded())
        duration = Int64((entry.seconds * 1000).rounded())
    }

    private struct Destination: Decodable {
        let id, name, team_id: String
        let archived: Bool
    }
    private struct Remote: Decodable {
        struct Target: Decodable { let id: String }
        let id: String
        let start: String
        let duration: String
        let task: Target?
        let billable: Bool?
    }
    private struct Page: Decodable { let data: [Remote] }
    private struct Created: Decodable { let data: Remote }

    private var endpoint: String { "https://api.clickup.com/api/v2/team/\(workspace)/time_entries" }

    private func request(_ token: String, path: String) throws -> URLRequest {
        var request = try PlanConnection.request(.clickup, token: token, database: workspace, cursor: nil)
        guard let url = URL(string: path) else { throw Failure.invalid }
        request.url = url
        return request
    }

    public func review(in store: Store, token: String) async throws -> String {
        try await review(in: store, token: token) { try await PlanConnection.readOnce($0) }
    }

    func review(in store: Store, token: String, send: (URLRequest) async throws -> Data) async throws -> String {
        try Task.checkCancellation()
        let lookup = try request(token, path: "https://api.clickup.com/api/v2/task/" + task)
        try validate(store, writing: false)
        let target = try JSONDecoder().decode(Destination.self, from: try await send(lookup))
        guard target.id == task, target.team_id == workspace, !target.archived, target.name.isWorkLabel,
            target.name.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw Failure.mismatch }
        try Task.checkCancellation()
        let from = max(0, start - 86_400_000)
        let until = start + duration + 86_400_000
        let dates = try request(token, path: endpoint + "?start_date=\(from)&end_date=\(until)")
        let page = try JSONDecoder().decode(Page.self, from: try await send(dates))
        try Task.checkCancellation()
        for row in page.data {
            guard let at = Int64(row.start), at >= 0, let length = Int64(row.duration),
                length > 0, length <= Int64.max - at,
                at >= start + duration || at + length <= start
            else { throw Failure.busy }
        }
        return target.name
    }

    private func validate(_ store: Store, writing: Bool) throws {
        guard store.mode == .professional else { throw ModeError.wrongHistory }
        try store.db.write { db in
            guard try WorkEntry.fetchOne(db, key: entry.id) == entry else { throw WorkError.stale }
            if let id = entry.planID {
                let book = try Store.value(db, "business", BusinessBook())
                guard let plan = book.plans.first(where: { $0.id == id }),
                    plan.sourceKey == nil || plan.sourceKey == PlanImport.key(.clickup, task)
                else { throw Failure.mismatch }
            }
            try Store.recordAccess(
                db, client: "ClickUp", operation: writing ? "time.create" : "time.check",
                permissions: writing ? ["time.create"] : ["tasks.read", "time.read"], now: Date())
        }
    }

    private actor Attempts {
        var ids = Set<String>()
        func begin(_ id: String) throws {
            guard ids.insert(id).inserted else { throw Failure.busy }
        }
        func end(_ id: String) { ids.remove(id) }
    }
    private static let attempts = Attempts()

    public func create(in store: Store, token: String, confirmedName: String) async throws -> String {
        try await create(in: store, token: token, confirmedName: confirmedName) {
            try await PlanConnection.readOnce($0)
        }
    }

    func create(in store: Store, token: String, confirmedName: String, send: (URLRequest) async throws -> Data)
        async throws -> String
    {
        try await Self.attempts.begin(entry.id)
        do {
            guard try await review(in: store, token: token, send: send) == confirmedName else {
                throw Failure.mismatch
            }
            var post = try request(token, path: endpoint)
            post.httpMethod = "POST"
            post.setValue("application/json", forHTTPHeaderField: "Content-Type")
            post.httpBody = try JSONSerialization.data(withJSONObject: [
                "tid": task, "start": start, "duration": duration, "billable": entry.billable == true,
            ])
            try Task.checkCancellation()
            try validate(store, writing: true)
            try Task.checkCancellation()
            let created: Remote
            do {
                created = try JSONDecoder().decode(Created.self, from: try await send(post)).data
                guard created.task?.id == task, Int64(created.start) == start,
                    Int64(created.duration) == duration, created.billable == (entry.billable == true),
                    (1...64).contains(created.id.utf8.count),
                    created.id.utf8.allSatisfy({ (48...57).contains($0) })
                else { throw Failure.uncertain }
            } catch { throw Failure.uncertain }
            await Self.attempts.end(entry.id)
            return created.id
        } catch {
            await Self.attempts.end(entry.id)
            throw error
        }
    }
}
