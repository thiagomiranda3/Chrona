import Foundation
import Testing

@testable import ChronaCore

@Test func savedTaskSnapshotReadsNewestFirstAndCountsOverlapOnce() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let personal = try Store(url: dir.appending(path: "personal.sqlite"))
    let start = Date(timeIntervalSince1970: 1_730_000_000)
    func time(_ s: Double) -> Date { start.addingTimeInterval(s) }
    let plan = WorkPlan("Plan", project: "", due: start, minutes: 30)
    var book = BusinessBook()
    book.plans = [plan]
    try store.saveBusiness(book, replacing: BusinessBook())
    func save(_ a: Double, _ b: Double) throws -> WorkEntry {
        try store.saveWork(WorkEntry(title: "Review", project: "", start: time(a), end: time(b), planID: plan.id))
    }
    let early = try save(-10, 20)
    let active = try save(20, 40)
    let late = try save(60, 130)
    _ = try save(130, 140)
    let range = DateInterval(start: start, end: time(90))
    let report = Report(
        Archive(apps: [AppInfo("a", "Editor")], sessions: [Session("a", time(15), time(65))]), in: range)
    let page = try await store.taskSnapshot(report: report, range: range, running: active.id)
    #expect(page.entries == [late, early])
    #expect(page.plans == [plan])
    #expect(page.summary.taskSeconds == 50 && page.summary.overlap == 10 && page.summary.combined == 90)
    let all = try await store.taskSnapshot(report: report, range: nil, running: nil)
    #expect(all.entries.count == 4 && all.summary.taskSeconds == 130)
    await #expect(throws: ModeError.wrongHistory) {
        try await personal.taskSnapshot(report: report, range: nil, running: nil)
    }
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await store.taskSnapshot(report: report, range: range, running: nil)
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
}

@Test func taskSummaryCanCancelDuringEitherSessionScanOrWhileClipping() throws {
    let start = Date(timeIntervalSince1970: 1_730_000_000)
    func time(_ s: Double) -> Date { start.addingTimeInterval(s) }
    var report = Report(Archive(apps: [], sessions: []))
    report.sessions = (0..<2048).map { Session("a", time(Double($0)), time(Double($0 + 1))) }
    let span = DateInterval(start: start, end: time(4096))
    let long = WorkEntry(title: "Review", project: "", start: start, end: time(2200))
    let past = WorkEntry(title: "After", project: "", start: time(2200), end: time(2210))
    let excluded = WorkEntry(title: "Excluded", project: "", start: time(-10), end: start)
    for rows in [[long], [past], Array(repeating: excluded, count: 1024)] {
        var checks = 0
        #expect(throws: CancellationError.self) {
            try WorkSummary(entries: rows, report: report, range: span) {
                checks += 1
                if checks == 3 { throw CancellationError() }
            }
        }
        #expect(checks == 3)
    }
}
