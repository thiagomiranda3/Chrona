import ChronaCore
import LocalAuthentication
import SwiftUI

struct PortableSettings: View {
    @ObservedObject var model: Monitor
    @State private var encrypted = true
    @State private var secret = ""
    @State private var confirmation = ""
    @State private var busy = false
    @State private var failure = ""
    @State private var plan = StorageRoute.Plan()
    @State private var show = false
    private var route: StorageRoute { StorageRoute(mode: model.mode) }

    private func refresh() {
        guard !model.preview else { return }
        model.attempt { plan = try route.read() }
    }
    private func schedule() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = l("Prepare migration", "Preparar migração")
        guard panel.runModal() == .OK, let folder = panel.url,
            !model.preview, !model.hub.locked, model.unlocked, model.enabled
        else { return }
        let key = encrypted ? secret : nil
        secret = ""
        confirmation = ""
        busy = true
        failure = ""
        let target = route
        Task {
            defer { busy = false }
            do {
                let (volume, image) = try await Task.detached(priority: .userInitiated) {
                    () throws -> (URL, URL?) in
                    guard let key else { return (folder, nil) }
                    let file = try EncryptedImage.create(in: folder, password: key)
                    return (try EncryptedImage.mount(file, password: key), file)
                }.value
                guard model.enabled, model.unlocked, !model.hub.locked else { return }
                try target.schedule(in: volume, image: image)
                refresh()
            } catch {
                failure = l(
                    "Could not prepare a new local volume. Check space, permissions and password.",
                    "Não foi possível preparar o volume local. Confira o espaço, as permissões e a senha.")
            }
        }
    }

    var body: some View {
        Section(l("Database location", "Local do banco de dados")) {
            LabeledContent(model.mode.title) {
                Button(
                    plan.current?.image != nil
                        ? l("Encrypted image", "Imagem criptografada")
                        : plan.current == nil
                            ? l("Application Support", "Pasta do aplicativo")
                            : l("Custom folder", "Pasta personalizada")
                ) {
                    NSWorkspace.shared.activateFileViewerSelecting([model.store.databaseFile])
                }.disabled(model.preview)
            }
            if let image = plan.current?.image {
                Text(image.path).textSelection(.enabled).font(.caption)
                hint(
                    l(
                        "Quit Chrona before ejecting. Unlock the image in Finder before starting again.",
                        "Encerre o Chrona antes de ejetar. Desbloqueie a imagem no Finder antes de iniciar novamente."
                    ))
            }
            if let pending = plan.pending {
                Label(l("Ready for next launch", "Pronto para a próxima abertura"), systemImage: "arrow.clockwise")
                Text((pending.image ?? pending.folder).path).textSelection(.enabled).font(.caption)
                hint(
                    l(
                        "Keep both locations mounted, quit and reopen Chrona. Cancel leaves the prepared folder or image in place.",
                        "Mantenha os dois locais montados, encerre e reabra o Chrona. Cancelar mantém a pasta ou imagem preparada."
                    ))
                Button(l("Cancel migration", "Cancelar migração")) {
                    model.attempt {
                        try route.cancel()
                        refresh()
                    }
                }
            } else {
                RecordsTransfer(model: model) { refresh() }.disabled(busy)
                DisclosureGroup(l("Move this mode…", "Mover este modo…"), isExpanded: $show) {
                    Picker(l("Destination", "Destino"), selection: $encrypted) {
                        Text(l("Encrypted image", "Imagem criptografada")).tag(true)
                        Text(l("Local folder", "Pasta local")).tag(false)
                    }.pickerStyle(.segmented)
                    if encrypted {
                        hint(
                            l(
                                "Creates a growing 16 GB APFS image using AES-256. Passwords are not stored. Eject the volume after quitting to lock it. Losing the password can make the new data inaccessible.",
                                "Cria uma imagem APFS expansível de 16 GB com AES-256. A senha não é salva. Ejete o volume após encerrar para bloqueá-lo. Perder a senha pode impedir o acesso aos novos dados."
                            ))
                        SecureField(
                            l("New password · 12+ characters", "Nova senha · 12 ou mais caracteres"), text: $secret
                        )
                        SecureField(l("Confirm password", "Confirmar senha"), text: $confirmation)
                    }
                    hint(
                        l(
                            "Use a local folder outside cloud sync. Next launch checks the new database and switches only after verification. MCP and API keys are revoked. Preferences and previous files stay where they were. A plain original remains unencrypted.",
                            "Use uma pasta local fora da sincronização em nuvem. Na próxima abertura, o banco só muda após verificação. MCP e chaves da API são revogados. Preferências e arquivos anteriores ficam onde estavam. Uma cópia original sem criptografia continua desprotegida."
                        ))
                    HStack {
                        Button(l("Choose destination…", "Escolher destino…")) { schedule() }
                            .disabled(
                                model.preview || busy
                                    || (encrypted
                                        && (secret.count < 12 || secret.utf8.count > 200 || confirmation != secret))
                            )
                        if busy { ProgressView().controlSize(.small) }
                    }
                    if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
                }
            }
            if plan.hasPrevious {
                Button(l("Reveal previous copy", "Mostrar cópia anterior")) {
                    NSWorkspace.shared.activateFileViewerSelecting([
                        plan.previous?.database ?? model.mode.location()
                    ])
                }
            }
        }.onAppear {
            refresh()
            #if DEBUG
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_MOVE"] == "1" { show = true }
            #endif
        }.onDisappear {
            secret = ""
            confirmation = ""
        }
    }
}

