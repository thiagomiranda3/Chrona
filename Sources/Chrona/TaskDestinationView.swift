import ChronaCore
import SwiftUI

struct TaskDraft: Identifiable {
    let id = UUID()
    let plan: WorkPlan
    let source: PlanImport.Source
}

struct TaskDestinationView: View {
    @ObservedObject var model: Monitor
    let draft: TaskDraft
    @Environment(\.dismiss) private var dismiss
    @State private var identifier = ""
    @State private var token = ""
    @State private var title = ""
    @State private var review: TaskDestination?
    @State private var pending: Task<Void, Never>?
    @State private var acknowledged = false
    @State private var message = ""
    @State private var finished = false
    private var notion: Bool { draft.source == .notion }
    private var todoist: Bool { draft.source == .todoist }
    private var asana: Bool { draft.source == .asana }
    private var name: String { todoist ? "Todoist" : draft.source.name }
    private var destination: String {
        if notion { return l("Data source ID", "ID da fonte de dados") }
        return asana || todoist ? l("Project ID", "ID do projeto") : l("List ID", "ID da lista")
    }
    private var allowed: Bool {
        model.professional && model.enabled && model.unlocked && !model.hub.locked && !model.changingHistory
            && !model.preview
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(
                    (notion ? l("New page", "Nova página") : l("New task", "Nova tarefa")) + " · " + name,
                    systemImage: "square.and.arrow.up"
                )
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(verbatim: draft.source.connectionHost ?? "").font(.callout.monospaced()).foregroundStyle(
                    .secondary)
            }
            Divider()
            if let review {
                confirmation(review)
            } else {
                setup.disabled(pending != nil)
            }
            if !message.isEmpty {
                Text(message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            actions
        }.padding(22).frame(width: 506).background(Color.page)
            .onDisappear { clear() }
            .onChange(of: allowed) {
                if !allowed {
                    clear()
                    dismiss()
                }
            }
            .onAppear {
                title = draft.plan.title
                #if DEBUG
                    if model.preview, let key = ProcessInfo.processInfo.environment["CHRONA_TASK_DESTINATION"] {
                        identifier = notion ? "8891ef2a-f013-458c-b622-d7a46830a34e" : "123"
                        if key.hasSuffix("Review") {
                            var sample =
                                asana
                                ? #"{"data":{"gid":"123","name":"Design","archived":false,"workspace":{"gid":"100","name":"Studio"}}}"#
                                : #"{"id":"123","name":"Design","archived":false,"space":{"id":"100","name":"Studio"}}"#
                            if todoist {
                                sample =
                                    #"{"id":"123","name":"Design","is_archived":false,"is_deleted":false,"is_frozen":false,"is_shared":true}"#
                            }
                            if notion {
                                sample =
                                    #"{"object":"data_source","id":"8891ef2a-f013-458c-b622-d7a46830a34e","in_trash":false,"parent":{"type":"database_id","database_id":"b986c023-e303-4b20-85ec-9ab12afade43"},"title":[{"plain_text":"Design"}],"properties":{"Task name":{"id":"title","type":"title","title":{}}}}"#
                            }
                            review = try? TaskDestination(
                                draft.source, id: identifier, response: Data(sample.utf8))
                        }
                    }
                #endif
            }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 11) {
            if notion {
                hint(
                    l(
                        "Use a Notion connection with read and insert access to this data source. Chrona creates a page containing only the reviewed title.",
                        "Use uma conexão do Notion com acesso de leitura e inserção na fonte de dados. A nova página terá apenas o título revisado."
                    ))
            } else if todoist {
                hint(
                    l(
                        "Use a Todoist API token and project ID. Remove @ from the title to avoid creating labels.",
                        "Use um token da API do Todoist e o ID do projeto. Remova @ do título para evitar a criação de etiquetas."
                    ))
            } else {
                hint(
                    asana
                        ? l(
                            "Use an Asana token with projects:read and tasks:write. Check the project before creating a task.",
                            "Use um token do Asana com projects:read e tasks:write. Confira o projeto antes de criar a tarefa."
                        )
                        : l(
                            "Use a ClickUp personal token. Lists with mandatory custom fields may require creation in ClickUp.",
                            "Use um token pessoal do ClickUp. Listas com campos obrigatórios podem exigir a criação no ClickUp."
                        ))
            }
            field(destination, $identifier)
            field(l("Outgoing title", "Título a enviar"), $title)
            let key = l("API token", "Token da API")
            Text(key).font(.headline).accessibilityHidden(true)
            SecureField("", text: $token).accessibilityLabel(key)
            hint(
                l(
                    "Checking reads destination details. The token stays in memory for this request and its confirmation.",
                    "A consulta lê os detalhes do destino. O token fica na memória para esta consulta e a confirmação."
                ))
        }
    }

    private func field(_ label: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.headline).accessibilityHidden(true)
            TextField("", text: value).accessibilityLabel(label)
        }
    }

    @ViewBuilder private func confirmation(_ value: TaskDestination) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let column = value.titleColumn {
                    detail(l("Database ID", "ID do banco de dados"), value.parentID)
                    detail(l("Data source", "Fonte de dados"), value.name + " · " + value.id)
                    detail(l("Title column", "Coluna de título"), column)
                } else {
                    if let shared = value.shared {
                        detail(
                            l("Sharing", "Compartilhamento"),
                            shared
                                ? l("Shared project", "Projeto compartilhado")
                                : l("No sharing reported", "Sem compartilhamento informado"))
                        if !value.parentID.isEmpty { detail(l("Workspace ID", "ID do espaço"), value.parentID) }
                    } else {
                        detail(asana ? "Workspace" : l("Space", "Espaço"), value.parent + " · " + value.parentID)
                    }
                    detail(
                        asana || todoist ? l("Project", "Projeto") : l("List", "Lista"),
                        value.name + " · " + value.id)
                }
                detail(l("Outgoing title", "Título a enviar"), title)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: notion ? 206 : 165)
        if !finished {
            if notion {
                hint(
                    l(
                        "Anyone with access to the destination may see this page. Notes, tracked time and client details stay here.",
                        "Quem tem acesso ao destino poderá ver a página. Notas, tempo e dados do cliente ficam aqui."
                    ))
            } else {
                hint(
                    l(
                        "People with access can see the task and may receive notifications. Only the title and destination are shared. Notes, time and client details stay here.",
                        "Quem tem acesso pode ver a tarefa e receber notificações. Só o título e o destino são enviados. Notas, tempo e dados do cliente ficam aqui."
                    ))
            }
            Toggle(l("I reviewed the destination and title", "Conferi o destino e o título"), isOn: $acknowledged)
                .disabled(pending != nil)
            if pending != nil {
                hint(l("Closing cannot undo a submitted task.", "Fechar não desfaz um envio já feito."))
            }
        }
    }

    private func detail(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.callout).foregroundStyle(Color.quiet)
            Text(verbatim: value).font(.headline).fixedSize(horizontal: false, vertical: true).textSelection(
                .enabled)
        }
    }

    private var actions: some View {
        HStack {
            Button(finished || (review != nil && pending != nil) ? l("Close", "Fechar") : l("Cancel", "Cancelar"))
            {
                clear()
                dismiss()
            }.keyboardShortcut(.cancelAction)
            Spacer()
            if pending != nil {
                ProgressView().controlSize(.small)
            } else if !finished {
                if let review {
                    Button(l("Back", "Voltar")) {
                        self.review = nil
                        message = ""
                        acknowledged = false
                    }
                    Button(notion ? l("Create page", "Criar página") : l("Create task", "Criar tarefa")) {
                        run(review)
                    }
                    .buttonStyle(.borderedProminent).disabled(!allowed || !acknowledged || token.isEmpty)
                } else {
                    Button(l("Check destination", "Conferir destino")) { run(nil) }
                        .disabled(!allowed || token.isEmpty || identifier.isEmpty || !validTitle)
                }
            }
        }
    }

    private var validTitle: Bool {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return (!todoist || !clean.contains("@")) && (1...175).contains(clean.count)
            && clean.rangeOfCharacter(from: .controlCharacters) == nil
            && clean.unicodeScalars.allSatisfy { !$0.properties.isBidiControl }
    }

    private func clear() {
        pending?.cancel()
        token = ""
        review = nil
        acknowledged = false
    }

    private func run(_ confirmed: TaskDestination?) {
        guard allowed, validTitle, pending == nil, !finished, !token.isEmpty,
            confirmed == nil || acknowledged
        else { return }
        let key = token
        let id = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if confirmed != nil { token = "" }
        message = ""
        pending = Task {
            defer { pending = nil }
            guard allowed && !Task.isCancelled else { return }
            do {
                if let confirmed {
                    let receipt = try await confirmed.create(
                        draft.plan, title: title, store: model.store, token: key)
                    guard allowed && !Task.isCancelled else { return }
                    finished = true
                    message =
                        receipt.id + " · "
                        + (receipt.linked
                            ? l("Created and linked", "Criada e vinculada")
                            : l("Created. The local link failed.", "Criada. Falha ao vincular à tarefa local."))
                    model.revision += 1
                } else {
                    let value = try await TaskDestination.check(
                        draft.source, id: id, plan: draft.plan, store: model.store, token: key)
                    guard allowed && !Task.isCancelled else { return }
                    review = value
                }
            } catch {
                guard allowed && !Task.isCancelled else { return }
                finished = confirmed != nil
                switch error {
                case IssueCreationFailure.uncertain:
                    message = l(
                        "The item may already exist. Check the service before trying again.",
                        "O item pode já existir. Confira no serviço antes de tentar novamente.")
                case IssueCreationFailure.changed:
                    message = l(
                        "The task or destination changed. Review it again.",
                        "A tarefa ou o destino mudou. Confira novamente.")
                default:
                    message = l("Check the ID, token and permissions.", "Confira o ID, o token e as permissões.")
                }
            }
        }
    }
}
