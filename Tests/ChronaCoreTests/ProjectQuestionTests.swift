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

@Test func compoundProjectQuestionsCarryBothFiltersThroughFollowups() throws {
    var app = AppInfo("e", "Editor", category: "Development")
    app.tags = "Programação"
    let projects = [Project("Ação", client: "", rate: 0)]
    let aliases = ["Development": "Desenvolvimento"]
    let cases: [(String, HistoryQuestion.Subject)] = [
        ("Quanto tempo no Editor no projeto Acao hoje?", .appInProject("e", "Ação")),
        ("Category Development in project Ação today", .categoryInProject("Development", "Ação")),
        ("Etiqueta Programação do projeto Ação ontem", .tagInProject("Programação", "Ação")),
        ("Tempo na categoria Desenvolvimento sem projeto esta semana", .categoryInProject("Development", "")),
        ("Tag Programacao without a project last week", .tagInProject("Programação", "")),
        ("Editor without project yesterday", .appInProject("e", "")),
    ]
    for (input, expected) in cases {
        let q = try #require(HistoryQuestion(input, apps: [app], projects: projects, aliases: aliases))
        #expect(q.subject == expected)
        #expect(
            HistoryQuestion(range: q.range, filter: expected.filter, project: expected.projectID).subject
                == expected)
        #expect(HistoryQuestion("And today?", apps: [app], projects: projects, previous: q)?.subject == expected)
        #expect(HistoryQuestion("E ontem?", apps: [], projects: projects, previous: q) == nil)
    }
    let ambiguous = projects + [Project("Acao", client: "", rate: 0)]
    #expect(HistoryQuestion("Editor in project Acao today", apps: [app], projects: ambiguous) == nil)
    #expect(HistoryQuestion("Editor in project Unknown today", apps: [app], projects: projects) == nil)
    #expect(
        HistoryQuestion(
            "Editor in project Acao today", apps: [app, AppInfo("2", "Editor in project Acao")], projects: projects
        ) == nil)
    #expect(
        HistoryComparison("Tag Programacao no projeto Acao hoje vs ontem", apps: [app], projects: ambiguous) == nil
    )
    app.ignored = true
    #expect(HistoryComparison("Editor in project Acao today vs yesterday", apps: [app], projects: projects) == nil)
}

@Test func filteredProjectComparisonsAndChartsUseOnlyVisibleRecordedAssignments() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "home.sqlite"))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let day = cal.startOfDay(for: Date(timeIntervalSince1970: 1_720_000_000))
    let now = day.addingTimeInterval(120)
    var app = AppInfo("x", "Editor", category: "Code")
    app.tags = "Build, Tools"
    app.project = "Later"
    var ignored = AppInfo("i", "Hidden", category: "Code")
    ignored.tags = "Build"
    ignored.ignored = true
    let apps = [app, ignored, AppInfo("m", "Mail", category: "Other")]
    for a in apps { try store.save(a) }
    let projects = [Project("Design", client: "", rate: 0)]
    func save(_ id: String, _ start: Double, _ end: Double, _ project: String) throws {
        try store.save(Session(id, day.addingTimeInterval(start), day.addingTimeInterval(end), project: project))
    }
    try save("i", -86400, -86380, "Design")
    try save("x", -30, 20, "Design")
    try save("m", 20, 45, "Design")
    try save("x", 45, 65, "")
    try save("i", 65, 90, "Design")
    try save("x", 90, 160, "Design")
    let compare = try #require(
        HistoryComparison(
            "Compare Editor in project Design today vs yesterday", apps: apps, projects: projects, now: now,
            calendar: cal))
    let first = try compare.totals(store)
    #expect(first.0 == 50 && first.1 == nil)
    try save("m", -86380, -86350, "Design")
    for input in ["Editor in project Design", "Categoria Code no projeto Design", "Tag Build in project Design"] {
        let question = try #require(
            HistoryComparison(
                input + " today vs yesterday", apps: apps, projects: projects, now: now, calendar: cal))
        let totals = try question.totals(store)
        #expect(totals.0 == 50 && totals.1 == 0)
        let context = HistoryQuestion(range: question.current, filter: question.filter, project: question.project)
        let series = try HistorySeries(store: store, question: context, now: now, calendar: cal)
        #expect(series.bins.map(\.total) == [50])
        let evidence = try store.evidence(
            in: question.current, filter: context.subject.filter, project: context.subject.projectID)
        #expect(evidence.map(\.name) == ["Editor", "Editor"])
        #expect(evidence.map { $0.end.timeIntervalSince($0.start) } == [30, 20])
    }
    let unassigned = try #require(
        HistoryComparison(
            "Compare tag Build sem projeto hoje vs ontem", apps: apps, projects: projects, now: now, calendar: cal)
    )
    #expect(try unassigned.totals(store).0 == 20)
}