struct StorageRecovery: View {
    @ObservedObject var hub: ModeHub
    let mode: TrackingMode
    @Binding var selected: ModeChoice
    @State private var confirm = false
    var route: StorageRoute { StorageRoute(mode: mode) }
    var body: some View {
        if let plan = try? route.read() {
            HStack {
                if let file = plan.current?.image, file.isFileURL, file.pathExtension == "sparsebundle" {
                    Button(l("Unlock image…", "Desbloquear imagem…")) { NSWorkspace.shared.open(file) }
                }
                if let pending = plan.pending {
                    if let image = pending.image, image.isFileURL, image.pathExtension == "sparsebundle" {
                        Button(l("Unlock destination…", "Desbloquear destino…")) { NSWorkspace.shared.open(image) }
                    }
                    Button(l("Cancel migration", "Cancelar migração")) {
                        do {
                            try route.cancel()
                            hub.choose(selected)
                        } catch { hub.failure = error.localizedDescription }
                    }
                } else if plan.hasPrevious {
                    Button(l("Recover previous copy…", "Recuperar cópia anterior…")) { confirm = true }
                        .confirmationDialog(
                            l(
                                "Switch back to the previous database? Later records remain only in the other file. Access grants reset.",
                                "Voltar ao banco anterior? Registros posteriores ficam apenas no outro arquivo. As permissões de acesso serão redefinidas."
                            ), isPresented: $confirm, titleVisibility: .visible
                        ) {
                            Button(l("Recover", "Recuperar")) {
                                Task {
                                    do {
                                        let reason = l(
                                            "Recover a previous Chrona database",
                                            "Recuperar um banco anterior do Chrona")
                                        guard
                                            try await LAContext().evaluatePolicy(
                                                .deviceOwnerAuthentication, localizedReason: reason),
                                            !hub.locked, hub.monitors[mode] == nil
                                        else { return }
                                        try route.recover()
                                        hub.choose(selected)
                                    } catch { hub.failure = error.localizedDescription }
                                }
                            }
                        }
                }
            }
        }
    }
}

