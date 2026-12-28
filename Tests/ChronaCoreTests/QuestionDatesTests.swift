import Foundation
import Testing

@testable import ChronaCore

@Test func explicitDateRangesIncludeBothCivilDaysAndRespectLocalClockChanges() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 11)))
    let app = AppInfo("editor", "Editor")
    func parse(_ input: String, _ previous: HistoryQuestion? = nil) throws -> HistoryQuestion {
        try #require(HistoryQuestion(input, apps: [app], now: now, calendar: cal, previous: previous))
    }
    let spring = try parse("Editor from 2026-03-08 to 2026-03-08")
    #expect(spring.subject == .app(app.id) && spring.range.duration == 23 * 3600)
    #expect(try parse("Editor 2026-03-08").range == spring.range)
    let fall = try parse("E de 2026-11-01 até 2026-11-01?", spring)
    #expect(fall.subject == spring.subject && fall.range.duration == 25 * 3600)
    let days = try parse("Entre 2026-10-31 e 2026-11-02, quais apps usei?")
    #expect(days.range.duration == 73 * 3600 && days.subject == .applications)
    #expect(try parse("Top apps between 2026-10-31 and 2026-11-02").range == days.range)
    #expect(try parse("2026-10-31 through 2026-11-02", spring).range == days.range)
    #expect(try parse("Tempo total de 2024-02-28 a 2024-03-01").range.duration == 72 * 3600)
    #expect(try parse("Total from 2026-11-30 to 2026-12-01").range.end > now)
    #expect(try parse("Total 2025").range.duration == 365 * 86400)
}

@Test func explicitRangesRejectMalformedAmbiguousAndFutureDates() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let now = try #require(cal.date(from: DateComponents(year: 2026, month: 7, day: 1)))
    let previous = try #require(HistoryQuestion("Total today", apps: [], now: now, calendar: cal))
    for query in [
        "2026-03-05 to 2026-03-04", "2026-02-29 to 2026-03-05", "2026-03-01 through 2026-03-32",
        "de 2026-01-03 até 2026-07-02", "from 1969-12-31 to 2026-01-01",
        "from 2026-03-04 to 2026-01", "2026-03-01 to 2026-03-02 today",
        "2026-03-01 to 2026-03-02 to 2026-03-03", "2026-03-01 and 2026-03-02",
        "de 2026-01-01 até 2026-00-04", "2026-03-01 to 2027-01-01",
    ] {
        #expect(HistoryQuestion(query, apps: [], now: now, calendar: cal, previous: previous) == nil)
    }
}
