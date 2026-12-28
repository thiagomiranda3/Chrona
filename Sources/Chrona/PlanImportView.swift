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
        case .gitlab: "GitLab Issues"
        case .jira: "Jira Cloud"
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
    @State private var query = ""
    @State private var selected = Set<String>()
    @State private var updates: PlanUpdates?
    @State private var fields = Set<PlanUpdates.Key>()
    @State private var showingChanges = false
    @State private var message = ""
    @State private var reading = false
    @State private var watchedID: UUID?
    @State private var unlocking: SavedPlanSource?
    @State private var connecting = false
    @State private var choosingSource = false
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
        let search = PlanImport.ReviewFilter(query)
        let available = batch?.available(book: book, projects: model.projects) ?? []
        let items = search.visible(available)
        let changes = search.visible(updates?.rows ?? [])
        let hidden = showingChanges ? search.hidden(fields, among: changes) : search.hidden(selected, among: items)
        VStack(alignment: .leading, spacing: 11) {
            Label(l("Import into planning", "Importar para o planejamento"), systemImage: "tray.and.arrow.down")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            HStack {
                if let batch {
                    Text(l("Source", "Origem") + " · " + batch.source.name).font(.headline)
                    Spacer()
                    Button(l("Change source", "Trocar origem"), action: clear).disabled(reading)
                } else {
                    Text(l("Source", "Origem") + " · " + source.name).font(.headline).lineLimit(1)
                    Spacer()
                    Button(l("Change source", "Trocar origem")) { choosingSource = true }
                        .disabled(reading).accessibilityValue(source.name)
                        .popover(isPresented: $choosingSource) {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(PlanImport.Source.allCases, id: \.self) { item in
                                    Button {
                                        choosingSource = false
                                        if source != item {
                                            source = item
                                            clear()
                                        }
                                    } label: {
                                        HStack {
                                            Text(item.name)
                                            Spacer()
                                            if source == item { Image(systemName: "checkmark") }
                                        }.padding(4).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                        .accessibilityAddTraits(source == item ? .isSelected : [])
                                }
                            }.padding(12).frame(width: 220)
                        }
                }
                Button(l("Choose JSON…", "Escolher JSON…"), action: choose).disabled(!allowed || reading)
                if source != .tasks && batch == nil {
                    Button(l("Connect…", "Conectar…")) { connecting = true }
                        .disabled(!allowed || reading)
                }
            }
            if let watch = model.planWatch {
                PlanWatchStatus(model: model, watch: watch, allowReview: batch == nil && !reading) { incoming in
                    clear()
                    source = incoming.source
                    receive(incoming)
                    watchedID = watch.id
                    watch.reviewed(incoming)
                    model.objectWillChange.send()
                }
            } else if let saved = model.savedPlanGrant {
                HStack {
                    VStack(alignment: .leading) {
                        let name = saved.needsUnlock
                            ? saved.source.name + l(" · Locked", " · Bloqueada") : saved.publicLabel
                        Text(verbatim: name).font(.headline).lineLimit(1).help(name)
                        if saved.device == model.storage.device {
                            hint(l("Next eligible check from ", "Próxima consulta a partir de ") +
                                 saved.next.formatted(.dateTime.day().month().hour().minute().locale(uiLocale)))
                        } else {
                            hint(l("Inactive on this Mac", "Inativo neste Mac"))
                        }
                    }
                    Spacer()
                    if saved.needsUnlock && saved.device == model.storage.device {
                        Button(l("Unlock…", "Desbloquear…")) { unlocking = saved }.disabled(!allowed || !model.canRegister)
                    }
                    Button(l("Disconnect", "Desconectar")) { model.attempt { try model.revokePlanSource(saved) } }
                        .disabled(!allowed)
                }.padding(10).surface()
            }
            if let batch {
                if let updates, !updates.rows.isEmpty {
                    Picker(l("Import type", "Tipo de importação"), selection: $showingChanges) {
                        Text(
                            l("New", "Novas")
                                + " · \(selected.count)/\(available.count)"
                        ).tag(false)
                        Text(
                            l("Changes", "Alterações")
                                + " · \(fields.count)/\(updates.rows.reduce(0) { $0 + $1.changes.count })"
                        ).tag(true)
                    }.pickerStyle(.segmented).labelsHidden()
                    if showingChanges { reviewChanges(changes, total: updates.rows.count) } else { review(batch, items: available, visible: items) }
                } else {
                    review(batch, items: available, visible: items)
                }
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
                Spacer(minLength: 0)
            }
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            Divider()
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if hidden > 0 {
                    Button(l("Reveal hidden selections", "Mostrar seleção oculta") + " · \(hidden)") { query = "" }
                }
                if reading { ProgressView().controlSize(.small) }
                Button(saveLabel) { if hidden == 0 { save() } }
                    .disabled(!allowed || reading || hidden > 0 || (selected.isEmpty && fields.isEmpty))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 608, height: 496, alignment: .topLeading)
        .background(Color.surface)
        .onChange(of: showingChanges) { query = "" }
        .onChange(of: model.planWatch?.id) {
            if let watchedID, watchedID != model.planWatch?.id { clear() }
        }
        .onChange(of: book) {
            guard let batch else { return }
            let origin = watchedID
            clear()
            watchedID = origin
            receive(batch)
            message = l(
                "Tasks changed. Review your selections again.",
                "As tarefas mudaram. Revise sua seleção novamente.")
        }
        .sheet(item: $unlocking) { grant in
            PlanSourcePassword(model: model, source: grant.source, grant: grant) { password in
                try await model.unlockPlanSource(grant, password: password)
            }
        }
        .sheet(isPresented: $connecting) {
            PlanConnectionView(model: model, source: source) { incoming, origin in
                guard allowed, incoming.source == source else { return }
                clear()
                watchedID = origin
                receive(incoming)
            }
        }
        #if DEBUG
            .onAppear {
                if model.preview, let preview = ProcessInfo.processInfo.environment["CHRONA_PROTECTED_SOURCE"], preview != "setup" {
                    source = .todoist
                    let sample = try? SavedPlanSource(source: .todoist, token: "demo", destination: "",
                        password: "preview password", device: model.storage.device)
                    model.savedPlanGrant = sample
                    if preview == "unlock" { unlocking = sample }
                } else if model.preview, ProcessInfo.processInfo.environment["CHRONA_PUBLIC_TRACK"] == "saved" {
                    source = ProcessInfo.processInfo.environment["CHRONA_GITLAB_SAVED"] == "1" ? .gitlab : .github
                    model.savedPlanGrant = try? SavedPlanSource(
                        path: source == .gitlab ? "12345678" : "sample/repository", device: model.storage.device,
                        source: source)
                } else if model.preview, ProcessInfo.processInfo.environment["CHRONA_WATCH_ACTIVE"] != nil {
                    source = .github
                    let data = Data(#"[{"id":1,"number":2,"state":"open","title":"Review"}]"#.utf8)
                    if let initial = try? PlanImport(data: data, source: .github) {
                        model.planWatch = try? PlanWatch(
                            store: model.store, first: initial,
                            token: "", database: "test/repository")
                    }
                } else if model.preview, ProcessInfo.processInfo.environment["CHRONA_PLAN_CHANGES"] != nil {
                    source = .tasks
                    Task { @MainActor in
                        await Task.yield()
                        let data = Data(
                            #"{"results":[{"id":"a","title":"Accessibility review","minutes":120,"day":"2026-11-10"},{"id":"b","title":"New"}]}"#
                                .utf8)
                        if let incoming = try? PlanImport(data: data, source: .tasks) {
                            receive(incoming)
                            showingChanges = true
                            if let key = updates?.rows.first?.changes.first { fields.insert(key) }
                        }
                    }
                } else if model.preview, ProcessInfo.processInfo.environment["CHRONA_DESTINATIONS"] == "1" {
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
                        query = ProcessInfo.processInfo.environment["CHRONA_IMPORT_QUERY"] ?? ""
                    }
                } else if model.preview, ProcessInfo.processInfo.environment["CHRONA_JIRA_REVIEW"] != nil {
                    source = .jira
                    Task { @MainActor in
                        await Task.yield()
                        let json = """
                            {"issues":[
                              {"id":"12","key":"APP-12","self":"https://example.atlassian.net/rest/api/3/issue/12",
                               "fields":{"summary":"Calendar export","project":{"key":"APP"},"timeoriginalestimate":5400,
                               "duedate":"2027-02-03","status":{"statusCategory":{"key":"new"}}}},
                              {"id":"38","key":"APP-38","self":"https://example.atlassian.net/rest/api/3/issue/38",
                               "fields":{"summary":"Accessibility review","project":{"key":"APP"},
                               "status":{"statusCategory":{"key":"indeterminate"}}}}]}
                            """
                        if let incoming = try? PlanImport(data: Data(json.utf8), source: .jira) { receive(incoming) }
                    }
                } else if model.preview, ProcessInfo.processInfo.environment["CHRONA_GITLAB_REVIEW"] != nil {
                    source = .gitlab
                    Task { @MainActor in
                        await Task.yield()
                        let json = """
                            [{"id":12,"iid":32,"project_id":42,"title":"Calendar export","state":"opened",
                              "issue_type":"issue","confidential":false,"time_stats":{"time_estimate":5400},
                              "due_date":"2027-02-03"},
                             {"id":13,"iid":41,"project_id":42,"title":"Review accessibility across the planning dashboard",
                              "state":"opened","issue_type":"issue","confidential":false}]
                            """
                        if let incoming = try? PlanImport(data: Data(json.utf8), source: .gitlab) {
                            receive(incoming)
                        }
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

    private func searchField(_ count: Int, total: Int) -> some View {
        HStack(spacing: 6) {
            let title = l("Title or project", "Título ou projeto")
            TextField(title, text: $query).accessibilityLabel(title)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).accessibilityLabel(l("Clear search", "Limpar busca"))
            }
            Text("\(count)/\(total)").monospacedDigit()
                .accessibilityLabel(l("Results", "Resultados") + " · \(count)/\(total)")
        }
    }

    @ViewBuilder private func review(_ batch: PlanImport, items: [PlanImport.Item], visible: [PlanImport.Item]) -> some View {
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
            searchField(visible.count, total: items.count)
            if skipped > 0 { hint("· \(skipped) " + l("skipped", skipped == 1 ? "ignorado" : "ignorados")) }
            let ids = Set(visible.map(\.id))
            Button(l("Select results", "Marcar resultados")) { selected.formUnion(ids) }
                .disabled(ids.isSubset(of: selected))
            Button(l("Uncheck", "Desmarcar")) { selected.subtract(ids) }.disabled(ids.isDisjoint(with: selected))
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if visible.isEmpty { hint(l("No results", "Nenhum resultado")) }
                ForEach(visible) { item in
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
        }.frame(minHeight: 60, maxHeight: .infinity).background(
            Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        if batch.more {
            hint(
                l(
                    "There may be more results. Import any remaining pages as JSON.",
                    "Pode haver mais resultados. Importe as páginas restantes em JSON."))
        }
        hint(
            l(
                "This list shows new items only. No hours are logged.",
                "Esta lista mostra apenas itens novos. Nenhuma hora será registrada."))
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

    private var saveLabel: String {
        if fields.isEmpty { return l("Import selected", "Importar seleção") + " · \(selected.count)" }
        return l("Apply selection", "Aplicar seleção") + " · \(selected.count + fields.count)"
    }

    private func receive(_ incoming: PlanImport) {
        batch = incoming
        let changes = PlanUpdates(incoming, book: book)
        updates = changes
        showingChanges = !changes.rows.isEmpty && incoming.available(book: book, projects: model.projects).isEmpty
    }

    private func reviewChanges(_ rows: [PlanUpdates.Row], total: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            hint(
                l(
                    "Check each field you want to replace. Selected new tasks and edits are saved together.",
                    "Marque os campos que quer substituir. As tarefas novas e as alterações selecionadas serão salvas juntas."
                ))
            searchField(rows.count, total: total)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if rows.isEmpty { hint(l("No results", "Nenhum resultado")) }
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 9) {
                            Text(row.before.title).font(.headline)
                            if !row.before.project.isEmpty { Text(row.before.project).foregroundStyle(.secondary) }
                            ForEach(row.changes, id: \.self) { key in
                                fieldChoice(row, key: key)
                            }
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).surface()
                    }
                }.padding(.trailing, 10)
            }.frame(minHeight: 60, maxHeight: .infinity)
            hint(
                l(
                    "Notes, scheduled blocks and logged hours stay unchanged.",
                    "Notas, blocos agendados e horas registradas permanecem iguais."))
        }
    }

    private func fieldChoice(_ row: PlanUpdates.Row, key: PlanUpdates.Key) -> some View {
        let label: String
        let before: String
        let after: String
        switch key.field {
        case .title:
            label = l("Title", "Título")
            before = row.before.title
            after = row.after.title
        case .due:
            label = l("Due date", "Prazo")
            let style = Date.FormatStyle.dateTime.locale(uiLocale).day().month().year()
            before = row.before.due.formatted(style)
            after = row.after.due.formatted(style)
        case .minutes:
            label = l("Estimate", "Estimativa")
            before = "\(row.before.minutes) min"
            after = "\(row.after.minutes) min"
        }
        return Toggle(
            isOn: Binding(
                get: { fields.contains(key) },
                set: { if $0 { fields.insert(key) } else { fields.remove(key) } }
            )
        ) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).frame(width: 90, alignment: .leading)
                Text(before).foregroundStyle(.secondary)
                Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(after).fontWeight(.medium)
            }.fixedSize(horizontal: false, vertical: true)
        }.accessibilityLabel(row.before.title + " · " + label + " · " + before + l(" to ", " para ") + after)
    }

    private func clear() {
        query = ""
        watchedID = nil
        fields.removeAll()
        showingChanges = false
        updates = nil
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
                receive(value)
            } catch {
                message = l(
                    "Check the JSON format, unique IDs, dates and file size.",
                    "Confira o formato JSON, os IDs únicos, as datas e o tamanho do arquivo.")
            }
        }
    }

    private func save() {
        guard allowed, !reading, let batch, batch.source == source else { return }
        if let watchedID {
            guard let watch = model.planWatch, watch.id == watchedID, watch.available(at: Date()),
                watch.latest == batch
            else {
                clear()
                message = l(
                    "Results changed. Review the latest read.", "Os resultados mudaram. Revise a última consulta.")
                return
            }
        }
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
                destinations: destinations.filter { selected.contains($0.key) },
                updates: updates, fields: fields)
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

extension SavedPlanSource {
    var publicLabel: String { (source == .gitlab ? "GitLab" : "GitHub") + " · " + path }
}
