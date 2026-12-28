import Foundation
import GRDB

/// A one-shot Professional export. The destination is transient and stays out of the access log.
public struct ZapierEntry: Sendable {
    public enum Failure: Error { case invalid, used, uncertain }
    private actor Review {
        private var used = false
        func consume() throws {
            guard !used else { throw Failure.used }
            used = true
        }
    }
    private let review = Review()
    private enum Source: Sendable {
        case time(WorkEntry)
        case plan(WorkPlan)
    }
    private let source: Source
    private let endpoint: URL
    private let body: Data
    private let scopes: [String]
    public var preview: String { String(decoding: body, as: UTF8.self) }

    private struct Payload: Encodable {
        let event = "chrona.time_entry"
        let start_utc: String
        let duration_ms: Int64
        let billable: Bool
        let title: String?
        let project: String?
    }

    private struct PlanPayload: Encodable {
        let event = "chrona.planned_task"
        let status: String
        let title: String?
        let project: String?
        let due_date: String?
        let estimate_minutes: Int?
    }

    private static func destination(_ hook: String) throws -> URL {
        let prefix = "https://hooks.zapier.com/hooks/catch/"
        guard hook.utf8.count <= 256, hook.hasPrefix(prefix), let endpoint = URL(string: hook)
        else { throw Failure.invalid }
        var parts = hook.dropFirst(prefix.count).split(separator: "/", omittingEmptySubsequences: false)
        if parts.last == "" { parts.removeLast() }
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty,
            parts[0].utf8.allSatisfy({ (48...57).contains($0) }),
            parts[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") })
        else { throw Failure.invalid }

        return endpoint
    }

    private static func encode(_ payload: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(payload)
    }

    public init(_ entry: WorkEntry, hook: String, title: Bool, project: Bool) throws {
        guard entry.valid(at: .now), !project || !entry.project.isEmpty else { throw Failure.invalid }
        endpoint = try Self.destination(hook)
        let payload = Payload(
            start_utc: entry.start.ISO8601Format(.init(includingFractionalSeconds: true)),
            duration_ms: Int64((entry.seconds * 1000).rounded()), billable: entry.billable == true,
            title: title ? entry.title : nil, project: project ? entry.project : nil)
        body = try Self.encode(payload)
        source = .time(entry)
        var permissions = ["time.share", "billable.share"]
        if title { permissions.append("title.share") }
        if project { permissions.append("project.share") }
        scopes = permissions
    }

    public init(
        _ plan: WorkPlan, hook: String, title: Bool, project: Bool, due: Bool, estimate: Bool,
        timeZone: TimeZone = .current
    ) throws {
        guard plan.valid, !project || !plan.project.isEmpty else { throw Failure.invalid }
        endpoint = try Self.destination(hook)
        source = .plan(plan)
        var permissions = ["status.share"]
        if title { permissions.append("title.share") }
        if project { permissions.append("project.share") }
        if due { permissions.append("due.share") }
        if estimate { permissions.append("estimate.share") }
        scopes = permissions

        // Planner dates are local calendar days. Converting midnight to UTC can change the date.
        var date: String?
        if due {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = timeZone
            let parts = cal.dateComponents([.era, .year, .month, .day], from: plan.due)
            guard parts.era == 1, let year = parts.year, (1...9999).contains(year),
                let month = parts.month, let day = parts.day
            else { throw Failure.invalid }
            date = String(format: "%04d-%02d-%02d", year, month, day)
        }
        body = try Self.encode(
            PlanPayload(
                status: plan.done ? "done" : "open", title: title ? plan.title : nil,
                project: project ? plan.project : nil, due_date: date,
                estimate_minutes: estimate ? plan.minutes : nil))
    }

    public func send(in store: Store) async throws {
        try await send(in: store) { try await PlanConnection.readOnce($0) }
    }

    func send(in store: Store, post: (URLRequest) async throws -> Data) async throws {
        guard store.mode == .professional else { throw ModeError.wrongHistory }
        try Task.checkCancellation()
        try await review.consume()
        try Task.checkCancellation()
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        try await store.db.write { db in
            let operation: String
            switch source {
            case .time(let entry):
                guard try WorkEntry.fetchOne(db, key: entry.id) == entry else { throw WorkError.stale }
                operation = "time.share"
            case .plan(let plan):
                let book = try Store.value(db, "business", BusinessBook())
                guard book.plans.contains(plan) else { throw WorkError.stale }
                operation = "plan.share"
            }
            try Store.recordAccess(db, client: "Zapier", operation: operation, permissions: scopes, now: .now)
        }
        try Task.checkCancellation()
        do { _ = try await post(request) } catch { throw Failure.uncertain }
    }
}
