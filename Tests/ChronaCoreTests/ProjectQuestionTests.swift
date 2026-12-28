import Foundation
import Testing

@testable import ChronaCore

@Test func projectQuestionsUseExplicitNamesAndRetainBothFilters() throws {
    let app = AppInfo("code", "Editor")
    let project = Project("Ação", client: "", rate: 0)
    let projects = [project]
    let first = try #require(
        HistoryQuestion("Quanto tempo no projeto Acao hoje?", apps: [app], projects: projects))
    #expect(first.subject == .project("Ação"))
    #expect(
        HistoryQuestion("And yesterday?", apps: [app], projects: projects, previous: first)?.subject
            == first.subject)
    #expect(
        HistoryQuestion("Time in project Ação last week", apps: [app], projects: projects)?.subject
            == first.subject)
    #expect(HistoryQuestion("Projetos mais usados na semana passada", apps: [])?.subject == .projects)
    #expect(HistoryQuestion("Time without a project today", apps: [])?.subject == .project(""))
    #expect(HistoryQuestion("Quanto tempo sem projeto ontem?", apps: [])?.subject == .project(""))
    #expect(
        HistoryQuestion("Project Unlisted today", apps: [AppInfo("u", "Project Unlisted")], projects: projects)
            == nil)
    let ambiguous = projects + [Project("Acao", client: "", rate: 0)]
    #expect(HistoryQuestion("Project Acao today", apps: [], projects: ambiguous) == nil)
    #expect(HistoryComparison("Compare project Acao today vs yesterday", apps: [], projects: ambiguous) == nil)
    let detail = HistoryQuestion(range: first.range, subject: .appInProject(app.id, project.id))
    let next = try #require(HistoryQuestion("E ontem?", apps: [app], projects: projects, previous: detail))
    #expect(next.subject.filter == .app(app.id))
    #expect(next.subject.projectID == project.id)
    #expect(HistoryQuestion("And yesterday?", apps: [], projects: projects, previous: next) == nil)
}

@Test func projectAnswersUseRecordedAssignmentsAndMatchSourceRecords() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let db = try Store(url: root.appending(path: "work.sqlite"), mode: .professional)
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let day = cal.startOfDay(for: Date(timeIntervalSince1970: 1_735_689_600))
    let now = day.addingTimeInterval(900)
    let name = "D'Água"
    var app = AppInfo("editor", "Editor")
    app.project = "Changed"
    var ignored = AppInfo("hidden", "Ignored")
    ignored.ignored = true
    try db.save(app)
    try db.save(ignored)
    try db.save(AppInfo("mail", "Mail"))
    func save(_ id: String, _ from: Double, _ to: Double, _ project: String) throws {
        try db.save(Session(id, day.addingTimeInterval(from), day.addingTimeInterval(to), project: project))
    }
    try save(app.id, -86400, -86350, "")
    try save(app.id, -60, 300, name)
    try save(app.id, 300, 400, "Other")
    try save(ignored.id, 400, 500, name)
    try save(app.id, 500, 600, "")
    try save("mail", 600, 1000, name)
    let comparison = try #require(
        HistoryComparison(
            "Compare projeto D Agua hoje vs ontem", apps: [app], projects: [Project(name, client: "", rate: 0)],
            now: now, calendar: cal))
    let pair = try comparison.totals(db)
    #expect(pair.0 == 600 && pair.1 == 0)
    let empty = try #require(
        HistoryComparison("Compare no project today vs yesterday", apps: [app], now: now, calendar: cal))
    let noProject = try empty.totals(db)
    #expect(noProject.0 == 100 && noProject.1 == 50)
    let range = comparison.current
    let report = try db.comparison(in: range, visibleOnly: true, includeProjects: true)
    #expect(report.projects == [name: 600, "Other": 100, "": 100] && report.total == 800)
    #expect(try db.comparison(in: range).projects.isEmpty)
    let selection = try db.comparison(in: range, filter: .app(app.id), visibleOnly: true, project: name)
    #expect(selection.apps == [app.id: 300])
    let records = try db.evidence(in: range, filter: nil, project: name)
    #expect(records.map(\.name) == ["Mail", "Editor"])
    #expect(records.first?.end == now && records.last?.start == day)
    let appRows = try db.evidence(in: range, filter: .app(app.id), project: name)
    #expect(appRows.count == 1 && appRows.first?.start == day)
    #expect(try db.evidence(in: range, filter: nil, before: day.addingTimeInterval(600), project: name).count == 1)
    #expect(try db.evidence(in: range, filter: nil, project: "").count == 1)
}
