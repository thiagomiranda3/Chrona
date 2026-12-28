import ChronaCore
import Security
import SwiftUI

enum StorageJob: String, CaseIterable {
    case backup, sync
    var label: String {
        self == .backup
            ? l("Daily encrypted backup", "Backup diário criptografado")
            : l("Sync between Macs", "Sincronização entre Macs")
    }
    var path: String { rawValue + ".folder" }
    var last: String { rawValue + ".last" }
    var interval: Double { self == .backup ? 86400 : 1800 }
    private func query(_ mode: TrackingMode) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: ownID + ".storage" + mode.namespace,
            kSecAttrAccount as String: rawValue, kSecAttrSynchronizable as String: false,
        ]
    }
    func removeSecret(_ mode: TrackingMode) throws {
        let code = SecItemDelete(query(mode) as CFDictionary)
        if code != errSecSuccess && code != errSecItemNotFound {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(code))
        }
    }
    func save(_ password: String, mode: TrackingMode) throws {
        var fields = query(mode)
        fields[kSecValueData as String] = Data(password.utf8)
        fields[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let code = SecItemAdd(fields as CFDictionary, nil)
        guard code == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(code)) }
    }
    func read(_ mode: TrackingMode) throws -> String {
        var fields = query(mode)
        fields[kSecReturnData as String] = true
        var result: CFTypeRef?
        let code = SecItemCopyMatching(fields as CFDictionary, &result)
        guard code == errSecSuccess, let bytes = result as? Data,
            let password = String(data: bytes, encoding: .utf8)
        else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(code)) }
        return password
    }
}

