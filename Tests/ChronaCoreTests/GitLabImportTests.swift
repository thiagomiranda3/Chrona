import Foundation
import Testing

@testable import ChronaCore

private func issue(_ id: Int, title: String = "Fix") -> String {
    """
    {"id":\(id),"iid":\(id+1),"project_id":42,"title":"\(title)","state":"opened","confidential":false,
    "issue_type":"issue","due_date":"2026-03-08","time_stats":{"time_estimate":3601},"description":"Private"}
    """
}

@Test func publicGitLabRequiresNumericProjectNoCredentialsAndMatchingResponse() async throws {
    for project in ["", "0", "-3", " 42", "+42", "042", "42?x=1", "org/project", "42#block"] {
        #expect(throws: PlanConnection.Issue.invalid) {
            try PlanConnection.request(.gitlab, token: "", database: project, cursor: nil)
        }
    }
    #expect(throws: PlanConnection.Issue.invalid) {
        try PlanConnection.request(.gitlab, token: "private", database: "42", cursor: nil)
    }
    let request = try PlanConnection.request(.gitlab, token: "", database: "42", cursor: "3")
    #expect(request.httpMethod == "GET")
    #expect(
        request.url?.absoluteString
            == "https://gitlab.com/api/v4/projects/42/issues?state=opened&scope=all&issue_type=issue&confidential=false&per_page=50&page=3"
    )
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    #expect(request.httpBody == nil)
    await #expect(throws: PlanConnection.Issue.response) {
        try await PlanConnection.fetch(.gitlab, token: "", database: "5") { _ in Data("[\(issue(1))]".utf8) }
    }
}

@Test func publicGitLabSkipsConfidentialAndClosedIssuesAndReviewsRevisions() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let work = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let home = try Store(url: folder.appending(path: "home.sqlite"))
    #expect(throws: HistoryError.disabled) { try home.auditPlanRead(.gitlab) }
    try work.auditPlanRead(.gitlab)
    #expect(try work.accesses().first?.client == "GitLab")
    #expect(try work.accesses().first?.permissions == ["issues.read"])
    let original = issue(1)
    let other = [
        original.replacingOccurrences(of: "opened", with: "closed"),
        original.replacingOccurrences(of: "false", with: "true"),
        original.replacingOccurrences(of: #""issue""#, with: #""incident""#),
        issue(3, title: "  "),
    ]
    let json = "[" + ([original] + other).joined(separator: ",") + "]"
    let batch = try PlanImport(data: Data(json.utf8), source: .gitlab)
    #expect(batch.skipped == 4 && batch.items.count == 1)
    let row = try #require(batch.items.first)
    #expect(row.title == "#2 Fix" && row.minutes == 61)
    #expect(row.id != PlanImport.key(.github, "1"))
    let date = try #require(row.due)
    #expect(Calendar.current.component(.day, from: date) == 8)
    #expect(try work.business().plans.isEmpty)
    try work.importPlans(batch, selection: [row.id], project: "", due: .now, minutes: 1, expectedProjects: [])
    let book = try work.business()
    #expect(book.plans.first?.minutes == 61 && book.plans.first?.notes == nil)
    let updated = try PlanImport(data: Data("[\(issue(1, title: "Review"))]".utf8), source: .gitlab)
    let changes = PlanUpdates(updated, book: book)
    #expect(changes.rows.first?.after.title == "#2 Review")
    #expect(throws: PlanImport.Issue.duplicate) {
        try PlanImport(data: Data("[\(original),\(original)]".utf8), source: .gitlab)
    }
}

@Test func publicGitLabPaginationStopsAtTheChosenLimitOrShortPage() async throws {
    for extended in [false, true] {
        var count = 0
        let result = try await PlanConnection.fetch(.gitlab, token: "", database: "42", extended: extended) {
            request in
            count += 1
            #expect(request.url?.absoluteString.hasSuffix("page=\(count)") == true)
            let page = (1...50).map { issue(count * 50 + $0) }
            return Data(("[" + page.joined(separator: ",") + "]").utf8)
        }
        #expect(count == (extended ? 10 : 5))
        #expect(result.items.count == 50 * count && result.more)
    }
    let end = try await PlanConnection.fetch(.gitlab, token: "", database: "42") { _ in Data("[]".utf8) }
    #expect(!end.more && end.items.isEmpty)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CHRONA_PUBLIC_GITLAB"] == "1"))
func readOnePublicGitLabPageWithoutCredentials() async throws {
    let request = try PlanConnection.request(.gitlab, token: "", database: "278964", cursor: nil)
    let data = try await PlanConnection.readOnce(request)
    let issues = try JSONDecoder().decode([PlanImport.GitLabIssue].self, from: data)
    #expect(issues.count <= 50)
    #expect(issues.allSatisfy { $0.project_id == 278964 })
    let batch = try PlanImport(gitLab: issues, more: false)
    #expect(batch.items.count + batch.skipped == issues.count)
    print("Public GitLab page · \(batch.items.count) available · \(batch.skipped) skipped")
}
