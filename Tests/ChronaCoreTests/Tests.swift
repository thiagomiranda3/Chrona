import CryptoKit
import Foundation
import Testing

@testable import ChronaCore

private let start = Date(timeIntervalSince1970: 1_704_497_400)  // Fri, Jan 5 2024 23:30 UTC
private func time(_ seconds: Int) -> Date { start.addingTimeInterval(Double(seconds)) }
private let apps = [AppInfo("a", "Editor"), AppInfo("b", "Browser")]
private func calendar(_ zone: String = "UTC") -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: zone)!
    return cal
}
private func database(_ body: (Store, URL) throws -> Void) throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appending(path: "test.sqlite")
    let store = try Store(url: url)
    for app in apps { try store.save(app) }
    try body(store, url)
}

@Test func onlyOneForegroundApp() {
    var tracker = Tracker()
    tracker.update(at: start, app: "a", idle: 0, threshold: 180)
    #expect(tracker.update(at: time(10), app: "a", idle: 1, threshold: 180) == nil)
    #expect(tracker.update(at: time(20), app: "b", idle: 0, threshold: 180)?.seconds == 20)
    #expect(tracker.update(at: time(30), app: nil, idle: 0, threshold: 180, reason: "pause")?.seconds == 10)
    #expect(tracker.update(at: time(500), app: nil, idle: 0, threshold: 180) == nil)
    #expect(tracker.current == nil)
}
@Test func retroactiveIdleAndResume() {
    var tracker = Tracker()
    tracker.update(at: start, app: "a", idle: 0, threshold: 180)
    tracker.update(at: time(90), app: "a", idle: 30, threshold: 180)
    let closed = tracker.update(at: time(240), app: "a", idle: 180, threshold: 180)
    #expect(closed?.end == time(60))
    #expect(tracker.current == nil)
    tracker.update(at: time(250), app: "a", idle: 3, threshold: 180)
    #expect(tracker.current?.start == time(247))
}
@Test func returnBetweenPolls() {
    var tracker = Tracker()
    tracker.update(at: start, app: "a", idle: 0, threshold: 180)
    tracker.update(at: time(150), app: "a", idle: 140, threshold: 180)
    #expect(tracker.update(at: time(200), app: "a", idle: 2, threshold: 180)?.end == time(10))
    #expect(tracker.current?.start == time(198))
}
@Test func projectBoundary() {
    var tracker = Tracker()
    tracker.update(at: start, app: "a", idle: 0, threshold: 180, project: "one")
    #expect(tracker.update(at: time(5), app: "a", idle: 0, threshold: 180, project: "two")?.project == "one")
    #expect(tracker.current?.project == "two")
}
@Test func fridayToSaturday() {
    let data = Report(Archive(apps: apps, sessions: [Session("a", start, time(5400))]), calendar: calendar())
    #expect(data.weekdays.seconds == 1800)
    #expect(data.weekends.seconds == 3600)
    #expect(data.daily.count == 2)
    #expect(data.weekends.share == 2.0 / 3.0)
    #expect(data.journeys["a"]?.days == 2)
}
@Test func dayOffComparisonUsesActiveDaysAndIncludesAppsMissingOnEitherSide() {
    let items = [
        AppInfo("a", "Editor", category: "Work"), AppInfo("b", "Browser", category: "Work"),
        AppInfo("c", "Reader", category: "Books"),
    ]
    let log = Archive(apps: items, sessions: [
        Session("a", time(1700), time(1900)), // Fri to Sat
        Session("b", time(2000), time(2100)), // Sat only
        Session("c", time(3 * 86400), time(3 * 86400 + 60)), // Mon only
    ])
    let data = Report(log, calendar: calendar())
    let rows = data.dayOffChanges(byApp: true)
    #expect(rows.map(\.id) == ["b", "a", "c"])
    #expect(rows.map(\.baseline) == [0, 50, 30])
    #expect(rows.map(\.current) == [100, 100, 0])
    #expect(rows.map(\.displayedDelta) == [100, 50, -30])
    let categories = data.dayOffChanges(byApp: false)
    #expect(categories.map(\.id) == ["Work", "Books"])
    #expect(categories.map(\.displayedDelta) == [150, -30])
    #expect(categories.reduce(0) { $0 + $1.current } == data.weekends.average)
    #expect(categories.reduce(0) { $0 + $1.baseline } == data.weekdays.average)
    let reversed = Report(log, calendar: calendar(), workdays: [7])
    #expect(reversed.dayOffChanges(byApp: true).map(\.displayedDelta) == [-100, -50, 30])
    #expect(Report(log, calendar: calendar(), workdays: []).dayOffChanges(byApp: false).isEmpty)
    #expect(Report(log, calendar: calendar(), workdays: Set(1...7)).dayOffChanges(byApp: true).isEmpty)
}

@Test func dayOffComparisonSortsTiesAndClipsAtTheSelectedRange() {
    let log = Archive(apps: apps, sessions: [
        Session("a", time(1700), time(1800)), Session("b", time(1800), time(2000)),
    ])
    let range = DateInterval(start: time(1710), end: time(1890))
    let rows = Report(log, in: range, calendar: calendar()).dayOffChanges(byApp: true)
    #expect(rows.map(\.id) == ["a", "b"])
    #expect(rows.map(\.displayedDelta) == [-90, 90])
}

@Test func dayWindowsRetainGapsClipAndPageAcrossClockChanges() throws {
    let cal = calendar("America/New_York")
    let first = cal.date(from: DateComponents(year: 2024, month: 3, day: 1))!
    let end = cal.date(byAdding: .day, value: 35, to: first)!
    let interval = DateInterval(start: first, end: end)
    let latest = cal.date(byAdding: .day, value: -1, to: end)!
    let log = [first: 300.0, latest: 60.0]
    let current = try #require(DayWindow(daily: log, interval: interval, page: -1, calendar: cal))
    #expect(current.page == 0 && current.pages == 2)
    #expect(current.bins.count == 31)
    #expect(current.bins.last?.end == end)
    #expect(current.bins.last?.total == 60)
    #expect(current.bins.dropLast().allSatisfy { $0.values.isEmpty })
    #expect(current.bins.filter { $0.end.timeIntervalSince($0.start) == 23 * 3600 }.count == 1)
    let earlier = try #require(DayWindow(daily: log, interval: nil, page: Int.max, calendar: cal))
    #expect(earlier.page == 1 && earlier.bins.count == 4)
    #expect(earlier.bins.first?.start == first)
    #expect(earlier.bins.first?.total == 300)
    #expect(earlier.bins.last?.end == current.bins.first?.start)
    #expect(DayWindow(daily: [:], interval: nil, page: 0, calendar: cal) == nil)
    let exact = DateInterval(start: current.bins[0].start, end: end)
    #expect(DayWindow(daily: log, interval: exact, page: 0, calendar: cal)?.pages == 1)
}

@Test func exactMidnight() {
    let data = Report(Archive(apps: apps, sessions: [Session("a", start, time(1800))]), calendar: calendar())
    #expect(data.journeys["a"]?.days == 1)
    #expect(data.weekends.days == 0)
}
@Test func gapAndWeekendMix() {
    let data = Report(
        Archive(
            apps: apps,
            sessions: [Session("a", start, time(5)), Session("a", time(3 * 86400), time(3 * 86400 + 15))]),
        calendar: calendar())
    #expect(data.journeys["a"]?.longestAbsence == 2)
    #expect(data.journeys["a"]?.gaps.count == 1)
    #expect(data.weekdays.average == 10)
    #expect(data.weekends.average == 0)
}
@Test func daylightSaving() {
    let cal = calendar("America/New_York")
    for month in [3, 11] {
        let date = cal.date(from: DateComponents(year: 2024, month: month, day: month == 3 ? 10 : 3))!
        let range = cal.dateInterval(of: .day, for: date)!
        let data = Report(Archive(apps: apps, sessions: [Session("a", range.start, range.end)]), calendar: cal)
        #expect(data.daily.count == 1)
        #expect(data.hourly.values.reduce(0, +) == (month == 3 ? 23.0 : 25.0) * 3600)
    }
}
@Test func groupedFocusAndSwitches() {
    var related = apps
    related[0].groupName = "work"
    related[1].groupName = "work"
    let data = Report(
        Archive(
            apps: related,
            sessions: [
                Session("a", start, time(600)), Session("b", time(600), time(1200)),
                Session("a", time(1200), time(1600)),
            ]))
    #expect(data.focusSeconds == 1600)
    #expect(data.switches == 2 && data.returns == 1 && data.interruptions == 0)
}
@Test func classifications() {
    #expect(AppInfo.classify("com.apple.dt.Xcode", "Test", declared: "public.app-category.games") == "Games")
    #expect(AppInfo.classify("unknown", "App", declared: "public.app-category.photo-video") == "Photo Video")
}
@Test func checkpointSurvivesReopen() throws {
    try database { store, url in
        var row = Session("a", start, time(90))
        try store.save(row)
        let reopened = try Store(url: url)
        #expect(try reopened.history().sessions.first?.seconds == 90)
        row.end = time(25)
        try reopened.save(row)
        #expect(try store.history().sessions.count == 1)
        #expect(try store.history().sessions.first?.seconds == 25)
    }
}
@Test func consentCheckedForEveryMCPRead() throws {
    try database { store, url in
        let reader = try Store(url: url, readOnly: true)
        #expect(throws: HistoryError.self) { try reader.history(mcp: true) }
        try store.set("mcp", true)
        #expect(try reader.history(mcp: true).apps.count == 2)
        try store.set("mcp", false)
        #expect(throws: HistoryError.self) { try reader.history(mcp: true) }
    }
}
@Test func eraseAndRestore() throws {
    try database { store, _ in
        try store.save(Session("a", start, time(100)))
        let original = try store.history()
        try store.remove(DateInterval(start: time(20), end: time(70)))
        let records = try store.history().sessions
        #expect(records.map(\.seconds) == [20, 30])
        var edit = records[1]
        edit.start = time(10)
        #expect(throws: HistoryError.self) { try store.edit(edit) }
        #expect(throws: HistoryError.self) {
            try store.restore(Archive(apps: apps, sessions: [records[0], edit]))
        }
        #expect(try store.history().sessions.count == 2)
        try store.restore(original)
        let range = DateInterval(start: time(20), end: time(45))
        #expect(try Report(store.history(range), in: range).total == 25)
    }
}

