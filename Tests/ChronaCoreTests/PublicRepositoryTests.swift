import Foundation
import Testing

@testable import ChronaCore

@MainActor @Test func publicChecksSurviveDashboardCloseButRespectGrantAndDeadline() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let now = Date(timeIntervalSince1970: 1_730_000_000)
    let store = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let personal = try Store(url: dir.appending(path: "home.sqlite"))
    let device = UUID()
    #expect(throws: PlanConnection.Issue.invalid) { try PublicRepository(path: "host/../repo", device: device) }
    let grant = try PublicRepository(path: "sample/repo", device: device, now: now)
    #expect(throws: ModeError.wrongHistory) { try personal.configureRepository(grant, device: device) }
    #expect(throws: HistoryError.disabled) { try store.configureRepository(grant, device: UUID()) }
    try store.configureRepository(grant, device: device)
    #expect(throws: HistoryError.disabled) { try store.configureRepository(grant, device: device) }
    #expect(throws: HistoryError.disabled) { try PlanWatch(store: store, repository: grant, device: UUID()) }
    let page = try PlanImport(
        data: Data(#"[{"id":12,"number":7,"title":"Unsaved","state":"open"}]"#.utf8), source: .github)
    let watch = try PlanWatch(store: store, repository: grant, device: device, first: page, now: now)
    #expect(!watch.due(at: now.addingTimeInterval(3599)))
    watch.close()
    #expect(watch.latest == nil && !watch.due(at: grant.next))
    let fresh = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let saved = try #require(try fresh.publicRepository())
    let restored = try PlanWatch(store: fresh, repository: saved, device: device, now: now)
    #expect(restored.due(at: grant.next) && restored.latest == nil)
    try await restored.refresh(clock: { grant.next }) { source, token, path in
        #expect(source == .github && token.isEmpty && path == grant.path)
        return page
    }
    #expect(restored.changed && restored.latest == page && !restored.due(at: grant.next))
    let updated = try #require(try fresh.publicRepository())
    #expect(updated.next == grant.next.addingTimeInterval(3600))
    #expect(throws: HistoryError.disabled) { try fresh.claimRepository(grant.id, device: device, at: grant.next) }
    #expect(try fresh.business().plans.isEmpty)
    let exported = String(decoding: try JSONEncoder().encode(fresh.history()), as: UTF8.self)
    #expect(!exported.contains("Unsaved") && !exported.contains(grant.path) && !exported.contains("sample"))
    do {
        try await restored.refresh(clock: { updated.next }) { _, _, _ in
            try fresh.configureRepository(grant, device: device, revoke: true)
            return page
        }
        Issue.record("Revoked result accepted")
    } catch HistoryError.disabled {}
    #expect(restored.latest == nil)
    #expect(try fresh.publicRepository() == nil)
    try fresh.configureRepository(grant, device: device)
    try fresh.clearHistory()
    #expect(try fresh.publicRepository() == nil)
}

@MainActor @Test func publicChecksBackOffOnFailureAndNeverResumeAfterRestore() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let now = Date()
    let grant = try PublicRepository(path: "demo/repo", device: UUID(), now: now)
    try store.configureRepository(grant, device: grant.device)
    let watch = try PlanWatch(store: store, repository: grant, device: grant.device, now: now)
    do {
        try await watch.refresh(clock: { grant.next }) { _, _, _ in throw URLError(.timedOut) }
        Issue.record("Missing failure")
    } catch is URLError {}
    #expect(watch.latest == nil)
    let stored = try #require(try store.publicRepository())
    #expect(stored.next.timeIntervalSince(grant.next) == 3600)
    try store.restore(store.history())
    #expect(try store.publicRepository() == nil)
}
