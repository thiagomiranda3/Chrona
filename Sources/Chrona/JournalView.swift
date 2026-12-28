import ChronaCore
import SwiftUI

extension JournalEntry.Kind {
    var title: String {
        switch self {
        case .daily: l("Daily journal", "Diário do dia")
        case .note: l("Time note", "Nota de intervalo")
        case .capsule: l("Time capsule", "Cápsula do tempo")
        case .milestone: l("Milestone", "Marco pessoal")
        case .phase: l("Life phase", "Fase da vida")
        }
    }
    var symbol: String {
        switch self {
        case .daily: "book.closed"
        case .note: "note.text"
        case .capsule: "envelope"
        case .milestone: "flag"
        case .phase: "calendar.badge.clock"
        }
    }
}

struct JournalEdit: Identifiable {
    let original: JournalEntry?
    let value: JournalEntry
    var id: String { value.id }
    init(_ value: JournalEntry, existing: Bool = false) {
        original = existing ? value : nil
        self.value = value
    }
}

struct JournalEditor: View {
    @ObservedObject var model: Monitor
    let original: JournalEntry?
    @State private var value: JournalEntry
    @State private var deleting = false
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    @FocusState private var typing: Bool

    init(model: Monitor, edit: JournalEdit) {
        self.model = model
        original = edit.original
        _value = State(initialValue: edit.value)
    }
    private var sealed: Bool { original?.sealed(at: .now) == true }
    private var allowed: Bool {
        value.valid && !sealed && value.start <= Date.now
            && (value.kind != .capsule || original != nil || value.end > Date.now)
    }

    private func save(delete: Bool = false) {
        do {
            if delete, let original {
                try model.store.removeJournal(original)
            } else {
                try model.store.saveJournal(value, replacing: original)
            }
            model.revision &+= 1
            dismiss()
        } catch {
            self.error = l(
                "Couldn't save changes. Check the dates and reopen this entry.",
                "Não foi possível salvar. Confira as datas e reabra o registro.")
        }
    }

