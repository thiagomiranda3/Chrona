import Foundation
import Testing

@testable import ChronaCore

@Test func planSnapshotUsesLinkedEntriesAndExcludesRunning() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let personal = try Store(url: dir.appending(path: "home.sqlite"))
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let task = WorkPlan("Plan", project: "", due: date, minutes: 1)
    var book = BusinessBook()
    book.plans = [task]
    try store.saveBusiness(book, replacing: BusinessBook())
    func log(_ second: Double, _ link: String?) throws -> WorkEntry {
        let start = date.addingTimeInterval(second)
        return try store.saveWork(
            WorkEntry(
                title: task.title, project: "", start: start,
                end: start.addingTimeInterval(32.25), planID: link))
    }
    _ = try log(0, task.id)
    _ = try log(40, nil)
    let running = try log(80, task.id)
    let page = try await store.planningSnapshot(excluding: running.id)
    #expect(page.book == book)
    #expect(page.seconds == [task.id: 32.25])
    #expect(try await store.planningSnapshot(excluding: nil).seconds[task.id] == 64.5)
    await #expect(throws: ModeError.wrongHistory) { try await personal.planningSnapshot(excluding: nil) }
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await store.planningSnapshot(excluding: nil)
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
}

@Test func estimateGroupsKeepOverrunsAndUnloggedWorkSeparate() throws {
    let d = Date(timeIntervalSince1970: 1_700_000_000)
    let a = WorkPlan("Read", project: "A", due: d, minutes: 30)
    let b = WorkPlan("Design", project: "B", due: d, minutes: 60)
    let c = WorkPlan("Send", project: "", due: d, minutes: 10)
    var delegated = WorkPlan("Write", project: "A", due: d, minutes: 75)
    delegated.member = UUID()
    let projects = [Project("A", client: "One", rate: 0), Project("B", client: "One", rate: 0)]
    let logs = [a.id: 2100.0, b.id: 1200, delegated.id: 180, "unknown": 25]
    let plans = [a, b, c, delegated]
    let clients = PlanEstimate.groups(plans, projects: projects, seconds: logs, byClient: true)
    #expect(clients.count == 2)
    let one = try #require(clients.first { $0.id == "One" })
    #expect(one.tasks.map(\.id) == [a.id, b.id])
    #expect(one.estimated == 5400 && one.logged == 3300 && one.overrun == 300 && one.remaining == 2400)
    #expect(one.over == 1 && one.missing == 0)
    let other = try #require(clients.first { $0.id.isEmpty })
    #expect(other.missing == 1 && other.logged == 0 && other.remaining == 600)
    let work = PlanEstimate.groups(plans, projects: projects, seconds: logs, byClient: false)
    #expect(work.count == 3 && work.first?.id == "A")
    let completed = plans.map { task in
        var done = task
        done.done = true
        return done
    }
    let done = PlanEstimate.groups(completed, projects: projects, seconds: logs, byClient: true)
    #expect(done.first { $0.id.isEmpty }?.estimated == 0)
    #expect(done.first { $0.id.isEmpty }?.missing == 1)
    #expect(done.first { $0.id == "One" }?.absoluteError == 2700)
    #expect(PlanEstimate.groups([], projects: [], seconds: [:], byClient: false).isEmpty)
}
