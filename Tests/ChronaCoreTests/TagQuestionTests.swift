import Foundation
import Testing

@testable import ChronaCore

@Test func tagQuestionKeepsTheSubjectAndRejectsHiddenOrAmbiguousTags() throws {
    var tagged = AppInfo("sample.code", "Editor")
    tagged.tags = "Pesquisa, Mac, Pesquisa, Pessoal Ágil"
    var ignored = AppInfo("sample.ignored", "Hidden")
    ignored.ignored = true
    ignored.tags = "Secret"
    var privateApp = AppInfo(Confidential.id, "Private")
    privateApp.tags = "Private"
    let apps = [tagged, ignored, privateApp]
    let initial = try #require(HistoryQuestion("Quanto tempo com a etiqueta pessoal agil hoje?", apps: apps))
    #expect(initial.subject == .tag("Pessoal Ágil"))
    #expect(HistoryQuestion("E ontem?", apps: apps, previous: initial)?.subject.filter == .tag("Pessoal Ágil"))
    #expect(HistoryQuestion("And yesterday?", apps: [], previous: initial) == nil)
    #expect(HistoryQuestion("Top tags last week", apps: apps)?.subject == .tags)
    #expect(HistoryQuestion("Etiquetas mais usadas na semana passada", apps: apps)?.subject == .tags)
    #expect(HistoryQuestion("Time with tag Mac this month", apps: apps)?.subject.filter == .tag("Mac"))
    #expect(HistoryQuestion("Tag Secret today", apps: apps) == nil)
    #expect(HistoryQuestion("Tag Private today", apps: apps) == nil)
    tagged.tags += ", Pessoal Agil"
    #expect(HistoryQuestion("Tag pessoal agil today", apps: [tagged]) == nil)
    #expect(HistoryComparison("Tag pessoal agil today vs yesterday", apps: [tagged]) == nil)
}

@Test func tagSummaryAndComparisonsRespectVisibleIntervalsAndSeparateModes() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "home.sqlite"))
    let work = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let day = cal.startOfDay(for: Date(timeIntervalSince1970: 1_735_689_600))
    let now = day.addingTimeInterval(1800)
    var a = AppInfo("editor", "Editor")
    var b = AppInfo("notes", "Notes")
    var ignored = AppInfo("ignored", "Ignored")
    a.tags = "Focus,Mac, Mac"
    b.tags = "Mac"
    ignored.ignored = true
    ignored.tags = "Focus,Ignored"
    for app in [a, b, ignored] { try store.save(app) }
    try work.save(a)
    func save(_ id: String, _ from: Double, _ to: Double) throws {
        try store.save(Session(id, day.addingTimeInterval(from), day.addingTimeInterval(to)))
    }
    try save(b.id, -86400, -86300)
    try save(ignored.id, -86300, -85800)
    try save(a.id, -30, 600)
    try save(ignored.id, 600, 700)
    try save(b.id, 700, 2000)
    let comparison = try #require(
        HistoryComparison(
            "Compare etiqueta Focus hoje vs ontem",
            apps: [a, b, ignored], now: now, calendar: cal))
    let values = try comparison.totals(store)
    #expect(values.0 == 600 && values.1 == 0)
    let empty = try comparison.totals(work)
    #expect(empty.0 == nil && empty.1 == nil)
    let question = HistoryQuestion(range: comparison.current, filter: comparison.filter)
    #expect(question.subject == .tag("Focus"))
    let report = try store.comparison(in: comparison.current, visibleOnly: true, includeTags: true)
    #expect(report.total == 1700 && report.tags == ["Mac": 1700, "Focus": 600])
    #expect(try store.comparison(in: comparison.current, visibleOnly: true).tags.isEmpty)
    let evidence = try store.evidence(in: question.range, filter: question.subject.filter)
    #expect(evidence.map(\.name) == ["Editor"] && evidence.first?.start == day)
}