    @ViewBuilder private var dates: some View {
        switch value.kind {
        case .daily: Text(studioDate(value.start)).foregroundStyle(Color.quiet)
        case .capsule:
            if sealed || original != nil {
                Label(displayDate(value.end), systemImage: sealed ? "envelope" : "envelope.open")
            } else {
                DatePicker(l("Open on", "Abrir em"), selection: $value.end, in: Date.now...)
            }
            hint(
                l(
                    "Hidden in Chrona until this date. Full backups include the text. History cleanup also applies.",
                    "Oculta no Chrona até essa data. O backup completo inclui o texto. A limpeza do histórico também se aplica."
                ))
        case .milestone:
            DatePicker(l("When", "Quando"), selection: $value.start, in: ...Date.now)
                .onChange(of: value.start) { value.end = value.start.addingTimeInterval(1) }
        case .phase, .note:
            HStack {
                DatePicker(l("From", "De"), selection: $value.start, in: ...Date.now)
                DatePicker(l("To", "Até"), selection: $value.end)
            }
            if value.end <= value.start {
                hint(l("The end must follow the start.", "O fim deve ser posterior ao início."))
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(value.kind.title, systemImage: value.kind.symbol).font(.title2.bold())
            dates
            if !sealed {
                if value.kind == .phase {
                    TextField(l("Name this phase", "Nome da fase"), text: $value.text).focused($typing)
                    if value.text.count > 120 { hint(l("Up to 120 characters.", "Até 120 caracteres.")) }
                } else {
                    TextEditor(text: $value.text).font(.body).focused($typing)
                        .accessibilityLabel(value.kind.title)
                        .scrollContentBackground(.hidden).padding(10)
                        .background(Color.page, in: RoundedRectangle(cornerRadius: 9))
                        .frame(height: value.kind == .daily ? 280 : 150)
                    if value.text.utf8.count > 65536 { hint(l("Limit of 64 KB.", "Limite de 64 KB.")) }
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            HStack {
                if original != nil {
                    Button(l("Delete…", "Apagar…"), role: .destructive) { deleting = true }
                        .confirmationDialog(
                            l("Delete this entry?", "Apagar este registro?"), isPresented: $deleting,
                            titleVisibility: .visible
                        ) {
                            Button(l("Delete", "Apagar"), role: .destructive) { save(delete: true) }
                        }
                }
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                if !sealed {
                    Button(l("Save", "Salvar")) { save() }.disabled(!allowed).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(24).frame(width: 565).background(Color.page).foregroundStyle(.primary).onAppear { typing = true }
            .interactiveDismissDisabled()
    }
}

extension Double {
    fileprivate var journalDuration: String { rounded() < 1 ? "00:00:00" : rounded().preciseElapsed }
}
extension JournalDraft {
    fileprivate func summary() -> String {
        func time(_ d: Date) -> String {
            d.formatted(.dateTime.locale(uiLocale).hour().minute().timeZone(.specificName(.short)))
        }
        let heading =
            l("Recorded", "Registrado") + " · " + recorded.journalDuration
            + "\n" + l("Unrecorded", "Sem registro") + " · " + missing.journalDuration
        let lines = blocks.map { block in
            let span = time(block.range.start) + " – " + time(block.range.end)
            let detail =
                block.gap
                ? l("Unrecorded", "Sem registro")
                : block.names.joined(separator: ", ") + " · " + block.recorded.journalDuration
            return span + "   " + detail
        }
        return heading + "\n\n" + lines.joined(separator: "\n")
    }
}

struct JournalView: View {
    @ObservedObject var model: Monitor
    let timeline: (DateInterval) -> Void
    @State private var tab = 0
    @State private var date = Date.now
    @State private var kind: JournalEntry.Kind?
    @State private var entries = [JournalEntry]()
    @State private var draft: JournalDraft?
    @State private var editing: JournalEdit?
    @State private var query = ""
    @State private var submitted = ""
    @State private var hits = [JournalHit]()
    @State private var loading = false
    @State private var expanded = false
    @State private var exporting = false
    @State private var activities: JournalDraft?

    private struct Request: Equatable {
        let revision: Int
        let tab: Int
        let date: Date
        let kind: JournalEntry.Kind?
        let query: String
    }
    private var request: Request {
        Request(revision: model.revision, tab: tab, date: date, kind: kind, query: submitted)
    }

    private func new(_ kind: JournalEntry.Kind) {
        let now = Date()
        let cal = Calendar.current
        let start: Date
        let end: Date
        switch kind {
        case .capsule:
            start = now
            end = cal.date(byAdding: .month, value: 1, to: now) ?? now.addingTimeInterval(86400)
        case .phase:
            start = cal.date(byAdding: .month, value: -1, to: now) ?? now.addingTimeInterval(-86400)
            end = now
        case .milestone:
            start = tab == 0 ? min(date, now) : now
            end = start.addingTimeInterval(1)
        case .note:
            end = tab == 0 ? min(date, now) : now
            start = end.addingTimeInterval(-1800)
        case .daily: return
        }
        editing = JournalEdit(JournalEntry(kind, start: start, end: end))
    }

    private var tools: some View {
        HStack {
            Picker(l("View", "Exibir"), selection: $tab) {
                Text(l("Day", "Dia")).tag(0)
                Text(l("Entries", "Registros")).tag(1)
                Text(l("Search", "Buscar")).tag(2)
                Text(l("Phases", "Fases")).tag(3)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 422)
            Spacer()
            Menu {
                ForEach(JournalEntry.Kind.allCases.filter { $0 != .daily }, id: \.self) { choice in
                    Button {
                        new(choice)
                    } label: {
                        Label(choice.title, systemImage: choice.symbol)
                    }
                }
            } label: {
                Label(l("New entry", "Novo registro"), systemImage: "plus")
            }.fixedSize()
        }
    }

    private func row(_ entry: JournalEntry) -> some View {
        let sealed = entry.sealed(at: Date.now)
        let label = sealed ? l("Opens ", "Abre em ") + displayDate(entry.end) : entry.text
        return Button {
            editing = JournalEdit(entry, existing: true)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: sealed ? "lock" : entry.kind.symbol).foregroundStyle(Color.sea).frame(width: 24)
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.kind.title + " · " + displayDate(entry.start)).font(.caption).foregroundStyle(
                        Color.quiet)
                    Text(label).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Color.faint)
            }.padding(10)
        }.buttonStyle(HoverButton())
    }

    @ViewBuilder private var day: some View {
        HStack {
            DatePicker(l("Date", "Data"), selection: $date, in: ...Date.now, displayedComponents: .date)
                .fixedSize()
            Button(l("Today", "Hoje")) { date = .now }
            Spacer()
            if let draft {
                Button {
                    exporting = true
                } label: {
                    Label("Obsidian…", systemImage: "square.and.arrow.up")
                }.help(l("Export selected notes to Markdown", "Exportar notas selecionadas em Markdown"))
                let existing = entries.first { $0.kind == .daily && $0.start == draft.range.start }
                Button {
                    if let existing {
                        editing = JournalEdit(existing, existing: true)
                    } else {
                        editing = JournalEdit(
                            JournalEntry(
                                .daily, start: draft.range.start, end: draft.range.end, text: draft.summary()))
                    }
                } label: {
                    Label(
                        existing == nil ? l("Create draft", "Criar rascunho") : l("Edit journal", "Editar diário"),
                        systemImage: "square.and.pencil")
                }.buttonStyle(.borderedProminent).disabled(draft.range.duration < 0.001)
            }
        }
        if let draft {
            HStack {
                stat(l("Recorded", "Registrado"), draft.recorded.journalDuration, "clock")
                stat(
                    l("Unrecorded", "Sem registro"), draft.missing.journalDuration,
                    "clock.badge.questionmark")
            }
            if !entries.isEmpty {
                panel(l("On this day", "Neste dia")) { ForEach(entries) { row($0) } }
            }
            panel(l("Activity outline", "Resumo de atividade")) {
                if !draft.activities.isEmpty {
                    Button {
                        activities = draft
                    } label: {
                        Label(
                            l("Review activities and tags", "Revisar atividades e etiquetas"),
                            systemImage: "checklist")
                    }
                }
                hint(
                    l(
                        "Gaps of five minutes or more separate blocks. Every gap counts as unrecorded. Drafts are saved only after review.",
                        "Intervalos a partir de cinco minutos separam os blocos. Toda lacuna conta como tempo sem registro. Você revisa antes de salvar."
                    ))
                let blocks = Array(draft.blocks.prefix(expanded ? draft.blocks.count : 10))
                ForEach(blocks, id: \.range.start) { block in
                    HStack(spacing: 16) {
                        Image(systemName: block.gap ? "circle.dotted" : "circle.fill")
                            .foregroundStyle(block.gap ? Color.faint : Color.sea).frame(width: 16)
                        Text(block.range.start.formatted(.dateTime.locale(uiLocale).hour().minute()))
                            .monospacedDigit().frame(minWidth: 65, alignment: .leading)
                        Text(block.gap ? l("Unrecorded", "Sem registro") : block.names.joined(separator: ", "))
                            .lineLimit(1).foregroundStyle(block.gap ? Color.quiet : Color.ink)
                        Spacer()
                        Text((block.gap ? block.range.duration : block.recorded).elapsed).monospacedDigit()
                        Button {
                            editing = JournalEdit(.init(.note, start: block.range.start, end: block.range.end))
                        } label: {
                            Image(systemName: "note.text.badge.plus")
                        }.accessibilityLabel(l("Add time note", "Adicionar nota ao intervalo"))
                            .help(l("Add time note", "Adicionar nota ao intervalo"))
                    }
                }
                if draft.blocks.count > 10 {
                    Button(expanded ? l("Less", "Menos") : l("Show all", "Ver tudo")) { expanded.toggle() }
                }
            }
        }
    }

    @ViewBuilder private var library: some View {
        Picker(l("Type", "Tipo"), selection: $kind) {
            Text(l("All entries", "Todos os registros")).tag(JournalEntry.Kind?.none)
            ForEach(JournalEntry.Kind.allCases, id: \.self) { type in Text(type.title).tag(Optional(type)) }
        }.frame(maxWidth: 360)
        if entries.isEmpty && !loading {
            ContentUnavailableView(l("No entries yet", "Nenhum registro ainda"), systemImage: "book.closed")
        } else if !entries.isEmpty {
            panel(l("Latest entries", "Registros recentes")) {
                ForEach(entries) { row($0) }
                if entries.count == 100 { hint(l("Showing the latest 100.", "Exibindo os 100 mais recentes.")) }
            }
        }
    }

    @ViewBuilder private var search: some View {
        panel(l("Find the earliest records", "Encontre os primeiros registros")) {
            HStack {
                TextField(l("When did I start learning Swift?", "Quando comecei a aprender Swift?"), text: $query)
                    .textFieldStyle(.roundedBorder).onSubmit { submitted = query }
                Button(l("Search", "Buscar")) { submitted = query }.disabled(JournalHit.topic(query).isEmpty)
            }
            hint(
                l(
                    "Search entries, apps, categories, tags and projects. Your first recorded match may be later than your actual start.",
                    "Busque em registros, apps, categorias, etiquetas e projetos. A primeira ocorrência registrada pode ser posterior ao início real."
                ))
        }
        if !submitted.isEmpty && !loading {
            if hits.isEmpty {
                ContentUnavailableView.search(text: submitted)
            } else {
                panel(l("Earliest matches · up to 50", "Primeiras ocorrências · até 50")) {
                    ForEach(hits) { hit in
                        if let entry = hit.entry {
                            row(entry)
                        } else {
                            Button {
                                timeline(.init(start: hit.start, end: hit.end))
                            } label: {
                                HStack {
                                    Image(systemName: "app").foregroundStyle(Color.sky)
                                    Text(hit.text).lineLimit(1)
                                    Spacer()
                                    Text(displayDate(hit.start)).foregroundStyle(Color.quiet)
                                    Image(systemName: "arrow.up.right")
                                }.padding(10)
                            }.buttonStyle(HoverButton()).help(l("Open timeline", "Abrir linha do tempo"))
                        }
                    }
                }
            }
        }
    }

    private func load(_ key: Request) async {
        let store = model.store
        let labels = Dictionary(
            uniqueKeysWithValues: Set(model.apps.values.map(\.category)).map { ($0, categoryName($0)) })
        draft = nil
        entries = []
        hits = []
        expanded = false
        loading = true
        let job = Task.detached(priority: .userInitiated) {
            () throws -> (JournalDraft?, [JournalEntry], [JournalHit]) in
            switch key.tab {
            case 0:
                guard let full = Calendar.current.dateInterval(of: .day, for: key.date) else {
                    throw HistoryError.invalid
                }
                let span = DateInterval(start: full.start, end: max(full.start, min(Date.now, full.end)))
                let draft = JournalDraft(try store.dashboard(span), during: span)
                let all = try store.journalForDay(full)
                return (draft, all, [])
            case 1: return (nil, try store.journal(key.kind), [])
            case 2: return (nil, [], try store.searchJournal(key.query, categories: labels))
            default: return (nil, try store.journal(.phase), [])
            }
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await job.value
            } onCancel: {
                job.cancel()
            }
            guard !Task.isCancelled && request == key else { return }
            (draft, entries, hits) = result
            #if DEBUG
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_ACTIVITIES"] == "1" {
                    activities = draft
                }
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_MARKDOWN"] == "1" && draft != nil {
                    exporting = true
                }
            #endif
        } catch is CancellationError { return } catch {
            if !Task.isCancelled { model.errorMessage = error.localizedDescription }
        }
        if !Task.isCancelled { loading = false }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let activities {
                ActivityReviewView(model: model, draft: activities) { self.activities = nil }
            } else {
                tools
                if loading { ProgressView().controlSize(.small) }
                switch tab {
                case 0: day
                case 1: library
                case 2: search
                default:
                    PhaseView(model: model, phases: entries, edit: { editing = JournalEdit($0, existing: true) })
                }
            }
        }
        .sheet(isPresented: $exporting) {
            if let draft {
                NoteExport(model: model, draft: draft, entries: entries.filter { !$0.sealed(at: .now) })
            }
        }
        .sheet(item: $editing) { JournalEditor(model: model, edit: $0) }
        .task(id: request) { await load(request) }
        #if DEBUG
            .onAppear {
                if model.preview {
                    let env = ProcessInfo.processInfo.environment
                    tab = Int(env["CHRONA_JOURNAL"] ?? "") ?? 0
                    if let day = Calendar.current.date(byAdding: .day, value: -2, to: .now) { date = day }
                    query = "Swift"
                    submitted = query
                }
            }
        #endif
    }
}

