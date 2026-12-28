import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

struct WorkCSVView: View {
    @ObservedObject var model: Monitor
    let imported: (WorkCSV.Receipt) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var choosing = false
    @State private var file: WorkCSV?
    @State private var name = ""
    @State private var options = WorkCSV.Options()
    @State private var zone = TimeZone.current.identifier
    @State private var findingZone = false
    @State private var zoneQuery = ""
    @State private var pending: Task<Void, Never>?
    @State private var review: WorkCSV.Review?
    @State private var selected = Set<Int>()
    @State private var skipped = false
    @State private var failure = ""
    @State private var saving = false

    private var allowed: Bool {
        model.enabled && model.professional && model.unlocked && !model.hub.locked && !model.changingHistory
    }
    private var busy: Bool { pending != nil || saving }
    private var noProject: String { l("No project", "Sem projeto") }

    private func explain(_ error: Error) -> String {
        switch error {
        case WorkCSV.Issue.people:
            l(
                "This file includes multiple people. Export one person at a time.",
                "O arquivo inclui várias pessoas. Exporte uma pessoa por vez.")
        case WorkCSV.Issue.columns:
            l(
                "Check the column names and include at least one time entry.",
                "Confira as colunas e inclua pelo menos um lançamento.")
        case WorkCSV.Issue.limit:
            l(
                "Choose a smaller file with up to 4 MB, 2,000 records and 100 columns.",
                "Escolha um arquivo de até 4 MB, 2.000 registros e 100 colunas.")
        case WorkError.overlap, WorkError.stale, WorkError.invalid:
            l(
                "The ledger or timer changed. Review the file again. Nothing was saved.",
                "Os registros ou o cronômetro mudaram. Revise o arquivo novamente. Nada foi salvo.")
        default:
            l(
                "Check the CSV format and file access. Nothing was saved.",
                "Confira o formato CSV e o acesso ao arquivo. Nada foi salvo.")
        }
    }

