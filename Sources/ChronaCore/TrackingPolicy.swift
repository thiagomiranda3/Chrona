import Foundation

public enum Presence: String, Sendable {
    case playback, meeting
    public static func signal(input: Bool, output: Bool) -> Self? {
        input && output ? .meeting : output ? .playback : nil
    }
}
public enum TrackingPolicy {
    public static func conservesPower(lowPower: Bool, thermalPressure: Bool, onBattery: Bool, adapt: Bool) -> Bool
    {
        lowPower || thermalPressure || (adapt && onBattery)
    }

    public static func threshold(minutes: Int, reader: Bool, app: String?) -> Double {
        let readers = [
            "com.apple.iBooksX", "com.apple.Preview", "com.adobe.Reader", "net.sourceforge.skim-app.skim",
        ]
        return Double(max(minutes, reader && readers.contains(app ?? "") ? 12 : 1)) * 60
    }
    public static func interval(away: Bool, contextual: Bool, media: Bool, saving: Bool, remaining: Double)
        -> Double
    {
        // Foreground changes still arrive immediately. The tracker backdates input in the same app.
        if away { return saving ? 15 : 8 }
        let cap: Double = contextual ? (saving ? 10 : 5) : media ? (saving ? 30 : 15) : 60
        // The idle counter only exposes the most recent input. A full interval ending at
        // the threshold can look like an entire idle gap even during continuous typing.
        // Sample once before that boundary, then keep the original deadline if still quiet.
        let next = remaining > 6 ? remaining - 5 : remaining
        return max(1, min(cap, next))
    }
}
extension ContextPolicy {
    public static func workspace(document: String, folders: [String: String], projects: [String]) -> String? {
        guard let file = URL(string: document), file.isFileURL,
            file.host == nil || file.host == "" || file.host == "localhost"
        else { return nil }
        let path = file.standardizedFileURL.pathComponents
        return projects.sorted().filter { name in
            guard let root = folders[name], root.hasPrefix("/") else { return false }
            let prefix = URL(fileURLWithPath: root, isDirectory: true).standardizedFileURL.pathComponents
            return prefix.count > 1 && path.starts(with: prefix)
        }.max { folders[$0]!.count < folders[$1]!.count }
    }
}
public enum ReviewReason: String, CaseIterable, Sendable {
    case clock, interrupted, longSession, veryShort, playback, meeting
    public static func flag(_ s: Session, active: String?) -> Self? {
        guard s.id != active else { return nil }
        switch s.reason {
        case "clock": return .clock
        case "checkpoint": return .interrupted
        case "meeting": return .meeting
        case "playback": return .playback
        default: return s.seconds >= 7200 ? .longSession : (s.seconds < 2 ? .veryShort : nil)
        }
    }
}

public struct ReviewItem: Identifiable, Sendable {
    public let session: Session
    public let reason: ReviewReason
    public let reviewed: Bool
    public var id: String { session.id }
}

public struct ReviewList: Sendable {
    public let total: Int
    public let completed: Int
    public let visible: [ReviewItem]
    public init(_ items: [ReviewItem], reviewed: Bool, reason: ReviewReason?, app: String?, longestFirst: Bool) {
        total = items.count
        completed = items.lazy.filter(\.reviewed).count
        var matching = items.filter {
            $0.reviewed == reviewed && (reason == nil || $0.reason == reason)
                && (app == nil || $0.session.app == app)
        }
        if longestFirst { matching.sort { $0.session.seconds > $1.session.seconds } }
        visible = matching
    }
}

extension ReviewItem {
    public func toggled() -> ReviewItem { ReviewItem(session: session, reason: reason, reviewed: !reviewed) }
}

/// Policy only. A notification grant on its own never schedules database work.
public struct ReminderClock: Sendable {
    public struct Due: Equatable, Sendable {
        public let frequent: Bool
        public let periodic: Bool
        public let needsMenu: Bool
        public var any: Bool { frequent || periodic }
        public static let none = Self(frequent: false, periodic: false, needsMenu: false)
    }
    private var recent = Date.distantPast
    private var slow = Date.distantPast
    public init() {}

    public func due(
        at now: Date, allowed: Bool, personal: Bool, active: Bool,
        goals: Bool, breaks: Bool, category: Bool, coach: Bool, bedtime: Bool,
        weekly: Bool, costs: Bool
    ) -> Due {
        guard allowed else { return .none }
        let usesMenu = active && (breaks || (personal && (category || coach)))
        let frequent =
            (usesMenu || goals || (active && personal && bedtime))
            && (now < recent || now.timeIntervalSince(recent) >= 60)
        let periodic =
            (weekly || (personal && costs))
            && (now < slow || now.timeIntervalSince(slow) >= 3600)
        return Due(frequent: frequent, periodic: periodic, needsMenu: frequent && usesMenu)
    }

