import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

extension PlanImport.Source {
    var name: String {
        switch self {
        case .notion: "Notion"
        case .asana: "Asana"
        case .clickup: "ClickUp"
        case .github: "GitHub Issues"
        case .linear: l("Linear issues", "Tarefas do Linear")
        case .linearProjects: l("Linear projects", "Projetos do Linear")
        case .todoist: l("Todoist tasks", "Tarefas do Todoist")
        case .projects: l("Todoist projects", "Projetos do Todoist")
        case .tasks: l("Other apps", "Outros apps")
        }
    }
}

struct PlanImportView: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    @Environment(\.dismiss) private var dismiss
    @State private var source = PlanImport.Source.notion
    @State private var batch: PlanImport?
    @State private var selected = Set<String>()
    @State private var message = ""
    @State private var reading = false
    @State private var connecting = false
    @State private var project = ""
    @State private var overrides = [String: String]()
    @State private var useNames = false
    @State private var date = Date()
    @State private var minutes = 30

    private var allowed: Bool {
        model.professional && model.enabled && model.unlocked && !model.changingHistory && !model.hub.locked
            && !model.preview
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(l("Import into planning", "Importar para o planejamento"), systemImage: "tray.and.arrow.down")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            HStack {
                if let batch {
                    Text(l("Source", "Origem") + " · " + batch.source.name).font(.headline)
                    Spacer()
                    Button(l("Change source", "Trocar origem"), action: clear).disabled(reading)
                } else {
                    Picker(l("Source", "Origem"), selection: $source) {
                        ForEach(PlanImport.Source.allCases, id: \.self) { item in Text(item.name).tag(item) }
                    }.disabled(reading).onChange(of: source) { clear() }
                }
                Button(l("Choose JSON…", "Escolher JSON…"), action: choose).disabled(!allowed || reading)
                if source != .tasks && batch == nil {
                    Button(l("Connect once…", "Conectar uma vez…")) { connecting = true }
                        .disabled(!allowed || reading)
                }
            }
            if let batch {
                review(batch)
            } else {
                hint(
                    l(
                        "Choose a local JSON file with one page of API results, up to 2 MB and 500 rows. Reading a file is offline.",
                        "Escolha um arquivo JSON com uma página de resultados da API, até 2 MB e 500 itens. A leitura de arquivos é local."
                    ))
                if source == .tasks {
                    Text(verbatim: #"{"results":[{"id":"123","title":"Review","day":"2027-01-25","minutes":30}]}"#)
                        .textSelection(.enabled).font(.caption.monospaced())
                }
                PlanFeedView(model: model, source: source).disabled(reading)
            }
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            Divider()
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if reading { ProgressView().controlSize(.small) }
                Button(l("Import selected", "Importar seleção") + " · \(selected.count)", action: save)
                    .disabled(!allowed || reading || selected.isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 608).fixedSize(horizontal: false, vertical: true)
        .background(Color.surface)
        .sheet(isPresented: $connecting) {
            PlanConnectionView(model: model, source: source) { incoming in
                guard allowed, incoming.source == source else { return }
                clear()
                batch = incoming
            }
        }
        #if DEBUG
            .onAppear {
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_DESTINATIONS"] == "1" {
                    source = .tasks
                    Task { @MainActor in
                        await Task.yield()
                        let json = """
                            {"results":[{"id":"a","title":"Test rendering on the narrowest possible dashboard","projectName":"atlas"},
                              {"id":"b","title":"Notes","projectName":"Aurora"},
                              {"id":"c","title":"Review","projectName":"Unknown"}]}
                            """
                        batch = try? PlanImport(data: Data(json.utf8), source: .tasks)
                        selected = Set(batch?.items.map(\.id) ?? [])
                        useNames = true
                    }
                } else if model.preview, let provider = ProcessInfo.processInfo.environment["CHRONA_CONNECT"] {
                    source = PlanImport.Source(rawValue: provider) ?? .notion
                    connecting = true
                } else if model.preview, ProcessInfo.processInfo.environment["CHRONA_FEED"] == nil,
                    ProcessInfo.processInfo.environment["CHRONA_PLANNER"] == "intake"
                {
                    let json = """
                        {"results":[{"object":"page","id":"a","properties":{"Name":{"type":"title","title":[{"plain_text":"Orbit Studio"}]}}},
                          {"object":"page","id":"b","properties":{"Name":{"type":"title","title":[{"plain_text":"Chrona Desktop"}]}}},
                          {"object":"page","id":"c","archived":true}]}
                        """
                    batch = try? PlanImport(data: Data(json.utf8), source: .notion)
                    if let first = batch?.items.first { selected = [first.id] }
                }
            }
        #endif
    }

    @ViewBuilder private func review(_ batch: PlanImport) -> some View {
        let items = batch.available(book: book, projects: model.projects)
        let matches = batch.matchingProjects(in: model.projects)
        let canRoute = !source.importsProjects && !model.projects.isEmpty && (items.count > 1 || !matches.isEmpty)
        if source.importsProjects {
            hint(
                l(
                    "New projects start without a client and with a zero rate. Existing names are skipped.",
                    "Novos projetos começam sem cliente e com tarifa zero. Nomes existentes ficam de fora."))
        } else {
            Picker(
                canRoute ? l("Default project", "Projeto padrão") : l("Destination project", "Projeto de destino"),
                selection: $project
            ) {
                Text(l("No project", "Sem projeto")).tag("")
                ForEach(model.projects) { Text($0.id).tag($0.id) }
            }
            if canRoute && items.contains(where: { matches[$0.id] != nil }) {
                Toggle(l("Match unique project names", "Associar nomes de projeto únicos"), isOn: $useNames)
            }
            HStack {
                DatePicker(l("If undated", "Se não houver prazo"), selection: $date, displayedComponents: .date)
                    .environment(\.locale, uiLocale)
                Spacer()
                Stepper(l("Default", "Padrão") + " · \(minutes) min", value: $minutes, in: 5...600, step: 5)
                    .fixedSize()
            }
        }
        HStack {
            let skipped = batch.skipped + batch.items.count - items.count
            Text("\(items.count) " + l("available", items.count == 1 ? "disponível" : "disponíveis")).font(
                .headline)
            hint("· \(skipped) " + l("skipped", skipped == 1 ? "ignorado" : "ignorados"))
            Spacer()
            Button(l("Select all", "Selecionar tudo")) { selected = Set(items.map(\.id)) }.disabled(items.isEmpty)
            Button(l("Clear", "Limpar")) { selected.removeAll() }.disabled(selected.isEmpty)
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(items) { item in
                    HStack {
                        Toggle(
                            isOn: Binding(
                                get: { selected.contains(item.id) },
                                set: {
                                    if $0 { selected.insert(item.id) } else { selected.remove(item.id) }
                                })
                        ) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: item.title).fixedSize(horizontal: false, vertical: true)
                                if let name = item.sourceProject {
                                    Text(l("Source", "Origem") + " · " + name).font(.caption).foregroundStyle(
                                        Color.quiet
                                    ).lineLimit(1)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if canRoute {
                            destination(item, matched: useNames ? matches[item.id] : nil)
                        }
                        if !source.importsProjects {
                            Text(
                                (item.due ?? date).formatted(
                                    .dateTime.day(.twoDigits).month(.twoDigits).year().locale(uiLocale))
                            )
                            .lineLimit(1).frame(width: 91, alignment: .trailing)
                            Text("\(item.minutes ?? minutes) min").monospacedDigit().frame(
                                minWidth: 55, alignment: .trailing)
                        }
                    }
                }
            }.padding(10)
        }.frame(height: 168).background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        if batch.more {
            hint(
                l(
                    "There may be more results. Import any remaining pages as JSON.",
                    "Pode haver mais resultados. Importe as páginas restantes em JSON."))
        }
        hint(
            l(
                "Adds new items only. No timers start and no hours are logged.",
                "Adiciona apenas itens novos, sem iniciar cronômetros nem registrar horas."))
    }

    private func destination(_ item: PlanImport.Item, matched: String?) -> some View {
        let automatic = matched ?? project
        let label = automatic.isEmpty ? l("No project", "Sem projeto") : automatic
        let description = matched == nil ? l("Default", "Padrão") : l("Match", "Sugestão")
        return Picker(
            l("Project for ", "Projeto de ") + item.title,
            selection: Binding<String?>(
                get: { overrides[item.id] }, set: { overrides[item.id] = $0 }
            )
        ) {
            Text(description + " · " + label).tag(nil as String?)
            Text(l("No project", "Sem projeto")).tag(Optional(""))
            ForEach(model.projects) { Text(verbatim: $0.id).tag(Optional($0.id)) }
        }.labelsHidden().frame(width: 168)
    }

    private func clear() {
        useNames = false
        overrides = [:]
        batch = nil
        selected.removeAll()
        message = ""
    }

    private func choose() {
        guard allowed, !reading else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, allowed, let url = panel.url else { return }
        clear()
        reading = true
        Task {
            defer { reading = false }
            do {
                let value = try await Task.detached(priority: .userInitiated) { [source] in
                    try PlanImport.read(url, source: source)
                }.value
                guard allowed else { return }
                guard !value.items.isEmpty else {
                    message = l(
                        "No eligible items. Check the source and the JSON file.",
                        "Nenhum item compatível. Confira a origem e o arquivo JSON.")
                    return
                }
                batch = value
            } catch {
                message = l(
                    "Check the JSON format, unique IDs, dates and file size.",
                    "Confira o formato JSON, os IDs únicos, as datas e o tamanho do arquivo.")
            }
        }
    }

    private func save() {
        guard allowed, !reading, let batch, batch.source == source else { return }
        do {
            let available = batch.available(book: book, projects: model.projects)
            let route =
                (available.count > 1 || !batch.matchingProjects(in: model.projects).isEmpty)
                && !model.projects.isEmpty && !source.importsProjects
            var destinations = useNames && route ? batch.matchingProjects(in: model.projects) : [:]
            if route { destinations.merge(overrides) { _, manual in manual } }
            try model.store.importPlans(
                batch, selection: selected, project: source.importsProjects ? "" : project,
                due: date, minutes: minutes, expectedProjects: model.projects,
                destinations: destinations.filter { selected.contains($0.key) })
            model.reload()
            model.revision += 1
            dismiss()
        } catch {
            message = l(
                "Unable to save. Reopen the import to review the latest changes.",
                "Não foi possível salvar. Reabra a importação para revisar as alterações.")
        }
    }
}
