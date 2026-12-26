import CryptoKit
import Foundation

public struct DomainSignal: Codable, Sendable {
    public let app: String
    public let host: String
    public let timestamp: Double
    public static let browsers = ["com.apple.Safari", "org.mozilla.firefox"]
    public static func newKey() -> String {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0).base64EncodedString() }
    }
    public static func read(_ packet: String, key: String, now: Date, after: Double, front: String) throws -> Self
    {
        guard packet.utf8.count < 1024, let data = Data(base64Encoded: packet), let raw = Data(base64Encoded: key),
            raw.count == 32
        else { throw HistoryError.invalid }
        let json = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: SymmetricKey(data: raw))
        let item = try JSONDecoder().decode(Self.self, from: json)
        let age = now.timeIntervalSince1970 - item.timestamp / 1000
        guard browsers.contains(front), item.app == front, age >= -1, age <= 5, item.timestamp > after,
            item.host.utf8.count <= 253,
            item.host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }
            )
        else { throw HistoryError.invalid }
        return item
    }
    public func value(at now: Date, exclusions: String) -> String {
        let age = now.timeIntervalSince1970 - timestamp / 1000
        guard age >= -1, age < 14, !host.isEmpty else { return "" }
        return ContextPolicy.host(of: "https://" + host, exclusions: exclusions)
    }
}