@Test func backupRoundTrip() throws {
    let archive = Archive(apps: apps, sessions: [Session("a", start, time(60))])
    let plain = try Backup.encode(archive, password: "")
    let encrypted = try Backup.encode(archive, password: "sample🔒")
    #expect(try Backup.decode(plain, password: "").sessions == archive.sessions)
    #expect(try Backup.decode(encrypted, password: "sample🔒").sessions == archive.sessions)
    #expect(throws: (any Error).self) { try Backup.decode(encrypted, password: "different") }
}

@Test func shortIntervalsKeepEverySecondAcrossCategories() {
    var groups = apps
    groups[0].category = "Design"
    groups[1].category = "Browsing"
    let report = Report(
        Archive(apps: groups, sessions: [Session("a", time(17), time(53)), Session("b", time(53), time(122))]),
        calendar: calendar())
    let bars = TimeBin.series(report, interval: nil, isDay: true, calendar: calendar())
    #expect(bars.count == 20)
    #expect(bars.reduce(0) { $0 + $1.total } == 105)
    #expect(bars.contains { $0.values.count == 2 })
    #expect(bars.allSatisfy { $0.total <= $0.end.timeIntervalSince($0.start) })
}
@Test func reportComparisonClipsSessionsAndDropsRawHistory() {
    let archive = Archive(
        apps: apps, sessions: [Session("a", time(-150), time(300)), Session("b", time(400), time(700))])
    let span = DateInterval(start: time(-3), end: time(538))
    let full = Report(archive, in: span)
    let comparison = Report.comparison(archive, in: span)
    #expect(comparison.apps == full.apps)
    #expect(comparison.categories == full.categories)
    #expect(comparison.total == full.total)
    #expect(comparison.sessions.isEmpty)
}
@Test func chartsKeepEmptyDaysAndSplitMidnight() {
    let cal = calendar()
    let week = DateInterval(start: cal.startOfDay(for: start), duration: 7 * 86400)
    let report = Report(Archive(apps: apps, sessions: [Session("a", start, time(3600))]), in: week, calendar: cal)
    let bins = TimeBin.series(report, interval: week, isDay: false, calendar: cal)
    #expect(bins.map(\.total) == [1800, 1800, 0, 0, 0, 0, 0])
}
@Test func unevenCalendarDaysDoNotDuplicateTime() {
    let cal = calendar("America/New_York")
    for month in [3, 11] {
        let day = cal.date(from: DateComponents(year: 2024, month: month, day: month == 3 ? 10 : 3))!
        let range = cal.dateInterval(of: .day, for: day)!
        let report = Report(
            Archive(apps: apps, sessions: [Session("a", range.start, range.end)]), in: range, calendar: cal)
        let bins = TimeBin.series(report, interval: range, isDay: true, calendar: cal)
        #expect(bins.reduce(0) { $0 + $1.total } == range.duration)
        #expect(bins.first?.start == range.start)
        #expect(bins.last?.end == range.end)
    }
}
@Test func annualChartIncludesAllMonths() {
    let cal = calendar()
    let range = cal.dateInterval(of: .year, for: start)!
    let report = Report(Archive(apps: apps, sessions: [Session("a", start, time(123))]), in: range, calendar: cal)
    let bins = TimeBin.series(report, interval: range, isDay: false, calendar: cal)
    #expect(bins.count == 12)
    #expect(bins.first?.total == 123)
    #expect(bins.last?.end == range.end)
}

@Test func compareBothSidesOfCategoryChanges() {
    var a = Report(Archive(apps: [], sessions: []))
    var b = a
    #expect(a.changes(since: b).isEmpty)
    a.categories = ["Gone": 40, "Both": 20, "Stable": 10]
    b.categories = ["New": 40, "Both": 30, "Stable": 10]
    let rows = b.changes(since: a)
    #expect(rows.map(\.id) == ["Gone", "New", "Both", "Stable"])
    #expect(rows.map(\.relativeChange) == [-1, nil, 0.5, 0])
    #expect(rows.map(\.maximum) == a.changes(since: b).map(\.maximum))
    #expect(rows.reduce(0) { $0 + $1.current } == 80)
    #expect(rows.reduce(0) { $0 + $1.baseline } == 70)
}

@Test func filtersKeepTagsCategoriesAndBundleIDsSeparate() {
    var tagged = AppInfo("app.one", "One", category: "Work")
    tagged.tags = "Read,  Music  , app.two"
    let other = AppInfo("app.two", "Two", category: "Music")
    #expect([tagged, other].filter(UsageFilter.category("Music").matches) == [other])
    #expect([tagged, other].filter(UsageFilter.tag("Music").matches) == [tagged])
    #expect([tagged, other].filter(UsageFilter.app("app.two").matches) == [other])
}

@Test func profileSplitsHoursAndKeepsSwitchDirection() throws {
    let rows = [
        Session("b", time(-30), start), Session("a", start, time(2100)),
        Session("b", time(2100), time(2160)), Session("a", time(2160), time(2280)),
        Session("b", time(2350), time(2400)),
    ]
    let r = Report(Archive(apps: apps, sessions: rows), calendar: calendar())
    let p = try #require(r.profile(for: "a"))
    #expect(p.hourly == [23: 1800, 0: 420])
    #expect(p.peakHour == 23)
    #expect(p.averageVisit == 1110)
    #expect(p.journey.days == 2)
    #expect(p.share == 2220.0 / 2360)
    #expect(p.incoming == [.init(id: "b", count: 2)])
    #expect(p.outgoing == [.init(id: "b", count: 1)])
    #expect(r.profile(for: "unknown") == nil)
    let clipped = Report(
        Archive(apps: apps, sessions: rows), in: DateInterval(start: time(1800), end: time(2000)),
        calendar: calendar())
    #expect(clipped.profile(for: "a")?.hourly == [0: 200])
    #expect(clipped.profile(for: "a")?.incoming.isEmpty == true)
    #expect(clipped.profile(for: "b") == nil)
}

@Test func chartAlignsPartialMonthsAndIncludesLastDraggedBar() throws {
    let cal = calendar("America/New_York")
    let first = cal.date(from: DateComponents(year: 2024, month: 1, day: 31))!
    let last = cal.date(from: DateComponents(year: 2024, month: 5, day: 7))!
    let interval = DateInterval(start: first, end: last)
    let report = Report(Archive(apps: apps, sessions: [Session("a", first, last)]), calendar: cal)
    let bins = TimeBin.series(report, interval: interval, isDay: false, calendar: cal)
    #expect(bins.map { cal.component(.day, from: $0.start) } == [31, 1, 1, 1, 1])
    #expect(bins.reduce(0) { $0 + $1.total } == interval.duration)
    let selected = try #require(TimeBin.selection(in: bins, from: 3, through: 1))
    #expect(selected == TimeBin.selection(in: bins, from: 1, through: 3))
    #expect(cal.component(.month, from: selected.end) == 5)
    #expect(TimeBin.selection(in: bins, from: 0, through: 4) == interval)
    #expect(TimeBin.selection(in: bins, from: 0, through: 0)?.duration == 86400)
    #expect(TimeBin.selection(in: bins, from: -1, through: 1) == nil)
    #expect(TimeBin.selection(in: [], from: 0, through: 0) == nil)
}

@Test func storedComparisonMatchesClippedHistoryWithFilters() throws {
    try database { store, _ in
        var a = apps[0]
        a.category = "Design"
        a.tags = "Music, Tools"
        var b = apps[1]
        b.category = "Music"
        try store.save(a)
        try store.save(b)
        let rows = [
            Session("a", time(-30), start), Session("b", start, time(12)),
            Session("a", time(15), time(20).addingTimeInterval(0.875)),
            Session("b", time(21), time(900)), Session("a", time(900), time(1000)),
        ]
        for row in rows { try store.save(row) }
        let range = DateInterval(start: start, end: time(900))
        let full = try Report(store.history(range), in: range)
        let summary = try store.comparison(in: range)
        #expect(summary.total == full.total)
        #expect(summary.categories == full.categories)
        #expect(summary.apps == full.apps)
        #expect(try store.comparison(in: range, filter: .tag("Music")).apps == ["a": 5.875])
        #expect(summary.sessions.isEmpty)
        #expect(try store.comparison(in: range, filter: .app("b")).total == 891)
        #expect(try store.comparison(in: range, filter: .category("Music")).total == 891)
        #expect(try store.comparison(in: range, filter: .tag("Music")).total == 5.875)
        #expect(try store.comparison(in: range, filter: .tag("missing")).total == 0)
        let clipped = DateInterval(start: time(1), end: time(22))
        #expect(try store.comparison(in: clipped).total == 17.875)
        #expect(try store.comparison(in: DateInterval(start: time(1001), duration: 10)).total == 0)
    }
}

