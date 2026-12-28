import Foundation
import Testing

@testable import ChronaCore

private func jiraIssue(
    _ id: Int = 12, site: String = "example", status: String = "new",
    title: String = "Calendar", date: String = "2026-03-08"
) -> String {
    """
    {"id":"\(id)","key":"APP-\(id)","self":"https://\(site).atlassian.net/rest/api/3/issue/\(id)",
     "fields":{"summary":"\(title)","project":{"key":"APP"},"status":{"statusCategory":{"key":"\(status)"}},
     "resolution":null,"duedate":"\(date)","timeoriginalestimate":3601,"description":"Discarded","comment":"Private"}}
    """
}

@Test func jiraSelectionUsesOneSiteAndBoundedUniqueKeys() throws {
    let input = try JiraIssues(site: "Example.atlassian.net", issues: " app-12, TEST2-27 ")
    #expect(input.destination == "example.atlassian.net/APP-12,TEST2-27")
    #expect(try JiraIssues(site: "example", issues: "APP-12").host == input.host)
    for invalid in [
        "", "-foo", "a.", "a.b", "site:443", "foo/bar", "foo.atlassian.net.other", "x@y", "https://site", "é",
    ] {
        #expect(throws: PlanConnection.Issue.invalid) { try JiraIssues(site: invalid, issues: "APP-12") }
    }
    for invalid in [
        "", "APP-0", "APP-01", "APP-12,", "APP-1,app-1", "A-2\n", "a-1?x=3", "APP-8/22", "A--4",
        (1...11).map { "APP-\($0)" }.joined(separator: ","),
    ] {
        #expect(throws: PlanConnection.Issue.invalid) { try JiraIssues(site: "example", issues: invalid) }
    }
    #expect(throws: HistoryError.disabled) {
        try SavedPlanSource(path: input.destination, device: UUID(), source: .jira)
    }
}

@Test func jiraRequestsAreAnonymousAndBoundToEachChosenIssue() async throws {
    let input = try JiraIssues(site: "example", issues: "APP-12, APP-38")
    var count = 0
    let incoming = try await PlanConnection.fetch(.jira, token: "", database: input.destination) { request in
        let id = count == 0 ? 12 : 38
        count += 1
        #expect(request.httpMethod == "GET")
        #expect(request.url?.host == "example.atlassian.net")
        #expect(request.url?.scheme == "https")
        #expect(request.url?.path == "/rest/api/3/issue/APP-\(id)")
        #expect(request.url?.query == "fields=summary,status,project,resolution,duedate,timetracking")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.httpBody == nil)
        return Data(jiraIssue(id, status: id == 12 ? "new" : "done").utf8)
    }
    #expect(count == 2)
    #expect(incoming.items.map(\.title) == ["APP-12 Calendar"])
    #expect(incoming.skipped == 1)
    let modern = jiraIssue().replacingOccurrences(
        of: #""timeoriginalestimate":3601"#,
        with: #""timetracking":{"originalEstimateSeconds":520,"timeSpentSeconds":7200}"#)
    let nested = try PlanImport(data: Data(modern.utf8), source: .jira)
    #expect(nested.items.first?.minutes == 9)
    for reply in [
        jiraIssue(38), jiraIssue(site: "other"),
        jiraIssue().replacingOccurrences(of: "/issue/12", with: "/issue/19"),
    ] {
        await #expect(throws: PlanConnection.Issue.response) {
            try await PlanConnection.fetch(.jira, token: "", database: input.destination) { _ in Data(reply.utf8) }
        }
    }
    await #expect(throws: PlanConnection.Issue.invalid) {
        try await PlanConnection.fetch(.jira, token: "other", database: input.destination) { _ in
            Issue.record("Unexpected request")
            return Data()
        }
    }
    let job = Task {
        try await PlanConnection.fetch(.jira, token: "", database: input.destination) { request in
            #expect(request.url?.lastPathComponent == "APP-12")
            withUnsafeCurrentTask { $0?.cancel() }
            return Data(jiraIssue().utf8)
        }
    }
    await #expect(throws: CancellationError.self) { try await job.value }
}

@Test func jiraFilesAreScopedToEachSiteAndReviewedBeforeSaving() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let work = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let home = try Store(url: folder.appending(path: "home.sqlite"))
    #expect(throws: HistoryError.disabled) { try home.auditPlanRead(.jira) }
    try work.auditPlanRead(.jira)
    #expect(try work.accesses().first?.client == "Jira Cloud")
    #expect(try work.accesses().first?.permissions == ["issues.read"])
    let rows = [
        jiraIssue(), jiraIssue(site: "another", status: "indeterminate"), jiraIssue(23, status: "done"),
        jiraIssue(45).replacingOccurrences(of: "null", with: "{}"), jiraIssue(55, title: " "),
    ]
    let page = "{\"issues\":[\(rows.joined(separator: ","))],\"nextPageToken\":\"continue\"}"
    let incoming = try PlanImport(data: Data(page.utf8), source: .jira)
    #expect(incoming.items.count == 2 && incoming.skipped == 3 && incoming.more)
    let row = try #require(incoming.items.first)
    #expect(row.sourceProject == "APP" && row.title == "APP-12 Calendar" && row.minutes == 61)
    #expect(incoming.items.last?.id != row.id)
    let date = try #require(row.due)
    #expect(StaffMember.dayKey(date) == "2026-03-08")
    #expect(try work.business().plans.isEmpty)
    try work.importPlans(incoming, selection: [row.id], project: "", due: .now, minutes: 30, expectedProjects: [])
    let saved = try work.business()
    #expect(saved.plans.count == 1)
    #expect(saved.plans.first?.notes == nil)
    let updated = try PlanImport(data: Data(jiraIssue(title: "Revised").utf8), source: .jira)
    #expect(PlanUpdates(updated, book: saved).rows.first?.after.title == "APP-12 Revised")
    #expect(try work.business() == saved)
    #expect(try home.history().business == nil)
    let duplicate = "{\"issues\":[\(jiraIssue()),\(jiraIssue())]}"
    #expect(throws: PlanImport.Issue.duplicate) { try PlanImport(data: Data(duplicate.utf8), source: .jira) }
    #expect(throws: PlanImport.Issue.malformed) {
        try PlanImport(data: Data(jiraIssue(date: "2026-02-30").utf8), source: .jira)
    }
}
