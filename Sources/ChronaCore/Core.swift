import CommonCrypto
import CryptoKit
import Foundation
import GRDB

public struct AppInfo: Codable, FetchableRecord, PersistableRecord, Sendable, Identifiable, Hashable {
    public static let databaseTableName = "apps"
    public var id: String
    public var name: String
    public var category: String
    public var tags = ""
    public var groupName = ""
    public var color = ""
    public var rating = "Neutral"
    public var ignored = false
    public var idleMinutes = 0
    public var project = ""

    public init(_ id: String, _ name: String, category: String? = nil) {
        self.id = id
        self.name = name
        self.category = category ?? Self.classify(id, name)
    }

    public static func classify(_ id: String, _ name: String, declared: String? = nil) -> String {
        let groups = [
            (
                "Development",
                [
                    "com.apple.dt.xcode", "com.apple.terminal", "com.microsoft.vscode", "com.googlecode.iterm2",
                    "com.todesktop.230313mzl4w4u92",
                ]
            ),
            (
                "Browsing",
                [
                    "com.apple.safari", "com.google.chrome", "org.mozilla.firefox", "com.brave.browser",
                    "company.thebrowser.browser", "com.microsoft.edgemac",
                ]
            ),
            (
                "Communication",
                [
                    "com.tinyspeck.slackmacgap", "com.apple.mail", "com.apple.ichat", "com.hnc.discord",
                    "net.whatsapp.whatsapp",
                ]
            ),
            ("AI", ["com.openai.chat", "com.openai.codex", "com.anthropic.claudefordesktop"]),
            ("Design", ["com.figma.desktop", "com.bohemiancoding.sketch3"]),
            ("Meetings", ["us.zoom.xos", "com.microsoft.teams2", "com.apple.facetime"]),
            ("System", ["com.apple.finder", "com.apple.systempreferences", "com.apple.activitymonitor"]),
            ("Infrastructure", ["com.docker.docker", "dev.kdrag0n.macos.orbstack"]),
            ("Databases", ["com.tinyapp.tableplus", "org.jkiss.dbeaver.core.product"]),
        ]
        if let known = groups.first(where: { $0.1.contains(id.lowercased()) }) { return known.0 }
        if id.hasPrefix("com.jetbrains.") { return "Development" }
        if let raw = declared?.split(separator: ".").last, !raw.isEmpty {
            if raw.hasSuffix("games") { return "Games" }
            if raw == "developer-tools" { return "Development" }
            return raw.replacingOccurrences(of: "-", with: " ").capitalized
        }
        if name.lowercased().contains("browser") { return "Browsing" }
        return "Uncategorized"
    }
}

public struct Session: Codable, FetchableRecord, PersistableRecord, Identifiable, Sendable, Hashable {
    public static let databaseTableName = "sessions"
    public var id = UUID().uuidString
    public var app: String
    public var start: Date
    public var end: Date
    public var project: String
    public var domain: String
    public var reason: String
    public var seconds: Double { max(0, end.timeIntervalSince(start)) }
    public init(
        _ app: String, _ start: Date, _ end: Date, project: String = "", domain: String = "",
        reason: String = "switch"
    ) {
        self.app = app
        self.start = start
        self.end = end
        self.project = project
        self.domain = domain
        self.reason = reason
    }
    public func clipped(to interval: DateInterval) -> Self? {
        var result = self
        result.start = max(start, interval.start)
        result.end = min(end, interval.end)
        return result.seconds > 0 ? result : nil
    }
}

public struct Tracker: Sendable {
    public private(set) var current: Session?
    public private(set) var isIdle = false
    private var idleApp: String?
    private var limit: Double = 180
    private var lastInput = Date.distantPast
    private var observed = Date.distantPast
    public init() {}

