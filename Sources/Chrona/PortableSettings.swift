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
