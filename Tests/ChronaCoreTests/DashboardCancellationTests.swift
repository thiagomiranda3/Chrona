import Foundation
import Testing

@testable import ChronaCore

private let origin = Date(timeIntervalSince1970: 1_700_000_000)

private func sessionList() -> Archive {
    let rows = (0..<4097).map { index in
        let start = origin.addingTimeInterval(Double(index) * 2)
        return Session(index.isMultiple(of: 2) ? "a" : "b", start, start.addingTimeInterval(1))
    }
    return Archive(apps: [AppInfo("a", "Editor"), AppInfo("b", "Browser")], sessions: rows)
}

private struct CancellationProbe {
    var count = 0
    mutating func check() throws {
        count += 1
        if count == 3 { throw CancellationError() }
    }
}

@Test func dashboardAbandonsIndividualRowsAndLongSessions() throws {
    let many = sessionList()
    let long = Archive(apps: many.apps, sessions: [Session("a", origin, origin.addingTimeInterval(3600 * 1024))])
    for archive in [many, long] {
        var probe = CancellationProbe()
        #expect(throws: CancellationError.self) {
            try Report(archive, checking: { try probe.check() })
        }
        #expect(probe.count == 3)
        let reference = Report(archive)
        let actual = try Report(archive, checking: Task.checkCancellation)
        #expect(actual.apps == reference.apps)
        #expect(actual.daily == reference.daily)
        #expect(actual.weekdays.days == reference.weekdays.days)
        #expect(actual.heat == reference.heat)
        #expect(actual.focus == reference.focus)
    }
}

@Test func chartsPropagateCancellationAndMatchUninterruptedValues() throws {
    let report = Report(sessionList(), focusMinutes: 0)
    for measure in [BoardStyle.Measure.activity, .focus, .short] {
        var probe = CancellationProbe()
        #expect(throws: CancellationError.self) {
            try TimeBin.measured(
                report, interval: nil, isDay: false, measure: measure, checking: { try probe.check() })
        }
        #expect(probe.count == 3)
        let expected = TimeBin.measured(report, interval: nil, isDay: false, measure: measure)
        let actual = try TimeBin.measured(
            report, interval: nil, isDay: false, measure: measure, checking: Task.checkCancellation)
        #expect(actual.map(\.values) == expected.map(\.values))
        #expect(actual.map(\.start) == expected.map(\.start))
    }
    var journey = CancellationProbe()
    #expect(throws: CancellationError.self) {
        try TimeBin.journey(report, interval: nil, checking: { try journey.check() })
    }
    #expect(journey.count == 3)
    let values = try TimeBin.journey(report, interval: nil, checking: Task.checkCancellation)
    #expect(values.map(\.values) == TimeBin.journey(report, interval: nil).map(\.values))
}

@Test func cancelledEmptyDashboardDoesNotReturnAnEmptyResult() async {
    let job = Task.detached {
        withUnsafeCurrentTask { $0?.cancel() }
        return try Report(Archive(apps: [], sessions: []), checking: Task.checkCancellation)
    }
    await #expect(throws: CancellationError.self) { try await job.value }
}

@Test func dashboardCanCancelWhileReadingAnApplicationInventory() {
    let apps = (0..<2048).map { AppInfo("example.\($0)", "Example \($0)") }
    var probe = CancellationProbe()
    #expect(throws: CancellationError.self) {
        try Report(Archive(apps: apps, sessions: []), checking: { try probe.check() })
    }
    #expect(probe.count == 3)
}

@Test func contextSummariesStopEvenWhenRowsHaveNoMetadata() async throws {
    var report = Report(sessionList())
    var probe = CancellationProbe()
    #expect(throws: CancellationError.self) {
        try ContextTotals(report, checking: { try probe.check() })
    }
    #expect(probe.count == 3)
    var context = ActivityContext()
    context.workspace = "Project"
    context.branch = "main"
    context.language = "Swift"
    context.power = "Battery Power"
    for index in [0, 255, 256, 4096] { report.sessions[index].context = context }
    let expected = ContextTotals(report)
    let actual = try await ContextTotals.load(report)
    #expect(actual.power == ["Battery Power": 4])
    #expect(actual.branch == ["Project / main": 4])
    #expect(actual.runs == expected.runs)
    #expect(actual.editors == expected.editors)
    #expect(actual.language == expected.language)
}

@Test func contextDoesNotStartAfterNavigationIsCancelled() async {
    let report = Report(sessionList())
    let task = Task.detached {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await ContextTotals.load(report)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}

@Test func recapCategoriesStopAtTodayAndHonorLocalClockChanges() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let apps = [AppInfo("a", "Editor", category: "Work"), AppInfo("b", "Browser", category: "Web")]
    for (month, day, hours) in [(1, 1, 24), (3, 10, 23), (11, 3, 25)] {
        let start = try #require(cal.date(from: DateComponents(year: 2024, month: month, day: day)))
        let split = start.addingTimeInterval(120)
        let end = try #require(cal.date(byAdding: .day, value: 1, to: start))
        let range = RecapPeriod.month.window(containing: start, calendar: cal)
        let rows = [Session("a", start, split), Session("b", split, end)]
        let data = Report(Archive(apps: apps, sessions: rows), in: range, calendar: cal)
        let bars = try Recap.activity(
            data, in: range, now: end.addingTimeInterval(-1), calendar: cal, checking: Task.checkCancellation)
        #expect(bars.count == day)
        let last = try #require(bars.last)
        #expect(last.end == end)
        #expect(last.duration(in: nil) == Double(hours * 3600))
        #expect(last.duration(in: "Web") == Double(hours * 3600 - 120))
        #expect(last.duration(in: "Work") == 120)
        #expect(last.duration(in: "Missing") == 0)
        #expect(bars.dropLast().allSatisfy { $0.duration(in: "Work") == 0 })
        let span = TimeBin.selection(in: bars, from: day - 1, through: 0)
        #expect(span == DateInterval(start: range.start, end: end))
    }
}

@Test func cancelledExploreChartAndPatternsStopAtCheckpoints() {
    let report = Report(sessionList(), focusMinutes: 0)
    let range = DateInterval(start: origin, duration: 86400)
    var chart = CancellationProbe()
    #expect(throws: CancellationError.self) {
        try Recap.activity(report, in: range, now: origin, checking: { try chart.check() })
    }
    var pattern = CancellationProbe()
    #expect(throws: CancellationError.self) {
        try Patterns(report, check: { try pattern.check() })
    }
}