@Test func cachedHoursPreserveRepeatedHoursAndExactEndTimes() throws {
    let cal = calendar("America/New_York")
    let midnight = cal.date(from: DateComponents(year: 2024, month: 11, day: 3))!
    let tomorrow = cal.date(byAdding: .day, value: 1, to: midnight)!
    var tagged = apps[0]
    tagged.tags = "Work, Work,  , Focus"
    let rows = (0..<100).map { n in
        Session(
            "a", midnight.addingTimeInterval(Double(n * 900)), midnight.addingTimeInterval(Double((n + 1) * 900)))
    }
    let report = Report(Archive(apps: [tagged], sessions: rows), calendar: cal, asOf: tomorrow)
    #expect(report.hourly[1] == 7200)
    #expect(report.hourly.count == 24)
    #expect(report.weekends.seconds == 90000)
    #expect(report.tags == ["Work": 90000, "Focus": 90000])
    let journey = try #require(report.journeys["a"])
    #expect(journey.days == 1)
    #expect(journey.last == tomorrow)
    #expect(journey.daysSinceUse == 1)
}

@Test func veryShortJourneyDoesNotInventAnEndTime() {
    let end = start.addingTimeInterval(0.00005)
    let report = Report(Archive(apps: apps, sessions: [Session("a", start, end)]))
    #expect(report.journeys["a"]?.last == end)
}

@Test func overnightSchedulesUseTheShiftStartWeekday() {
    let shift = WorkSchedule(workdays: [6, 7], start: 22, end: 6)
    #expect(!shift.contains(weekday: 6, hour: 5))
    #expect(shift.contains(weekday: 6, hour: 22))
    #expect(shift.contains(weekday: 7, hour: 5))
    #expect(shift.contains(weekday: 1, hour: 0))
    #expect(!shift.contains(weekday: 1, hour: 6))
    #expect(!shift.contains(weekday: 1, hour: 23))
    #expect(!WorkSchedule(workdays: [1], start: 10, end: 10).contains(weekday: 1, hour: 10))
}

@Test func weekdayAveragesUseActiveDaysAndPreserveGaps() throws {
    var cal = calendar()
    cal.firstWeekday = 2
    let rows = [Session("a", start, time(5400)), Session("b", time(604800), time(605400))]
    let r = Report(Archive(apps: apps, sessions: rows), calendar: cal)
    let stats = r.weekdayUsage(schedule: WorkSchedule(workdays: [6], start: 9, end: 24), calendar: cal)
    #expect(stats.map(\.id) == [2, 3, 4, 5, 6, 7, 1])
    #expect(stats[0].average == nil)
    #expect(stats[4].days == 2)
    #expect(stats[4].average == 1200)
    #expect(stats[5].outside == 3600)
    #expect(stats.reduce(0) { $0 + $1.total } == r.total)
    let night = r.weekdayUsage(schedule: WorkSchedule(workdays: [6], start: 22, end: 2), calendar: cal)
    #expect(night.reduce(0) { $0 + $1.scheduled } == r.total)
}

@Test func boundedHistoryIncludesLongSessionsAndSupportsReadOnlyClients() throws {
    try database { store, url in
        let interval = DateInterval(start: start, end: time(100))
        let crossing = Session("a", time(-10), time(5 * 86400))
        try store.save(crossing)
        try store.save(Session("b", time(6 * 86400), time(8 * 86400)))
        let reader = try Store(url: url, readOnly: true)
        let found = try reader.history(interval).sessions
        let total = try reader.comparison(in: interval).total
        #expect(found == [crossing])
        #expect(total == 100)
        try store.remove(interval)
        let remaining = try store.history(interval).sessions
        let lengths: [Double] = try store.history().sessions.map { $0.seconds }
        let expected: [Double] = [10, 431_900, 172_800]
        #expect(remaining.isEmpty)
        #expect(lengths == expected)
    }
}

@Test func boundedHistoryDoesNotDuplicateSessionsOnCutoff() throws {
    try database { store, _ in
        let interval = DateInterval(start: start, end: time(100))
        let session = Session("a", time(75), time(86500))
        try store.save(session)
        #expect(try store.history(interval).sessions == [session])
        #expect(try store.comparison(in: interval).total == 25)
    }
}

@Test func upgradeAddsSparseIndexWithoutChangingExistingHistory() throws {
    try database { store, url in
        let row = Session("a", start, time(3 * 86400))
        try store.save(row)
        try store.set("mcp", true)
        // Recreate the v1 schema inside the temporary fixture only.
        try store.db.write { db in
            try db.execute(sql: "DROP INDEX sessionsLong")
            try db.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'long-session-index'")
        }
        let interval = DateInterval(start: time(3600), duration: 60)
        let reader = try Store(url: url, readOnly: true)
        #expect(try reader.history(interval, mcp: true).sessions == [row])
        let upgraded = try Store(url: url)
        #expect(try upgraded.history(interval, mcp: true).sessions == [row])
        #expect(try upgraded.comparison(in: interval).total == 60)
        let indexNames: [String] = try upgraded.db.read { db in
            let indexes = try db.indexes(on: "sessions")
            return indexes.map { $0.name }
        }
        #expect(indexNames.contains("sessionsLong"))
    }
}

@Test func quickReturnsMeasureTheEntireVisitAcrossProjectChanges() {
    let rows = [
        Session("a", start, time(30)),
        Session("b", time(30), time(34), project: "One"),
        Session("b", time(34), time(39), project: "Two"),
        Session("a", time(39), time(65)),
        Session("b", time(65), time(69)),
        Session("b", time(69), time(75)),
        Session("a", time(75), time(120)),
    ]
    let r = Report(Archive(apps: apps, sessions: rows))
    #expect(r.returns == 3)
    #expect(r.quickReturns == 1)
    #expect(r.quickReturnSeconds == 9)
    #expect(r.quickReturnsByApp == ["b": 1])
    #expect(r.histogram[0] == 4)
    #expect(r.interruptions == 4)
}

@Test func gapsAndRangeBoundariesDoNotCreateQuickReturns() {
    let rows = [
        Session("a", start, time(10)), Session("b", time(11), time(15)), Session("a", time(15), time(20)),
        Session("b", time(21), time(25)), Session("a", time(26), time(30)),
    ]
    let r = Report(Archive(apps: apps, sessions: rows))
    #expect(r.returns == 0)
    #expect(r.quickReturns == 0)
    let interval = DateInterval(start: time(2), end: time(40))
    let clipped = Report(
        Archive(
            apps: apps,
            sessions: [
                Session("a", start, time(2)), Session("b", time(2), time(6)), Session("a", time(6), time(45)),
            ]), in: interval)
    #expect(clipped.quickReturnsByApp.isEmpty)
}

@Test func switchesWithinAGroupCanStillBeQuickReturns() {
    var group = apps
    group[0].groupName = "Code"
    group[1].groupName = "Code"
    let rows = [Session("a", start, time(60)), Session("b", time(60), time(65)), Session("a", time(65), time(90))]
    let report = Report(Archive(apps: group, sessions: rows))
    #expect(report.quickReturns == 1)
    #expect(report.interruptions == 0)
    #expect(report.switches == 2)
}

@Test func tiedPeakHoursSelectTheEarlierHour() {
    let report = Report(Archive(apps: apps, sessions: [Session("a", start, time(3600))]), calendar: calendar())
    #expect(report.peak == 0)
}

@Test func inputDuringPauseCannotBackdateTheNextSession() {
    for reason in ["pause", "locked", "ignored"] {
        var tracker = Tracker()
        tracker.update(at: start, app: "a", idle: 0, threshold: 180)
        tracker.update(at: time(200), app: nil, idle: 195, threshold: 180, reason: reason)
        tracker.update(at: time(600), app: "a", idle: 30, threshold: 180)
        #expect(tracker.current?.start == time(600))
    }
}

@Test func changingAppsAfterIdleStartsAtActivation() {
    var tracker = Tracker()
    tracker.update(at: start, app: "a", idle: 0, threshold: 180)
    tracker.update(at: time(181), app: "a", idle: 181, threshold: 180)
    tracker.update(at: time(200), app: "b", idle: 3, threshold: 180)
    #expect(tracker.current?.start == time(200))
}

@Test func shorteningIdleLimitAppliesToCurrentAppImmediately() {
    var tracker = Tracker()
    tracker.update(at: start, app: "a", idle: 0, threshold: 180)
    tracker.update(at: time(40), app: "a", idle: 5, threshold: 180)
    let closed = tracker.update(at: time(100), app: "a", idle: 65, threshold: 60)
    #expect(closed?.end == time(35))
    #expect(closed?.reason == "idle")
    #expect(tracker.isIdle)
    #expect(tracker.current == nil)
}

