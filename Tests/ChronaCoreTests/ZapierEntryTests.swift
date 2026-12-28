import Foundation
import Testing

@testable import ChronaCore

private let exampleHook = "https://hooks.zapier.com/hooks/catch/1234/example/"
private func sampleTime() -> WorkEntry {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    return WorkEntry(
        title: "Sensitive", project: "Private", start: start,
        end: start.addingTimeInterval(630), billable: true, tags: "Classified", team: "Secret")
}

@Test func zapierOnlyAcceptsUnambiguousCatchHooks() throws {
    for url in [
        "", "http://hooks.zapier.com/hooks/catch/123/abc", "https://hooks.zapier.com.invalid/hooks/catch/123/abc/",
        "https://hooks.zapier.com:443/hooks/catch/123/abc/",
        "https://hooks.zapier.com@invalid/hooks/catch/123/abc/",
        "https://hooks.zapier.com/hooks/catch//abc/", "https://hooks.zapier.com/hooks/catch/1//",
        exampleHook + "/", exampleHook + "?test=1", exampleHook + "#frag", exampleHook + "../abc",
        exampleHook + "\n", exampleHook + "silent/", "https://hooks.zapier.com/hooks/catch/1/a%2Fb/",
    ] {
        #expect(throws: ZapierEntry.Failure.invalid) {
            try ZapierEntry(sampleTime(), hook: url, title: false, project: false)
        }
    }
    let share = try ZapierEntry(sampleTime(), hook: String(exampleHook.dropLast()), title: true, project: true)
    #expect(share.preview.contains("Sensitive"))
    #expect(share.preview.contains("Private"))
    #expect(!share.preview.contains("Classified"))
    #expect(!share.preview.contains("Secret"))
}

@Test func zapierOneShotUsesTheExactPreviewAndAuditsOnlyScopes() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let row = try store.saveWork(sampleTime())
    let share = try ZapierEntry(row, hook: exampleHook, title: false, project: false)
    #expect(try store.accesses().isEmpty)
    var count = 0
    try await share.send(in: store) { request in
        count += 1
        #expect(request.url?.absoluteString == exampleHook)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let data = try #require(request.httpBody)
        #expect(data == Data(share.preview.utf8))
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(fields.keys) == ["event", "start_utc", "duration_ms", "billable"])
        #expect(fields["event"] as? String == "chrona.time_entry")
        #expect(fields["duration_ms"] as? Int == 630000)
        #expect(fields["start_utc"] as? String == "2023-11-14T22:13:20.000Z")
        #expect(fields["billable"] as? Bool == true)
        return Data()
    }
    #expect(count == 1)
    let events = try store.accesses()
    #expect(events.count == 1)
    #expect(events.first?.client == "Zapier")
    #expect(events.first?.permissions == ["billable.share", "time.share"])
    let log = String(decoding: try JSONEncoder().encode(events), as: UTF8.self)
    for text in ["Sensitive", "Secret", "Private", "example", "Classified", row.id] {
        #expect(!log.contains(text))
    }
}

@Test func zapierRejectsPersonalAndStaleRowsAndNeverRetries() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let home = try Store(url: folder.appending(path: "home.sqlite"))
    let row = try store.saveWork(sampleTime())
    let share = try ZapierEntry(row, hook: exampleHook, title: true, project: false)
    var count = 0
    func attempt(_ request: URLRequest) throws -> Data {
        count += 1
        throw URLError(.timedOut)
    }
    await #expect(throws: ModeError.wrongHistory) { try await share.send(in: home, post: attempt) }
    #expect(count == 0)
    await #expect(throws: ZapierEntry.Failure.uncertain) { try await share.send(in: store, post: attempt) }
    #expect(count == 1)
    let copy = share
    await #expect(throws: ZapierEntry.Failure.used) { try await copy.send(in: store, post: attempt) }
    let stale = try ZapierEntry(row, hook: exampleHook, title: true, project: false)
    var changed = row
    changed.title = "Other"
    let saved = try store.saveWork(changed, replacing: row)
    await #expect(throws: WorkError.stale) { try await stale.send(in: store, post: attempt) }
    let removed = try ZapierEntry(saved, hook: exampleHook, title: false, project: false)
    try store.deleteWork(saved)
    await #expect(throws: WorkError.stale) { try await removed.send(in: store, post: attempt) }
    #expect(count == 1)
    #expect(try store.accesses().count == 1)
    #expect(try home.accesses().isEmpty)
}

