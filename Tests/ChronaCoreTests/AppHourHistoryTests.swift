import Foundation
import Testing

@testable import ChronaCore

@Test func appHourHistoryClipsVisitsAndSortsByOccurrenceOrDuration() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = .gmt
    let day = Date(timeIntervalSince1970: 1_735_689_600)
    func at(_ hour: Int, _ minute: Int = 0) -> Date {
        day.addingTimeInterval(Double(hour * 3600 + minute * 60))
    }
    let input = Archive(
        apps: [AppInfo("a", "Editor"), AppInfo("b", "Mail")],
        sessions: [
            Session("a", at(8, 35), at(9, 12)), Session("b", at(9, 12), at(9, 20)),
            Session("a", at(9, 30), at(10, 2)), Session("a", at(33), at(33, 5)),
            Session("a", at(57, 10), at(57, 16)),
        ])
    let report = Report(input, in: DateInterval(start: at(9, 5), end: at(57, 15)), calendar: cal)
    let recent = try AppHourHistory(report, app: "a", hour: 9, calendar: cal)
    #expect(recent.days == 3)
    #expect(recent.rows.map(\.id) == [at(57), at(33), at(9)])
    #expect(recent.rows.map(\.seconds) == [300, 300, 2220])
    #expect(recent.rows.map(\.sessions) == [1, 1, 2])
    #expect(recent.seconds == report.profile(for: "a")?.hourly[9])
    let ranked = try AppHourHistory(report, app: "a", hour: 9, mostTime: true, calendar: cal)
    #expect(ranked.rows.map(\.id) == [at(9), at(57), at(33)])
    #expect(try AppHourHistory(report, app: "b", hour: 8, calendar: cal).rows.isEmpty)
    #expect(try AppHourHistory(report, app: "a", hour: 24, calendar: cal).rows.isEmpty)
}

@Test func appHourHistorySeparatesRepeatedHoursAndPartialTransitions() throws {
    func activity(_ region: String, _ month: Int, _ day: Int, _ hour: Int) throws -> AppHourHistory {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: region))
        let start = try #require(cal.date(from: DateComponents(year: 2024, month: month, day: day)))
        let span = try #require(cal.dateInterval(of: .day, for: start))
        let report = Report(
            Archive(apps: [AppInfo("a", "Editor")], sessions: [Session("a", start, span.end)]), calendar: cal)
        let result = try AppHourHistory(report, app: "a", hour: hour, calendar: cal)
        #expect(result.seconds == report.profile(for: "a")?.hourly[hour, default: 0])
        for row in result.rows {
            #expect(row.interval.duration == row.seconds)
            #expect(cal.component(.hour, from: row.id) == hour)
        }
        return result
    }
    let autumn = try activity("America/New_York", 11, 3, 1)
    #expect(autumn.days == 1)
    #expect(autumn.rows.map(\.seconds) == [3600, 3600])
    #expect(autumn.rows.first?.id == autumn.rows.last?.interval.end)
    #expect(try activity("America/New_York", 3, 10, 2).rows.isEmpty)
    let half = try activity("Australia/Lord_Howe", 4, 7, 1)
    #expect(half.rows.map(\.seconds) == [1800, 3600])
    #expect(half.rows.first?.id == half.rows.last?.interval.end)
    #expect(try activity("Australia/Lord_Howe", 10, 6, 2).rows.map(\.seconds) == [1800])
}

@Test func appHourHistoryCancelsDuringScanAndAcrossLongVisits() throws {
    var checks = 0
    func stop() throws {
        checks += 1
        if checks == 4 { throw CancellationError() }
    }
    let origin = Date(timeIntervalSince1970: 1_700_000_000)
    let sessions = (0..<1024).map { i in
        Session("a", origin.addingTimeInterval(Double(i * 2)), origin.addingTimeInterval(Double(i * 2 + 1)))
    }
    let rows = Report(Archive(apps: [AppInfo("a", "Editor")], sessions: sessions))
    #expect(throws: CancellationError.self) {
        try AppHourHistory(rows, app: "unknown", hour: 0, checking: stop)
    }
    checks = 0
    let long = Session("a", origin, origin.addingTimeInterval(86400 * 30))
    let report = Report(Archive(apps: [AppInfo("a", "Editor")], sessions: [long]))
    #expect(throws: CancellationError.self) {
        try AppHourHistory(report, app: "a", hour: 0, checking: stop)
    }
}
