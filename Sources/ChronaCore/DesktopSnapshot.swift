import Foundation
import Security

/// Only this file is shared with the WidgetKit target. The widget cannot
/// query Chrona's database or request additional fields.
public struct DesktopSnapshot: Codable, Equatable, Sendable {
    public static let kind = "ChronaPersonalSummary"
    public let timestamp: Date
    public let recordedMinutes: Int
    public let focusMinutes: Int

    public init(timestamp: Date, recorded: Double, focus: Double) {
        self.timestamp = timestamp
        recordedMinutes = Int(min(93600, max(0, recorded)) / 60)
        focusMinutes = min(recordedMinutes, Int(min(93600, max(0, focus)) / 60))
    }

    public static var group: String? {
        guard let process = SecTaskCreateFromSelf(nil),
            let groups = SecTaskCopyValueForEntitlement(
                process, "com.apple.security.application-groups" as CFString, nil) as? [String]
        else { return nil }
        return groups.first { key in
            let team = key.prefix(10)
            return team.count == 10 && team.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) }
                && key == team + ".io.github.thiagomiranda3.Chrona.summary"
        }
    }

    public static func sharedFile() -> URL? {
        guard let group,
            let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        return folder.appending(path: "personal-today.json")
    }

    public func expiration(calendar cal: Calendar = .current) -> Date {
        let limit = timestamp.addingTimeInterval(1800)
        return min(limit, cal.dateInterval(of: .day, for: timestamp)?.end ?? limit)
    }

    public static func read(_ url: URL, now: Date = .now, calendar cal: Calendar = .current) -> Self? {
        guard let bytes = try? Data(contentsOf: url), bytes.count <= 1024,
            let value = try? JSONDecoder().decode(Self.self, from: bytes),
            value.timestamp <= now, now < value.expiration(calendar: cal),
            (0...1560).contains(value.recordedMinutes),
            (0...value.recordedMinutes).contains(value.focusMinutes)
        else { return nil }
        return value
    }

    public static func publish(_ value: Self?, to url: URL) throws {
        if let value {
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
        } else {
            do { try FileManager.default.removeItem(at: url) } catch let error as CocoaError
                where error.code == .fileNoSuchFile
            {}
        }
    }
}