@Test func newAppIdleLimitDoesNotTrimThePreviousApp() {
    var tracker = Tracker()
    tracker.update(at: start, app: "a", idle: 0, threshold: 300)
    let closed = tracker.update(at: time(90), app: "b", idle: 70, threshold: 60)
    #expect(closed?.end == time(90))
    #expect(tracker.current == nil)
}

@Test func lockSleepAndSessionEventsWaitForFreshInput() {
    var gate = ActivityGate()
    for event in ["sleep", "lock", "switch", "lock"] { gate.suspend(event) }
    #expect(gate.generation == 3)
    gate.resume("sleep", at: start)
    gate.resume("switch", at: time(2))
    let whileLocked = gate.allowsTracking(at: time(3), idle: 0)
    #expect(!whileLocked)
    gate.resume("lock", at: time(5))
    gate.resume("lock", at: time(8))
    let stale = gate.allowsTracking(at: time(10), idle: 6)
    let fresh = gate.allowsTracking(at: time(10), idle: 4)
    #expect(!stale)
    #expect(fresh)
}

@Test func recoverOnlyConfirmedInputAfterInterruptedSession() throws {
    try database { store, url in
        var tracker = Tracker()
        tracker.update(at: start, app: "a", idle: 0, threshold: 180)
        #expect(tracker.checkpoint == nil)
        tracker.update(at: time(60), app: "a", idle: 40, threshold: 180)
        try store.save(#require(tracker.checkpoint))
        let reopened = try Store(url: url)
        #expect(try reopened.history().sessions.map(\.seconds) == [20])
        let complete = tracker.update(at: time(80), app: "b", idle: 0, threshold: 180)
        try store.save(#require(complete))
        #expect(try reopened.history().sessions.map(\.seconds) == [80])
    }
}

@Test func clockRollbackAndRapidSwitchesKeepSessionsDisjoint() {
    var tracker = Tracker()
    tracker.update(at: start, app: "a", idle: 0, threshold: 180)
    tracker.update(at: time(10), app: "a", idle: 0, threshold: 180)
    let row = tracker.update(at: time(1), app: "b", idle: 0, threshold: 180)
    #expect(row?.end == time(10))
    #expect(row?.reason == "clock")
    #expect(tracker.current == nil)
    var rows = [Session]()
    for i in 0...1200 {
        let date = time(10).addingTimeInterval(Double(i) / 10)
        if let item = tracker.update(at: date, app: i.isMultiple(of: 2) ? "a" : "b", idle: 0, threshold: 180) {
            rows.append(item)
        }
    }
    #expect(rows.count == 1200)
    #expect(rows.reduce(0.0) { $0 + $1.seconds } == 120)
    #expect(zip(rows, rows.dropFirst()).allSatisfy { $0.end == $1.start })
}

@Test func onlyPublicWebHostsAndKnownProjectNamesAreRetained() {
    let rules = " https://ExAmPlE.org/private, *.test.example.,\nblocked.net"
    for raw in [
        "about:blank", "file:///tmp/private", "https://example.org", "https://mail.example.org./?s=1",
        "https://foo.test.example", "https://blocked.net:8888", "chrome://settings",
    ] {
        #expect(ContextPolicy.host(of: raw, exclusions: rules).isEmpty)
    }
    #expect(
        ContextPolicy.host(of: "https://NOTexample.org:443/p?q=secret#frag", exclusions: rules) == "notexample.org"
    )
    #expect(
        ContextPolicy.project(title: "File.swift — Chrona Pro", names: ["Chrona", "Chrona Pro"]) == "Chrona Pro")
    #expect(ContextPolicy.project(title: "private file", names: ["Chrona"]) == "")
}

@Test func clearingSessionsPreservesRulesAndBackupDoesNotGrantAccess() throws {
    try database { store, _ in
        var app = apps[0]
        app.ignored = true
        app.tags = "work"
        try store.save(app)
        try store.save(Session("b", start, time(12)))
        try store.set("mcp", true)
        try store.set("focus", 40)
        try store.set("workdays", Set([1, 3, 5]))
        try store.set("goals", [Goal("Focus", minutes: 50, period: "day", isLimit: false)])
        try store.set("projects", [Project("Demo", client: "", rate: 10)])
        let archive = try store.history()
        try store.clearHistory()
        let after = try store.history(mcp: true)
        #expect(after.sessions.isEmpty)
        #expect(after.apps.contains(app))
        #expect(after.goals.count == 1 && after.projects == archive.projects)
        #expect(after.workdays == [1, 3, 5] && after.focusMinutes == 40)
        try store.set("focus", 10)
        try store.restore(archive)
        #expect(throws: HistoryError.self) { try store.history(mcp: true) }
        let restored = try store.history()
        #expect(restored.workdays == [1, 3, 5] && restored.focusMinutes == 40)
        #expect(restored.sessions == archive.sessions)
        let legacy = Archive(apps: apps, sessions: archive.sessions)
        let decoded = try JSONDecoder().decode(Archive.self, from: JSONEncoder().encode(legacy))
        try store.restore(decoded)
        #expect(try store.history().focusMinutes == 25)
    }
}

@Test func invalidArchivesCannotReplaceExistingData() throws {
    try database { store, _ in
        let original = Session("a", start, time(5))
        try store.save(original)
        for archive in [
            Archive(apps: apps, sessions: [Session("missing", start, time(6))]),
            Archive(apps: apps, sessions: [original], workdays: [0]),
            Archive(apps: apps, sessions: [original], focusMinutes: 0),
            Archive(apps: apps, sessions: [Session("a", start, start)]),
            Archive(apps: apps, sessions: [original], projects: [Project("A", client: "", rate: -1)]),
            Archive(
                apps: apps, sessions: [original],
                goals: [Goal("Total", minutes: 1, period: "unknown", isLimit: false)]),
        ] {
            #expect(throws: HistoryError.self) { try store.restore(archive) }
            #expect(try store.history().sessions == [original])
        }
    }
}

@Test func sessionExportsKeepSubsecondTimesAndEscapeSpreadsheetCells() throws {
    try database { _, url in
        let output = url.deletingLastPathComponent().appending(path: "report")
        let session = Session("a", start, start.addingTimeInterval(0.125), project: " =hello,\"world\"")
        let report = Report(Archive(apps: apps, sessions: [session]))
        try report.writeSessions(to: output, asCSV: true)
        let csv = try String(contentsOf: output, encoding: .utf8)
        #expect(csv.contains(".125Z"))
        #expect(csv.contains("\"' =hello,\"\"world\"\"\""))
        try report.writeSessions(to: output, asCSV: false)
        let rows = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: output)) as? [[String: String]])
        #expect(rows.count == 1)
        #expect(rows.first?["project"] == session.project)
        #expect(rows.first?["end"] == "2024-01-05T23:30:00.125Z")
        let empty = Report(Archive(apps: apps, sessions: []))
        try empty.writeSessions(to: output, asCSV: false)
        #expect(try String(contentsOf: output, encoding: .utf8) == "[]")
    }
}

@Test func timelineClipsEdgesAndIdentifiesExactForegroundAndGaps() throws {
    let sessions = [
        Session("a", start, time(20)), Session("b", time(20), time(28)), Session("a", time(35), time(55)),
    ]
    let view = try TimelineSlice(sessions, selection: DateInterval(start: time(18), end: time(37)))
    #expect(view.rows.map(\.seconds) == [2, 8, 2])
    #expect(view.total == 12)
    #expect(view.index(at: time(20)) == 1)
    #expect(view.index(at: time(28)) == nil)
    #expect(view.index(at: time(34)) == nil)
    #expect(view.index(at: time(37)) == nil)
    #expect(view.index(at: time(17)) == nil)
    let hidden = try TimelineSlice(sessions, selection: view.range, hideShort: true)
    #expect(hidden.total == 4)
    #expect(hidden.lanes.first?.runs.count == 2)
    #expect(hidden.index(at: time(20)) == nil)
    #expect(hidden.zoom(from: 0.5) == nil)
}

@Test func timelineRanksDeterministicallyAndKeepsOtherAppsInspectable() throws {
    var sessions = [Session]()
    for index in 0..<9 {
        sessions.append(Session("demo.\(index)", time(index * 100), time((index + 1) * 100)))
    }
    let view = try TimelineSlice(sessions)
    #expect(view.lanes.count == 6)
    #expect(view.lanes[0].app == "demo.0")
    #expect(view.lanes[5].app == nil)
    #expect(view.lanes[5].seconds == 400)
    #expect(view.lanes[5].runs.count == 1)
    #expect(view.index(at: time(839)) == 8)
    #expect(view.lanes.reduce(0.0) { $0 + $1.seconds } == view.total)
    #expect(view.zoom(from: 0.8, to: 0.2) == view.zoom(from: 0.2, to: 0.8))
    #expect(view.zoom(from: 0.999, to: 1)?.end == time(900))
    #expect(view.zoom(from: -1)?.duration == 225)
    #expect(view.zoom(from: 0.5, to: 0.501)?.duration == 60)
    let gap = try TimelineSlice(sessions, selection: DateInterval(start: time(1000), duration: 120))
    #expect(gap.rows.isEmpty && gap.range?.duration == 120)
    #expect(gap.zoom(from: 0.5)?.duration == 60)
}

