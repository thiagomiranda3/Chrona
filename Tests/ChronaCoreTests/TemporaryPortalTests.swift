import Foundation
import Testing

@testable import ChronaCore

@MainActor @Test func temporaryPortalServesOnlyOneSnapshotAndExpires() async throws {
    let project = Project("Private project", client: "Studio", rate: 100)
    let end = Date.now.addingTimeInterval(-3600)
    let row = WorkEntry(
        title: "Private task", project: project.id, start: end.addingTimeInterval(-3600),
        end: end, billable: true)
    let invoice = try Invoice(entries: [row], projects: [project], currency: "BRL")
    let statement = try #require(ClientStatement.groups([invoice]).first)
    let host = TemporaryPortal()
    defer { host.stop() }
    func start(_ seconds: Int) async throws -> URL {
        try host.start(statement: statement, portuguese: true, projects: false, payments: false, seconds: seconds)
        for _ in 0..<80 where host.url == nil && !host.failed { try await Task.sleep(for: .milliseconds(50)) }
        return try #require(host.url)
    }
    let first = try await start(30)
    #expect(first.host == "127.0.0.1")
    #expect(host.active)
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 5
    config.connectionProxyDictionary = [:]
    let client = URLSession(configuration: config)
    defer { client.invalidateAndCancel() }
    let (data, result) = try await client.data(from: first)
    let response = try #require(result as? HTTPURLResponse)
    #expect(response.statusCode == 200)
    #expect(response.value(forHTTPHeaderField: "Cache-Control") == "no-store")
    let text = String(decoding: data, as: UTF8.self)
    #expect(text.contains("Studio") && !text.contains("Private") && !text.contains(invoice.id.uuidString))
    let (missing, other) = try await client.data(from: first.deletingLastPathComponent())
    #expect(missing.isEmpty && (other as? HTTPURLResponse)?.statusCode == 404)
    host.stop()
    #expect(host.url == nil && !host.active)
    let last = try await start(1)
    #expect(first.path != last.path)
    try await Task.sleep(for: .milliseconds(1250))
    #expect(host.url == nil && !host.active)
}
