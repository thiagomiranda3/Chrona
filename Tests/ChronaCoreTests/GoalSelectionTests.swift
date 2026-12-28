import Foundation
import Testing

@testable import ChronaCore

@Test func filteredLimitsKeepTheIntersectionAcrossRulesRestoreAndTagEdits() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "personal.sqlite"))
    let work = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let calendar = Calendar.current
    let day = calendar.startOfDay(for: .now.addingTimeInterval(-86400))
    let now = day.addingTimeInterval(20000)
    let target = GoalSelection(scope: .category("Studio"), subject: .tag("Studio"))
    var apps = [
        AppInfo("editor", "Editor", category: "Studio"),
        AppInfo("Studio", "Studio", category: "Other"),
        AppInfo("music", "Music", category: "Studio"),
        AppInfo("ignored", "Ignored", category: "Studio"),
        AppInfo(Confidential.id, "Private", category: "Studio"),
    ]
    apps[3].ignored = true
    for i in apps.indices {
        if i != 2 { apps[i].tags = "Studio, Studio" }
        try store.save(apps[i])
        let start = day.addingTimeInterval(Double(i * 1200))
        try store.save(Session(apps[i].id, start, start.addingTimeInterval(600)))
    }
    let legacy = Goal("Total", minutes: 30, period: "week", isLimit: false)
    try store.set("goals", [legacy])
    let goals = try store.saveDailyLimit(selection: target, minutes: 10, rest: 20, mode: .personal)
    #expect(goals.count == 2 && goals.first?.id == legacy.id)
    let goal = try #require(goals.last)
    let interval = DateInterval(start: day, end: now)
    let report = try store.comparison(in: interval)
    let metadata = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
    #expect(goal.seconds(in: report, apps: metadata) == 600)
    #expect(legacy.seconds(in: report, apps: metadata) == report.total)
    func crossed(_ workdays: Set<Int>, _ excluded: Set<String> = []) throws -> Bool? {
        try RuleThreshold.measure(
            goal, store: store, now: now, excluding: excluded, focus: 15, workdays: workdays)?.reached
    }
    #expect(try crossed(Set(1...7)) == true)
    #expect(try crossed([]) == false)
    #expect(try crossed(Set(1...7), ["editor"]) == false)
    let swapped = GoalSelection(scope: .tag("Studio"), subject: .category("Studio"))
    #expect(throws: Store.LimitError.duplicate) {
        try store.saveDailyLimit(selection: swapped, minutes: 25, rest: nil, mode: .personal)
    }
    #expect(throws: ModeError.wrongHistory) {
        try work.saveDailyLimit(selection: target, minutes: 10, rest: nil, mode: .personal)
    }
    #expect(try work.history().goals.isEmpty)
    try work.save(apps[0])
    let independent = try work.saveDailyLimit(selection: target, minutes: 12, rest: nil, mode: .professional)
    #expect(independent.count == 1 && independent.first?.minutes == 12)
    let restored = try Store(url: dir.appending(path: "restored.sqlite"))
    let encoded = try JSONEncoder().encode(store.history())
    var archive = try JSONDecoder().decode(Archive.self, from: encoded)
    try restored.restore(archive)
    #expect(try restored.history().goals.last?.selection == target)
    archive.goals[1].target = "Total"
    #expect(throws: (any Error).self) { try restored.restore(archive) }
    apps[0].tags = ""
    try store.save(apps[0])
    #expect(try crossed(Set(1...7)) == false)
}

@Test func dailyLimitReviewCountsEqualityAndUsesConfiguredDaysOff() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    let a = Date(timeIntervalSince1970: 0)
    let b = a.addingTimeInterval(86400)
    let values = [a: 600.0, b: 600.0]
    let result = UsageScenario(
        observed: values, target: values, lifetime: 1200, past: 0, year: 0,
        comparison: DateInterval(start: a, end: b))
    #expect(result.savings(days: 2, reduction: 0, minutes: 10).daysAbove == 0)
    #expect(result.reached(minutes: 10, rest: nil, workdays: [], calendar: calendar) == 2)
    #expect(result.reached(minutes: 10, rest: 15, workdays: [5], calendar: calendar) == 1)
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "personal.sqlite"))
    let selection = GoalSelection(scope: nil, subject: .tag("Missing"))
    #expect(throws: Store.LimitError.unavailable) {
        try db.saveDailyLimit(selection: selection, minutes: 10, rest: nil, mode: .personal)
    }
    let all = GoalSelection(scope: nil, subject: nil)
    try db.save(AppInfo("a", "Editor"))
    for (minutes, rest) in [(0, 1), (1, 1441), (1441, 1), (1, -1)] {
        #expect(throws: Store.LimitError.unavailable) {
            try db.saveDailyLimit(selection: all, minutes: minutes, rest: rest, mode: .personal)
        }
    }
    #expect(all.conflicts(with: Goal("Total", minutes: 10, period: "day", isLimit: true)))
    #expect(try db.history().goals.isEmpty)
}

@Test func goalEditsKeepIdentityRejectStaleWritesAndPreserveOtherGoals() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "test.sqlite"))
    let a = Goal("Total", minutes: 120, period: "day", isLimit: false)
    let b = Goal("Focus", minutes: 330, period: "week", isLimit: false)
    func change(_ before: Goal?, _ after: Goal?) throws -> [Goal] {
        try db.changeGoal(original: before, replacement: after, mode: .personal)
    }
    #expect(try change(nil, a) == [a])
    #expect(try change(nil, b) == [a, b])
    var edited = a
    edited.minutes = 45
    edited.restDayMinutes = 15
    #expect(try change(a, edited) == [edited, b])
    #expect(throws: Store.GoalChangeError.stale) { try change(a, nil) }
    #expect(throws: Store.GoalChangeError.stale) { try change(a, edited) }
    #expect(throws: Store.GoalChangeError.invalid) { try change(edited, b) }
    #expect(throws: ModeError.wrongHistory) {
        try db.changeGoal(original: b, replacement: nil, mode: .professional)
    }
    #expect(throws: Store.GoalChangeError.invalid) {
        try change(nil, Goal("Focus", minutes: 10081, period: "week", isLimit: true))
    }
    #expect(throws: Store.GoalChangeError.duplicate) {
        try change(nil, Goal("Total", minutes: 15, period: "day", isLimit: false))
    }
    #expect(try change(edited, nil) == [b])
    #expect(try db.history().goals == [b])
    try db.save(AppInfo("reader", "Reader"))
    let selection = GoalSelection(scope: nil, subject: .app("reader"))
    let first = try db.saveDailyLimit(selection: selection, minutes: 30, rest: 20, mode: .personal)
    let old = try #require(first.last)
    var updated = old
    updated.minutes = 15
    updated.restDayMinutes = nil
    #expect(try change(old, updated) == [b, updated])
    #expect(throws: Store.GoalChangeError.duplicate) {
        try change(nil, Goal("reader", minutes: 10, period: "day", isLimit: true))
    }
    #expect(try db.history().goals.last?.selection == selection)
}