private struct PhaseView: View {
    @ObservedObject var model: Monitor
    let phases: [JournalEntry]
    let edit: (JournalEntry) -> Void
    @State private var first = ""
    @State private var second = ""
    @State private var loaded: Comparison?
    @State private var byApp = false
    @State private var failed: Request?
    @State private var limit = 6

    private struct Request: Sendable, Equatable {
        let left, right: JournalEntry?
        let focus, revision: Int
    }

    private struct Comparison: Sendable {
        let key: Request
        let asOf: Date
        let left, right: PhaseSummary?
        let categories, applications: [PhaseSummary.Change]
    }

    private var request: Request {
        Request(
            left: phases.first { $0.id == first }, right: phases.first { $0.id == second },
            focus: model.focus, revision: model.revision)
    }

    private func column(_ selected: Binding<String>, except other: String, result: PhaseSummary?, marker: String)
        -> some View
    {
        VStack(alignment: .leading, spacing: 10) {
            Picker(l("Phase ", "Fase ") + marker, selection: selected) {
                Text(l("Select", "Selecionar")).tag("")
                ForEach(phases.filter { $0.id != other }) { phase in
                    Text(phase.text).tag(phase.id)
                }
            }
            if let phase = phases.first(where: { $0.id == selected.wrappedValue }) {
                Text(displayDate(phase.start) + " – " + displayDate(phase.end)).font(.caption).foregroundStyle(
                    Color.quiet)
                if let value = result {
                    LabeledContent(l("Recorded", "Registrado"), value: value.total.elapsed)
                    LabeledContent(l("Daily average", "Média diária"), value: value.average.elapsed)
                    LabeledContent(l("Active days", "Dias ativos"), value: "\(value.days) / \(value.length)")
                    LabeledContent(l("Focus", "Foco"), value: value.focus.elapsed)
                    LabeledContent(l("App switches", "Trocas de app"), value: "\(value.switches)")
                    LabeledContent(
                        l("Top category", "Principal categoria"), value: value.top.map(categoryName) ?? "—")
                } else if phase.start > .now {
                    hint(l("This phase has not started.", "Esta fase ainda não começou."))
                } else if failed == request {
                    hint(l("Unable to load this comparison.", "Não foi possível carregar a comparação."))
                } else {
                    ProgressView().controlSize(.small)
                }
                Button(l("Edit phase", "Editar fase")) { edit(phase) }
                    .accessibilityLabel(l("Edit phase", "Editar fase") + " · " + phase.text)
            }
        }.padding(16).surface()
    }

