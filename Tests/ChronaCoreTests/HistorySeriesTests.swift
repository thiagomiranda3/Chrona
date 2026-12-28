import Foundation
import Testing

@testable import ChronaCore

@Test func answerChartsSplitAtActualLocalHoursAndRespectSelections() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "local.sqlite"))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    var app = AppInfo("editor", "Editor", category: "Development")
    app.tags = "Work, Private label"
    var ignored = AppInfo("hidden", "Hidden")
    ignored.ignored = true
    try db.save(app)
    try db.save(ignored)
    for (month, day, hours) in [(3, 8, 23), (11, 1, 25)] {
        let start = try #require(cal.date(from: DateComponents(year: 2026, month: month, day: day)))
        let range = try #require(cal.dateInterval(of: .day, for: start))
        try db.save(
            Session(app.id, start.addingTimeInterval(-20), start.addingTimeInterval(7205), project: "Design"))
        try db.save(
            Session(app.id, start.addingTimeInterval(7205), start.addingTimeInterval(7405), project: "Other"))
        try db.save(Session(ignored.id, start.addingTimeInterval(7405), range.end))
        let question = HistoryQuestion(range: range, subject: .appInProject(app.id, "Design"))
        let series = try HistorySeries(store: db, question: question, now: range.end, calendar: cal)
        #expect(series.unit == .hour && series.bins.count == hours)
        #expect(series.bins.prefix(3).map(\.total) == [3600, 3600, 5])
        #expect(series.bins.first?.start == start && series.bins.last?.end == range.end)
        let selected = try #require(TimeBin.selection(in: series.bins, from: 2, through: 1))
        let totals = try db.comparison(
            in: selected, filter: question.subject.filter, visibleOnly: true, project: question.subject.projectID)
        #expect(totals.total == 3605)
        let running = try HistorySeries(
            store: db, question: HistoryQuestion(range: range, subject: .tag("Work")),
            now: start.addingTimeInterval(7300), calendar: cal)
        #expect(running.bins.map(\.total) == [3600, 3600, 100])
        let regular = try HistorySeries(
            store: db, question: HistoryQuestion(range: range, subject: .total), now: range.end, calendar: cal)
        #expect(regular.bins.reduce(0) { $0 + $1.total } == 7405)
    }
}

@Test func answerChartsKeepCalendarGapsWithoutLoadingHistoryIntoMemory() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "local.sqlite"))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let app = AppInfo("editor", "Editor")
    try db.save(app)
    let now = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 14)))
    let midnight = cal.startOfDay(for: now)
    try db.save(Session(app.id, midnight.addingTimeInterval(-30), midnight.addingTimeInterval(20)))
    let past = try #require(cal.date(from: DateComponents(year: 2024, month: 2, day: 29)))
    try db.save(Session(app.id, past, past.addingTimeInterval(90)))
    func chart(_ text: String) throws -> HistorySeries {
        let question = try #require(HistoryQuestion(text, apps: [app], now: now, calendar: cal))
        return try HistorySeries(store: db, question: question, now: now, calendar: cal)
    }
    let daily = try chart("Total last 90 days")
    #expect(daily.unit == .day && daily.bins.count == 90)
    #expect(daily.bins.suffix(3).map(\.total) == [0, 30, 20])
    let year = try chart("Total 2024")
    #expect(year.unit == .month && year.bins.count == 12)
    #expect(year.bins[1].total == 90)
    let history = try chart("Total all time")
    #expect(history.unit == .year && history.bins.map(\.total) == [90, 0, 50])
}