    // Feed both activation events and idle samples through a single transition.
    @discardableResult public mutating func update(
        at now: Date, app: String?, idle: Double, threshold: Double,
        project: String = "", domain: String = "", reason: String = "switch"
    ) -> Session? {
        let input = now.addingTimeInterval(-max(0, idle))
        var closed: Session?
        if var old = current {
            // If the user returned between polls, recover the gap from the last sample.
            let gap = input > observed.addingTimeInterval(0.25) && input.timeIntervalSince(lastInput) >= limit
            // A shorter limit applies immediately, but only to the same foreground app.
            let inactive = idle >= limit || gap || (old.app == app && idle >= threshold)
            if !inactive && old.app == app && old.project == project && old.domain == domain && now >= observed {
                lastInput = input
                limit = threshold
                observed = now
                current?.end = now
                return nil
            }
            old.end = max(old.start, min(now, gap ? lastInput : (inactive ? input : now)))
            old.reason = inactive ? "idle" : reason
            closed = old
            current = nil
        }
        // Only recover input time while the same eligible app stayed in front.
        // Paused, locked and excluded periods have no eligible app.
        let resumed = (isIdle && idleApp == app) || (closed?.reason == "idle" && closed?.app == app)
        isIdle = idle >= threshold || (closed?.reason == "idle" && input <= observed && app == nil)
        idleApp = isIdle ? app : nil
        if let app, !isIdle {
            let start = resumed ? min(now, max(observed, input)) : now
            current = Session(app, start, now, project: project, domain: domain, reason: "checkpoint")
        }
        observed = now
        limit = threshold
        lastInput = input
        return closed
    }
}

public struct Goal: Codable, Sendable, Identifiable {
    public var id = UUID()
    public var target: String
    public var minutes: Int
    public var period: String
    public var isLimit: Bool
    public init(_ target: String, minutes: Int, period: String, isLimit: Bool) {
        self.target = target
        self.minutes = minutes
        self.period = period
        self.isLimit = isLimit
    }
}

public struct Project: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var client: String
    public var rate: Double
    public init(_ name: String, client: String, rate: Double) {
        id = name
        self.client = client
        self.rate = rate
    }
}

public struct Archive: Codable, Sendable {
    public let apps: [AppInfo]
    public let sessions: [Session]
    public var projects: [Project]
    public var goals: [Goal]
    public init(apps: [AppInfo], sessions: [Session], projects: [Project] = [], goals: [Goal] = []) {
        self.apps = apps
        self.sessions = sessions
        self.projects = projects
        self.goals = goals
    }
}

public enum HistoryError: LocalizedError {
    case invalid, disabled
    public var errorDescription: String? {
        switch self {
        case .invalid: "Invalid or overlapping session data."
        case .disabled: "Local MCP access is disabled in Chrona."
        }
    }
}

public enum Backup {
    private static let magic = Data("ChronaBackup1".utf8)
    private static func key(_ password: String, _ salt: Data) throws -> SymmetricKey {
        let bytes = Array(password.utf8CString)
        var key = [UInt8](repeating: 0, count: 32)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), bytes, bytes.count - 1,
            Array(salt), salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &key, 32)
        guard status == kCCSuccess else { throw HistoryError.invalid }
        return SymmetricKey(data: key)
    }
    public static func encode(_ archive: Archive, password: String) throws -> Data {
        let json = try JSONEncoder().encode(archive)
        guard !password.isEmpty else { return json }
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        guard let box = try AES.GCM.seal(json, using: key(password, salt)).combined else {
            throw HistoryError.invalid
        }
        return magic + salt + box
    }
    public static func decode(_ data: Data, password: String) throws -> Archive {
        let json: Data
        if data.starts(with: magic) {
            let bytes = data.dropFirst(magic.count)
            guard bytes.count >= 44 else { throw HistoryError.invalid }
            let salt = Data(bytes.prefix(16))
            let box = try AES.GCM.SealedBox(combined: bytes.dropFirst(16))
            json = try AES.GCM.open(box, using: key(password, salt))
        } else {
            json = data
        }
        return try JSONDecoder().decode(Archive.self, from: json)
    }
}