    private func load(_ url: URL) {
        guard !busy, allowed else { return }
        failure = ""
        file = nil
        name = ""
        pending = Task {
            defer { pending = nil }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let input = try await WorkCSV.read(url)
                guard allowed, !Task.isCancelled else { return }
                options = WorkCSV.Options()
                zone = TimeZone.current.identifier
                file = input
                name = url.lastPathComponent
            } catch {
                if !Task.isCancelled { failure = explain(error) }
            }
        }
    }

    private func preview() {
        guard let file, !busy, allowed || model.preview else { return }
        if !file.utc {
            guard let source = TimeZone(identifier: zone) else {
                failure = l("Enter a time zone such as Europe/Paris.", "Informe um fuso como America/Sao_Paulo.")
                return
            }
            options.zone = source
        }
        options.untitled = l("Imported work", "Trabalho importado")
        let store = model.store
        let cutoff = model.workTimer?.start ?? Date()
        let settings = options
        failure = ""
        selected.removeAll()
        pending = Task {
            defer { pending = nil }
            do {
                let result = try await store.reviewCSV(file, options: settings, before: cutoff)
                guard !Task.isCancelled, model.store === store, allowed || model.preview else { return }
                skipped = result.eligible.isEmpty
                review = result
                #if DEBUG
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_WORK_CSV"] == "skipped" {
                        skipped = true
                    }
                #endif
            } catch {
                if !Task.isCancelled { failure = explain(error) }
            }
        }
    }

    private func save(_ review: WorkCSV.Review) {
        guard allowed, !model.preview, !busy, !selected.isEmpty else { return }
        let store = model.store
        let ids = selected
        failure = ""
        saving = true
        pending = Task {
            defer {
                saving = false
                pending = nil
            }
            guard allowed, model.store === store else { return }
            do {
                let result = try await store.importCSV(
                    ids, from: review, before: model.workTimer?.start ?? Date())
                guard model.store === store else { return }
                if allowed { imported(result) }
                model.revision += 1
                dismiss()
            } catch {
                if !Task.isCancelled {
                    self.review = nil
                    selected.removeAll()
                    failure = explain(error)
                }
            }
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Button(l("Choose CSV…", "Escolher CSV…")) { choosing = true }
                if let file {
                    Text(verbatim: name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(String(file.count) + l(" records", " registros")).foregroundStyle(Color.quiet)
                }
            }
            if let file {
                if file.utc {
                    hint(
                        l(
                            "Chrona UTC timestamps will be shown in this Mac’s time zone.",
                            "Os horários UTC do Chrona serão exibidos no fuso deste Mac."))
                } else {
                    Picker(l("Date order", "Ordem da data"), selection: $options.order) {
                        Text("2025-12-31").tag(WorkCSV.Order.year)
                        Text("31/12/2025").tag(WorkCSV.Order.day)
                        Text("12/31/2025").tag(WorkCSV.Order.month)
                    }.pickerStyle(.segmented)
                    HStack {
                        Text(l("Source time zone", "Fuso de origem")).foregroundStyle(Color.quiet)
                        TextField("America/Sao_Paulo", text: $zone)
                            .accessibilityLabel(l("Source time zone", "Fuso de origem"))
                        Button(l("Find…", "Buscar…")) {
                            failure = ""
                            zoneQuery = ""
                            findingZone = true
                        }
                        Button(l("Use Mac setting", "Usar fuso do Mac")) { zone = TimeZone.current.identifier }
                    }
                }
                Divider()
                Toggle(
                    l("Match existing projects by exact name", "Associar projetos com nome idêntico"),
                    isOn: $options.matchProjects)
                Picker(l("Default project", "Projeto padrão"), selection: $options.fallback) {
                    Text(noProject).tag("")
                    ForEach(model.projects) { project in Text(project.id).tag(project.id) }
                }
                hint(
                    l(
                        "Unmatched entries use the default. No projects are created.",
                        "Sem correspondência, vale o projeto padrão. Nenhum projeto será criado."))
                Toggle(l("Keep tags and team", "Manter tags e equipe"), isOn: $options.labels)
                Toggle(l("Keep billable status", "Manter indicação de horas faturáveis"), isOn: $options.billable)
                hint(
                    l(
                        "Billable entries may appear in future invoice drafts at current project rates.",
                        "Horas faturáveis podem aparecer em futuras faturas com as tarifas atuais dos projetos."))
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Label(
                        l("A detailed report for one person", "Relatório detalhado de uma pessoa"),
                        systemImage: "person.crop.circle"
                    ).font(.headline)
                    Text(
                        l(
                            "Use a Chrona timesheet or a detailed export with English headers. Include Start date and Start time with End time or Duration. Use hours, minutes and seconds for durations.",
                            "Use uma folha do Chrona ou exporte o relatório com cabeçalhos em inglês. Inclua Start date e Start time com End time ou Duration. Use horas, minutos e segundos nas durações."
                        ))
                    Text(
                        verbatim:
                            "Description,Project,Start date,Start time,Duration\nReview,Studio,2025-12-31,09:00,00:45:00"
                    )
                    .font(.callout.monospaced()).textSelection(.enabled)
                    hint(
                        l(
                            "UTF-8 · comma or semicolon · up to 4 MB and 2,000 records",
                            "UTF-8 · vírgula ou ponto e vírgula · até 4 MB e 2.000 registros"))
                }.padding(16).surface()
                hint(
                    l(
                        "Review before saving. Imports create manual work entries in Professional only.",
                        "Revise antes de salvar. A importação cria lançamentos manuais apenas no Profissional."))
            }
            Spacer(minLength: 0)
        }.disabled(busy)
    }

    private func reason(_ problem: WorkCSV.Problem) -> String {
        switch problem {
        case .date: l("Invalid or ambiguous date or time", "Data ou hora inválida ou ambígua")
        case .duration: l("Invalid duration", "Duração inválida")
        case .invalid: l("Invalid title, project, tags or team", "Título, projeto, tags ou equipe inválidos")
        case .future: l("Future or active timer", "No futuro ou durante o cronômetro ativo")
        case .occupied: l("Already logged", "Horário já registrado")
        case .overlap: l("Overlaps another CSV record", "Coincide com outro registro do CSV")
        }
    }

    private func interval(_ entry: WorkEntry) -> String {
        let format = Date.FormatStyle.dateTime.locale(uiLocale).year().month(.abbreviated).day().hour().minute()
            .second()
        return entry.start.formatted(format) + " – " + entry.end.formatted(format)
    }

    private func detail(_ row: WorkCSV.Row, _ entry: WorkEntry) -> some View {
        let project = entry.project.isEmpty ? noProject : entry.project
        let charge = entry.billable == true ? l("Billable", "Faturável") : l("Non-billable", "Não faturável")
        let source =
            row.sourceProject.isEmpty || row.sourceProject == entry.project ? "" : row.sourceProject + " → "
        let parts = [source + project, charge, entry.team, entry.tags].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("#\(row.id) · " + entry.title).fontWeight(.semibold).lineLimit(2).help(entry.title)
                Spacer()
                Text(entry.seconds.preciseElapsed).monospacedDigit()
            }
            Text(interval(entry)).font(.callout.monospacedDigit())
            Text(parts.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
        }.padding(.vertical, 4)
    }

    @ViewBuilder private func record(_ row: WorkCSV.Row) -> some View {
        if let problem = row.problem {
            VStack(alignment: .leading, spacing: 3) {
                Text("#\(row.id) · " + reason(problem)).fontWeight(.medium)
                if let entry = row.entry {
                    Text(entry.title + " · " + interval(entry)).font(.callout).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 5).accessibilityElement(children: .combine)
        } else if let entry = row.entry {
            Toggle(
                isOn: Binding(
                    get: { selected.contains(row.id) },
                    set: { if $0 { selected.insert(row.id) } else { selected.remove(row.id) } }
                )
            ) { detail(row, entry) }.toggleStyle(.checkbox)
        }
    }

    @ViewBuilder private func reviewList(_ data: WorkCSV.Review) -> some View {
        let ready = data.eligible
        let ignored = data.rows.filter { $0.problem != nil }
        let shown = skipped ? ignored : ready
        let total = ready.reduce(0.0) { $0 + (selected.contains($1.id) ? $1.entry?.seconds ?? 0 : 0) }
        Picker(l("Records", "Registros"), selection: $skipped) {
            Text(l("Available", "Disponíveis") + " · \(ready.count)").tag(false)
            Text(l("Skipped", "Ignorados") + " · \(ignored.count)").tag(true)
        }.pickerStyle(.segmented).labelsHidden()
        HStack {
            if !skipped {
                Button(l("Select all", "Selecionar tudo")) { selected = Set(ready.map(\.id)) }
                    .disabled(selected.count == ready.count)
                Button(l("Clear", "Limpar")) { selected.removeAll() }.disabled(selected.isEmpty)
            }
            Spacer()
            Text(
                l("Selected", "Selecionados") + " · \(selected.count) · "
                    + (total == 0 ? "00:00:00" : total.preciseElapsed)
            )
            .font(.headline.monospacedDigit())
        }
        if shown.isEmpty {
            ContentUnavailableView(l("No records here", "Nenhum registro aqui"), systemImage: "tray")
        } else {
            List(shown) { row in record(row) }.listStyle(.inset)
                .accessibilityLabel(
                    skipped
                        ? l("Skipped records", "Registros ignorados")
                        : l("Available records", "Registros disponíveis"))
        }
        hint(
            l("Times shown in ", "Horários em ") + TimeZone.current.identifier
                + l(
                    ". Overlaps are checked across all workspaces, earliest start first.",
                    ". A verificação de conflitos considera todos os espaços, começando pelo horário mais cedo."))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(l("Import time", "Importar horas"), systemImage: "square.and.arrow.down")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
            }
            if findingZone {
                CSVZonePicker(query: $zoneQuery) { newZone in
                    if let newZone { zone = newZone }
                    findingZone = false
                }
            } else if let review {
                Group { reviewList(review) }.disabled(busy)
            } else {
                setup
            }
            if !findingZone {
                if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose).font(.callout) }
                Divider()
                HStack {
                    Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction).disabled(saving)
                    Spacer()
                    if let review {
                        Button(l("Back", "Voltar")) {
                            self.review = nil
                            selected.removeAll()
                        }.disabled(busy)
                        Button(l("Import selected", "Importar seleção")) { save(review) }
                            .disabled(selected.isEmpty || busy || !allowed || skipped || model.preview)
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button(l("Review", "Revisar")) { preview() }
                            .disabled(file == nil || busy || !allowed).keyboardShortcut(.defaultAction)
                    }
                }
            }
        }.padding(20).frame(width: 636, height: 524).background(Color.surface)
            .textFieldStyle(.roundedBorder)
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.commaSeparatedText, .plainText]) {
                result in
                if case .success(let url) = result { load(url) }
            }
            .interactiveDismissDisabled(saving)
            .onDisappear { pending?.cancel() }
            .onChange(of: allowed) { if !allowed { dismiss() } }
            #if DEBUG
                .onAppear {
                    if model.preview, let state = ProcessInfo.processInfo.environment["CHRONA_WORK_CSV"],
                        state != "empty"
                    {
                        name = "Studio.csv"
                        file = try? WorkCSV(
                            Data(
                                """
                                Description,Project,Start date,Start time,Duration,Billable,Tags
                                Sketch the monthly calendar,Atlas,2021-10-18,09:00,01:15:00,Yes,Design
                                Review accessibility,Atlas,2021-10-18,10:15,00:45:30,No,Review
                                Project meeting,Archive,2021-10-19,14:20,00:30:00,No,Planning
                                Overlap,Atlas,2021-10-18,10:45,00:05:00,No,Review
                                Check date,Atlas,2021-02-30,12:00,00:20:00,No,Review
                                """.utf8))
                        if state == "zone" {
                            zoneQuery = "São Paulo"
                            findingZone = true
                        } else if state != "setup" {
                            options.matchProjects = true
                            options.billable = true
                            options.labels = true
                            preview()
                        }
                    }
                }
            #endif
    }
}