@Test func timelineVisualCompactionPreservesBriefGaps() throws {
    var sessions = [Session]()
    for index in 0..<10000 {
        sessions.append(Session("a", time(index * 2), time(index * 2 + 1)))
    }
    let view = try TimelineSlice(sessions)
    #expect(view.lanes.first?.runs.count == 1)
    #expect(view.index(at: time(9999)) == nil)
    #expect(view.index(at: time(10000)) == 5000)
    #expect(view.total == 10000)
}

@Test func inProgressComparisonsRespectBoundariesAndDaylightSaving() throws {
    let cal = calendar("America/New_York")
    let midnight = try #require(cal.date(from: DateComponents(year: 2024, month: 3, day: 10)))
    let spring = try #require(cal.dateInterval(of: .day, for: midnight))
    let before = try #require(cal.dateInterval(of: .day, for: midnight.addingTimeInterval(-1)))
    let noon = try #require(cal.date(from: DateComponents(year: 2024, month: 3, day: 10, hour: 12)))
    let matching = try #require(spring.matchingElapsedTime(in: before, asOf: noon))
    #expect(matching.duration == 11 * 3600)
    #expect(matching.start == before.start)
    #expect(spring.matchingElapsedTime(in: before, asOf: spring.end) == nil)
    #expect(spring.matchingElapsedTime(in: before, asOf: spring.start) == nil)
    #expect(spring.matchingElapsedTime(in: spring, asOf: noon) == nil)
    let march = try #require(cal.dateInterval(of: .month, for: noon))
    let feb = try #require(cal.dateInterval(of: .month, for: march.start.addingTimeInterval(-1)))
    #expect(march.matchingElapsedTime(in: feb, asOf: march.end.addingTimeInterval(-100)) == nil)
}

@Test func appChangesRankAbsoluteMovementAndIncludeDisappearingApps() {
    var before = Report(Archive(apps: [], sessions: []))
    before.apps = ["steady": 800, "lost": 120, "down": 80]
    var now = Report(Archive(apps: [], sessions: []))
    now.apps = ["steady": 805, "new": 120, "down": 60]
    let rows = now.changes(since: before, byApp: true)
    #expect(rows.map(\.id) == ["lost", "new", "down", "steady"])
    #expect(rows[0].relativeChange == -1)
    #expect(rows[1].relativeChange == nil)
    #expect(rows[2].relativeChange == -0.25)
}

@Test func appDeltaMatchesVisibleSecondsDespiteFractionalEdges() {
    let delta = CategoryChange(id: "app", baseline: 406.950, current: 1486.002)
    #expect(delta.displayedDelta == 1080)
    let reverse = CategoryChange(id: "app", baseline: 1486.002, current: 406.950)
    #expect(reverse.displayedDelta == -1080)
}

@Test func liveTotalOnlyExtendsMatchingSnapshot() {
    let session = Session("a", start, time(20))
    let report = Report(Archive(apps: apps, sessions: [session]))
    #expect(report.liveTotal(at: time(33), active: session, calendar: calendar()) == 33)
    #expect(report.liveTotal(at: time(33), active: nil) == 20)
    #expect(report.liveTotal(at: time(33), active: Session("b", time(22), time(30))) == 20)
    #expect(report.liveTotal(at: time(1900), active: session, calendar: calendar()) == 20)
}

@Test func patternsSeparateFocusAndAppRatingsAcrossMidnight() throws {
    var rated = apps[0]
    rated.rating = "Distracting"
    let report = Report(Archive(apps: [rated], sessions: [Session("a", start, time(5400))]), calendar: calendar())
    let patterns = Patterns(report, calendar: calendar())
    #expect(patterns.activeDays == 2)
    #expect(patterns.focused[23] == 1800)
    #expect(patterns.focused[0] == 3600)
    #expect(patterns.focusPeak == 0)
    #expect(patterns.cells.count == 168)
    #expect(patterns.peak?.mean == 3600)
    #expect(patterns.distracting == 5400)
    #expect(patterns.returnsPerHour == 0)
    #expect(Patterns(Report(Archive(apps: [], sessions: []))).peak == nil)
}
@Test func historicalBaselineMatchesWeekdaysAndSkipsMissingDays() {
    let past = Report(
        Archive(
            apps: apps,
            sessions: [
                Session("a", time(-7 * 86400), time(-7 * 86400 + 100)),
                Session("b", time(-14 * 86400), time(-14 * 86400 + 300)),
                Session("a", time(-6 * 86400), time(-6 * 86400 + 800)),
            ]), calendar: calendar())
    let current = Report(Archive(apps: apps, sessions: [Session("b", start, time(400))]), calendar: calendar())
    let result = RoutineBaseline(
        current: current, history: past, dates: DateInterval(start: time(-28 * 86400), end: start),
        calendar: calendar())
    #expect(result.samples == 2)
    #expect(result.mean == 200)
    #expect(result.comparableMean == 400)
    #expect(result.matchedDays == 1)
}
@Test func annualStreakHandlesDSTAndGaps() throws {
    let cal = calendar("America/New_York")
    let march = try #require(cal.date(from: DateComponents(year: 2024, month: 3, day: 9)))
    let dates = [0, 1, 2, 5].map { cal.date(byAdding: .day, value: $0, to: march)! }
    let rows = dates.map { Session("a", $0, $0.addingTimeInterval(120)) }
    let report = Report(Archive(apps: apps, sessions: rows), calendar: cal)
    let recap = Recap(report, calendar: cal)
    #expect(recap.longestStreak == 3)
    #expect(recap.busiest == march)
    #expect(recap.mostFrequent == "a")
    #expect(recap.leadingApp == "a")
}

@Test func foregroundConfirmationEndsWithItsOwner() {
    var tracker = Tracker()
    tracker.update(at: start, app: "a", idle: 0, threshold: 60)
    for tick in stride(from: 15, through: 180, by: 15) {
        tracker.update(at: time(tick), app: "a", idle: Double(tick), threshold: 60, presence: .meeting)
    }
    #expect(tracker.checkpoint?.end == time(180))
    let closed = tracker.update(at: time(195), app: "b", idle: 195, threshold: 60)
    #expect(closed?.reason == "meeting")
    #expect(tracker.current == nil)
    #expect(Presence.signal(input: true, output: false) == nil)
    #expect(Presence.signal(input: false, output: true) == .playback)
    #expect(Presence.signal(input: true, output: true) == .meeting)
    tracker.update(at: time(200), app: "b", idle: 0, threshold: 60)
    tracker.update(at: time(245), app: "b", idle: 45, threshold: 60, presence: .playback)
    #expect(tracker.update(at: time(310), app: "b", idle: 110, threshold: 60)?.end == time(245))
}
@Test func workspaceBoundariesAndReview() {
    let roots = ["one": "/tmp/work", "two": "/tmp/work/sub"]
    func match(_ path: String) -> String? {
        ContextPolicy.workspace(document: path, folders: roots, projects: ["one", "two"])
    }
    #expect(match("file:///tmp/work/sub/name%20here") == "two")
    #expect(match("file:///tmp/work2/sub") == nil)
    #expect(match("file:///tmp/work/../other") == nil)
    #expect(match("https://example.org/tmp/work") == nil)
    let s = Session("a", start, time(8000))
    #expect(ReviewReason.flag(s, active: s.id) == nil)
    #expect(ReviewReason.flag(s, active: nil) == .longSession)
    #expect(TrackingPolicy.threshold(minutes: 3, reader: true, app: "com.apple.Preview") == 720)
    #expect(TrackingPolicy.threshold(minutes: 3, reader: true, app: "a") == 180)
    #expect(TrackingPolicy.interval(away: false, contextual: true, media: false, saving: true, remaining: 3) == 3)
}

@Test func domainSignalsRequirePairingFocusFreshnessAndConsentRules() throws {
    let key = DomainSignal.newKey()
    let app = "com.apple.Safari"
    let stamp = start.timeIntervalSince1970 * 1000
    func read(_ host: String, front: String = "com.apple.Safari", after: Double = 0, now: Date = start) throws
        -> DomainSignal
    {
        let raw = try JSONEncoder().encode(DomainSignal(app: app, host: host, timestamp: stamp))
        let packet = try AES.GCM.seal(raw, using: SymmetricKey(data: Data(base64Encoded: key)!)).combined!
        return try DomainSignal.read(packet.base64EncodedString(), key: key, now: now, after: after, front: front)
    }
    let signal = try read("www.example.org")
    #expect(signal.value(at: start, exclusions: "") == "www.example.org")
    #expect(signal.value(at: time(15), exclusions: "") == "")
    #expect(signal.value(at: start, exclusions: "example.org") == "")
    #expect(throws: HistoryError.self) { try read("example.org/path") }
    #expect(throws: HistoryError.self) { try read("example.org", front: "org.mozilla.firefox") }
    #expect(throws: HistoryError.self) { try read("example.org", after: stamp) }
    #expect(throws: HistoryError.self) { try read("example.org", now: time(10)) }
}