    var body: some View {
        let key = request
        let comparison = loaded?.key == key ? loaded : nil
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                hint(
                    l(
                        "Daily averages include days with no activity.",
                        "As médias diárias incluem dias sem registro."))
                Spacer()
                Button {
                    let saved = first
                    first = second
                    second = saved
                } label: {
                    Label(l("Swap", "Inverter"), systemImage: "arrow.left.arrow.right")
                }
                .disabled(key.left == nil || key.right == nil)
            }
            if phases.isEmpty {
                ContentUnavailableView(
                    l("Add a phase under New entry", "Adicione uma fase em Novo registro"), systemImage: "calendar"
                )
            } else {
                HStack(alignment: .top) {
                    column($first, except: second, result: comparison?.left, marker: "A")
                    column($second, except: first, result: comparison?.right, marker: "B")
                }
                if let comparison, comparison.left != nil, comparison.right != nil {
                    changes(byApp ? comparison.applications : comparison.categories)
                }
            }
        }.onChange(of: phases, initial: true) {
            guard !phases.isEmpty else { return }
            if !phases.contains(where: { $0.id == first }) {
                first = phases.last(where: { $0.id != second })?.id ?? ""
            }
            if !phases.contains(where: { $0.id == second }) {
                second = phases.first(where: { $0.id != first })?.id ?? ""
            }
        }
        .task(id: key) { await refresh(key) }
        #if DEBUG
            .onAppear {
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_PHASE_APPS"] != nil {
                    byApp = true
                }
            }
        #endif
    }

    private func changes(_ rows: [PhaseSummary.Change]) -> some View {
        panel(l("Daily change · A → B", "Variação diária · A → B")) {
            Picker(l("Group by", "Agrupar por"), selection: $byApp) {
                Text(Page.categories.title).tag(false)
                Text(Page.applications.title).tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width: 280)
                .accessibilityLabel(l("Group by", "Agrupar por")).onChange(of: byApp) { limit = 6 }
            if rows.isEmpty {
                hint(l("No visible activity in these phases.", "Sem atividade visível nessas fases."))
            } else {
                HStack {
                    Text(l("Daily average", "Média diária"))
                    Spacer()
                    Text("A").frame(width: 86, alignment: .trailing)
                    Text("B").frame(width: 86, alignment: .trailing)
                    Text(l("Change", "Variação")).frame(width: 100, alignment: .trailing)
                }.font(.caption).foregroundStyle(Color.quiet)
                ForEach(rows.prefix(limit)) { item in
                    let delta = item.difference
                    let diff = abs(delta) < 0.5 ? "—" : (delta > 0 ? "+" : "−") + abs(delta).elapsed
                    let label = byApp ? model.apps[item.id]?.name ?? item.id : categoryName(item.id)
                    HStack {
                        Text(label).lineLimit(1).help(label)
                        Spacer()
                        Text(item.before.elapsed).frame(width: 86, alignment: .trailing)
                        Text(item.after.elapsed).frame(width: 86, alignment: .trailing)
                        Text(diff).foregroundStyle(delta > 0 ? Color.lilac : Color.sea)
                            .frame(width: 100, alignment: .trailing)
                    }.monospacedDigit().accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            label + " · A " + item.before.elapsed + " · B " + item.after.elapsed
                                + l(" · Change ", " · Variação ") + diff)
                }
                if rows.count > limit {
                    Button(l("Show more", "Mostrar mais")) { limit += 20 }
                }
            }
        }
    }

    private func refresh(_ key: Request) async {
        failed = nil
        limit = 6
        let cached = loaded
        loaded = nil
        guard key.left != nil || key.right != nil else { return }
        let store = model.store
        let job = Task.detached(priority: .userInitiated) {
            let now = Date()
            let calendar = Calendar.current
            func load(_ entry: JournalEntry?) throws -> PhaseSummary? {
                try Task.checkCancellation()
                guard let entry, entry.start < now else { return nil }
                if let cached, cached.key.revision == key.revision, cached.key.focus == key.focus,
                    entry.end <= cached.asOf
                {
                    if cached.key.left == entry, let summary = cached.left { return summary }
                    if cached.key.right == entry, let summary = cached.right { return summary }
                }
                return try PhaseSummary(store: store, phase: entry, focus: key.focus, now: now, calendar: calendar)
            }
            let left = try load(key.left)
            let right = try load(key.right)
            let groups = try left.flatMap { try right?.changes(from: $0, byApp: false) } ?? []
            let apps = try left.flatMap { try right?.changes(from: $0, byApp: true) } ?? []
            return Comparison(
                key: key, asOf: now, left: left, right: right, categories: groups, applications: apps)
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await job.value
            } onCancel: {
                job.cancel()
            }
            guard !Task.isCancelled && request == key else { return }
            loaded = result
        } catch {
            guard !Task.isCancelled && request == key else { return }
            failed = key
        }
    }
}

