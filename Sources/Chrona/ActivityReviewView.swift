import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

private func suggestedActivity(_ category: String?) -> String {
    switch category {
    case "Development", "Infrastructure", "Databases": l("Software development", "Desenvolvimento de software")
    case "Communication": l("Messages and replies", "Mensagens e respostas")
    case "Meetings": l("Meetings", "Reuniões")
    case "Browsing": l("Web browsing", "Navegação na web")
    case "Education": l("Study", "Estudo")
    case "Reference", "News": l("Reading and research", "Leitura e pesquisa")
    case "Productivity", "Organization": l("Organization and planning", "Organização e planejamento")
    case "Design", "Photo Video", "Video", "Creation": l("Creative work", "Criação visual")
    case "Games", "Entertainment", "Music": l("Leisure", "Lazer")
    case "Finance": l("Finances", "Finanças")
    case nil: l("Mixed activity", "Atividade mista")
    default: l("Personal activity", "Atividade pessoal")
    }
}

struct ActivityReviewView: View {
    @ObservedObject var model: Monitor
    let draft: JournalDraft
    let close: () -> Void
    @State private var rows: [ActivityDraft]
    @State private var times = false
    @State private var apps = false
    @State private var tags = false
    @State private var reviewing = false
    @State private var failure = ""
    @State private var note: JournalEntry?
    @State private var limit = 12
    @State private var discard = false
    init(model: Monitor, draft: JournalDraft, close: @escaping () -> Void) {
        self.model = model
        self.draft = draft
        self.close = close
        _rows = State(
            initialValue: draft.activities.map { ActivityDraft($0, title: suggestedActivity($0.category)) })
    }

    private var picked: [ActivityDraft] { rows.filter(\.included) }
    private func preview() {
        do {
            note = try ActivityDraft.note(rows, locale: uiLocale, times: times, apps: apps, tags: tags)
            reviewing = true
            failure = ""
        } catch {
            failure = l(
                "Select fewer items and check their titles and tags.",
                "Selecione menos itens e confira os títulos e as etiquetas.")
        }
    }
    private func verified(_ row: JournalEntry) throws -> Data {
        guard model.enabled, model.unlocked, !model.professional, !model.changingHistory, row.valid else {
            throw HistoryError.invalid
        }
        let current = JournalDraft(try model.store.dashboard(draft.range), during: draft.range)
        let ids = Set(picked.map(\.id))
        guard current.activities.filter({ ids.contains($0.id) }) == picked.map(\.activity) else {
            throw ProtectionError.changed
        }
        return Data(row.text.utf8)
    }
    private func save(_ item: JournalEntry, file: Bool) {
        do {
            if file {
                try saveDocument("Chrona.txt", type: .plainText) { try verified(item) }
            } else {
                _ = try verified(item)
                try model.store.saveJournal(item)
                model.revision += 1
                close()
            }
        } catch {
            failure = l(
                "Could not save. Check the text or reopen the activity list if the day changed.",
                "Não foi possível salvar. Confira o texto ou reabra a lista se o dia mudou.")
        }
    }
    private func evidence(_ item: JournalDraft.Activity) -> String {
        let time = item.range.start.formatted(.dateTime.locale(uiLocale).hour().minute())
        var fields = [time, item.names.joined(separator: ", ")]
        if let category = item.category {
            fields.append(
                categoryName(category) + " " + item.share.formatted(.percent.precision(.fractionLength(0))))
        }
        return fields.joined(separator: " · ")
    }
    private func card(_ index: Int) -> some View {
        let item = rows[index].activity
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Toggle(isOn: $rows[index].included) { Text(evidence(item)).lineLimit(1) }.toggleStyle(.checkbox)
                Spacer()
                Text(item.recorded.elapsed).fontWeight(.medium).monospacedDigit()
            }
            HStack {
                TextField(l("Activity", "Atividade"), text: $rows[index].title)
                    .accessibilityLabel(l("Activity title", "Título da atividade"))
                TextField(l("Tags", "Etiquetas"), text: $rows[index].tags)
                    .accessibilityLabel(l("Tags", "Etiquetas"))
            }.textFieldStyle(.roundedBorder)
        }.padding(14).surface()
    }
    @ViewBuilder private var select: some View {
        hint(
            l(
                "Review local suggestions. Titles follow the main activity in each block. Only selected items enter the preview.",
                "Revise as sugestões locais. Os títulos seguem a atividade predominante em cada bloco. Só os itens marcados entram na prévia."
            ))
        HStack {
            Toggle(l("Times", "Horários"), isOn: $times)
            Toggle(l("App names", "Nomes dos apps"), isOn: $apps)
            Toggle(l("Tags", "Etiquetas"), isOn: $tags)
            Spacer()
            Text(String(picked.count) + " · " + picked.reduce(0.0) { $0 + $1.activity.recorded }.elapsed)
                .monospacedDigit()
            Button(l("Preview", "Prévia")) { preview() }.disabled(picked.isEmpty || !picked.allSatisfy(\.valid))
                .buttonStyle(.borderedProminent)
        }.toggleStyle(.checkbox)
        ForEach(rows.indices.prefix(limit), id: \.self) { i in card(i) }
        if rows.count > limit { Button(l("Show more", "Mostrar mais")) { limit += 12 } }
    }
    @ViewBuilder private var output: some View {
        if let note {
            hint(
                l(
                    "The file contains exactly this text. A journal note also keeps the start and end of the selected interval. Going back resets text edits.",
                    "O arquivo contém exatamente este texto. Uma nota do diário também guarda o início e o fim do intervalo selecionado. Voltar descarta as edições do texto."
                ))
            TextEditor(text: Binding(get: { self.note?.text ?? "" }, set: { self.note?.text = $0 }))
                .font(.body).frame(minHeight: 180).padding(10).surface()
                .accessibilityLabel(l("Final text", "Texto final"))
            HStack {
                Button(l("Back", "Voltar")) {
                    reviewing = false
                    failure = ""
                }
                Spacer()
                Button(l("Save text…", "Salvar texto…")) { save(note, file: true) }.disabled(!note.valid)
                Button(l("Save note", "Salvar nota")) { save(note, file: false) }.disabled(!note.valid)
                    .buttonStyle(.borderedProminent)
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label(l("Activities", "Atividades"), systemImage: "checklist").sectionTitle()
                Text(studioDate(draft.range.start)).foregroundStyle(Color.quiet)
                Spacer()
                Button(l("Close", "Fechar")) { if picked.isEmpty { close() } else { discard = true } }
                    .confirmationDialog(l("Discard review?", "Descartar revisão?"), isPresented: $discard) {
                        Button(l("Discard", "Descartar"), role: .destructive, action: close)
                    }
            }
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
            if reviewing { output } else { select }
        }
    }
}