@Test func vaultIsVerifiedBeforeRemovalAndConflictsRollBack() throws {
    try database { db, url in
        let secret = UUID().uuidString
        let file = url.appendingPathExtension("chronavault")
        let one = Session("a", start, time(20), domain: "secret.example")
        let two = Session("b", time(30), time(80))
        try db.save(one)
        try db.save(two)
        #expect(throws: ProtectionError.self) { try db.seal(before: time(90), to: file, password: "short") }
        #expect(try db.history().sessions.count == 2)
        #expect(try db.seal(before: time(90), to: file, password: secret) == 2)
        #expect(try db.history().sessions.isEmpty)
        #expect(try Data(contentsOf: file).range(of: Data("secret.example".utf8)) == nil)
        #expect(throws: (any Error).self) { try db.unseal(file, password: "wrong") }
        let overlap = Session("a", time(40), time(50))
        try db.save(overlap)
        #expect(throws: ProtectionError.self) { try db.unseal(file, password: secret) }
        #expect(try db.history().sessions == [overlap])
        try db.clearHistory()
        #expect(try db.unseal(file, password: secret) == 2)
        #expect(try db.unseal(file, password: secret) == 0)
        #expect(throws: (any Error).self) { try db.seal(before: time(90), to: file, password: secret) }
        #expect(try db.history().sessions == [one, two])
    }
}
@Test func syncRedactsAndCountsSimultaneousActivityOnce() throws {
    try database { db, url in
        let folder = url.deletingLastPathComponent()
        let key = UUID().uuidString
        let range = DateInterval(start: start, end: time(200))
        let one = UUID()
        let two = UUID()
        let first = Archive(
            apps: apps, sessions: [Session("a", start, time(90), project: "private", domain: "example.org")])
        let second = Archive(apps: apps, sessions: [Session("b", time(60), time(120))])
        _ = try PrivateSync.share(first, folder: folder, device: one, password: key, range: range)
        let saved = try Backup.openEncrypted(folder.appending(path: one.uuidString + ".chronasync"), password: key)
        #expect(saved.sessions.first?.domain == "")
        #expect(saved.sessions.first?.project == "")
        #expect(saved.apps.count == 1)
        try JSONEncoder().encode(first).write(to: folder.appending(path: UUID().uuidString + ".chronasync"))
        let combined = try PrivateSync.share(second, folder: folder, device: two, password: key, range: range)
        #expect(combined.devices.count == 2)
        #expect(combined.unreadable == 1)
        #expect(combined.overlap == 30)
        #expect(combined.top == ["a": 60, "b": 60])
        #expect(combined.total == 120)
        let after = try PrivateSync.share(
            Archive(apps: [], sessions: []), folder: folder, device: one, password: key, range: range)
        #expect(after.total == 60)
        let own = folder.appending(path: one.uuidString + ".chronasync")
        let original = try Data(contentsOf: own)
        #expect(throws: SyncIssue.self) {
            try PrivateSync.share(first, folder: folder, device: one, password: UUID().uuidString, range: range)
        }
        #expect(throws: SyncIssue.self) {
            try PrivateSync.withdraw(folder: folder, device: one, mode: .personal, password: UUID().uuidString)
        }
        #expect(try Data(contentsOf: own) == original)
        try PrivateSync.withdraw(folder: folder, device: one, mode: .personal, password: key)
        #expect(!FileManager.default.fileExists(atPath: own.path))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: two.uuidString + ".chronasync").path))
        #expect(try db.history().sessions.isEmpty)
    }
}

@Test func updateRequiresOfficialAssetAndNewerStableVersion() throws {
    func example(_ tag: String = "v2.0.0", host: String = "github.com", preview: Bool = false) throws -> Release {
        let name = "Chrona-" + tag.dropFirst() + ".zip"
        let object: [String: Any] = [
            "tag_name": tag, "draft": false, "prerelease": preview,
            "assets": [
                [
                    "name": name, "size": 3,
                    "digest": "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
                    "browser_download_url": "https://" + host + "/thiagomiranda3/Chrona/releases/download/" + tag
                        + "/" + name,
                ]
            ],
        ]
        return try JSONDecoder().decode(Release.self, from: JSONSerialization.data(withJSONObject: object))
    }
    let release = try example()
    #expect(release.url != nil)
    #expect(release.matches(Data("abc".utf8)))
    #expect(!release.matches(Data("abd".utf8)))
    #expect(release.newer(than: "1.99.1"))
    #expect(!release.newer(than: "2.0.0"))
    #expect(!release.newer(than: "2.0.1"))
    #expect(try example("v2.0.0-rc1").url == nil)
    #expect(try example(host: "example.invalid").url == nil)
    #expect(try example(preview: true).url == nil)
}

@Test func displayedDatesNeverPrecedeTheFirstSecond() {
    for duration in [0.0, 0.25, 1, 60] {
        let interval = DateInterval(start: start, duration: duration)
        #expect(interval.displayEnd >= start)
        #expect(interval.displayEnd == time(duration == 60 ? 59 : 0))
    }
    let midnight = calendar().startOfDay(for: start)
    let nearMidnight = midnight.addingTimeInterval(-0.125)
    #expect(DateInterval(start: nearMidnight, end: midnight).displayEnd == nearMidnight)
    #expect(DateInterval(start: nearMidnight, duration: 0.25).displayEnd == midnight)
}