@MainActor final class StorageController: ObservableObject {
    @Published var summary: DeviceSummary?
    @Published var state: [StorageJob: String] = [:]
    @Published var busy = Set<StorageJob>()
    private var tasks: [StorageJob: Task<Void, Never>] = [:]
    private var due: [StorageJob: Date] = [:]
    private let preferences: UserDefaults
    private let mode: TrackingMode
    init(mode: TrackingMode, preferences: UserDefaults) {
        self.mode = mode
        self.preferences = preferences
    }
    func folder(_ job: StorageJob) -> URL? { preferences.url(forKey: job.path) }
    func last(_ job: StorageJob) -> Date? { preferences.object(forKey: job.last) as? Date }
    var device: UUID {
        if let id = UUID(uuidString: preferences.string(forKey: "deviceUUID") ?? "") { return id }
        let id = UUID()
        preferences.set(id.uuidString, forKey: "deviceUUID")
        return id
    }
    var cloud: Bool { preferences.bool(forKey: "sync.iCloud") }
    func configure(_ job: StorageJob, folder: URL, secret: String, db: Store, iCloud: Bool = false) throws {
        guard !busy.contains(job), self.folder(job) == nil else { throw HistoryError.invalid }
        if iCloud && !FileManager.default.isUbiquitousItem(at: folder) { throw CloudFolderError() }
        guard secret.count >= 12 else { throw ProtectionError.shortPassword }
        try job.removeSecret(mode)
        try job.save(secret, mode: mode)
        if job == .sync { preferences.set(iCloud, forKey: "sync.iCloud") }
        preferences.set(folder, forKey: job.path)
        run(job, db: db)
    }
    func disable(_ job: StorageJob) throws {
        tasks[job]?.cancel()
        preferences.removeObject(forKey: job.path)
        preferences.removeObject(forKey: job.last)
        due[job] = nil
        state[job] = nil
        if job == .sync {
            preferences.removeObject(forKey: "sync.iCloud")
            summary = nil
        }
        try job.removeSecret(mode)
    }
    func withdraw() {
        guard let url = folder(.sync), !busy.contains(.sync) else { return }
        let id = device
        let mode = self.mode
        busy.insert(.sync)
        let work = Task.detached(priority: .utility) {
            try PrivateSync.withdraw(folder: url, device: id, mode: mode, password: StorageJob.sync.read(mode))
        }
        tasks[.sync] = Task {
            defer {
                busy.remove(.sync)
                tasks[.sync] = nil
            }
            do {
                try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled else { return }
                try disable(.sync)
            } catch {
                guard !Task.isCancelled else { return }
                do { try disable(.sync) } catch {
                    state[.sync] = error.localizedDescription
                    return
                }
                state[.sync] = l(
                    "Sharing stopped. Check the folder to remove the encrypted copy.",
                    "Sincronização interrompida. Confira a pasta para remover a cópia criptografada.")
            }
        }
    }
    func suspend() {
        for task in tasks.values { task.cancel() }
        summary = nil
    }
    func tick(_ now: Date, db: Store) {
        for job in StorageJob.allCases where !busy.contains(job) && now >= due[job, default: .distantPast] {
            due[job] = now.addingTimeInterval(120)
            guard folder(job) != nil else { continue }
            let next = (last(job) ?? .distantPast).addingTimeInterval(job.interval)
            if next <= now { run(job, db: db) } else { due[job] = next }
        }
    }
    func run(_ job: StorageJob, db: Store) {
        guard let url = folder(job), !busy.contains(job) else { return }
        let id = device
        let requiresCloud = job == .sync && cloud
        busy.insert(job)
        state[job] = nil
        let work = Task.detached(priority: .utility) { () throws -> DeviceSummary? in
            if requiresCloud && !FileManager.default.isUbiquitousItem(at: url) { throw CloudFolderError() }
            let password = try job.read(db.mode)
            try Task.checkCancellation()
            if job == .backup {
                let file = url.appending(
                    path: "Chrona-" + db.mode.rawValue + "-"
                        + Date().formatted(.iso8601).replacingOccurrences(of: ":", with: "-") + "-"
                        + UUID().uuidString.prefix(6) + ".chrona")
                try Backup.writeVerified(db.history(), to: file, password: password)
                return nil
            }
            let now = Date()
            let interval = DateInterval(
                start: Calendar.current.date(byAdding: .day, value: -30, to: now)!, end: now)
            return try PrivateSync.share(
                db.history(interval), folder: url, device: id, password: password, range: interval)
        }
        tasks[job] = Task {
            defer {
                tasks[job] = nil
                busy.remove(job)
            }
            do {
                let result = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled, self.folder(job) == url else { return }
                if let result { summary = result }
                try db.audit(job == .sync ? .sync : .backup)
                preferences.set(Date(), forKey: job.last)
                due[job] = Date().addingTimeInterval(job.interval)
            } catch {
                guard !Task.isCancelled else { return }
                switch error {
                case SyncIssue.downloading:
                    state[job] = l(
                        "Waiting for iCloud Drive. Retry after download.",
                        "Aguardando o iCloud Drive. Tente após o download.")
                case SyncIssue.conflictingVersion:
                    state[job] = l(
                        "Resolve the conflicting file in Finder before retrying.",
                        "Resolva o conflito no Finder antes de tentar de novo.")
                case SyncIssue.unverified:
                    state[job] = l(
                        "Cannot verify this Mac’s copy. Check the password or choose a new folder.",
                        "Não foi possível verificar a cópia deste Mac. Confira a senha ou escolha outra pasta.")
                default: state[job] = error.localizedDescription
                }
                due[job] = Date().addingTimeInterval(1800)
            }
        }
    }
}
struct CloudFolderError: LocalizedError {
    var errorDescription: String? {
        l(
            "Choose a downloaded folder inside iCloud Drive in Finder.",
            "Escolha uma pasta baixada do iCloud Drive no Finder.")
    }
}
struct JobView: View {
    let job: StorageJob
    @ObservedObject var model: Monitor
    @ObservedObject var controller: StorageController
    @State private var password = ""
    @State private var confirmation = ""
    @State private var iCloud = false
    @State private var removing = false
    var body: some View {
        Section(job.label) {
            if job == .sync {
                Text(
                    l(
                        "Choose the same shared folder and password on each Mac. Every 30 minutes, sync 30 days of app names, IDs and times. No projects or domains. Disabling leaves existing files in the folder.",
                        "Selecione a mesma pasta compartilhada e senha em cada Mac. A cada 30 minutos sincroniza 30 dias de nomes, IDs e horários dos apps. Projetos e domínios ficam de fora. Desativar mantém os arquivos existentes na pasta."
                    )
                ).font(.caption)
            } else {
                Text(
                    l(
                        "One encrypted copy of active history every 24 hours while tracking. Keep your password for Restore in Data. Older files remain until you remove them.",
                        "Uma cópia criptografada do histórico ativo a cada 24 horas durante o monitoramento. Guarde a senha para restaurar em Dados. As cópias anteriores permanecem até você removê-las."
                    )
                ).font(.caption)
            }
            if let folder = controller.folder(job) {
                HStack {
                    Button(folder.lastPathComponent) { NSWorkspace.shared.open(folder) }
                    Spacer()
                    if controller.busy.contains(job) { ProgressView().controlSize(.small) }
                    Button(l("Run now", "Executar agora")) { controller.run(job, db: model.store) }.disabled(
                        controller.busy.contains(job))
                    Button(l("Disable", "Desativar")) { model.attempt { try controller.disable(job) } }
                }
                if job == .sync {
                    if controller.cloud { Label("iCloud Drive", systemImage: "icloud") }
                    Button(
                        l("Disable and delete this Mac’s copy…", "Desativar e apagar a cópia deste Mac…"),
                        role: .destructive
                    ) {
                        removing = true
                    }.disabled(controller.busy.contains(job))
                        .confirmationDialog(
                            l(
                                "Remove this mode’s encrypted file from the shared folder? Other Macs keep their own files.",
                                "Excluir o arquivo criptografado deste modo da pasta compartilhada? Os outros Macs mantêm seus arquivos."
                            ), isPresented: $removing, titleVisibility: .visible
                        ) {
                            Button(l("Disable and delete", "Desativar e apagar"), role: .destructive) {
                                controller.withdraw()
                            }
                        }
                }
                if let date = controller.last(job) {
                    LabeledContent(l("Last success", "Último sucesso"), value: date.formatted())
                }
            } else {
                if job == .sync {
                    Picker(l("Location", "Local"), selection: $iCloud) {
                        Text(l("Shared folder", "Pasta compartilhada")).tag(false)
                        Text("iCloud Drive").tag(true)
                    }.pickerStyle(.segmented)
                    if iCloud {
                        Text(
                            l(
                                "Choose a private iCloud Drive folder in Finder and keep it downloaded. Conflicts pause updates until resolved. Apple handles transfers.",
                                "Escolha uma pasta privada no iCloud Drive pelo Finder e mantenha o download. Conflitos suspendem atualizações até a resolução. A Apple faz a transferência."
                            )
                        ).font(.caption)
                    }
                }
                SecureField(l("Password · 12+ characters", "Senha · 12 ou mais caracteres"), text: $password)
                SecureField(l("Confirm password", "Confirmar senha"), text: $confirmation)
                Button(
                    l("Choose folder and save password in Keychain…", "Escolher pasta e salvar senha nas Chaves…")
                ) {
                    let panel = NSOpenPanel()
                    if iCloud {
                        panel.message = l("Select a folder in iCloud Drive", "Selecione uma pasta no iCloud Drive")
                    }
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    model.attempt {
                        try controller.configure(
                            job, folder: url, secret: password, db: model.store, iCloud: iCloud)
                    }
                    password = ""
                    confirmation = ""
                }.disabled(password.count < 12 || password != confirmation || controller.busy.contains(job))
            }
            if let problem = controller.state[job] { Text(problem).foregroundStyle(.red) }
            if job == .sync, let data = controller.summary {
                LabeledContent(l("30 days · all Macs", "30 dias · todos os Macs"), value: data.total.elapsed)
                LabeledContent(
                    l("Simultaneous time removed", "Tempo simultâneo descontado"), value: data.overlap.elapsed)
                Text(
                    l(
                        "Local activity takes priority. Other devices are read-only and stay outside MCP.",
                        "Atividade local tem prioridade. Outros dispositivos são somente leitura e ficam fora do MCP."
                    )
                ).font(.caption)
                ForEach(data.devices) { d in
                    LabeledContent(
                        (d.id == controller.device.uuidString
                            ? l("This Mac", "Este Mac") : "Mac " + d.id.prefix(6)) + " · " + d.updated.formatted(),
                        value: d.total.elapsed)
                }
                if data.unreadable > 0 {
                    Text(
                        l(
                            "Skipped files (check downloads, passwords or conflicts) · ",
                            "Arquivos ignorados (verifique downloads, senhas ou conflitos) · ")
                            + String(data.unreadable)
                    )
                    .foregroundStyle(.orange)
                }
                ForEach(ranking(data.top).prefix(8), id: \.key) { row in
                    HStack {
                        Text(data.names[row.key] ?? row.key).lineLimit(1)
                        Spacer()
                        Track(ratio: row.value / max(data.total, 1), color: .sea).frame(width: 110)
                        Text(row.value.elapsed).monospacedDigit()
                    }
                }
            }
        }.disabled(model.preview)
    }
}
struct VaultView: View {
    @ObservedObject var model: Monitor
    @State private var password = ""
    @State private var repeatPassword = ""
    @State private var selectedApp = ""
    @State private var cutoff = Calendar.current.startOfDay(for: Date())
    @State private var busy = false
    @State private var moving = false
    @State private var importing = false
    @State private var inspected: URL?
    @State private var preview: Report?
    @State private var notice = ""
    enum Operation { case seal, inspect, restore }
    func run(_ operation: Operation, _ file: URL) {
        let secret = password
        let db = model.store
        let date = Calendar.current.startOfDay(for: cutoff)
        let app = selectedApp.isEmpty ? nil : selectedApp
        let active = model.active?.id
        password = ""
        repeatPassword = ""
        preview = nil
        inspected = nil
        notice = ""
        busy = true
        Task {
            defer { busy = false }
            do {
                let result = try await Task.detached(priority: .utility) { () throws -> (Int, Report?) in
                    switch operation {
                    case .seal:
                        return (
                            try db.seal(before: date, to: file, password: secret, excluding: active, app: app), nil
                        )
                    case .inspect:
                        let archive = try Backup.openEncrypted(file, password: secret)
                        try db.mode.validate(archive)
                        return (0, Report(archive))
                    case .restore: return (try db.unseal(file, password: secret), nil)
                    }
                }.value
                if let report = result.1 {
                    preview = report
                    inspected = file
                } else {
                    notice = l("Sessions moved · ", "Sessões movidas · ") + String(result.0)
                    model.revision += 1
                    model.refreshToday()
                    if operation == .seal { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }
            } catch { notice = error.localizedDescription }
        }
    }
    var body: some View {
        Section("Privacy Vault") {
            Text(
                l(
                    "Move completed sessions into a separate encrypted file. Keep a safe copy and remember the password. Active history, app rules and existing backups remain separate.",
                    "Mova sessões concluídas para um arquivo criptografado separado. Guarde uma cópia e lembre a senha. Histórico ativo, regras de apps e backups existentes ficam separados."
                )
            ).font(.caption)
            SecureField(l("Vault password", "Senha do cofre"), text: $password)
            if let report = preview {
                LabeledContent(
                    l("Locked archive · sessions", "Arquivo protegido · sessões"),
                    value: String(report.sessions.count))
                LabeledContent(l("Duration", "Duração"), value: report.total.elapsed)
                HStack {
                    Button(l("Lock", "Bloquear")) {
                        preview = nil
                        inspected = nil
                        password = ""
                    }
                    Button(l("Restore missing sessions…", "Restaurar sessões ausentes…")) { importing = true }
                        .disabled(password.isEmpty)
                }
                Text(
                    l(
                        "Reenter the password to restore. Overlaps cancel the entire import.",
                        "Digite a senha novamente para restaurar. Sobreposições cancelam a importação inteira.")
                ).font(.caption)
            } else {
                Button(l("Inspect encrypted file…", "Inspecionar arquivo criptografado…")) {
                    let panel = NSOpenPanel()
                    if panel.runModal() == .OK, let file = panel.url { run(.inspect, file) }
                }.disabled(password.isEmpty)
                Picker(l("Protect", "Proteger"), selection: $selectedApp) {
                    Text(l("All apps", "Todos os apps")).tag("")
                    ForEach(model.apps.values.sorted { $0.name < $1.name }) { app in Text(app.name).tag(app.id) }
                }
                DatePicker(
                    l("Seal sessions ending before", "Proteger sessões encerradas antes de"), selection: $cutoff,
                    in: ...Date(), displayedComponents: .date)
                SecureField(l("Repeat password to seal", "Repita a senha para proteger"), text: $repeatPassword)
                Button(l("Move to vault…", "Mover para o cofre…")) { moving = true }.disabled(
                    password.count < 12 || password != repeatPassword)
                Text(
                    l(
                        "Use at least 12 characters. The vault password is never saved.",
                        "Use 12 ou mais caracteres. A senha do cofre nunca é salva.")
                ).font(.caption)
            }
            if busy { ProgressView().controlSize(.small) }
            if !notice.isEmpty { Text(notice) }
        }.disabled(busy || model.preview)
            .confirmationDialog(
                l(
                    "Remove these sessions from active history after verifying the file?",
                    "Remover essas sessões do histórico ativo após verificar o arquivo?"), isPresented: $moving,
                titleVisibility: .visible
            ) {
                Button(l("Choose vault destination…", "Escolher destino do cofre…"), role: .destructive) {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let folder = panel.url {
                        run(.seal, folder.appending(path: "Chrona-" + UUID().uuidString + ".chronavault"))
                    }
                }
            }
            .confirmationDialog(
                l(
                    "Add sessions back to unencrypted history?",
                    "Devolver as sessões ao histórico sem criptografia?"), isPresented: $importing,
                titleVisibility: .visible
            ) {
                Button(l("Restore", "Restaurar")) { if let file = inspected { run(.restore, file) } }
            }
    }
}