@Test func plannedZapierExportsKeepLocalDatesAndShareOnlySelectedFields() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let due = try Date("2026-06-14T23:45:00Z", strategy: .iso8601)
    var plan = WorkPlan("Prototype", project: "Confidential", due: due, minutes: 75)
    plan.notes = "Internal"
    plan.steps = ["Private"]
    plan.tags = "Hidden"
    plan.team = "Sensitive"
    var book = BusinessBook()
    book.plans = [plan]
    try store.saveBusiness(book, replacing: BusinessBook())
    let open = try ZapierEntry(plan, hook: exampleHook, title: false, project: false, due: false, estimate: false)
    let minimal = try JSONDecoder().decode([String: String].self, from: Data(open.preview.utf8))
    #expect(minimal == ["event": "chrona.planned_task", "status": "open"])
    let share = try ZapierEntry(
        plan, hook: exampleHook, title: true, project: true, due: true, estimate: true,
        timeZone: try #require(TimeZone(secondsFromGMT: 9 * 3600)))
    #expect(try store.accesses().isEmpty)
    try await share.send(in: store) { request in
        #expect(request.url?.absoluteString == exampleHook)
        let data = try #require(request.httpBody)
        #expect(data == Data(share.preview.utf8))
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(fields.keys) == ["event", "status", "title", "project", "due_date", "estimate_minutes"])
        #expect(fields["title"] as? String == "Prototype")
        #expect(fields["project"] as? String == "Confidential")
        #expect(fields["estimate_minutes"] as? Int == 75)
        #expect(fields["due_date"] as? String == "2026-06-15")
        return Data()
    }
    let events = try store.accesses()
    #expect(events.first?.operation == "plan.share")
    #expect(
        events.first?.permissions == [
            "due.share", "estimate.share", "project.share", "status.share", "title.share",
        ])
    let log = String(decoding: try JSONEncoder().encode(events), as: UTF8.self)
    for text in ["Internal", "Sensitive", plan.id, "example", "Private", "Hidden"] {
        #expect(!log.contains(text) && !share.preview.contains(text))
    }
    #expect(!log.contains(plan.title) && !log.contains(plan.project))
}

@Test func plannedZapierExportsCheckTaskOnSendAndConsumeEachReviewOnce() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(url: folder.appending(path: "work.sqlite"), mode: .professional)
    let home = try Store(url: folder.appending(path: "home.sqlite"))
    let plan = WorkPlan("Review", project: "", due: .now, minutes: 5)
    var book = BusinessBook()
    book.plans = [plan]
    try store.saveBusiness(book, replacing: BusinessBook())
    func draft(_ task: WorkPlan) throws -> ZapierEntry {
        try ZapierEntry(task, hook: exampleHook, title: true, project: false, due: false, estimate: false)
    }
    let share = try draft(plan)
    #expect(throws: ZapierEntry.Failure.invalid) {
        try ZapierEntry(plan, hook: exampleHook, title: true, project: true, due: false, estimate: false)
    }
    #expect(throws: ZapierEntry.Failure.invalid) {
        try ZapierEntry(plan, hook: exampleHook + "?x=1", title: true, project: false, due: false, estimate: false)
    }
    var count = 0
    func post(_ request: URLRequest) throws -> Data {
        count += 1
        throw URLError(.timedOut)
    }
    await #expect(throws: ModeError.wrongHistory) { try await share.send(in: home, post: post) }
    var done = book
    done.plans[0].done = true
    try store.saveBusiness(done, replacing: book)
    await #expect(throws: WorkError.stale) { try await share.send(in: store, post: post) }
    #expect(count == 0)
    let complete = try draft(done.plans[0])
    #expect(complete.preview.contains("\"done\""))
    await #expect(throws: ZapierEntry.Failure.uncertain) { try await complete.send(in: store, post: post) }
    await #expect(throws: ZapierEntry.Failure.used) { try await complete.send(in: store, post: post) }
    let deleted = try draft(done.plans[0])
    try store.saveBusiness(BusinessBook(), replacing: done)
    await #expect(throws: WorkError.stale) { try await deleted.send(in: store, post: post) }
    #expect(count == 1)
    #expect(try store.accesses().count == 1)
    #expect(try home.accesses().isEmpty)
}
