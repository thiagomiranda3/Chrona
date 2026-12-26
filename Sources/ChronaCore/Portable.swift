import Foundation

/// Aggregates only. Intentionally separate from Archive, which carries app and project identities.
public struct Portable: Codable, Sendable, Equatable {
    public struct Day: Codable, Identifiable, Sendable, Equatable {
        public let id: String
        public let seconds: Int
        public init(_ id: String, _ seconds: Int) {
            self.id = id
            self.seconds = seconds
        }
    }
    public let version: Int
    public let mode: String
    public let generated: Date
    public let days: [Day]
    public let focus: Int
    public let switches: Int
    public var total: Int { days.reduce(0) { $0 + $1.seconds } }
    public init(mode: String, generated: Date, days: [Day], focus: Int, switches: Int) {
        version = 1
        self.mode = mode
        self.generated = generated
        self.days = days
        self.focus = focus
        self.switches = switches
    }
    public static func read(_ data: Data) throws -> Self {
        guard data.count <= 2_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let value = try JSONDecoder().decode(Self.self, from: data)
        guard value.version == 1, ["personal", "professional"].contains(value.mode), value.days.count <= 20000,
            value.days.allSatisfy({
                (0...172800).contains($0.seconds) && $0.id.count == 10
                    && $0.id.allSatisfy { $0.isNumber || $0 == "-" }
            }),
            Set(value.days.map(\.id)).count == value.days.count, value.switches >= 0,
            value.switches < 1_000_000_000, value.focus >= 0,
            value.focus <= value.total + value.days.count + value.switches + 1
        else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }
}

public struct TimerHandoff: Sendable {
    public static let activity = "io.github.thiagomiranda3.Chrona.focus"
    public let mode: String
    public let until: Date
    public let rest: Bool
    public init?(payload: [AnyHashable: Any]?, now: Date = .now) {
        guard let mode = payload?["mode"] as? String, ["personal", "professional"].contains(mode),
            let end = payload?["end"] as? Date, let rest = payload?["rest"] as? Bool,
            end > now, end.timeIntervalSince(now) <= 14400
        else { return nil }
        self.mode = mode
        until = end
        self.rest = rest
    }
}
