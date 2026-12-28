import Foundation
import Testing

@testable import ChronaCore

@Test func gitHubIssueReadUsesAnOptionalCredentialAndAConstrainedPath() throws {
    let repo = "sample-owner/repo.one"
    let request = try PlanConnection.request(.github, token: "", database: repo, cursor: nil)
    #expect(request.httpMethod == "GET" && request.httpBody == nil)
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    #expect(
        request.url?.absoluteString
            == "https://api.github.com/repos/sample-owner/repo.one/issues?state=open&per_page=50&page=1")
    #expect(request.value(forHTTPHeaderField: "X-GitHub-Api-Version") == "2026-03-10")
    let token = "github_pat_fixture"
    let privateRead = try PlanConnection.request(.github, token: token, database: repo, cursor: "2")
    #expect(privateRead.value(forHTTPHeaderField: "Authorization") == "Bearer " + token)
    #expect(privateRead.url?.absoluteString.hasSuffix("page=2") == true)
    #expect(privateRead.url?.absoluteString.contains(token) == false)
    for path in [
        "", "owner", "/repo", "org/.", "../repo", "owner/foo%2Fbar", "owner/foo/bar", "org/r?x=1", "org/repo#3",
    ] {
        #expect(throws: PlanConnection.Issue.invalid) {
            try PlanConnection.request(.github, token: "", database: path, cursor: nil)
        }
    }
    #expect(throws: PlanConnection.Issue.invalid) {
        try PlanConnection.request(.github, token: "fixture", database: repo, cursor: nil)
    }
    #expect(throws: PlanConnection.Issue.invalid) {
        try PlanConnection.request(.todoist, token: token, database: "", cursor: nil)
    }
}

@Test func gitHubOpenIssuesUseStableIDsIgnorePullRequestsAndDiscardDetails() throws {
    let data = Data(
        """
        [
          {"id":11,"number":1,"state":"open","title":" Review ","body":"Sensitive","user":{"login":"Sensitive"}},
          {"id":12,"number":2,"state":"open","title":"Patch","pull_request":{"url":"https://example.org"}},
          {"id":13,"number":3,"state":"closed","title":"Done"}
        ]
        """.utf8)
    let batch = try PlanImport(data: data, source: .github)
    #expect(batch.items.map(\.title) == ["#1 Review"] && batch.skipped == 2 && !batch.more)
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let file = dir.appending(path: "issues.json")
    try Data("[]".utf8).write(to: file)
    let device = UUID()
    let feed = try PlanFeed(file: file, source: .github, project: "", minutes: 20, device: device)
    try db.configureFeed(feed)
    try data.write(to: file, options: .atomic)
    let changed = Data(#"[{"id":11,"number":5,"state":"open","title":"Updated"}]"#.utf8)
    let update = try #require(try feed.read(device: device))
    #expect(try db.applyFeed(update, device: device) == 1)
    try changed.write(to: file, options: .atomic)
    let next = try #require(try feed.read(device: device))
    #expect(try db.applyFeed(next, device: device) == 0)
    try db.auditPlanRead(.github)
    let report = try #require(try db.accesses().first)
    #expect(report.client == "GitHub" && report.permissions == ["issues.read"])
    let book = try db.business()
    #expect(book.plans.map(\.title) == ["#1 Review"])
    #expect(try !String(decoding: JSONEncoder().encode(book), as: UTF8.self).contains("Sensitive"))
    #expect(try db.workEntries().isEmpty)
}

@Test func gitHubIssuesStopAtFivePagesOrFirstShortResponse() async throws {
    var requests = 0
    let result = try await PlanConnection.fetch(.github, token: "", database: "sample/demo") { request in
        requests += 1
        #expect(request.url?.absoluteString.hasSuffix("page=\(requests)") == true)
        let rows = (1...50).map { i in
            ["id": requests * 100 + i, "number": i, "title": "Work", "state": "open"] as [String: Any]
        }
        return try JSONSerialization.data(withJSONObject: rows)
    }
    #expect(requests == 5 && result.more && result.items.count == 250)
    var emptyCalls = 0
    let empty = try await PlanConnection.fetch(.github, token: "", database: "sample/demo") { _ in
        emptyCalls += 1
        return Data("[]".utf8)
    }
    #expect(emptyCalls == 1 && empty.items.isEmpty && !empty.more)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CHRONA_PUBLIC_ISSUES"] == "1"))
func livePublicChronaIssuesWithoutCredentials() async throws {
    let result = try await PlanConnection.read(.github, token: "", database: "thiagomiranda3/Chrona")
    #expect(result.source == .github && result.items.count <= 250)
}
