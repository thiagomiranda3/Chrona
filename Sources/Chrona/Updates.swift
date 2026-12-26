import ChronaCore
import Security
import SwiftUI

enum Updater {
    struct Pending: Sendable {
        let folder: URL
        let version: String
        let team: String
        var app: URL { folder.appending(path: "Chrona.app") }
    }
    static var currentTeam: String? {
        var code: SecCode?
        var fixed: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
            SecCodeCopyStaticCode(code, [], &fixed) == errSecSuccess, let fixed,
            SecCodeCopySigningInformation(fixed, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
                == errSecSuccess,
            let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
            team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil
        else { return nil }
        return team
    }
    static func execute(_ binary: String, _ args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = args
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ProtectionError.untrusted }
    }
    static func validate(_ pending: Pending, online: Bool) throws {
        let file = pending.app
        guard try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
            let plist = try PropertyListSerialization.propertyList(
                from: Data(contentsOf: file.appending(path: "Contents/Info.plist")), format: nil)
                as? [String: Any],
            plist["CFBundleIdentifier"] as? String == ownID,
            plist["CFBundleShortVersionString"] as? String == pending.version
        else { throw ProtectionError.untrusted }
        let requirement =
            "=anchor apple generic and identifier \"" + ownID
            + "\" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \""
            + pending.team + "\""
        try execute(
            "/usr/bin/codesign",
            ["--verify", "--deep", "--strict", "--all-architectures", "-R", requirement]
                + (online ? ["--check-notarization"] : []) + [file.path])
        if online { try execute("/usr/sbin/spctl", ["--assess", "--type", "execute", file.path]) }
    }
    static func stage(_ release: Release, team: String) async throws -> Pending {
        guard let url = release.url, Bundle.main.bundleURL.pathExtension == "app" else {
            throw ProtectionError.untrusted
        }
        let (file, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url?.scheme == "https",
            try release.matches(Data(contentsOf: file, options: .mappedIfSafe))
        else { throw ProtectionError.untrusted }
        let folder = Bundle.main.bundleURL.deletingLastPathComponent().appending(
            path: ".chronaupdate-" + UUID().uuidString)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            try execute("/usr/bin/ditto", ["-x", "-k", file.path, folder.path])
            let pending = Pending(folder: folder, version: release.version, team: team)
            try validate(pending, online: true)
            return pending
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
    static func install(_ item: Pending) throws {
        guard currentTeam == item.team else { throw ProtectionError.untrusted }
        try validate(item, online: false)
        let current = Bundle.main.bundleURL
        guard renamex_np(current.path, item.app.path, UInt32(RENAME_SWAP)) == 0 else {
            throw ProtectionError.untrusted
        }
        // Preserve the previous bundle as a local rollback copy.
        let backup = URL.applicationSupportDirectory.appending(
            path: "Chrona/Previous-" + UUID().uuidString + ".app")
        if (try? FileManager.default.moveItem(at: item.app, to: backup)) != nil {
            try? FileManager.default.removeItem(at: item.folder)
        }
    }
}

@MainActor final class UpdateService: ObservableObject {
    static let shared = UpdateService()
    let preview = CommandLine.arguments.contains("--preview")
    let defaults = UserDefaults.standard
    var updateGeneration = 0
    var pendingUpdate: Updater.Pending?
    @Published var updateStatus = ""
    @Published var availableVersion = ""

    func resetUpdater() {
        updateGeneration &+= 1
        if let pendingUpdate { try? FileManager.default.removeItem(at: pendingUpdate.folder) }
        pendingUpdate = nil
        updateStatus = ""
        availableVersion = ""
        defaults.removeObject(forKey: "updateChecked")
        checkForUpdates()
    }
    func checkForUpdates() {
        guard defaults.bool(forKey: "updates"), !preview, pendingUpdate == nil,
            Date().timeIntervalSince(defaults.object(forKey: "updateChecked") as? Date ?? .distantPast) >= 86400
        else { return }
        let generation = updateGeneration
        defaults.set(Date(), forKey: "updateChecked")
        updateStatus = l("Checking…", "Consultando…")
        Task {
            do {
                let url = URL(string: "https://api.github.com/repos/thiagomiranda3/Chrona/releases/latest")!
                let (data, response) = try await URLSession.shared.data(from: url)
                guard generation == updateGeneration else { return }
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                    let installed = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
                else { throw ProtectionError.untrusted }
                let release = try JSONDecoder().decode(Release.self, from: data)
                guard release.newer(than: installed) else {
                    updateStatus = l("Up to date", "Atualizado")
                    return
                }
                availableVersion = release.tag_name
                updateStatus = l("Available · ", "Disponível · ") + availableVersion
                guard defaults.bool(forKey: "automaticUpdates"), let team = Updater.currentTeam else { return }
                let staged = try await Updater.stage(release, team: team)
                guard generation == updateGeneration, defaults.bool(forKey: "updates"),
                    defaults.bool(forKey: "automaticUpdates")
                else {
                    try? FileManager.default.removeItem(at: staged.folder)
                    return
                }
                pendingUpdate = staged
                updateStatus =
                    l("Verified for installation on quit · ", "Verificada para instalar ao sair · ")
                    + release.version
            } catch {
                if generation == updateGeneration {
                    updateStatus = l(
                        "Check or verification failed. Current app retained.",
                        "Falha na consulta ou verificação. App atual mantido.")
                }
            }
        }
    }
    func finishUpdate() {
        guard let pendingUpdate, !preview, defaults.bool(forKey: "updates"),
            defaults.bool(forKey: "automaticUpdates")
        else { return }
        do { try Updater.install(pendingUpdate) } catch {
            try? FileManager.default.removeItem(at: pendingUpdate.folder)
            defaults.removeObject(forKey: "updateChecked")
        }
    }
}
