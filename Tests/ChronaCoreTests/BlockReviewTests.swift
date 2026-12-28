import Foundation
import Testing

@testable import ChronaCore

private struct ReviewDay {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let store: Store
    let day: WorkCalendar.Day
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let calendar: Calendar

    init() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "UTC"))
        calendar = cal
        store = try Store(url: directory.appending(path: "work.sqlite"), mode: .professional)
        var book = BusinessBook()
        var main = WorkPlan("Layout", project: "Studio", due: start, minutes: 75)
        main.tags = "Draft, Swift"
        main.team = "Tools"
        main.blocks = [PlannedBlock(start: start, minutes: 75)]
        var other = WorkPlan("Handoff", project: "Other", due: start, minutes: 45)
        let member = StaffMember(name: "Colleague", role: "Design", minutes: 90)
        try book.configure(member)
        other.member = member.id
        other.blocks = [PlannedBlock(start: start, minutes: 45)]
        book.plans = [main, other]
        try store.saveBusiness(book, replacing: BusinessBook())
        let month = WorkCalendar(month: start, plans: book.plans, entries: [], calendar: cal)
        let date = cal.startOfDay(for: start)
        day = try #require(month.days.first { $0.id == date })
    }

    func time(_ minute: Int) -> Date { start.addingTimeInterval(Double(minute * 60)) }

    func occupy(_ a: Int, _ b: Int) throws {
        try store.saveWork(WorkEntry(title: "Hidden", project: "Elsewhere", start: time(a), end: time(b)))
    }

    func preview(until minute: Int = 75) async throws -> WorkBlockReview {
        try await store.reviewBlocks(day: day.id, blocks: day.blocks, before: time(minute), calendar: calendar)
    }

    func finish() { try? FileManager.default.removeItem(at: directory) }
}

@Test func scheduleReviewOnlyLogsChosenUncoveredGapsForTheLocalUser() async throws {
    let f = try ReviewDay()
    defer { f.finish() }
    try f.occupy(15, 25)
    try f.occupy(40, 60)
    let preview = try await f.preview()
    #expect(preview.rows.map(\.id) == [f.time(0), f.time(25), f.time(60)])
    #expect(preview.rows.map(\.entry.seconds) == [900, 900, 900])
    #expect(preview.elapsed == 4500)
    #expect(preview.available == 2700)
    let selection: Set<Date> = [f.time(0), f.time(60)]
    try await f.store.logBlocks(selection, from: preview)
    let entries = try f.store.workEntries()
    #expect(entries.count == 4)
    let logged = entries.filter { $0.title == "Layout" }
    #expect(logged.count == 2)
    #expect(logged.allSatisfy { $0.planID != nil && $0.project == "Studio" && $0.billable == false && !$0.timed })
    #expect(logged.allSatisfy { $0.team == "Tools" && $0.labels == ["Draft", "Swift"] })
    let rest = try await f.preview()
    #expect(rest.rows.map(\.id) == [f.time(25)])
    await #expect(throws: WorkError.overlap) { try await f.store.logBlocks(selection, from: preview) }
    try await f.store.logBlocks([f.time(25)], from: rest)
    let complete = try await f.preview()
    #expect(complete.rows.isEmpty)
}

@Test func scheduleReviewRollsBackAllSelectionsWhenTimeOrPlanChanges() async throws {
    let f = try ReviewDay()
    defer { f.finish() }
    try f.occupy(20, 30)
    let preview = try await f.preview()
    let all = Set(preview.rows.map(\.id))
    await #expect(throws: WorkError.invalid) {
        try await f.store.logBlocks(all, from: preview, before: f.time(40))
    }
    #expect(try f.store.workEntries().count == 1)
    try f.occupy(68, 80)
    await #expect(throws: WorkError.overlap) { try await f.store.logBlocks(all, from: preview) }
    #expect(try f.store.workEntries().count == 2)
    let old = try f.store.business()
    var new = old
    new.plans[0].title = "Revised"
    try f.store.saveBusiness(new, replacing: old)
    await #expect(throws: WorkError.stale) { try await f.store.logBlocks([f.time(0)], from: preview) }
    await #expect(throws: WorkError.stale) { try await f.preview() }
    #expect(try f.store.workEntries().count == 2)
}

@Test func scheduleReviewHonorsTimerBoundaryCancellationAndHistoryMode() async throws {
    let f = try ReviewDay()
    defer { f.finish() }
    try f.occupy(-5, 10)
    try f.occupy(15, 25)
    let preview = try await f.preview(until: 20)
    #expect(preview.available == 300)
    #expect(preview.rows.map(\.id) == [f.time(10)])
    let notYet = try await f.preview(until: 0)
    #expect(notYet.rows.isEmpty)
    let home = try Store(url: f.directory.appending(path: "home.sqlite"))
    await #expect(throws: ModeError.wrongHistory) {
        try await home.reviewBlocks(day: f.day.id, blocks: f.day.blocks)
    }
    await #expect(throws: ModeError.wrongHistory) { try await home.logBlocks([f.time(10)], from: preview) }
    for selection in [Set<Date>(), [f.time(17)], Set((1...201).map(f.time))] {
        await #expect(throws: WorkError.invalid) { try await f.store.logBlocks(selection, from: preview) }
    }
    let task = Task.detached {
        withUnsafeCurrentTask { $0?.cancel() }
        try await f.store.logBlocks([f.time(10)], from: preview)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(try f.store.workEntries().count == 2)
}

@Test func scheduleReviewSplitsMidnightAndHonorsHalfOpenBoundaries() async throws {
    let f = try ReviewDay()
    defer { f.finish() }
    let cal = f.calendar
    let midnight = try #require(cal.date(byAdding: .day, value: 1, to: f.day.id))
    let start = midnight.addingTimeInterval(-600)
    let old = try f.store.business()
    var book = old
    try book.schedule(book.plans[0].id, at: start, minutes: 20)
    try f.store.saveBusiness(book, replacing: old)
    let month = WorkCalendar(month: start, plans: book.plans, entries: [], calendar: cal)
    let today = try #require(month.days.first { $0.id == f.day.id })
    let tonight = try #require(today.blocks.first { $0.interval.start == start })
    let tomorrow = try #require(month.days.first { $0.id == midnight })
    try f.store.saveWork(
        WorkEntry(title: "Before", project: "Other", start: start.addingTimeInterval(-120), end: start))
    try f.store.saveWork(
        WorkEntry(
            title: "Across days", project: "Other", start: midnight.addingTimeInterval(-120),
            end: midnight.addingTimeInterval(120)))
    try f.store.saveWork(
        WorkEntry(
            title: "After", project: "Other", start: midnight.addingTimeInterval(600),
            end: midnight.addingTimeInterval(720)))
    let first = try await f.store.reviewBlocks(day: today.id, blocks: [tonight], calendar: cal)
    let second = try await f.store.reviewBlocks(day: tomorrow.id, blocks: tomorrow.blocks, calendar: cal)
    #expect(first.available == 480)
    #expect(second.available == 480)
    #expect(first.rows.first?.entry.start == start)
    #expect(second.rows.first?.entry.end == midnight.addingTimeInterval(600))
    await #expect(throws: WorkError.invalid) {
        try await f.store.reviewBlocks(day: tomorrow.id, blocks: [tonight], calendar: cal)
    }
    try await f.store.logBlocks([start], from: first)
    try await f.store.logBlocks([midnight.addingTimeInterval(120)], from: second)
    #expect(try f.store.workEntries().count == 5)
}
