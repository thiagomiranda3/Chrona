import ChronaCore
import SwiftUI

struct LinearIssueView: View {
    @ObservedObject var model: Monitor
    let plan: WorkPlan
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var title = ""
    @State private var teams = [LinearIssue.Team]()
    @State private var choice: UUID?
    @State private var review: LinearIssue?
    @State private var pending: Task<Void, Never>?
    @State private var message = ""
    @State private var finished = false

    private var allowed: Bool {
        model.professional && model.enabled && model.unlocked && !model.hub.locked
            && !model.preview && !model.changingHistory
    }
    private var draft: LinearIssue? {
        guard let team = teams.first(where: { $0.id == choice }) else { return nil }
        return try? LinearIssue(plan, team: team, title: title)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(l("New Linear issue", "Nova tarefa no Linear"), systemImage: "square.and.arrow.up")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(verbatim: "api.linear.app").font(.callout.monospaced()).foregroundStyle(.secondary)
            }
            Divider()
            if let review {
                LabeledContent(l("Team", "Equipe"), value: review.team.name)
                Text(verbatim: review.team.id.uuidString).font(.callout.monospaced()).foregroundStyle(.secondary)
                Text(verbatim: review.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                if !finished {
                    hint(
                        l(
                            "Create one issue visible to the Linear team. Only the title and team ID are submitted. Chrona links the issue to your local task. Notes, files and hours stay on this Mac.",
                            "A equipe do Linear poderá ver a tarefa. Só o título e o ID da equipe serão enviados. O Chrona vincula a tarefa local à nova tarefa do Linear. Notas, arquivos e horas ficam neste Mac."
                        ))
                }
            } else if !finished {
                fields.disabled(pending != nil)
            }
            if !message.isEmpty { Text(message).textSelection(.enabled) }
            Divider()
            HStack {
                Button(
                    pending != nil
                        ? l("Stop waiting", "Parar de aguardar")
                        : (finished ? l("Done", "Concluir") : l("Cancel", "Cancelar"))
                ) { close() }
                .keyboardShortcut(.cancelAction)
                Spacer()
                if pending != nil {
                    ProgressView().controlSize(.small)
                } else if !finished {
                    if let review {
                        Button(l("Back", "Voltar")) { self.review = nil }
                        Button(l("Create in Linear", "Criar no Linear")) { run(review) }
                            .buttonStyle(.borderedProminent).disabled(!allowed || token.isEmpty)
                    } else if teams.isEmpty {
                        Button(l("Load teams", "Consultar equipes")) { run(nil) }
                            .disabled(!allowed || token.isEmpty)
                    } else {
                        Button(l("Disconnect", "Desconectar")) { reset() }
                        Button(l("Review", "Revisar")) { review = draft }
                            .disabled(!allowed || draft == nil)
                    }
                }
            }
        }
        .padding(20).frame(width: 512).fixedSize(horizontal: false, vertical: true)
        .background(Color.surface).textFieldStyle(.roundedBorder)
        .interactiveDismissDisabled(pending != nil)
        .onChange(of: allowed) {
            if !allowed {
                reset()
                dismiss()
            }
        }
        .onDisappear { reset() }
        .onAppear {
            title = plan.title
            #if DEBUG
                if model.preview, let step = ProcessInfo.processInfo.environment["CHRONA_NEW_ISSUE"], step != "team" {
                    let data = Data(#"{"name":"Design","id":"11111111-1111-1111-1111-111111111111"}"#.utf8)
                    if let team = try? JSONDecoder().decode(LinearIssue.Team.self, from: data) {
                        if step == "review" {
                            review = try? LinearIssue(plan, team: team, title: plan.title)
                        } else {
                            teams = [team]
                            choice = team.id
                        }
                    }
                }
            #endif
        }
    }

    @ViewBuilder private var fields: some View {
        if teams.isEmpty {
            hint(
                l(
                    "Use a personal Linear key restricted to the intended teams with read and issue creation permissions. Loading team names and IDs sends no task details. Chrona does not save the key.",
                    "Use uma chave pessoal do Linear limitada às equipes desejadas, com leitura e criação de tarefas. A consulta de nomes e IDs das equipes não envia dados da tarefa. A chave não é salva."
                ))
            SecureField(l("Personal API key", "Chave pessoal da API"), text: $token)
                .accessibilityLabel(l("Personal API key", "Chave pessoal da API"))
        } else {
            Picker(l("Team", "Equipe"), selection: $choice) {
                Text(l("Choose a team", "Escolha uma equipe")).tag(UUID?.none)
                ForEach(teams) { team in
                    Text(verbatim: team.name + " · " + String(team.id.uuidString.prefix(8))).tag(Optional(team.id))
                }
            }
            TextField(l("Issue title", "Título da tarefa"), text: $title, axis: .vertical)
                .lineLimit(1...4).accessibilityLabel(l("Issue title", "Título da tarefa"))
            hint(
                l(
                    "Edit the shared title here. Your local title stays unchanged.",
                    "Edite o título que será enviado. O título local continua igual."))
        }
    }

    private func reset() {
        pending?.cancel()
        pending = nil
        token = ""
        teams = []
        choice = nil
        review = nil
        message = ""
    }
    private var uncertain: String {
        l(
            "The issue may already exist. Check Linear before trying again.",
            "A tarefa pode já existir. Confira o Linear antes de tentar novamente.")
    }

    private func close() {
        if let pending {
            pending.cancel()
            self.pending = nil
            token = ""
            finished = true
            message = review == nil ? l("Check canceled.", "Consulta cancelada.") : uncertain
        } else {
            reset()
            dismiss()
        }
    }

    private func run(_ confirmed: LinearIssue?) {
        guard allowed, !token.isEmpty, pending == nil, !finished else { return }
        let key = token
        if confirmed != nil { token = "" }
        message = ""
        pending = Task {
            defer { pending = nil }
            guard !Task.isCancelled, allowed else { return }
            do {
                if let confirmed {
                    let receipt = try await confirmed.create(in: model.store, token: key)
                    guard allowed, !Task.isCancelled else { return }
                    finished = true
                    message =
                        receipt.identifier + " · "
                        + (receipt.linked
                            ? l("Created and linked", "Criada e vinculada")
                            : l(
                                "Created in Linear. The local link failed.",
                                "Criada no Linear. Falha ao vincular a tarefa local."))
                    model.revision += 1
                } else {
                    let available = try await LinearIssue.teams(in: model.store, for: plan, token: key)
                    guard allowed, !Task.isCancelled else { return }
                    teams = available
                    if teams.isEmpty { message = l("No teams available.", "Nenhuma equipe disponível.") }
                }
            } catch {
                guard allowed, !Task.isCancelled else { return }
                finished = confirmed != nil
                switch error {
                case LinearIssue.Failure.uncertain: message = uncertain
                case LinearIssue.Failure.changed:
                    message = l(
                        "Task or team changed. Review again.", "A tarefa ou a equipe mudou. Revise novamente.")
                default:
                    message = l(
                        "Check your key and permissions. No issue was created.",
                        "Confira a chave e as permissões. Nenhuma tarefa foi criada.")
                }
            }
        }
    }
}