struct WorkCSVNotice: View {
    @ObservedObject var model: Monitor
    let receipt: WorkCSV.Receipt
    let close: () -> Void
    @State private var confirming = false
    @State private var saving = false
    @State private var error = ""

    private var allowed: Bool {
        model.enabled && model.unlocked && model.professional && !model.hub.locked && !model.changingHistory
    }

    private func undo() {
        guard allowed, !saving else { return }
        let store = model.store
        saving = true
        Task {
            defer { saving = false }
            guard allowed, model.store === store else { return }
            do {
                try await store.undoCSV(receipt)
                guard model.store === store else { return }
                model.revision += 1
                close()
            } catch {
                self.error = l(
                    "Unable to undo. Check for edited, missing or invoiced entries. Nothing was removed.",
                    "Não foi possível desfazer. Confira se há lançamentos editados, ausentes ou faturados. Nada foi removido."
                )
            }
        }
    }

    var body: some View {
        let title = l("Undo import", "Desfazer importação")
        let text =
            l("Imported entries", "Lançamentos importados") + " · \(receipt.count) · "
            + receipt.seconds.preciseElapsed
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(text, systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Color.sea)
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                Button(title + "…") { confirming = true }.disabled(saving || !allowed)
                Button(action: close) {
                    Image(systemName: "xmark")
                }.buttonStyle(.plain).accessibilityLabel(
                    l("Dismiss import summary", "Fechar resumo da importação")
                )
                .disabled(saving)
            }
            if let interval = receipt.interval {
                let dates = (interval.start..<interval.displayEnd).formatted(
                    .interval.year().month(.abbreviated).day().locale(uiLocale))
                Text(l("Dates in this batch", "Datas do lote") + " · " + dates)
                    .font(.callout.weight(.medium))
            }
            if !error.isEmpty {
                Text(error).foregroundStyle(Color.rose).font(.callout)
            } else {
                hint(
                    l(
                        "Undo is available here until you dismiss this summary, leave Timesheet or import again.",
                        "Desfaça antes de fechar este resumo, sair da folha de horas ou importar novamente."))
            }
        }.padding(14).surface()
            .confirmationDialog(title, isPresented: $confirming, titleVisibility: .visible) {
                Button(title, role: .destructive) { undo() }
                Button(l("Cancel", "Cancelar"), role: .cancel) {}
            } message: {
                Text(
                    l(
                        "Remove only this batch if all its entries are still unchanged and unbilled?",
                        "Remover só este lote se todos os lançamentos ainda estiverem intactos e sem fatura?"))
            }
    }
}