private struct NoteExport: View {
    @ObservedObject var model: Monitor
    let draft: JournalDraft
    let entries: [JournalEntry]
    @State private var selected = Set<String>()
    @State private var summary = false
    @State private var details = false
    @State private var error = ""
    @State private var saved: URL?
    @Environment(\.dismiss) private var dismiss

    private var markdown: String {
        var text: String?
        if summary {
            text =
                details
                ? draft.summary()
                : l("Recorded", "Registrado") + " · " + draft.recorded.journalDuration + "\n"
                    + l("Unrecorded", "Sem registro") + " · " + draft.missing.journalDuration
        }
        return JournalMarkdown.document(
            date: studioDate(draft.range.start), summary: text,
            entries: entries, selected: selected
        ) { $0.title }
    }
    private func save() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = l("Save here", "Salvar aqui")
        let generation = model.hub.generation
        let output = markdown
        guard panel.runModal() == .OK, let folder = panel.url, !model.preview, !model.hub.locked,
            model.hub.generation == generation, model.enabled, !model.professional
        else { return }
        do { saved = try JournalMarkdown.write(output, to: folder, day: draft.range.start) } catch {
            self.error = error.localizedDescription
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Obsidian · Markdown").font(.title2.bold())
            hint(
                l(
                    "Choose a vault or any folder. A new plain text note stays there after export. Vault sync and plugins may share the contents.",
                    "Escolha um cofre ou uma pasta. A nova nota fica em texto simples após a exportação. Sincronização e plugins podem compartilhar seu conteúdo."
                ))
            if let saved {
                Label(saved.lastPathComponent, systemImage: "checkmark.circle")
                Button(l("Show in Finder", "Mostrar no Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([saved])
                }
                Spacer()
            } else {
                Toggle(l("Include daily totals", "Incluir totais do dia"), isOn: $summary)
                Toggle(
                    l("Include times and app names", "Incluir horários e nomes de apps"),
                    isOn: Binding(get: { summary && details }, set: { details = $0 })
                ).disabled(!summary)
                if !entries.isEmpty {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(entries) { entry in
                                Toggle(
                                    isOn: Binding(
                                        get: { selected.contains(entry.id) },
                                        set: {
                                            if $0 { selected.insert(entry.id) } else { selected.remove(entry.id) }
                                        })
                                ) {
                                    Text(entry.kind.title + " · " + entry.text).lineLimit(2)
                                }
                            }
                        }
                    }.frame(maxHeight: 120)
                }
                Text(l("File preview", "Prévia do arquivo")).font(.headline)
                ScrollView {
                    Text(
                        verbatim: markdown.isEmpty
                            ? l("Select a summary or note.", "Escolha um resumo ou uma nota.") : markdown
                    )
                    .font(.caption.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }.padding(10).background(Color.control, in: RoundedRectangle(cornerRadius: 10))
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }
            HStack {
                Spacer()
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
                if saved == nil {
                    Button(l("Choose vault folder…", "Escolher pasta do cofre…")) { save() }
                        .disabled(markdown.isEmpty || model.preview).buttonStyle(.borderedProminent)
                }
            }
        }.padding(22).frame(width: 540, height: 510).background(Color.surface)
            .onAppear { if model.preview { summary = true } }
    }
}
