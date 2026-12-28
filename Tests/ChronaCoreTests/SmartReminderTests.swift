import Foundation
import Testing

@testable import ChronaCore

@Test func smartRemindersRespectClockWeekdaysAndExplicitDeferral() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try #require(cal.date(from: DateComponents(year: 2025, month: 3, day: 9, hour: 9)))
    let start = now.addingTimeInterval(-1200)
    let info = AppInfo("editor", "Editor", category: "Development")
    var rule = SmartReminder("Stretch")
    rule.sustained = 20
    #expect(rule.due(at: now, app: info, since: start, calendar: cal))
    #expect(!rule.due(at: now, app: info, since: start.addingTimeInterval(1), calendar: cal))
    #expect(!rule.due(at: start, app: info, since: start.addingTimeInterval(-1800), calendar: cal))
    rule.weekdays = [2]
    #expect(!rule.due(at: now, app: info, since: start, calendar: cal))
    rule.weekdays = [1, 2]
    rule.snooze = now.addingTimeInterval(3600)
    #expect(!rule.due(at: now, app: info, since: start, calendar: cal))
    #expect(rule.due(at: now.addingTimeInterval(3600), app: info, since: start, calendar: cal))
    rule.handled = now
    #expect(!rule.due(at: now.addingTimeInterval(7200), app: info, since: start, calendar: cal))
    let tomorrow = try #require(cal.date(byAdding: .day, value: 1, to: now))
    #expect(rule.due(at: tomorrow, app: info, since: tomorrow.addingTimeInterval(-1200), calendar: cal))
}

@Test func smartReminderRequiresEligibleForeground() {
    let stamp = Date()
    var info = AppInfo("editor", "Editor", category: "Development")
    var rule = SmartReminder("Wrap up")
    rule.minute = 0
    rule.target = .category
    rule.match = "Development"
    #expect(rule.due(at: stamp, app: info, since: stamp))
    rule.target = .app
    #expect(!rule.due(at: stamp, app: info, since: stamp))
    rule.match = info.id
    #expect(rule.due(at: stamp, app: info, since: stamp))
    info.ignored = true
    #expect(!rule.due(at: stamp, app: info, since: stamp))
    rule.target = .any
    rule.match = ""
    #expect(!rule.due(at: stamp, app: AppInfo(Confidential.id, "Private"), since: stamp))
    rule.enabled = false
    #expect(!rule.due(at: stamp, app: AppInfo("other", "Other"), since: stamp))
}

@Test func smartReminderStorageIsPersonalAndRejectsStaleEdits() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let home = try Store(url: root.appending(path: "home.sqlite"))
    let work = try Store(url: root.appending(path: "work.sqlite"), mode: .professional)
    let rule = SmartReminder("Plan tomorrow")
    #expect(throws: ModeError.wrongHistory) { try work.saveReminders([rule], replacing: []) }
    #expect(throws: ModeError.wrongHistory) { try work.smartReminders() }
    #expect(throws: HistoryError.invalid) { try home.saveReminders([rule, rule], replacing: []) }
    #expect(throws: HistoryError.invalid) { try home.saveReminders([SmartReminder(" \n")], replacing: []) }
    try home.saveReminders([rule], replacing: [])
    #expect(throws: HistoryError.invalid) { try home.saveReminders([], replacing: []) }
    try home.clearHistory()
    #expect(try home.smartReminders() == [rule])
    try home.restore(Archive(apps: [], sessions: []))
    #expect(try home.smartReminders().isEmpty)
}
