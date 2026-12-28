import Foundation
import Testing

@testable import ChronaCore

@Test func memoriesMatchTheVisibleReportAcrossMidnightAndTimeChanges() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "history.sqlite"))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let today = try #require(calendar.date(from: DateComponents(year: 2025, month: 3, day: 10)))
    let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
    #expect(today.timeIntervalSince(yesterday) == 23 * 3600)
    var first = AppInfo("editor", "Editor", category: "Code")
    var second = AppInfo("browser", "Browser", category: "Research")
    first.groupName = "Work"
    second.groupName = "Work"
    second.rating = "Distracting"
    var hidden = AppInfo("ignored", "Ignored")
    hidden.ignored = true
    hidden.rating = "Distracting"
    let anonymous = AppInfo(Confidential.id, "Private")
    for app in [first, second, hidden, anonymous] { try store.save(app) }
    let marker = JournalEntry(.milestone, start: yesterday, end: today, text: "Finished")
    try store.saveJournal(marker)
    try store.saveJournal(.init(.note, start: yesterday, end: today, text: "Private note"))
    let older = try #require(calendar.date(byAdding: .year, value: -1, to: today))
    try store.save(Session(first.id, older, older.addingTimeInterval(610)))
    try store.save(Session(first.id, yesterday.addingTimeInterval(-600), yesterday.addingTimeInterval(600)))
    try store.save(Session(second.id, yesterday.addingTimeInterval(600), yesterday.addingTimeInterval(1500)))
    try store.save(Session(hidden.id, yesterday.addingTimeInterval(1500), yesterday.addingTimeInterval(4000)))
    try store.save(Session(anonymous.id, yesterday.addingTimeInterval(4000), yesterday.addingTimeInterval(6000)))
    try store.save(Session(second.id, today.addingTimeInterval(-300), today.addingTimeInterval(60)))
    let page = try await store.memorySnapshot(focusMinutes: 25, now: today, calendar: calendar)
    let book = page.book
    let raw = try store.dashboard(nil)
    let report = Report(
        Archive(apps: [first, second], sessions: raw.sessions), calendar: calendar, focusMinutes: 25, asOf: today)
    #expect(page.milestones == [marker])
    #expect(book.appSeconds == report.apps && book.daily == report.daily)
    #expect(book.lastUse == report.journeys.mapValues(\.last))
    #expect(book.longestFocus?.duration == 2100 && book.longestFocus == report.focus.first)
    #expect(book.distracted == [yesterday: 1200, today: 60])
    #expect(book.years.map(\.days) == [3, 1])
    #expect(book.anniversaries[older] == [first.id: 610])
    #expect(book.rediscovered.keys.sorted() == [first.id])
    let win = try await page.balance(days: 7, hours: 1, minutes: 20, now: today, calendar: calendar)
    #expect(win.wins == 2 && win.streak == 2 && win.missing == 5)
    let loss = try await page.balance(days: 7, hours: 1, minutes: 19, now: today, calendar: calendar)
    #expect(loss.days.count == 7 && loss.days.first?.id == yesterday && loss.days.first?.total == 1800)
    #expect(loss.days.first?.overDistraction == true && loss.days.first?.overTotal == false)
    #expect(loss.days.first?.distracted == 1200 && loss.days.last?.total == nil)
    #expect(loss.wins == 1 && loss.streak == 0 && loss.missing == 5)
    let work = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let empty = try await work.memorySnapshot(focusMinutes: 25)
    #expect(empty.milestones.isEmpty && empty.book.daily.isEmpty)
}

@Test func memoriesCancelDuringReadsVisitsAndStreaks() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "home.sqlite"))
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await store.memorySnapshot(focusMinutes: 25)
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
    let now = Date(timeIntervalSince1970: 1_730_000_000)
    let page = try await store.memorySnapshot(focusMinutes: 25, now: now)
    var scans = 0
    #expect(throws: CancellationError.self) {
        try page.balance(days: 90, hours: 8, minutes: 30, now: now, calendar: .current) {
            scans += 1
            if scans == 5 { throw CancellationError() }
        }
    }
    #expect(scans == 5)
    for long in [false, true] {
        var count = 0
        var checks = 0
        #expect(throws: CancellationError.self) {
            try MemoryBook(
                now: now, calendar: .current, plan: nil, categories: ["a": "Editor"], groups: [:],
                distracting: [], focusMinutes: 25,
                next: {
                    defer { count += 1 }
                    if count >= (long ? 1 : 5000) { return nil }
                    let end = now.addingTimeInterval(Double(count))
                    return MemoryVisit(app: "a", start: end.addingTimeInterval(long ? -86400 * 30 : -1), end: end)
                },
                check: {
                    checks += 1
                    if checks == 6 { throw CancellationError() }
                })
        }
        #expect(checks == 6 && count < 1500)
    }
}