@Test func reviewPersistsWithoutChangingUsageOrExports() throws {
    try database { store, url in
        let range = DateInterval(start: start, end: time(12000))
        let older = Session("a", time(-60), time(8000))
        let recent = Session("b", time(8000), time(8001))
        let normal = Session("a", time(8100), time(8180))
        let active = Session("b", time(8300), time(8600), reason: "checkpoint")
        for row in [older, recent, normal, active] { try store.save(row) }
        let before = try store.history()
        let flagged = try store.review(in: range, excluding: active.id)
        #expect(flagged.map(\.session) == [recent, older])
        let queue = ReviewList(flagged, reviewed: false, reason: nil, app: nil, longestFirst: true)
        #expect(queue.visible.map(\.session) == [older, recent])
        let item = try #require(flagged.first)
        try store.setReviewed(true, for: item)
        let reopened = try Store(url: url)
        let list = try reopened.review(in: range, excluding: active.id)
        let reviewed = ReviewList(list, reviewed: true, reason: .veryShort, app: "b", longestFirst: false)
        #expect(reviewed.completed == 1 && reviewed.total == 2)
        #expect(reviewed.visible.map(\.id) == [recent.id])
        #expect(try store.history().sessions == before.sessions)
        #expect(try store.comparison(in: range).total == Report(before, in: range).total)
        try store.setReviewed(false, for: item)
        #expect(try store.review(in: range, excluding: nil).allSatisfy { !$0.reviewed })
    }
}
@Test func reviewClearsOnEditEraseAndRestore() throws {
    try database { db, _ in
        let range = DateInterval(start: start, end: time(300))
        var s = Session("a", start, time(1))
        try db.save(s)
        func first() throws -> ReviewItem { try #require(db.review(in: range, excluding: nil).first) }
        let item = try first()
        try db.setReviewed(true, for: item)
        s.project = "New"
        try db.edit(s)
        #expect(try !first().reviewed)
        #expect(throws: HistoryError.self) { try db.setReviewed(true, for: item) }
        try db.setReviewed(true, for: first())
        try db.remove(range)
        try db.save(s)
        #expect(try !first().reviewed)
        try db.setReviewed(true, for: first())
        let snapshot = try db.history()
        try db.restore(snapshot)
        #expect(try !first().reviewed)
        try db.setReviewed(true, for: first())
        try db.clearHistory()
        #expect(try db.review(in: range, excluding: nil).isEmpty)
    }
}

@Test func editorIncludesSecondsAndMilliseconds() {
    #expect(0.25.preciseElapsed == "250 ms")
    #expect(1.125.preciseElapsed == "00:00:01.125")
    #expect(59.9999.preciseElapsed == "00:01:00")
    #expect(90061.0.preciseElapsed == "25:01:01")
}

@Test func upgradeFromTwoPreservesHistoryAndAddsPrivateReviewState() throws {
    try database { store, url in
        let brief = Session("b", time(5), time(6), domain: "private.example")
        try store.save(brief)
        try store.set("mcp", true)
        try store.db.write { db in
            try db.execute(
                sql: """
                    DROP TRIGGER resetSessionReview;
                    DROP TABLE reviewedSessions;
                    DELETE FROM grdb_migrations WHERE identifier='reviewed-sessions';
                    """)
        }
        let before = try store.history()
        let current = try Store(url: url)
        #expect(try current.history(mcp: true).sessions == before.sessions)
        let range = DateInterval(start: start, end: time(120))
        let item = try #require(current.review(in: range, excluding: nil).first)
        #expect(!item.reviewed)
        try current.setReviewed(true, for: item)
        #expect(try current.history(mcp: true).sessions == before.sessions)
        let path = url.appendingPathExtension("chronavault")
        let password = UUID().uuidString
        #expect(try current.seal(before: time(120), to: path, password: password) == 1)
        #expect(try current.review(in: range, excluding: nil).isEmpty)
        #expect(try current.unseal(path, password: password) == 1)
        let restored = try #require(current.review(in: range, excluding: nil).first)
        #expect(restored.session == brief)
        #expect(!restored.reviewed)
    }
}

@Test func modeSelectionIsExplicitAndLegacyUpgradesStayPersonal() {
    #expect(ModeChoice.initial(saved: nil, hasPersonal: false, hasProfessional: false) == nil)
    #expect(ModeChoice.initial(saved: nil, hasPersonal: true, hasProfessional: false) == .personal)
    #expect(
        ModeChoice.initial(saved: "professional", hasPersonal: true, hasProfessional: false)?.modes == [
            .professional
        ])
    #expect(
        ModeChoice.initial(saved: "both", hasPersonal: true, hasProfessional: true)?.modes == [
            .personal, .professional,
        ])
    #expect(ModeChoice.initial(saved: "unknown", hasPersonal: true, hasProfessional: true) == nil)
}
@Test func separateHistoriesSurvivePausesDeletionAndWrongArchive() throws {
    try database { personal, original in
        let workURL = TrackingMode.professional.location(relativeTo: original)
        #expect(!FileManager.default.fileExists(atPath: workURL.path))
        let work = try Store(url: workURL, mode: .professional)
        var office = Tracker()
        var home = Tracker()
        for db in [work, personal] { try db.save(apps[0]) }
        try personal.set("mcp", true)
        home.update(at: start, app: "a", idle: 0, threshold: 180)
        office.update(at: start, app: "a", idle: 0, threshold: 600, project: "Client")
        let stopWork = office.update(at: time(15), app: nil, idle: 0, threshold: 600, reason: "pause")
        let first = try #require(stopWork)
        try work.save(first)
        let stopHome = home.update(at: time(90), app: nil, idle: 0, threshold: 180)
        let second = try #require(stopHome)
        try personal.save(second)
        #expect(first.id != second.id)
        #expect(try personal.history(mcp: true).sessions == [second])
        #expect(throws: HistoryError.self) { try work.history(mcp: true) }
        #expect(try work.history().sessions == [first])
        #expect(throws: ModeError.self) { try Store(url: workURL, readOnly: true) }
        #expect(throws: ModeError.self) { try Store(url: original, mode: .professional) }
        #expect(throws: ModeError.self) { try personal.restore(work.history()) }
        #expect(throws: ModeError.self) { try work.restore(personal.history()) }
        #expect(throws: ModeError.self) { try work.restore(Archive(apps: [], sessions: [])) }
        let reader = try Store(url: workURL, readOnly: true, mode: .professional)
        #expect(try reader.history().sessions == [first])
        try personal.clearHistory()
        #expect(try work.history().sessions == [first])
        try personal.restore(Archive(apps: apps, sessions: [second]))
        try work.clearHistory()
        #expect(try personal.history().sessions == [second])
    }
}
@Test func sharedFolderAndVaultKeepModesSeparateEvenWithSamePassword() throws {
    try database { personal, original in
        let folder = original.deletingLastPathComponent()
        let work = try Store(url: TrackingMode.professional.location(relativeTo: original), mode: .professional)
        try work.save(apps[0])
        try work.save(Session("a", start, time(40)))
        try personal.save(Session("b", start, time(15)))
        let range = DateInterval(start: start, end: time(120))
        let key = UUID().uuidString
        for db in [work, personal] {
            let summary = try PrivateSync.share(
                db.history(), folder: folder, device: UUID(), password: key, range: range)
            #expect(summary.devices.count == 1)
            #expect(summary.total == (db.mode == .personal ? 15 : 40))
        }
        let vault = folder.appending(path: "work.chronavault")
        try work.seal(before: time(100), to: vault, password: key)
        #expect(throws: ModeError.self) { try personal.unseal(vault, password: key) }
        #expect(try personal.history().sessions.first?.seconds == 15)
        #expect(try work.unseal(vault, password: key) == 1)
    }
}
@Test func independentScheduleHandlesOvernightAndDST() throws {
    let overnight = WorkSchedule(workdays: [6], start: 22, end: 6)
    #expect(overnight.includes(start, calendar: calendar()))
    #expect(overnight.nextBoundary(after: start, calendar: calendar()) == time(6 * 3600 + 1800))
    let sunday = WorkSchedule(workdays: [1], start: 1, end: 4)
    let ny = calendar("America/New_York")
    let early = try #require(ny.date(from: DateComponents(year: 2024, month: 3, day: 10, hour: 1)))
    #expect(sunday.nextBoundary(after: early, calendar: ny) == early.addingTimeInterval(7200))
}

@Test func clientBreakdownCountsEachIntervalOnce() {
    let totals = ProjectBreakdown(
        times: ["API": 3600, "Web": 1800, "Imported": 300, "": 600],
        projects: [
            Project("API", client: "Studio", rate: 85), Project("Web", client: "Studio", rate: 100),
            Project("Internal", client: "", rate: 0),
        ])
    #expect(totals.estimate == 135)
    #expect(totals.assigned == 5700)
    #expect(totals.unassigned == 600)
    #expect(totals.byClient.map(\.seconds) == [5400, 300])
    #expect(totals.byClient.first?.count == 2)
    #expect(totals.byProject.map(\.id) == ["API", "Web", "Imported", "Internal"])
}

