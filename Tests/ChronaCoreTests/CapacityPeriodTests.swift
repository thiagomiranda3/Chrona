import Foundation
import Testing

@testable import ChronaCore

@Test func monthlyCapacityClipsAtLocalMidnightAndRespectsDaysOff() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let personal = try Store(url: dir.appending(path: "personal.sqlite"))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let first = try #require(cal.date(from: DateComponents(year: 2024, month: 3, day: 1)))
    let last = try #require(cal.date(from: DateComponents(year: 2024, month: 4, day: 1)))
    let now = first.addingTimeInterval(2 * 3600)
    var book = BusinessBook()
    var local = book.roster[0]
    local.daysOff = ["2024-03-01"]
    try book.configure(local)
    var plan = WorkPlan("Migration", project: "", due: last, minutes: 60)
    plan.blocks = [PlannedBlock(start: last.addingTimeInterval(-600), minutes: 30)]
    book.plans = [plan]
    func entry(_ offset: Double) throws -> WorkEntry {
        let start = first.addingTimeInterval(offset)
        return try store.saveWork(
            WorkEntry(
                title: "Support", project: "", start: start,
                end: start.addingTimeInterval(3600), billable: true))
    }
    _ = try entry(-900)
    let running = try entry(3600)
    let report = try await store.capacityForecast(
        book: book, anchor: now, period: .month, running: running.id, now: now, calendar: cal)
    #expect(report.range == DateInterval(start: first, end: last) && report.range.duration == (31 * 24 - 1) * 3600)
    let load = try #require(report.loads.first)
    #expect(load.capacity == 20 * 8 * 3600 && load.logged == 2700 && load.billable == 2700)
    #expect(load.days.count == 31 && load.days.first?.logged == 2700 && load.days.first?.over == true)
    #expect(load.days.last?.remaining == 600 && load.days.last?.logged == nil)
    #expect(load.days.reduce(0.0) { $0 + $1.expected } == load.expected)
    #expect(load.scheduled == 600 && load.remaining == 600 && load.expected == 3300)
    let week = try await store.capacityForecast(
        book: book, anchor: now, period: .week, running: nil, now: now, calendar: cal)
    #expect(week.loads.first?.logged == 7200 && week.loads.first?.remaining == 0)
    await #expect(throws: ModeError.wrongHistory) {
        try await personal.capacityForecast(book: book, anchor: now, period: .month, running: nil)
    }
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await store.capacityForecast(book: book, anchor: now, period: .month, running: nil)
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
}

@Test func capacityStopsDuringLongBlockScan() {
    let date = Date()
    var book = BusinessBook()
    var plan = WorkPlan("Testing", project: "", due: date, minutes: 60)
    plan.blocks = (0..<5000).map { PlannedBlock(start: date.addingTimeInterval(Double($0) * 3600), minutes: 30) }
    book.plans = [plan]
    var count = 0
    #expect(throws: CancellationError.self) {
        try StaffForecast(book: book, entries: [], anchor: date, period: .month, now: date, calendar: .current) {
            count += 1
            if count == 6 { throw CancellationError() }
        }
    }
    #expect(count == 6)
}

@Test func capacitySplitsOvernightTimeAndFutureBlocksAtLocalMidnight() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let day = try #require(cal.date(from: DateComponents(year: 2024, month: 3, day: 10)))
    let end = try #require(cal.date(byAdding: .day, value: 1, to: day))
    let now = end.addingTimeInterval(3600)
    let log = WorkEntry(title: "Design", project: "", start: day.addingTimeInterval(-10), end: now)
    var plan = WorkPlan("Launch", project: "", due: now, minutes: 120)
    plan.blocks = [PlannedBlock(start: end.addingTimeInterval(23 * 3600), minutes: 120)]
    var book = BusinessBook()
    book.plans = [plan]
    let report = StaffForecast(
        book: book, entries: [log], anchor: now, period: .month, now: now, calendar: cal, check: {})
    let load = try #require(report.loads.first)
    #expect(load.days[8].logged == 10 && load.days[9].logged == 23 * 3600)
    #expect(load.days[10].logged == 3600 && load.days[10].remaining == 3600)
    #expect(load.days[11].logged == nil && load.days[11].remaining == 3600)
    #expect(load.logged == 24 * 3600 + 10 && load.remaining == 7200)
}
