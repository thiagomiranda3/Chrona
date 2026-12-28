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

@Test func weekdayPairsMatchLocalDatesAndKeepMissingDaysSeparateFromZero() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    for (month, day, hours) in [(3, 10, 23), (11, 3, 25), (1, 1, 24)] {
        let start = try #require(cal.date(from: DateComponents(year: 2024, month: month, day: day)))
        func bin(_ offset: Int, _ values: [String: Double]) throws -> TimeBin {
            let date = try #require(cal.date(byAdding: .day, value: offset, to: start))
            let span = try #require(cal.dateInterval(of: .day, for: date))
            return TimeBin(start: span.start, end: span.end, values: values)
        }
        let recent = try (0..<7).map { index in
            try bin(index, index == 5 ? [:] : ["Studio": 100, "Web": 30])
        }
        let prior = try [
            bin(-7, ["Studio": 90]), bin(-6, ["Web": 10]), bin(-5, ["Studio": 70]),
            bin(-4, ["Studio": 120]), bin(-3, [:]), bin(-2, ["Studio": 300]),
        ]
        let pairs = WeekdayPairs(current: recent, prior: prior.reversed(), category: "Studio", calendar: cal)
        #expect(pairs.rows.count == 7)
        #expect(pairs.matched == 4)
        #expect(pairs.meanDifference == 30)
        #expect(pairs.maximum == 300)
        #expect(pairs.rows.map(\.previousValue) == [90, 0, 70, 120, nil, 300, nil])
        #expect(pairs.rows.map(\.difference) == [10, 100, 30, -20, nil, nil, nil])
        #expect(pairs.rows.first?.day.duration == Double(hours * 3600))
        #expect(pairs.rows[1].previous.start == prior[1].start)
        #expect(pairs.rows[1].day.start == recent[1].start)
        let all = WeekdayPairs(current: recent, prior: prior, category: nil, calendar: cal)
        #expect(all.rows[1].difference == 120)
        let sparse = WeekdayPairs(current: recent, prior: Array(prior.prefix(3)), category: nil, calendar: cal)
        #expect(sparse.matched == 3)
        #expect(sparse.meanDifference == nil)
    }
}

@Test func weekdayPairsNeverComparePartialBarsOrOtherWeeks() {
    let cal = Calendar(identifier: .gregorian)
    let start = cal.startOfDay(for: origin)
    let end = cal.date(byAdding: .day, value: 1, to: start)!
    let full = TimeBin(start: start, end: end, values: ["Work": 120])
    let partial = TimeBin(start: start, end: start.addingTimeInterval(120), values: ["Work": 120])
    let pairs = WeekdayPairs(current: [partial, full], prior: [full], category: nil, calendar: cal)
    #expect(pairs.rows.count == 1)
    #expect(pairs.matched == 0)
    #expect(pairs.rows.first?.previousValue == nil)
    #expect(pairs.rows.first?.currentValue == 120)
    #expect(WeekdayPairs(current: [], prior: [full], category: nil).maximum == 0)
}

@Test func profitRankingKeepsUnpricedWorkLastAndTotalsIntact() async throws {
    let rates = [("A", 120.0), ("B", 15), ("C", 0), ("D", 100), ("E", 120)]
    let projects = rates.map { Project($0.0, client: $0.0, rate: $0.1) }
    let entries = projects.enumerated().map { index, project in
        let start = origin.addingTimeInterval(Double(index * 3600))
        return WorkEntry(
            title: project.id, project: project.id, start: start, end: start.addingTimeInterval(3600),
            billable: project.id != "D")
    }
    var book = BusinessBook()
    var me = book.roster[0]
    me.hourlyCost = 30
    try book.configure(me)
    book.expenses = [Expense("Travel", project: "A", date: origin, amount: 10)]
    let sheet = Timesheet(entries: entries, projects: projects, book: book, range: nil)
    let report = try await ProfitReport.load(sheet: sheet, roster: book.roster, group: .project)
    let expected: [ProfitReport.Order: [String]] = [
        .time: ["A", "B", "C", "D", "E"], .profit: ["E", "A", "B", "D", "C"],
        .losses: ["D", "B", "A", "E", "C"], .revenue: ["A", "E", "B", "D", "C"],
        .margin: ["E", "A", "B", "C", "D"], .lowMargin: ["B", "A", "E", "C", "D"],
    ]
    for order in ProfitReport.Order.allCases {
        let result = try await report.ranked(by: order)
        #expect(result.map(\.label) == expected[order])
        #expect(result.first(where: { $0.label == "C" })?.profit == nil)
        #expect(result.first(where: { $0.label == "D" })?.profit == -30)
        #expect(result.first(where: { $0.label == "D" })?.margin == nil)
    }
    #expect(report.total.profit == nil)
    #expect(report.total.labor == 150)
    #expect(report.total.expenses == 10)
    #expect(report.rows.map(\.label) == expected[.time])
}