private struct CSVZonePicker: View {
    @Binding var query: String
    let finish: (String?) -> Void
    @State private var selection: String?
    @FocusState private var searching: Bool

    var body: some View {
        let results = WorkCSV.SourceZones.matching(query)
        let choice = results.count == 1 ? results.first : selection.flatMap { results.contains($0) ? $0 : nil }
        HStack {
            Text(l("Source time zone", "Fuso de origem")).font(.headline)
            Spacer()
            Text(l("Matches", "Resultados") + " · " + String(results.count))
                .foregroundStyle(.secondary).monospacedDigit()
        }
        TextField(l("City or region", "Cidade ou região"), text: $query)
            .accessibilityLabel(l("City or region", "Cidade ou região"))
            .focused($searching).onAppear { searching = true }
            .onChange(of: query) { selection = nil }
        if results.isEmpty {
            ContentUnavailableView(
                l("No matching time zone", "Nenhum fuso encontrado"),
                systemImage: "globe",
                description: Text(l("Try a nearby city in English.", "Tente uma cidade próxima em inglês.")))
        } else {
            List(results, id: \.self, selection: $selection) { id in
                HStack {
                    Text(verbatim: id).fontWeight(.medium)
                    Spacer()
                    if let zone = TimeZone(identifier: id) {
                        Text(zone.localizedName(for: .generic, locale: uiLocale) ?? "")
                            .foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 3).tag(id).accessibilityElement(children: .combine)
            }.listStyle(.inset)
                .accessibilityLabel(l("Time zones", "Fusos horários"))
        }
        hint(
            l(
                "Choose the zone used by the export. Each date uses its own daylight saving rules.",
                "Escolha o fuso usado na exportação. O horário de verão é calculado para cada data."))
        Divider()
        HStack {
            Button(l("Back", "Voltar")) { finish(nil) }.keyboardShortcut(.cancelAction)
            Spacer()
            Button(l("Use time zone", "Usar fuso")) {
                if let choice { finish(choice) }
            }.disabled(choice == nil).keyboardShortcut(.defaultAction)
        }
    }
}
