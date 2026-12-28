import Foundation
import Testing

@testable import ChronaCore

@Test func routineTimelineSplitsActivityAcrossBlocksAndAccountsOnlyElapsedGaps() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let day = cal.startOfDay(for: Date(timeIntervalSince1970: 1_785_000_000))
    func at(_ minute: Int) -> Date { day.addingTimeInterval(Double(minute * 60)) }
    let code = AppInfo("code", "Editor", category: "Development")
    let art = AppInfo("art", "Paint", category: "Design")
    let hidden = AppInfo(Confidential.id, "Private")
    let report = Report(
        Archive(
            apps: [code, art, hidden],
            sessions: [
                Session(code.id, at(30), at(90)), Session(art.id, at(90), at(135)),
                Session(hidden.id, at(135), at(150)), Session(code.id, at(165), at(195)),
            ]))
    let first = IdealBlock("Code", category: "Development", start: 60, end: 120)
    let second = IdealBlock("Anything", start: 120, end: 180)
    var plan = Routine()
    plan.blocks = [second, first]
    let summary = try RoutineTimeline(plan: plan, report: report, day: day, now: at(171), calendar: cal)
    #expect(summary.blocks == [first, second])
    #expect(summary.periods.count == 4)
    #expect(summary.planned == 7200 && summary.matched == 51 * 60 && summary.outside == 1800)
    let before = try #require(summary.byBlock[first.id])
    #expect(before.other == 1800 && before.matched == 1800 && before.gap == 0)
    let current = try #require(summary.byBlock[second.id])
    #expect(current.matched == 21 * 60 && current.remaining == 9 * 60 && current.gap == 30 * 60)
    #expect(current.categories == ["Design": 900, "Development": 360])
    #expect(summary.periods.last?.gap == 0)
    plan.breaks = [.init(from: day, through: day, calendar: cal)]
    let rest = try RoutineTimeline(plan: plan, report: report, day: day, now: at(210), calendar: cal)
    #expect(rest.periods.count == 1 && rest.outside == 135 * 60 && rest.planned == 0)
}

@Test func routineTimelineFollowsCivilDaysAndHandlesEmptyAndFutureIntervals() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let empty = Report(Archive(apps: [], sessions: []))
    let block = IdealBlock("Morning", start: 0, end: 240)
    var plan = Routine()
    plan.blocks = [block]
    for (month, date, expected) in [(3, 8, 23), (11, 1, 25)] {
        let day = try #require(cal.date(from: DateComponents(year: 2026, month: month, day: date)))
        let history = try RoutineTimeline(plan: plan, report: empty, day: day, now: .distantFuture, calendar: cal)
        #expect(history.planned == Double(expected - 20) * 3600)
        #expect(history.periods.reduce(0) { $0 + $1.gap } == Double(expected) * 3600)
        let future = try RoutineTimeline(plan: plan, report: empty, day: day, now: .distantPast, calendar: cal)
        #expect(future.periods.allSatisfy { $0.gap == 0 && $0.remaining == $0.span.duration })
    }
}