@Test func profitCancellationAndFixedFeesAcrossGroups() async throws {
    let entries = (0..<520).map { index in
        let start = origin.addingTimeInterval(Double(index * 10))
        return WorkEntry(
            title: "Task \(index)", project: "A", start: start, end: start.addingTimeInterval(9),
            billable: true, tags: "Tag \(index)", team: "Team \(index)")
    }
    var book = BusinessBook()
    try book.setFee(FixedFee(project: "A", currency: "USD", amount: 123, start: origin, end: origin))
    let sheet = Timesheet(entries: entries, projects: [Project("A", client: "One", rate: 80)], book: book, range: nil)
    let roster = book.roster
    for group in ProfitReport.Group.allCases {
        var probe = CancellationProbe()
        #expect(throws: CancellationError.self) {
            try ProfitReport(sheet: sheet, roster: roster, group: group, checking: { try probe.check() })
        }
        let report = try await ProfitReport.load(sheet: sheet, roster: roster, group: group, currency: "USD")
        #expect(report.total.revenue == 123)
        let ordered = try await report.ranked(by: .revenue)
        #expect(ordered.reduce(Decimal.zero) { $0 + ($1.revenue ?? 0) } == 123)
        if group == .task {
            var ranking = CancellationProbe()
            #expect(throws: CancellationError.self) {
                try report.ranked(by: .margin, checking: { try ranking.check() })
            }
        }
    }
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await ProfitReport.load(sheet: sheet, roster: roster, group: .task)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}

@Test func hourComparisonDistinguishesMissingPeriodsFromQuietHours() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let first = cal.startOfDay(for: origin)
    let info = [AppInfo("a", "Editor", category: "Studio"), AppInfo("b", "Browser", category: "Web")]
    func range(_ name: String, _ start: Double, _ end: Double) -> Session {
        Session(name, first.addingTimeInterval(start), first.addingTimeInterval(end))
    }
    func report(_ rows: [Session]) -> Report {
        var data = Report(Archive(apps: info, sessions: rows), calendar: cal)
        data.sessions = []
        return data
    }
    let a = report([range("a", 3500, 3700), range("b", 3800, 3850)])
    let b = report([range("a", 100, 108), range("b", 3800, 3810)])
    let hours = HourComparison.hours(before: a, after: b)
    #expect(hours.count == 24)
    #expect(hours[0].difference == -92)
    #expect(hours[1].difference == -140)
    #expect(hours[2].difference == 0)
    #expect(hours[1].maximum == 150)
    let studio = HourComparison.hours(before: a, after: b, category: "Studio")
    #expect(studio[1].current == 0)
    #expect(studio[1].difference == -100)
    let missing = HourComparison.hours(before: report([]), after: b)
    #expect(missing.allSatisfy { $0.baseline == nil && $0.difference == nil })
    #expect(missing[1].current == 10)
    let apps = b.changes(since: a, hour: 1)
    #expect(apps.map(\.id) == ["a", "b"])
    #expect(apps.map(\.current) == [0, 10])
    #expect(apps.map(\.baseline) == [100, 50])
    #expect(b.changes(since: a, hour: 1, category: "Web").map(\.id) == ["b"])
    #expect(b.changes(since: a, hour: 24).isEmpty)
    #expect(b.changes(since: a, hour: -1).isEmpty)
}

@Test func hourComparisonIncludesBothOccurrencesOfTheRepeatedLocalHour() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    func wholeDay(_ month: Int, _ day: Int) throws -> Report {
        let date = try #require(cal.date(from: DateComponents(year: 2024, month: month, day: day)))
        let interval = try #require(cal.dateInterval(of: .day, for: date))
        let data = Archive(apps: [AppInfo("a", "Editor", category: "Studio")],
                           sessions: [Session("a", interval.start, interval.end)])
        return Report(data, calendar: cal)
    }
    let spring = try wholeDay(3, 10)
    let autumn = try wholeDay(11, 3)
    let pairs = HourComparison.hours(before: spring, after: autumn, category: "Studio")
    #expect(pairs[1].current == 7200)
    #expect(pairs[2].baseline == 0)
    #expect(pairs.compactMap(\.baseline).reduce(0, +) == 23 * 3600)
    #expect(pairs.compactMap(\.current).reduce(0, +) == 25 * 3600)
    #expect(autumn.changes(since: spring, hour: 1).first?.current == 7200)
}