    public mutating func begin(_ due: Due, at now: Date) {
        if due.frequent { recent = now }
        if due.periodic { slow = now }
    }
}

/// Two snapshots are sufficient to normalize a measurement. No extra timer or history writes.
public struct ResourceSample: Sendable {
    public struct Snapshot: Sendable {
        let uptime, cpuSeconds: Double
        public let memory: Int64
        public let checks, scheduled: Int
        public let economy, lowPower, thermalPressure: Bool
        public let pluggedIn: Bool?
        public let charge: Double?
        let energyNanojoules: UInt64?
        let interrupts: UInt64?

        public init(
            uptime: Double, cpuSeconds: Double, memory: Int64, checks: Int, scheduled: Int,
            economy: Bool, lowPower: Bool, thermalPressure: Bool, pluggedIn: Bool?, charge: Double?,
            energyNanojoules: UInt64? = nil, interrupts: UInt64? = nil
        ) {
            self.uptime = uptime
            self.cpuSeconds = cpuSeconds
            self.memory = memory
            self.checks = checks
            self.scheduled = scheduled
            self.economy = economy
            self.lowPower = lowPower
            self.thermalPressure = thermalPressure
            self.pluggedIn = pluggedIn
            self.energyNanojoules = energyNanojoules
            self.interrupts = interrupts
            self.charge = charge.flatMap { (0...1).contains($0) ? $0 : nil }
        }
    }
    public let start, end: Snapshot
    public let queryMS: Double
    public var elapsed: Double { end.uptime - start.uptime }
    public var cpuPercent: Double { (end.cpuSeconds - start.cpuSeconds) * 100 / elapsed }
    public var checks: Int { end.checks - start.checks }
    public var scheduled: Int { end.scheduled - start.scheduled }
    public var other: Int { checks - scheduled }
    public var scheduledPerMinute: Double { Double(scheduled) * 60 / elapsed }
    /// Per-process counters can be unsupported or reset. Never interpret a flat energy counter as zero costs.
    public var processMilliwatts: Double? {
        guard let a = start.energyNanojoules, let b = end.energyNanojoules, b > a else { return nil }
        let average = Double(b - a) / 1_000_000 / elapsed
        return average.isFinite ? average : nil
    }
    public var interruptWakeups: UInt64? {
        guard let a = start.interrupts, let b = end.interrupts, b >= a else { return nil }
        return b - a
    }
    public var conditionsChanged: Bool {
        start.pluggedIn != end.pluggedIn || start.economy != end.economy
            || start.lowPower != end.lowPower || start.thermalPressure != end.thermalPressure
    }

    public init?(start: Snapshot, end: Snapshot, queryMS: Double) {
        guard start.uptime.isFinite, end.uptime.isFinite, end.uptime > start.uptime, start.uptime >= 0,
            start.cpuSeconds >= 0, end.cpuSeconds >= start.cpuSeconds, end.cpuSeconds.isFinite,
            start.checks >= 0, end.checks >= start.checks, start.scheduled >= 0, end.scheduled >= start.scheduled,
            end.scheduled - start.scheduled <= end.checks - start.checks, queryMS.isFinite, queryMS >= 0
        else { return nil }
        self.start = start
        self.end = end
        self.queryMS = queryMS
    }
}

/// A controller can be used outside the foreground game. Only accept a change
/// after that game took focus. No button identities or values enter the tracker.
public struct GamepadActivity: Sendable {
    public private(set) var foreground: String?
    private var began = Date.distantPast
    private var observed = Date.distantPast
    private var lastChange: Date?

    public init() {}

    public static func eligible(_ app: AppInfo?, mode: TrackingMode, enabled: @autoclosure () -> Bool) -> String? {
        guard mode == .personal, let app, !app.ignored, app.id != Confidential.id,
            app.category == "Games", enabled() else { return nil }
        return app.id
    }

    public mutating func sample(
        _ game: String?, at now: Date, idle: Double, changeAge: @autoclosure () -> Double?
    ) -> Double {
        defer { observed = now }
        guard let game, foreground == game, now >= observed else {
            foreground = game
            lastChange = nil
            began = now
            return idle
        }
        if let age = changeAge(), age.isFinite, age >= 0, age < now.timeIntervalSince(began) {
            lastChange = max(lastChange ?? began, now.addingTimeInterval(-age))
        }
        guard let lastChange else { return idle }
        return min(idle, now.timeIntervalSince(lastChange))
    }
}
