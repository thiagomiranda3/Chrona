import Foundation
import Testing

@testable import ChronaCore

@Test func goalHistoryCountsOnlyFinishedObservedPeriodsAndRespectsRestTargets() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "personal.sqlite"))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let today = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 9)))
    let now = today.addingTimeInterval(3600)
    func day(_ i: Int) -> Date { cal.date(byAdding: .day, value: -i, to: today)! }
    var app = AppInfo("editor", "Editor", category: "Studio")
    app.tags = "Mac"
    try store.save(app)
    try store.save(AppInfo("other", "Other"))
    try store.save(AppInfo(Confidential.id, "Private"))
    try store.save(Session("editor", day(2), day(2).addingTimeInterval(1200)))
    try store.save(Session("editor", today.addingTimeInterval(-600), now))
    try store.save(Session("editor", day(3), day(3).addingTimeInterval(600)))
    try store.save(Session("other", day(4), day(4).addingTimeInterval(100)))
    try store.save(Session(Confidential.id, day(5), day(5).addingTimeInterval(100)))
    try store.set("timeOff", [TimeOff(from: day(3), through: day(3), calendar: cal)])
    let selection = GoalSelection(scope: .category("Studio"), subject: .tag("Mac"))
    let limits = try store.saveDailyLimit(selection: selection, minutes: 10, rest: 20, mode: .personal)
    let limit = try #require(limits.last)
    let history = try store.goalHistory(
        for: limit, count: 7, workdays: [2, 3, 4, 5, 6], focusMinutes: 25, mode: .personal, now: now, calendar: cal
    )
    #expect(history.successes == 2 && history.recorded == 3)
    #expect(history.entries.map(\.success) == [true, false, nil, true, nil, nil, nil])
    #expect(history.entries.map(\.seconds) == [600, 1200, 0, 0, 0, 0, 0])
    #expect(history.entries[0].range.duration == 23 * 3600)
    #expect(history.entries[2].timeOff && !history.entries[4].timeOff)
    #expect(history.entries[0].threshold == 1200 && history.entries[3].threshold == 600)
    #expect(throws: ModeError.self) {
        try store.goalHistory(for: limit, count: 7, workdays: [], focusMinutes: 25, mode: .professional)
    }
    #expect(throws: Store.GoalChangeError.self) {
        try store.goalHistory(for: limit, count: 91, workdays: [], focusMinutes: 25, mode: .personal)
    }
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try store.goalHistory(for: limit, count: 7, workdays: [], focusMinutes: 25, mode: .personal)
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
}

@Test func goalHistoryMatchesReportsAcrossMonthWeekFocusAndOverlappingTimeOff() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "UTC"))
    cal.firstWeekday = 2
    let now = try #require(cal.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 11)))
    let stop = cal.startOfDay(for: now)
    func day(_ i: Int) -> Date { cal.date(byAdding: .day, value: -i, to: stop)! }
    for mode in [TrackingMode.personal, .professional] {
        let store = try Store(url: dir.appending(path: mode.rawValue + ".sqlite"), mode: mode)
        var editor = AppInfo("e", "Editor", category: "Design")
        var notes = AppInfo("n", "Notes", category: "Studio")
        editor.groupName = "tools"
        notes.groupName = "tools"
        let apps = ["e": editor, "n": notes]
        for app in apps.values { try store.save(app) }
        try store.save(Session("e", day(1), day(1).addingTimeInterval(900)))
        try store.save(Session("n", day(1).addingTimeInterval(900), day(1).addingTimeInterval(1800)))
        try store.save(Session("n", day(8), day(2)))
        let pauses = [
            TimeOff(from: day(6), through: day(5), calendar: cal),
            TimeOff(from: day(5), through: day(4), calendar: cal),
        ]
        if mode == .personal { try store.set("timeOff", pauses) }
        var routine = Routine()
        routine.breaks = try store.timeOff()
        for period in ["month", "week", "day"] {
            for target in ["Focus", "Total", "n", "Design"] {
                let goal = Goal(target, minutes: 30, period: period, isLimit: false)
                let history = try store.goalHistory(
                    for: goal, count: 3, workdays: [], focusMinutes: 25, mode: mode, now: now, calendar: cal)
                if period == "day" && target == "Focus" {
                    #expect(history.entries[0].success == true && history.entries[0].seconds == 1800)
                }
                for entry in history.entries {
                    let archive = try store.dashboard(entry.range)
                    let report = Report(
                        routine.eligible(archive, in: entry.range, calendar: cal), in: entry.range, calendar: cal)
                    #expect(entry.seconds == goal.seconds(in: report, apps: apps))
                    #expect((entry.success == nil) == (report.total == 0))
                }
            }
        }
    }
}
