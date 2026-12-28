import Foundation
import Testing

@testable import ChronaCore

private struct DirectoryFixture {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let org = UUID()
    let id = UUID()
    let store: Store
    let token = "lin_api_example"
    init() throws { store = try Store(url: dir.appending(path: "roster.sqlite"), mode: .professional) }
    func finish() { try? FileManager.default.removeItem(at: dir) }
    func user(_ name: String, _ uuid: UUID = UUID(), flag: String? = nil) -> [String: Any] {
        var row: [String: Any] = [
            "id": uuid.uuidString, "displayName": name, "active": true, "app": false, "guest": false,
            "isMe": false,
        ]
        if let flag { row[flag] = flag != "active" }
        return row
    }
    func page(_ users: [[String: Any]], cursor: String? = nil, orgID: UUID? = nil, partial: Bool = false) throws
        -> Data
    {
        var info: [String: Any] = ["hasNextPage": cursor != nil]
        info["endCursor"] = cursor
        let group = ["name": "Studio", "id": (orgID ?? org).uuidString]
        let people: [String: Any] = ["nodes": users, "pageInfo": info]
        var result: [String: Any] = ["data": ["organization": group, "users": people]]
        if partial { result["errors"] = [["message": "problem"]] }
        return try JSONSerialization.data(withJSONObject: result)
    }
}

@Test func linearDirectoryReadsOnlyTheRosterAndPersistsReviewedNames() async throws {
    let f = try DirectoryFixture()
    defer { f.finish() }
    var initial = BusinessBook()
    var local = StaffMember(name: "Private member", role: "Operations", minutes: 45)
    local.hourlyCost = 100
    try initial.configure(local)
    try f.store.saveBusiness(initial, replacing: BusinessBook())
    var calls = 0
    let directory = try await LinearDirectory.read(in: f.store, token: f.token) { request in
        #expect(request.url?.absoluteString == "https://api.linear.app/graphql")
        #expect(request.httpMethod == "POST" && request.value(forHTTPHeaderField: "Authorization") == f.token)
        let data = try #require(request.httpBody)
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let query = try #require(fields["query"] as? String)
        #expect(query.contains("users(") && !query.contains("email") && !query.contains("mutation"))
        #expect(!String(decoding: data, as: UTF8.self).contains(local.name))
        let variables = try #require(fields["variables"] as? [String: String])
        #expect(variables == (calls == 0 ? [:] : ["after": "next"]))
        calls += 1
        if calls == 1 {
            return try f.page(
                [
                    f.user(" Ava ", f.id), f.user("Me", flag: "isMe"), f.user("Bot", flag: "app"),
                    f.user("Guest", flag: "guest"), f.user("Inactive", flag: "active"), f.user("André"),
                ], cursor: "next")
        }
        return try f.page([f.user("private  MEMBER"), f.user("Andre"), f.user("Taylor"), f.user("bad\nname")])
    }
    #expect(calls == 2 && directory.workspace == "Studio" && directory.remaining == 98)
    #expect(directory.rows.filter { $0.status == .available }.map(\.name) == ["Ava", "Taylor"])
    #expect(directory.rows.filter { $0.status == .ambiguous }.count == 3)
    #expect(try f.store.business() == initial)
    #expect(try f.store.accesses().map(\.operation) == ["directory.check", "directory.check"])
    let ava = try #require(directory.rows.first(where: { $0.name == "Ava" }))
    let blocked = try #require(directory.rows.first(where: { $0.status == .ambiguous }))
    var book = initial
    for keys: Set<String> in [[], [ava.id, blocked.id], [ava.id, "unknown"]] {
        #expect(throws: LinearDirectory.Failure.invalid) { try directory.add(keys, to: &book) }
        #expect(book == initial)
    }
    try directory.add([ava.id], to: &book)
    #expect(book.roster.count == 3 && book.roster[1] == local)
    var member = book.roster[2]
    #expect(member.name == "Ava" && member.minutes == 480 && member.hourlyCost == nil && member.reported.isEmpty)
    #expect(!String(decoding: try JSONEncoder().encode(book), as: UTF8.self).contains(f.id.uuidString))
    member.name = "Local edit"
    try book.configure(member)
    try f.store.saveBusiness(book, replacing: initial)
    let again = try await LinearDirectory.read(in: f.store, token: f.token) { _ in
        try f.page([f.user("Different", f.id)])
    }
    #expect(again.rows.first?.status == .existing)
    #expect(throws: LinearDirectory.Failure.stale) { try directory.add([ava.id], to: &book) }
    #expect(try f.store.business() == book)
}

@Test func linearDirectoryRejectsTruncatedPagesAndWrongHistory() async throws {
    let f = try DirectoryFixture()
    defer { f.finish() }
    let personal = try Store(url: f.dir.appending(path: "personal.sqlite"))
    await #expect(throws: ModeError.wrongHistory) {
        try await LinearDirectory.read(in: personal, token: f.token) { _ in
            Issue.record("Personal directory read")
            return Data()
        }
    }
    for fault in ["duplicate", "moved", "error", "loop", "empty"] {
        var calls = 0
        await #expect(throws: LinearDirectory.Failure.invalid) {
            try await LinearDirectory.read(in: f.store, token: f.token) { _ in
                calls += 1
                if calls == 1 { return try f.page([f.user("A", f.id)], cursor: fault == "empty" ? "" : "next") }
                return try f.page(
                    [f.user("B", fault == "duplicate" ? f.id : UUID())],
                    cursor: fault == "loop" ? "next" : nil, orgID: fault == "moved" ? UUID() : f.org,
                    partial: fault == "error")
            }
        }
        #expect(calls <= 2)
    }
    #expect(try f.store.business() == BusinessBook())
}

@Test func linearDirectoryCancelsAndProtectsConcurrentRosterEdits() async throws {
    let f = try DirectoryFixture()
    defer { f.finish() }
    await #expect(throws: CancellationError.self) {
        try await Task {
            try await LinearDirectory.read(in: f.store, token: f.token) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return try f.page([f.user("A")])
            }
        }.value
    }
    var book = BusinessBook()
    book.staffing = book.roster + (1...98).map { StaffMember(name: "Person \($0)") }
    await #expect(throws: LinearDirectory.Failure.stale) {
        try await LinearDirectory.read(in: f.store, token: f.token) { _ in
            try f.store.saveBusiness(book, replacing: BusinessBook())
            return try f.page([f.user("A")])
        }
    }
    let snapshot = try await LinearDirectory.read(in: f.store, token: f.token) { _ in
        try f.page([f.user("A"), f.user("B")])
    }
    #expect(snapshot.remaining == 1)
    #expect(throws: LinearDirectory.Failure.capacity) { try snapshot.add(Set(snapshot.rows.map(\.id)), to: &book) }
    #expect(try f.store.business() == book)
}