@Test func behaviorMeasuresMultiAppRecoveryAndDiscardsGaps() {
    var list = apps + [AppInfo("c", "Chat")]
    list[1].rating = "Distracting"
    list[2].rating = "Distracting"
    let report = Report(
        Archive(
            apps: list,
            sessions: [
                Session("a", time(0), time(10)), Session("b", time(10), time(80)),
                Session("c", time(80), time(610)),
                Session("a", time(610), time(690)), Session("b", time(710), time(740)),
                Session("a", time(750), time(760)),
            ]))
    let p = Behavior(report, apps: Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) }))
    #expect(p.returns.count == 1)
    #expect(p.returns.first?.id == "b")
    #expect(p.returns.first?.mean == 600)
    #expect(p.detours == 1 && p.detourSeconds == 600)
    #expect(p.preceding == ["a": 1])
    #expect(p.visits == 6 && p.shortVisits == 3)
}
@Test func contextBoundariesDoNotCountSwitchesOrDuplicatedTime() throws {
    try database { db, url in
        var tracker = Tracker()
        var c = ActivityContext()
        c.branch = "sensitive-branch"
        c.workspace = "Workspace"
        c.language = "Swift"
        tracker.update(at: start, app: "a", idle: 0, threshold: 180, context: c)
        let after = c
        c.branch = "next"
        let initial = tracker.update(at: time(10), app: "a", idle: 0, threshold: 180, context: c)
        var closed = try #require(initial)
        closed.purpose = .study
        #expect(closed.context == after)
        try db.save(closed)
        let final = tracker.update(at: time(25), app: nil, idle: 0, threshold: 180)
        try db.save(#require(final))
        let archive = try db.history()
        let report = Report(archive)
        #expect(report.total == 25 && report.switches == 0)
        #expect(ContextTotals(report).branch == ["Workspace / sensitive-branch": 10, "Workspace / next": 15])
        let folder = url.deletingLastPathComponent()
        let export = folder.appending(path: "normal.json")
        try report.writeSessions(to: export, asCSV: false)
        #expect(try !String(contentsOf: export, encoding: .utf8).contains("sensitive-branch"))
        let device = UUID()
        let key = UUID().uuidString
        _ = try PrivateSync.share(
            archive, folder: folder, device: device, password: key,
            range: DateInterval(start: start, end: time(50)))
        let sync = try Backup.openEncrypted(
            folder.appending(path: device.uuidString + ".chronasync"), password: key)
        #expect(sync.sessions.allSatisfy { $0.context == nil && $0.purpose == nil })
        #expect(try !String(contentsOf:export,encoding:.utf8).contains("purpose"))
        try db.set("mcp",true)
        #expect(try db.history(mcp:true).sessions.allSatisfy { $0.purpose == nil })
        try db.restore(archive)
        #expect(try db.history().sessions.first?.context == after)
        #expect(try db.history().sessions.first?.purpose == .study)
    }
}
@Test func privateMaskKeepsExclusionAndStripsIdentifiers() {
    var a = apps[0]
    a.tags = "secret"
    a.project = "secret"
    a.idleMinutes = 7
    let privateApp = Confidential.anonymized(a, hidden: ["a"])
    #expect(privateApp.id == Confidential.id && privateApp.project.isEmpty && privateApp.tags.isEmpty)
    #expect(privateApp.idleMinutes == 7)
    a.ignored = true
    #expect(Confidential.anonymized(a, hidden: ["a"]).ignored)
    #expect(ActivityContext.language(for: "file:///private/project/test.SWIFT") == "Swift")
    #expect(ActivityContext.language(for: "https://example.org/test.swift").isEmpty)
}
@Test func selectiveVaultProtectsOnlyRequestedApplication() throws {
    try database { db, url in
        let file = url.deletingLastPathComponent().appending(path: "vault")
        let key = UUID().uuidString
        try db.save(Session("a", start, time(60)))
        try db.save(Session("b", time(60), time(120)))
        #expect(try db.seal(before: time(200), to: file, password: key, app: "a") == 1)
        #expect(try db.history().sessions.map(\.app) == ["b"])
        #expect(try db.unseal(file, password: key) == 1)
        #expect(try db.history().sessions.count == 2)
    }
}
@Test func redactionAndCompanionOmitAllIdentities() throws {
    let rows = [Session("SecretApp", start, time(3600), project: "Client", domain: "test.private")]
    let report = Report(Archive(apps: [AppInfo("SecretApp", "Client")], sessions: rows), calendar: calendar())
    let summary = report.summary(mode: .professional, now: time(7200), calendar: calendar())
    let data = try JSONEncoder().encode(summary)
    #expect(try Portable.read(data) == summary)
    #expect(summary.total == 3600 && summary.days.count == 2 && summary.mode == "professional")
    let redacted = report.redacted()
    #expect(redacted.total == 3600 && redacted.sessions.first?.id != rows.first?.id)
    for secret in ["SecretApp", "Client", "test.private"] {
        #expect(!String(decoding: data, as: UTF8.self).contains(secret))
        #expect(try !String(decoding: JSONEncoder().encode(redacted.sessions), as: UTF8.self).contains(secret))
    }
    #expect(throws: (any Error).self) { try Portable.read(Data("[]".utf8)) }
    let malformed = Portable(mode: "both", generated: start, days: [], focus: 0, switches: 0)
    #expect(throws: (any Error).self) { try Portable.read(JSONEncoder().encode(malformed)) }
}
@Test func renewalUsesOriginalAnchorAcrossLeapFebruary() throws {
    let cal = calendar()
    let jan = cal.date(from: DateComponents(year: 2024, month: 1, day: 31))!
    let feb = cal.date(from: DateComponents(year: 2024, month: 2, day: 29))!
    let mar = cal.date(from: DateComponents(year: 2024, month: 3, day: 31))!
    var plan = LicenseCost(app: "a", amount: 120, cycle: .monthly, start: jan)
    #expect(plan.annual == 1440 && plan.hourly(seconds: 7200) == 60)
    #expect(plan.hourly(seconds: 0) == nil)
    #expect(plan.period(now: feb, calendar: cal) == DateInterval(start: feb, end: mar))
    plan.cycle = .lifetime
    #expect(plan.annual == 0 && plan.period(now: mar, calendar: cal)?.start == jan)
}
@Test func experimentsCompareElapsedDaysAndIgnoreMissingDays() throws {
    let cal = calendar()
    let experiment = Experiment("Test", app: "a", start: start, days: 14, hour: 12, limit: 0)
    let (a, b) = try #require(experiment.intervals(now: time(2 * 86400), calendar: cal))
    #expect(a.duration == b.duration && a.end <= b.start)
    let r = Report(
        Archive(apps: apps, sessions: [Session("a", start, time(100)), Session("a", time(3600), time(4000))]),
        calendar: cal)
    let score = experiment.adherence(r, through: b.end, calendar: cal)
    #expect(score.0 == 1 && score.1 == 2)
}
@Test func forecastsUseObservedDaysAndHandleZero() {
    let forecast = Projection([start: 100], observed: [start: 400, time(86400): 100])
    #expect(forecast.mean == 50 && forecast.expected(days: 14) == 700 && forecast.daysUntil(seconds: 201) == 5)
    #expect(forecast.band(days: 14).contains(700))
    #expect(Projection([:], observed: [:]).daysUntil(seconds: 100) == nil)
}
@Test func memoryGroupsConsecutiveMonthsAndSplitsAnniversary() throws {
    let cal = calendar()
    let now = cal.date(byAdding: .year, value: 1, to: start)!
    let later = cal.date(byAdding: .day, value: 35, to: start)!
    let r = Report(
        Archive(
            apps: apps,
            sessions: [Session("a", start, time(3600)), Session("a", later, later.addingTimeInterval(90))]),
        calendar: cal)
    let m = MemoryBook(r, now: now, calendar: cal)
    #expect(m.anniversaries[cal.startOfDay(for: start)]?["a"] == 1800)
    #expect(m.rediscovered["a"] == later && m.dormant == ["a"])
    #expect(m.eras.count == 1 && m.eras.first?.seconds == 3690)
}

@Test func personalSettingsRoundTripAndInvalidImportIsAtomic() throws {
    try database { db, url in
        let plan = LicenseCost(app: "a", amount: 40, cycle: .monthly, start: start)
        let experiment = Experiment("Morning", app: "b", start: start, days: 14, hour: 12, limit: 10)
        try db.set("licenses", [plan])
        try db.set("experiments", [experiment])
        let pass = UUID().uuidString
        let file = url.deletingLastPathComponent().appending(path: "backup.chrona")
        try Backup.writeVerified(db.history(), to: file, password: pass)
        let backup = try Backup.openEncrypted(file, password: pass)
        #expect(backup.licenses == [plan])
        #expect(backup.experiments == [experiment])
        try db.restore(backup)
        var invalid = backup
        invalid.licenses = [plan, plan]
        #expect(throws: HistoryError.self) { try db.restore(invalid) }
        #expect(try db.get("licenses", [LicenseCost]()) == [plan])
        #expect(try db.get("experiments", [Experiment]()) == [experiment])
        #expect(try db.history(DateInterval(start: start, end: time(200))).licenses == nil)
        try db.set("mcp", true)
        #expect(try db.history(mcp: true).experiments == nil)
        let office = try Store(url: TrackingMode.professional.location(relativeTo: url), mode: .professional)
        var mismatch = backup
        mismatch.mode = .professional
        #expect(throws: HistoryError.self) { try office.restore(mismatch) }
    }
}
@Test func migrationPreservesLegacySessionsWithoutContext() throws {
    try database { db, url in
        let original = Session("a", start, time(23), project: "Legacy")
        try db.save(original)
        try db.db.write { sql in
            try sql.execute(
                sql:
                    "ALTER TABLE sessions DROP COLUMN context; DELETE FROM grdb_migrations WHERE identifier='optional-environment';"
            )
        }
        let migrated = try Store(url: url)
        #expect(try migrated.history().sessions == [original])
        var c = ActivityContext()
        c.power = "Battery Power"
        var updated = original
        updated.context = c
        try migrated.save(updated)
        #expect(try migrated.history().sessions.first?.context == c)
        try migrated.save(original)
        #expect(try migrated.history().sessions == [original])
    }
}

@Test func handoffOnlyAcceptsFutureBoundedTimersForOneMode() {
    var payload: [AnyHashable: Any] = ["mode": "personal", "end": time(25 * 60), "rest": false]
    #expect(TimerHandoff(payload: payload, now: start)?.until == time(1500))
    #expect(TimerHandoff(payload: payload, now: time(1600)) == nil)
    payload["mode"] = "both"
    #expect(TimerHandoff(payload: payload, now: start) == nil)
    payload["mode"] = "professional"
    payload["end"] = time(14401)
    #expect(TimerHandoff(payload: payload, now: start) == nil)
    #expect(TimerHandoff(payload: nil, now: start) == nil)
}

@Test func browserTimerRequiresFreshFrontBrowserAndSeparatePairing() throws {
    let key = DomainSignal.newKey()
    let app = "com.apple.Safari"
    let time = start.timeIntervalSince1970 * 1000
    func seal(_ action:BrowserTimerSignal.Action, _ title:String, source: String = "com.apple.Safari") throws -> String {
        let signal = BrowserTimerSignal(action:action,app:source,timestamp:time,title:title,project:"")
        let data = try JSONEncoder().encode(signal)
        let box = try AES.GCM.seal(data,using:SymmetricKey(data:Data(base64Encoded:key)!))
        return "timer." + box.combined!.base64EncodedString()
    }
    let packet = try seal(.start,"Prototype")
    func decode(_ value:String, offset:Double=0, after:Double=0, front:String="com.apple.Safari") throws -> BrowserTimerSignal {
        try BrowserTimerSignal.read(value,key:key,now:start.addingTimeInterval(offset),after:after,front:front)
    }
    for browser in ["com.google.Chrome","com.brave.Browser","com.microsoft.edgemac"] {
        #expect(!DomainSignal.browsers.contains(browser))
        let command = try seal(.start,"Prototype",source:browser)
        #expect(try decode(command,front:browser).action == .start)
        #expect(throws: HistoryError.invalid) { try decode(command) }
    }
    #expect(throws: HistoryError.invalid) { try decode(seal(.start,"Prototype",source:"x"),front:"x") }
    #expect(try decode(packet).action == .start)
    #expect(try decode(seal(.stop,"")).action == .stop)
    #expect(throws: HistoryError.invalid) { try decode(packet,after:time) }
    #expect(throws: HistoryError.invalid) { try decode(packet,offset:6) }
    #expect(throws: HistoryError.invalid) { try decode(packet,front:"org.mozilla.firefox") }
    #expect(throws: HistoryError.invalid) { try decode(seal(.start,"  ")) }
    #expect(throws: HistoryError.invalid) { try decode(seal(.stop,"unexpected")) }
    #expect(throws: HistoryError.invalid) { try decode(seal(.start,"A\nB")) }
    #expect(throws:(any Error).self) {
        try BrowserTimerSignal.read(packet,key:DomainSignal.newKey(),now:start,after:0,front:app)
    }
}
