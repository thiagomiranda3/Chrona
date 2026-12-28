import Foundation
import Network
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

@MainActor @Test func proxyConfigurationRequiresOneHostAndAnExplicitLocalPort() throws {
    for host in [
        "", "http://example.com", "a.example/path", "a.example:80", "client@a.example",
        "192.0.2.1", "example", ".test", "a..test", "-a.example", "a-.example", "a.example\r\n", "a.example?",
    ] {
        #expect(throws: HistoryError.invalid) { try PortalProxy(host: host, port: 51000) }
    }
    #expect(throws: HistoryError.invalid) { try PortalProxy(host: "a.example", port: 443) }
    let url = try #require(URL(string: "https://client.example/fixture"))
    let lines = ["GET /fixture HTTP/1.1", "Host: client.example", "X-Forwarded-Proto: https"]
    #expect(TemporaryPortal.accepts(lines, for: url))
    #expect(!TemporaryPortal.accepts(Array(lines.prefix(2)), for: url))
    #expect(!TemporaryPortal.accepts(lines + ["Host: client.example"], for: url))
    #expect(!TemporaryPortal.accepts(lines + ["Content-Length: 1"], for: url))
    #expect(!TemporaryPortal.accepts([lines[0], "Host: other.example", lines[2]], for: url))
    #expect(!TemporaryPortal.accepts([lines[0], lines[1], "X-Forwarded-Proto: http"], for: url))
}

@MainActor @Test func proxyServesSyntheticSnapshotOnlyThroughTheConfiguredRoute() async throws {
    let project = Project("Sample project", client: "Example studio", rate: 75)
    let end = Date.now.addingTimeInterval(-3600)
    let row = WorkEntry(
        title: "Private task", project: project.id, start: end.addingTimeInterval(-3600), end: end, billable: true)
    let bill = try Invoice(entries: [row], projects: [project], currency: "USD")
    let statement = try #require(ClientStatement.groups([bill]).first)
    let server = TemporaryPortal()
    defer { server.stop() }
    var selected: PortalProxy?
    for _ in 0..<4 {
        let route = try PortalProxy(host: "Client.Example", port: UInt16.random(in: 49152...65535))
        try server.start(
            statement: statement, portuguese: false, projects: false, payments: false, seconds: 30, proxy: route)
        for _ in 0..<80 where server.url == nil && !server.failed { try await Task.sleep(for: .milliseconds(50)) }
        if server.url != nil {
            selected = route
            break
        }
        server.stop()
    }
    let proxy = try #require(selected)
    let url = try #require(server.url)
    #expect(url.host == "client.example" && url.scheme == "https" && url.port == nil)
    let port = try #require(NWEndpoint.Port(rawValue: proxy.port))
    let connection = NWConnection(host: .ipv4(.loopback), port: port, using: .tcp)
    defer { connection.cancel() }
    let request = Data(
        "GET \(url.path) HTTP/1.1\r\nHost: client.example\r\nX-Forwarded-Proto: https\r\nConnection: close\r\n\r\n"
            .utf8)
    let queue = DispatchQueue(label: "test.chrona.proxy")
    connection.start(queue: queue)
    queue.asyncAfter(deadline: .now() + 5) { connection.cancel() }
    let response: Data = await withCheckedContinuation { continuation in
        connection.send(
            content: request,
            completion: .contentProcessed { _ in
                connection.receive(minimumIncompleteLength: 20000, maximumLength: 65536) { data, _, _, _ in
                    continuation.resume(returning: data ?? Data())
                }
            })
    }
    let text = String(decoding: response, as: UTF8.self)
    #expect(text.hasPrefix("HTTP/1.1 200 OK"))
    #expect(text.contains("Example studio") && !text.contains("Private task") && !text.contains("Sample project"))
    #expect(text.contains("X-Robots-Tag: noindex"))
    if ProcessInfo.processInfo.environment["CHRONA_PROXY_TEST"] == "1" {
        let code = try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
            process.arguments = [
                "python3", root.appending(path: "scripts/test-portal-proxy.py").path, String(proxy.port),
            ]
            let pipe = Pipe()
            process.standardInput = pipe
            try process.run()
            try pipe.fileHandleForWriting.write(contentsOf: Data((url.path + "\n").utf8))
            try pipe.fileHandleForWriting.close()
            process.waitUntilExit()
            return process.terminationStatus
        }.value
        #expect(code == 0)
    }
    server.stop()
    #expect(!server.active && server.url == nil)
}

@Test func portalAuditIsScopedToProfessionalAndOptionalFields() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    let home = try Store(url: dir.appending(path: "home.sqlite"))
    #expect(throws: ModeError.wrongHistory) { try home.auditPortal(projects: true, payments: true) }
    try db.auditPortal(projects: false, payments: false)
    try db.auditPortal(projects: true, payments: true)
    let events = try db.accesses()
    #expect(
        events.map(\.permissions) == [["payments.read", "projects.read", "statement.read"], ["statement.read"]])
    #expect(events.allSatisfy { $0.client == "HTTPS" && $0.operation == "portal.request" && $0.grantID == nil })
    #expect(try home.accesses().isEmpty)
}
