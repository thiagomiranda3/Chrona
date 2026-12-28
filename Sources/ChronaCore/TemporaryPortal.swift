import Combine
import Foundation
import Network

/// Host and local port of a user-managed HTTPS reverse proxy on the same Mac.
/// The listener itself never binds to a LAN or internet interface.
public struct PortalProxy: Equatable, Sendable {
    public let host: String
    public let port: UInt16

    public init(host: String, port: UInt16) throws {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard port >= 49152, host.utf8.count <= 253, labels.count >= 2,
            let suffix = labels.last, suffix.count >= 2, suffix.allSatisfy(\.isLetter),
            labels.allSatisfy({ label in
                (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
                    && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            })
        else { throw HistoryError.invalid }
        self.host = host.lowercased()
        self.port = port
    }
}

/// One explicitly reviewed, immutable statement on loopback. No filesystem or database access.
@MainActor public final class TemporaryPortal: ObservableObject {
    @Published public private(set) var url: URL?
    @Published public private(set) var expires: Date?
    @Published public private(set) var failed = false
    public var active: Bool { expires != nil }
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var expiry: Task<Void, Never>?
    private var response = Data()
    private var started: ContinuousClock.Instant?
    private var duration: Duration = .zero
    public init() {}

    public func start(
        statement: ClientStatement, portuguese: Bool, projects: Bool, payments: Bool,
        seconds: Int, proxy: PortalProxy? = nil
    ) throws {
        guard !active, (1...3600).contains(seconds) else { throw BillingError.invalid }
        let page = try statement.portal(portuguese: portuguese, projects: projects, payments: payments)
        guard page.utf8.count <= 8_388_608 else { throw BillingError.invalid }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(
            host: .ipv4(.loopback), port: proxy.flatMap { NWEndpoint.Port(rawValue: $0.port) } ?? .any)
        params.requiredInterfaceType = .loopback
        let service = try NWListener(using: params)
        listener = service
        failed = false
        started = .now
        duration = .seconds(seconds)
        expires = Date.now.addingTimeInterval(Double(seconds))
        response = Self.packet(body: page)
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.stop()
        }
        service.stateUpdateHandler = { [weak self, weak service] state in
            MainActor.assumeIsolated {
                guard let self, let service, self.listener === service else { return }
                switch state {
                case .ready:
                    guard let port = service.port else {
                        self.stop()
                        self.failed = true
                        return
                    }
                    let key = UUID().uuidString + UUID().uuidString
                    if let proxy {
                        guard port.rawValue == proxy.port else {
                            self.stop()
                            self.failed = true
                            return
                        }
                        self.url = URL(string: "https://\(proxy.host)/\(key)")
                    } else {
                        self.url = URL(string: "http://127.0.0.1:\(port.rawValue)/\(key)")
                    }
                case .failed, .cancelled, .waiting:
                    self.stop()
                    self.failed = true
                default: break
                }
            }
        }
        service.newConnectionHandler = { [weak self, weak service] connection in
            MainActor.assumeIsolated {
                guard let self, let service, self.listener === service, self.current,
                    self.connections.count < 4
                else {
                    connection.cancel()
                    return
                }
                self.accept(connection)
            }
        }
        service.start(queue: .main)
    }

    private var current: Bool {
        guard let expires, let started else { return false }
        return Date.now < expires && started.duration(to: .now) < duration
    }

    public func stop() {
        let service = listener
        listener = nil
        service?.cancel()
        expiry?.cancel()
        expiry = nil
        for connection in connections.values { connection.cancel() }
        connections.removeAll()
        response = Data()
        url = nil
        expires = nil
        started = nil
    }

    private func finish(_ connection: NWConnection) {
        connections.removeValue(forKey: ObjectIdentifier(connection))
        connection.cancel()
    }

    private func accept(_ connection: NWConnection) {
        connections[ObjectIdentifier(connection)] = connection
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self, weak connection] in
            guard let self, let connection else { return }
            self.finish(connection)
        }
        read(connection, Data())
    }

    private func read(_ connection: NWConnection, _ partial: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384 - partial.count) {
            [weak self, weak connection] bytes, _, done, error in
            MainActor.assumeIsolated {
                guard let self, let connection else { return }
                guard self.current, let url = self.url, error == nil, let bytes, !bytes.isEmpty,
                    self.connections[ObjectIdentifier(connection)] != nil
                else {
                    self.finish(connection)
                    return
                }
                var data = partial
                data.append(bytes)
                let delimiter = Data("\r\n\r\n".utf8)
                guard let end = data.range(of: delimiter) else {
                    if data.count < 16384 && !done { self.read(connection, data) } else { self.finish(connection) }
                    return
                }
                let head = String(decoding: data[..<end.lowerBound], as: UTF8.self)
                let lines = head.components(separatedBy: "\r\n")
                let valid = end.upperBound == data.endIndex && Self.accepts(lines, for: url)
                let packet = valid ? self.response : Self.packet(body: nil)
                connection.send(
                    content: packet,
                    completion: .contentProcessed { [weak self, weak connection] _ in
                        MainActor.assumeIsolated {
                            if let connection { self?.finish(connection) }
                        }
                    })
            }
        }
    }

    static func accepts(_ lines: [String], for url: URL) -> Bool {
        guard lines.first == "GET \(url.path) HTTP/1.1" else { return false }
        var hosts = [String]()
        var protocols = [String]()
        for header in lines.dropFirst() {
            let parts = header.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty, !parts[0].contains(where: \.isWhitespace) else {
                return false
            }
            switch parts[0].lowercased() {
            case "host": hosts.append(parts[1].trimmingCharacters(in: .whitespaces).lowercased())
            case "x-forwarded-proto": protocols.append(parts[1].trimmingCharacters(in: .whitespaces))
            case "transfer-encoding": return false
            case "content-length": if parts[1].trimmingCharacters(in: .whitespaces) != "0" { return false }
            default: break
            }
        }
        if url.scheme == "https", let host = url.host {
            return hosts == [host] && protocols == ["https"]
        }
        return hosts == ["127.0.0.1:\(url.port ?? 0)"] && protocols.isEmpty
    }

    private static func packet(body: String?) -> Data {
        let status = body == nil ? "404 Not Found" : "200 OK"
        let html = body ?? ""
        let headers = [
            "HTTP/1.1 " + status, "Content-Type: text/html; charset=utf-8",
            "Content-Length: \(html.utf8.count)", "Cache-Control: no-store", "Referrer-Policy: no-referrer",
            "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
            "X-Robots-Tag: noindex, nofollow, noarchive", "X-Content-Type-Options: nosniff", "Connection: close",
            "", "",
        ]
        return Data((headers.joined(separator: "\r\n") + html).utf8)
    }
}

extension Store {
    public func auditPortal(projects: Bool, payments: Bool) throws {
        guard mode == .professional else { throw ModeError.wrongHistory }
        let scopes = ["statement.read"] + (projects ? ["projects.read"] : []) + (payments ? ["payments.read"] : [])
        try db.write { db in
            try Self.recordAccess(
                db, client: "HTTPS", operation: "portal.request", permissions: scopes, now: Date())
        }
    }
}
