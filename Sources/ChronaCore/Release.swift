import CryptoKit
import Foundation

public struct Release: Decodable, Sendable {
    public struct Asset: Decodable, Sendable {
        let name: String
        let browser_download_url: String
        let digest: String?
        let size: Int
    }
    public let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]
    public var version: String { String(tag_name.dropFirst()) }
    public func newer(than installed: String) -> Bool {
        func parts(_ value: String) -> [Int]? {
            let strings = value.split(separator: ".", omittingEmptySubsequences: false)
            let values = strings.compactMap { Int($0) }
            guard values.count == 3, strings.count == 3, values.allSatisfy({ $0 >= 0 }),
                values.map(String.init).joined(separator: ".") == value
            else { return nil }
            return values
        }
        guard !draft, !prerelease, tag_name.first == "v", let old = parts(installed), let new = parts(version)
        else { return false }
        return old.lexicographicallyPrecedes(new)
    }
    private var archive: Asset? {
        let filename = "Chrona-" + version + ".zip"
        return assets.first {
            $0.name == filename && $0.size > 0 && $0.size <= 200_000_000 && $0.digest != nil
                && $0.browser_download_url == "https://github.com/thiagomiranda3/Chrona/releases/download/"
                    + tag_name + "/" + filename
        }
    }
    public var url: URL? {
        guard newer(than: "0.0.0"), let asset = archive else { return nil }
        return URL(string: asset.browser_download_url)
    }
    public func matches(_ bytes: Data) -> Bool {
        guard let asset = archive, asset.size == bytes.count else { return false }
        return asset.digest == "sha256:" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}
