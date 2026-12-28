import Foundation
import Testing

@testable import ChronaCore

@Test func localDayPartsAndRecentQuestionsFollowDifferentClocks() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let safari = AppInfo("safari", "Safari")
    for (month, day, hours) in [(3, 8, 5), (11, 1, 7)] {
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 20)))
        let today = calendar.startOfDay(for: now)
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        func ask(_ text: String, _ previous: HistoryQuestion? = nil) throws -> HistoryQuestion {
            try #require(HistoryQuestion(text, apps: [safari], now: now, calendar: calendar, previous: previous))
        }
        let first = try ask("Quanto tempo no Safari hoje de madrugada?")
        #expect(first.subject == .app(safari.id) && first.range.start == today)
        #expect(first.range.duration == Double(hours * 3600))
        let morning = try ask("E hoje de manhã?", first)
        #expect(morning.subject == first.subject && morning.range.start == first.range.end)
        #expect(morning.range.duration == 21600)
        let afternoon = try ask("This afternoon, top apps")
        #expect(afternoon.subject == .applications && afternoon.range.start == morning.range.end)
        let evening = try ask("Top tags this evening")
        #expect(evening.range.start == afternoon.range.end && evening.subject == .tags)
        let previous = try ask("Apps mais usados ontem à noite")
        #expect(previous.range.end == today && previous.range.duration == 21600)
        #expect(try ask("Top apps last night").range == previous.range)
        #expect(try ask("Time in Safari over the past hour").range.duration == 3600)
        #expect(try ask("Tempo total nos últimos 30 minutos").range.duration == 1800)
        #expect(try ask("Tempo total nas últimas 24 horas").range.duration == 86400)
        #expect(try ask("Top apps yesterday morning").range.start == yesterday.addingTimeInterval(21600))
        #expect(try ask("E ontem?", morning).range == DateInterval(start: yesterday, end: today))
        #expect(HistoryQuestion("Total last 4 minutes", apps: [], now: now, calendar: calendar) == nil)
    }
}

@Test func dayPartComparisonsStopAtMatchingLocalTime() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 9, minute: 45)))
    let apps = [AppInfo("a", "Safari")]
    let morning = try #require(
        HistoryComparison(
            "Compare Safari hoje de manhã vs ontem de manhã", apps: apps, now: now, calendar: calendar))
    #expect(morning.current.end == now && morning.current.duration == 13500)
    #expect(morning.prior.duration == 13500)
    #expect(morning.current.start.timeIntervalSince(morning.prior.start) == 23 * 3600)
    let early = try #require(
        HistoryComparison("early today vs early yesterday", apps: apps, now: now, calendar: calendar))
    #expect(early.current.duration == 18000 && early.prior.duration == 21600)
    #expect(
        HistoryComparison("this evening vs yesterday evening", apps: apps, now: now, calendar: calendar) == nil)
}

@Test func recentChartKeepsHourlyBinsAcrossMidnight() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "local.sqlite"))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try #require(cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 10, minute: 30)))
    let question = try #require(HistoryQuestion("Total last 24 hours", apps: [], now: now, calendar: cal))
    try db.save(AppInfo("editor", "Editor"))
    try db.save(Session("editor", now.addingTimeInterval(-90000), now.addingTimeInterval(300)))
    let result = try HistorySeries(store: db, question: question, now: now, calendar: cal)
    #expect(result.unit == .hour && result.bins.count == 25)
    for limit in 1...12 {
        let labels = TimeBin.axisLabels(result.bins, limit: limit, calendar: cal)
        #expect(!labels.isEmpty && labels.count <= limit)
        let gap = Int(ceil(Double(result.bins.count) / Double(limit)))
        #expect(zip(labels, labels.dropFirst()).allSatisfy { $1 - $0 >= gap })
    }
    #expect(result.bins.reduce(0) { $0 + $1.total } == 86400)
    #expect(result.bins.first?.total == 1800 && result.bins.last?.total == 1800)
}
