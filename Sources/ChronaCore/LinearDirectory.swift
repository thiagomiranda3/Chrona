import Foundation

/// A read-only workspace snapshot. Only selected names and one-way identity keys enter staffing.
public struct LinearDirectory: Sendable {
    public enum Failure: Error { case invalid, capacity, stale }
    public struct Row: Identifiable, Sendable {
        public enum Status: Sendable { case available, existing, ambiguous }
        public let id: String
        public let name: String
        public let status: Status
    }
    public let workspace: String
    public let rows: [Row]
    public let remaining: Int
    private let original: [StaffMember]

    private struct Page: Decodable {
        struct Problem: Decodable {}
        struct Result: Decodable {
            struct Workspace: Equatable, Decodable {
                let id: UUID
                let name: String
            }
            struct List: Decodable {
                struct User: Decodable {
                    let id: UUID
                    let displayName: String
                    let active, app, guest, isMe: Bool
                }
                let nodes: [User]
                let pageInfo: PlanImport.LinearPage.Connection.PageInfo
            }
            let organization: Workspace
            let users: List
        }
        let data: Result?
        let errors: [Problem]?
    }

    private static func normalized(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .folding(
                options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                locale: Locale(identifier: "en_US_POSIX"))
    }

    private init(workspace: String, roster: [StaffMember], people: [(key: String, name: String)]) {
        self.workspace = workspace
        self.original = roster
        remaining = 100 - roster.count
        let known = Set(roster.compactMap(\.directoryKey))
        let names = Set(roster.map { Self.normalized($0.name) } + ["this mac", "este mac"])
        let groups = Dictionary(grouping: people) { Self.normalized($0.name) }
        rows = people.map { person in
            let name = Self.normalized(person.name)
            let status: Row.Status
            if known.contains(person.key) {
                status = .existing
            } else if names.contains(name) || groups[name]?.count != 1 {
                status = .ambiguous
            } else {
                status = .available
            }
            return Row(id: person.key, name: person.name, status: status)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func add(_ selection: Set<String>, to book: inout BusinessBook) throws {
        guard book.roster == original else { throw Failure.stale }
        let picked = rows.filter { selection.contains($0.id) }
        guard !picked.isEmpty, picked.count == selection.count, picked.allSatisfy({ $0.status == .available })
        else { throw Failure.invalid }
        guard picked.count <= remaining else { throw Failure.capacity }
        var next = book
        next.staffing = original + picked.map { row in
            var member = StaffMember(name: row.name)
            member.directoryKey = row.id
            return member
        }
        guard next.staffingValid else { throw Failure.invalid }
        book = next
    }

    public static func read(in store: Store, token: String) async throws -> Self {
        try await read(in: store, token: token) { try await PlanConnection.readOnce($0) }
    }

    static func read(in store: Store, token: String, send: (URLRequest) async throws -> Data) async throws -> Self
    {
        guard store.mode == .professional else { throw ModeError.wrongHistory }
        let query = """
            query ChronaDirectory($after: String) {
              organization { id name }
              users(first: 50, after: $after, includeArchived: false, includeDisabled: false) {
                nodes { id displayName active app guest isMe }
                pageInfo { hasNextPage endCursor }
              }
            }
            """
        let roster = try store.business().roster
        guard roster.count < 100 else { throw Failure.capacity }
        var workspace: Page.Result.Workspace?
        var people = [(key: String, name: String)]()
        var ids = Set<UUID>()
        var cursor: String?
        var seen = Set<String>()
        for _ in 0..<10 {
            try Task.checkCancellation()
            let request = try LinearIssue.request(
                token: token, query: query, variables: cursor.map { ["after": $0] } ?? [:])
            try await store.db.write { db in
                guard try Store.value(db, "business", BusinessBook()).roster == roster else { throw Failure.stale }
                try Store.recordAccess(
                    db, client: "Linear", operation: "directory.check", permissions: ["users.read"], now: Date())
            }
            try Task.checkCancellation()
            let bytes = try await send(request)
            try Task.checkCancellation()
            guard bytes.count <= PlanImport.limit else { throw Failure.invalid }
            let page = try JSONDecoder().decode(Page.self, from: bytes)
            guard page.errors?.isEmpty != false, let result = page.data,
                result.users.nodes.count <= 50, workspace == nil || workspace == result.organization,
                result.organization.name.isWorkLabel,
                result.organization.name.rangeOfCharacter(from: .controlCharacters) == nil
            else { throw Failure.invalid }
            workspace = result.organization
            for user in result.users.nodes {
                guard ids.insert(user.id).inserted else { throw Failure.invalid }
                guard user.active, !user.guest, !user.app, !user.isMe else { continue }
                let name = user.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard StaffMember(name: name).valid, !Self.normalized(name).isEmpty else { continue }
                let key = PlanImport.key(
                    .linear, "user/" + result.organization.id.uuidString + "/" + user.id.uuidString)
                people.append((key, name))
            }
            let pageInfo = result.users.pageInfo
            if !pageInfo.hasNextPage {
                guard try store.business().roster == roster else { throw Failure.stale }
                try Task.checkCancellation()
                return Self(workspace: result.organization.name, roster: roster, people: people)
            }
            guard let next = pageInfo.endCursor, (1...2048).contains(next.utf8.count), seen.insert(next).inserted
            else { throw Failure.invalid }
            cursor = next
        }
        throw Failure.invalid
    }

    #if DEBUG
        public static func preview(roster: [StaffMember]) -> Self {
            let people = ["Andrea", "Camila", "Daniel", "Andréa", "Morgan"].enumerated().map {
                (key: PlanImport.key(.linear, "preview/\($0.offset)"), name: $0.element)
            }
            return Self(workspace: "Example", roster: roster, people: people)
        }
    #endif
}
