import Foundation
import Testing

@testable import ChronaCore

private func publicBatch(_ title: String) throws -> PlanImport {
    try PlanImport(data: Data(#"[{"id":1,"number":4,"title":"\#(title)","state":"open"}]"#.utf8), source: .github)
}

@MainActor @Test func planWatchChecksOnlyWhileAuthorizedAndNeverWritesTasks() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let db = try Store(url: root.appending(path: "work.sqlite"), mode: .professional)
    let personal = try Store(url: root.appending(path: "personal.sqlite"))
    let now = Date()
    let first = try publicBatch("First")
    let second = try publicBatch("Second")
    #expect(throws: HistoryError.disabled) {
        try PlanWatch(store: personal, first: first, token: "", database: "owner/repo")
    }
    #expect(throws: PlanConnection.Issue.invalid) {
        try PlanWatch(store: db, first: first, token: "", database: "owner/../repo")
    }
    let watch = try PlanWatch(store: db, first: first, token: "", database: "owner/repo", now: now)
    #expect(!watch.due(at: now.addingTimeInterval(899)))
    try await watch.refresh(clock: { now }) { _, _, _ in
        Issue.record("Not due yet")
        return first
    }
    #expect(try db.accesses().isEmpty)
    let tick = now.addingTimeInterval(900)
    #expect(watch.due(at: tick))
    try await watch.refresh(clock: { tick }) { source, token, database in
        #expect(source == .github && token.isEmpty && database == "owner/repo")
        return second
    }
    #expect(!watch.due(at: tick) && watch.changed && watch.latest == second && watch.checked == tick)
    watch.reviewed(first)
    #expect(watch.changed)
    watch.reviewed(second)
    #expect(!watch.changed)
    #expect(try db.business().plans.isEmpty)
    #expect(try db.accesses().count == 1)
    #expect(!watch.due(at: watch.expires))
    do {
        try await watch.refresh(clock: { watch.expires }) { _, _, _ in
            Issue.record("Expired read")
            return second
        }
        Issue.record("Expired grant survived")
    } catch HistoryError.disabled {}
    #expect(watch.latest == nil && !watch.available(at: tick))
}

@MainActor @Test func planWatchRevocationClearsLateResultsAndErrors() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let db = try Store(url: root.appending(path: "work.sqlite"), mode: .professional)
    let now = Date()
    let first = try publicBatch("First")
    let tick = now.addingTimeInterval(999)
    for mode in 0...2 {
        let watch = try PlanWatch(store: db, first: first, token: "", database: "owner/repo", now: now)
        do {
            try await watch.refresh(clock: { tick }) { _, _, _ in
                if mode == 0 {
                    await watch.close()
                    return first
                }
                if mode == 1 { throw URLError(.cancelled) }
                return try PlanImport(data: Data(#"{"results":[]}"#.utf8), source: .tasks)
            }
            Issue.record("Unexpected success")
        } catch {}
        #expect(watch.latest == nil && !watch.fetching && !watch.changed)
        #expect(!watch.available(at: tick) && !watch.due(at: tick))
    }
}