extension Monitor {
    func handleArrival() throws {
        guard try store.get("transferArrival", false) else { return }
        for job in StorageJob.allCases where storage.folder(job) != nil {
            do { try storage.disable(job) } catch { errorMessage = error.localizedDescription }
        }
        refreshSearch(clear: true)
        if widgetEnabled { setWidget(false) }
        defaults.removeObject(forKey: "domainPairing")
        resetBrowserTimer()
        if professional { clearTimerAutomations() }
        defaults.removeObject(forKey:"coachDaily")
        defaults.removeObject(forKey:"coachDelivery")
        defaults.removeObject(forKey: "coachCalendar")
        defaults.removeObject(forKey:"coachSnooze")
        retentionPolicy = RetentionPolicy()
        for key in [
            "shortcutTotals", "spokenTotals", "spokenFocus", "shortcutProjects", "notifications", "handoffClock", "web", "editor",
            "domainBridge", "reading", "detectMedia", "gamepadActivity", "devInsights", "macSignals", "focusLabels",
        ] {
            defaults.set(false, forKey: key)
        }
        if !professional {
            var dormant = smartReminders
            for i in dormant.indices { dormant[i].enabled = false }
            if dormant != smartReminders {
                try store.saveReminders(dormant, replacing: smartReminders)
                smartReminders = dormant
            }
            rules.shortcutEnabled = false
            defaults.set(try JSONEncoder().encode(rules), forKey: "personalRules")
        }
        defaults.set(Date.distantFuture, forKey: "pause")
        pausedUntil = .distantFuture
        try store.set("transferArrival", false)
    }
}

private struct RecordsTransfer: View {
    @ObservedObject var model: Monitor
    let refresh: () -> Void
    @State private var action = 1
    @State private var password = ""
    @State private var confirmation = ""
    @State private var preview: TransferDocument?
    @State private var saved: URL?
    @State private var status = ""
    @State private var busy = false
    @State private var expanded = false
    @State private var confirming = false

