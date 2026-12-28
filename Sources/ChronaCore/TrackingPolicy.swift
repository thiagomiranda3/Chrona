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
