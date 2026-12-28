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
    #expect(throws: PlanConnection.Issue.invalid) { try SavedPlanSource(path: "host/../repo", device: device) }
    let grant = try SavedPlanSource(path: "sample/repo", device: device, now: now)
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
    let saved = try #require(try fresh.savedPlanSource())
    let restored = try PlanWatch(store: fresh, repository: saved, device: device, now: now)
    #expect(restored.due(at: grant.next) && restored.latest == nil)
    try await restored.refresh(clock: { grant.next }) { source, token, path in
        #expect(source == .github && token.isEmpty && path == grant.path)
        return page
    }
    #expect(restored.changed && restored.latest == page && !restored.due(at: grant.next))
    let updated = try #require(try fresh.savedPlanSource())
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
    #expect(try fresh.savedPlanSource() == nil)
    try fresh.configureRepository(grant, device: device)
    try fresh.clearHistory()
    #expect(try fresh.savedPlanSource() == nil)
}

@MainActor @Test func publicChecksBackOffOnFailureAndNeverResumeAfterRestore() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let now = Date()
    let grant = try SavedPlanSource(path: "demo/repo", device: UUID(), now: now)
    try store.configureRepository(grant, device: grant.device)
    let watch = try PlanWatch(store: store, repository: grant, device: grant.device, now: now)
    do {
        try await watch.refresh(clock: { grant.next }) { _, _, _ in throw URLError(.timedOut) }
        Issue.record("Missing failure")
    } catch is URLError {}
    #expect(watch.latest == nil)
    let stored = try #require(try store.savedPlanSource())
    #expect(stored.next.timeIntervalSince(grant.next) == 3600)
    try store.restore(store.history())
    #expect(try store.savedPlanSource() == nil)
}

@MainActor @Test func protectedSourcesRequireLocalUnlockAndRevokeInFlight() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "work.sqlite")
    let store = try Store(url: url, mode: .professional)
    let personal = try Store(url: dir.appending(path: "personal.sqlite"))
    let token = "demo-credential-only"
    let destination = "222333444555"
    let password = "temporary test password"
    let device = UUID()
    let now = Date()
    let grant = try SavedPlanSource(
        source: .asana, token: token, destination: destination,
        password: password, device: device, now: now)
    #expect(grant.needsUnlock && grant.source == .asana && grant.path.isEmpty)
    let json = String(decoding: try JSONEncoder().encode(grant), as: UTF8.self)
    #expect(!json.contains(token) && !json.contains(password) && !json.contains(destination))
    #expect(throws: ModeError.wrongHistory) { try personal.configureRepository(grant, device: device) }
    try store.configureRepository(grant, device: device)
    let fresh = try Store(url: url, mode: .professional)
    let saved = try #require(try fresh.savedPlanSource())
    #expect(throws: HistoryError.disabled) { try PlanWatch(store: fresh, repository: saved, device: device) }
    #expect(throws: HistoryError.disabled) { try saved.unlock(password: password, device: UUID()) }
    #expect(throws: (any Error).self) { try saved.unlock(password: "wrong password entered", device: device) }
    let access = try saved.unlock(password: password, device: device)
    let watch = try PlanWatch(store: fresh, repository: saved, device: device, access: access)
    #expect(!watch.due(at: now) && watch.latest == nil)
    let page = try PlanImport(
        data: Data(#"{"data":[{"gid":"z","name":"Unsaved","completed":false}]}"#.utf8), source: .asana)
    try await watch.refresh(clock: { saved.next }) { source, credential, path in
        #expect(source == .asana && credential == token && path == destination)
        return page
    }
    #expect(watch.latest == page && watch.changed)
    let renewed = try #require(try fresh.savedPlanSource())
    #expect(renewed.next == grant.next.addingTimeInterval(3600))
    #expect(throws: HistoryError.disabled) {
        try PlanWatch(store: fresh, repository: renewed, device: device, access: access)
    }
    watch.close()
    #expect(watch.latest == nil && !watch.available(at: renewed.next))
    let resumed = try PlanWatch(
        store: fresh, repository: renewed, device: device,
        access: renewed.unlock(password: password, device: device))
    let exported = String(decoding: try JSONEncoder().encode(fresh.history()), as: UTF8.self)
    #expect(
        !exported.contains(grant.id.uuidString) && !exported.contains("Unsaved") && !exported.contains(destination)
    )
    do {
        try await resumed.refresh(clock: { renewed.next }) { _, _, _ in
            try fresh.configureRepository(renewed, device: device, revoke: true)
            return page
        }
        Issue.record("Revoked access accepted a result")
    } catch HistoryError.disabled {}
    #expect(resumed.latest == nil)
    #expect(try fresh.savedPlanSource() == nil)
    #expect(try fresh.business().plans.isEmpty)
    try store.configureRepository(grant, device: device)
    try store.restore(store.history())
    #expect(try store.savedPlanSource() == nil)
}

@Test func legacyPublicRepositoryDecodesAndProtectedSourceRejectsEmptySecrets() throws {
    struct Legacy: Encodable {
        let id, device: UUID
        let path: String
        let next: Date
    }
    let old = Legacy(id: UUID(), device: UUID(), path: "demo/repo", next: .now)
    let decoded = try JSONDecoder().decode(SavedPlanSource.self, from: JSONEncoder().encode(old))
    #expect(!decoded.needsUnlock && decoded.path == old.path && decoded.source == .github)
    for pair in [
        ("", "demopassphrase"), ("example", ""), ("example", "short"), ("demopassphrase", "demopassphrase"),
    ] {
        #expect(throws: HistoryError.invalid) {
            try SavedPlanSource(
                source: .github, token: pair.0, destination: old.path, password: pair.1, device: old.device)
        }
    }
}