    private var allowed: Bool {
        model.enabled && model.unlocked && !model.preview && !model.hub.locked && !model.changingHistory
    }
    private func clear() {
        preview = nil
        password = ""
        confirmation = ""
        saved = nil
        status = ""
    }
    private func select() {
        let panel = NSOpenPanel()
        let reading = action == 2
        panel.canChooseDirectories = !reading
        panel.canChooseFiles = reading
        panel.allowsMultipleSelection = false
        panel.prompt = reading ? l("Inspect", "Conferir") : l("Save here", "Salvar aqui")
        let generation = model.hub.generation
        guard panel.runModal() == .OK, let url = panel.url, allowed, generation == model.hub.generation else {
            return
        }
        let secret = password
        let open = action == 0
        let database = model.store
        let mode = model.mode
        clear()
        busy = true
        Task {
            defer { busy = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    () throws -> (TransferDocument, URL?) in
                    if reading {
                        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                        guard info.isRegularFile == true, info.isSymbolicLink != true else {
                            throw HistoryError.invalid
                        }
                        let document = try TransferDocument.decode(Data(contentsOf: url), password: secret)
                        try mode.validate(document.archive)
                        return (document, nil)
                    }
                    let document = try database.document()
                    let suffix = open ? ".json" : ".chronamove"
                    let file = url.appending(
                        path: "Chrona-" + mode.rawValue + "-" + UUID().uuidString.prefix(8) + suffix)
                    try document.write(to: file, password: open ? nil : secret)
                    return (document, file)
                }.value
                guard generation == model.hub.generation, allowed else { return }
                (preview, saved) = result
            } catch {
                status = l(
                    "Verification failed. Check the file, mode, password or folder permissions.",
                    "Falha na verificação. Confira arquivo, modo, senha ou permissões da pasta.")
            }
        }
    }
    private func install(_ document: TransferDocument) {
        guard allowed, document.mode == model.mode else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    try StorageRoute(mode: document.mode).scheduleTransfer(document)
                }.value
                clear()
                refresh()
            } catch {
                status = l(
                    "Could not verify the new database. The active location has not changed.",
                    "Não foi possível verificar o novo banco. O local ativo foi mantido.")
            }
        }
    }
    @ViewBuilder private func result(_ document: TransferDocument) -> some View {
        Label(
            l("Verified", "Verificado") + " · " + document.mode.title + " · " + displayDate(document.created),
            systemImage: "checkmark.shield")
        LabeledContent(
            l("Apps · visits · reviewed", "Apps · visitas · revisões"),
            value:
                "\(document.archive.apps.count) · \(document.archive.sessions.count) · \(document.reviewed.count)")
        if let saved {
            Button(l("Show file in Finder", "Mostrar arquivo no Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([saved])
            }
        } else {
            hint(
                l(
                    "A separate database will be prepared on this volume. It becomes active next launch. Existing records remain in the previous database. Nothing is merged. Sharing and automatic cleanup reset. Review privacy rules before resuming capture.",
                    "Um banco separado será preparado neste volume e usado na próxima abertura. Os registros atuais ficarão no banco anterior, sem mesclar. Compartilhamento e limpeza automática serão desativados. Reveja a privacidade antes de retomar a coleta."
                ))
            Button(l("Prepare switch…", "Preparar troca…")) { confirming = true }
                .disabled(!allowed)
                .confirmationDialog(
                    l(
                        "Use the transferred history on next launch?",
                        "Usar o histórico transferido na próxima abertura?"), isPresented: $confirming,
                    titleVisibility: .visible
                ) {
                    Button(l("Prepare switch", "Preparar troca")) { install(document) }
                }
        }
        Button(l("Clear preview", "Fechar prévia")) { clear() }
    }
    var body: some View {
        DisclosureGroup(
            l("Export records or transfer to another Mac", "Exportar registros ou transferir para outro Mac"),
            isExpanded: $expanded
        ) {
            Picker(l("Action", "Ação"), selection: $action) {
                Text("JSON").tag(0)
                Text(l("Create copy", "Criar cópia")).tag(1)
                Text(l("Receive", "Receber")).tag(2)
            }.pickerStyle(.segmented).onChange(of: action) { clear() }
            if let preview {
                result(preview)
            } else {
                if action == 0 {
                    Label(
                        l(
                            "Unencrypted. Includes domains, context, private notes, sealed capsules, work details and financial data where present. Store privately.",
                            "Sem criptografia. Inclui domínios, contexto, notas privadas, cápsulas fechadas, dados de trabalho e financeiros quando disponíveis. Guarde em local privado."
                        ), systemImage: "lock.open"
                    )
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                } else {
                    hint(
                        action == 1
                            ? l(
                                "Encrypt this mode’s records, including sensitive notes or work data. Transfer the .chronamove file privately, then select Receive on the other Mac. No automatic upload.",
                                "Criptografe os registros deste modo, incluindo notas ou dados de trabalho sensíveis. Transfira o .chronamove de forma privada e use Receber no outro Mac. Sem envio automático."
                            )
                            : l(
                                "Choose a trusted .chronamove file for this mode and unlock it to review before switching.",
                                "Escolha um .chronamove confiável deste modo e desbloqueie para conferir antes da troca."
                            ))
                    SecureField(l("Password · 12+ characters", "Senha · 12 ou mais caracteres"), text: $password)
                    if action == 1 { SecureField(l("Confirm password", "Confirmar senha"), text: $confirmation) }
                }
                Button(
                    action == 2
                        ? l("Inspect file…", "Conferir arquivo…")
                        : l("Create verified file…", "Criar arquivo verificado…")
                ) { select() }
                .disabled(
                    !allowed || (action != 0 && password.count < 12) || (action == 1 && confirmation != password))
            }
            if !status.isEmpty { Text(status).foregroundStyle(Color.rose) }
            if busy { ProgressView().controlSize(.small) }
        }.disabled(busy).onDisappear { clear() }.onChange(of: expanded) { if !expanded { clear() } }
            .onAppear {
                #if DEBUG
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_MOVE"] == "2" {
                        expanded = true
                    }
                #endif
            }
    }
}
