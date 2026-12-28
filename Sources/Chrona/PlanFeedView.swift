import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

extension Monitor {
    func changePlanFeed(_ grant: PlanFeed, remove: Bool = false) throws {
        guard enabled, professional, unlocked, !preview, !hub.locked, !changingHistory,
            remove || grant.device == storage.device
        else { throw HistoryError.disabled }
        feedJob?.cancel()
        try store.configureFeed(grant, remove: remove)
        planFeed = try store.planFeed()
        feedStamp = nil
        nextFeedCheck = .distantPast
        feedStatus = ""
    }

    var feedAvailable: Bool {
        professional && !preview && canRegister && !hub.locked && !changingHistory
            && (!needsAuth || unlocked) && planFeed?.device == storage.device
    }

    func checkPlanFeed(_ now: Date, manual: Bool = false) {
        guard manual || now >= nextFeedCheck, feedJob == nil, let grant = planFeed, feedAvailable,
            manual ? unlocked : active != nil && active?.app != Confidential.id
        else { return }
        nextFeedCheck = now.addingTimeInterval(300)
        let device = storage.device
        let stamp = feedStamp
        let job = Task.detached(priority: .utility) {
            try grant.read(device: device, ignoring: stamp)
        }
        feedJob = job
        Task {
            defer { feedJob = nil }
            let result = await job.result
            guard !job.isCancelled, planFeed?.id == grant.id, feedAvailable,
                manual ? unlocked : active != nil && active?.app != Confidential.id
            else { return }
            do {
                if let update = try result.get() {
                    let added = try store.applyFeed(update, device: device, at: now)
                    feedStamp = update.stamp
                    planFeed = try store.planFeed()
                    if added > 0 {
                        if grant.source.importsProjects { projects = try store.get("projects", []) }
                        revision += 1
                    }
                }
                feedStatus = l("Checked at ", "Verificado às ") + now.formatted(date: .omitted, time: .shortened)
            } catch PlanImport.Issue.large {
                feedStatus = l(
                    "Limit reached. Check the file or import manually.",
                    "Limite atingido. Confira o arquivo ou importe manualmente.")
            } catch {
                feedStatus = l(
                    "Check the file, format and destination project.",
                    "Confira o arquivo, o formato e o projeto de destino.")
            }
        }
    }
}

struct PlanFeedView: View {
    @ObservedObject var model: Monitor
    let source: PlanImport.Source
    @State private var setup = false
    @State private var error = ""
    var body: some View {
        Divider()
        if let feed = model.planFeed {
            VStack(alignment: .leading, spacing: 6) {
                Label(
                    l("Automatic import", "Importação automática") + " · " + feed.source.name,
                    systemImage: "arrow.triangle.2.circlepath"
                )
                .font(.headline)
                Text(verbatim: feed.folder.path + "/" + feed.filename).lineLimit(1).truncationMode(.middle)
                    .textSelection(.enabled)
                if !feed.source.importsProjects {
                    hint(
                        (feed.project.isEmpty ? l("No project", "Sem projeto") : feed.project)
                            + " · \(feed.minutes) min")
                }
                HStack {
                    Text(l("Added", "Adicionados") + " · \(feed.imported)")
                    Spacer()
                    Button(l("Check now", "Verificar agora")) { model.checkPlanFeed(.now, manual: true) }
                        .disabled(!model.feedAvailable || model.feedJob != nil)
                    Button(l("Revoke", "Revogar"), role: .destructive) {
                        do { try model.changePlanFeed(feed, remove: true) } catch {
                            self.error = workMessage(error)
                        }
                    }
                }
                if feed.device != model.storage.device {
                    hint(l("Inactive on this Mac.", "Inativa neste Mac."))
                } else if !model.feedStatus.isEmpty {
                    hint(model.feedStatus)
                }
            }
        } else {
            Button {
                setup = true
            } label: {
                Label(
                    l("Import new items automatically…", "Importar novos itens automaticamente…"),
                    systemImage: "arrow.triangle.2.circlepath")
            }.sheet(isPresented: $setup) { FeedSetup(model: model, source: source) }
                #if DEBUG
                    .onAppear {
                        if model.preview && ProcessInfo.processInfo.environment["CHRONA_FEED"] != nil {
                            setup = true
                        }
                    }
                #endif
        }
        if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
    }
}

private struct FeedSetup: View {
    @ObservedObject var model: Monitor
    let source: PlanImport.Source
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var project = ""
    @State private var minutes = 30
    @State private var baselineJob: Task<PlanFeed, Error>?
    private var reading: Bool { baselineJob != nil }
    @State private var error = ""
    @State private var accepted = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(l("Automatic import", "Importação automática"), systemImage: "arrow.triangle.2.circlepath")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(source.name).font(.headline)
            Text(
                l(
                    "Chrona checks one local JSON file every five minutes during active work. Existing items are skipped. Up to 50 new IDs per check and 5,000 in total.",
                    "O Chrona verifica um arquivo JSON local a cada cinco minutos de trabalho ativo. Ignora os itens atuais. Aceita até 50 novos IDs por vez e 5.000 no total."
                ))
            HStack {
                Button(l("Choose JSON…", "Escolher JSON…")) {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.json]
                    panel.resolvesAliases = false
                    if panel.runModal() == .OK {
                        file = panel.url
                        accepted = false
                        error = ""
                    }
                }.disabled(model.preview)
                Text(verbatim: file?.path ?? l("No file selected", "Nenhum arquivo selecionado"))
                    .lineLimit(1).truncationMode(.middle).help(file?.path ?? "")
            }
            if source.importsProjects {
                hint(
                    l(
                        "New projects start with no client and zero rate.",
                        "Novos projetos começam sem cliente e com tarifa zero."))
            } else {
                Picker(l("Destination project", "Projeto de destino"), selection: $project) {
                    Text(l("No project", "Sem projeto")).tag("")
                    ForEach(model.projects) { Text($0.id).tag($0.id) }
                }
                Stepper(l("Default", "Padrão") + " · \(minutes) min", value: $minutes, in: 5...600, step: 5)
                hint(
                    l(
                        "Missing dates default to the day of import. No time or charges are recorded.",
                        "Sem data, vale o dia da importação. Nenhum tempo ou cobrança será registrado."))
            }
            Toggle(
                l(
                    "I allow apps that can replace this file to add items to Professional.",
                    "Autorizo os apps que podem substituir esse arquivo a adicionar itens ao modo Profissional."),
                isOn: $accepted)
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            Divider()
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if reading { ProgressView().controlSize(.small) }
                Button(l("Enable import", "Ativar importação"), action: enable)
                    .disabled(!accepted || file == nil || model.preview).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 510).fixedSize(horizontal: false, vertical: true)
            .disabled(reading).interactiveDismissDisabled(reading)
            .onDisappear { baselineJob?.cancel() }
    }
    private func enable() {
        guard let file, accepted, !reading, !model.preview else { return }
        let device = model.storage.device
        let job = Task.detached(priority: .utility) { [source, project, minutes] in
            try PlanFeed(file: file, source: source, project: project, minutes: minutes, device: device)
        }
        baselineJob = job
        Task {
            defer { baselineJob = nil }
            do {
                let feed = try await job.value
                guard !job.isCancelled else { return }
                try model.changePlanFeed(feed)
                dismiss()
            } catch {
                self.error = l(
                    "Check the local file and source format.", "Confira o arquivo local e o formato de origem.")
            }
        }
    }
}
