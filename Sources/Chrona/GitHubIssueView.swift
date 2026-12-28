import ChronaCore
import SwiftUI

struct GitHubIssueView: View {
    @ObservedObject var model: Monitor
    let plan: WorkPlan
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var name = ""
    @State private var title = ""
    @State private var review: GitHubIssueDraft?
    @State private var pending: Task<Void, Never>?
    @State private var message = ""
    @State private var finished = false
    @State private var acknowledged = false

    private var allowed: Bool {
        model.professional && model.enabled && model.unlocked && !model.hub.locked
            && !model.preview && !model.changingHistory
    }
    private var uncertain: String {
        l(
            "The issue may already exist. Check GitHub before trying again.",
            "A issue pode já existir. Confira o GitHub antes de tentar novamente.")
    }
    private var clean: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(l("New GitHub issue", "Nova issue no GitHub"), systemImage: "square.and.arrow.up")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(verbatim: "api.github.com").font(.callout.monospaced()).foregroundStyle(.secondary)
            }
            Divider()
            if let review {
                confirmation(review)
            } else if !finished {
                inputs.disabled(pending != nil)
            }
            if !message.isEmpty { Text(message).textSelection(.enabled) }
            Divider()
            buttons
        }
        .padding(20).frame(width: 526).fixedSize(horizontal: false, vertical: true)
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
                if model.preview, let step = ProcessInfo.processInfo.environment["CHRONA_GH_ISSUE"] {
                    name = "studio/design"
                    let data = Data(
                        #"{"id":42,"full_name":"studio/design","visibility":"public","archived":false,"disabled":false,"has_issues":true}"#
                            .utf8)
                    if step == "review",
                        let repo = try? JSONDecoder().decode(GitHubIssueDraft.Repository.self, from: data)
                    {
                        review = try? GitHubIssueDraft(plan, repo: repo, title: plan.title)
                    }
                }
            #endif
        }
    }

    @ViewBuilder private var inputs: some View {
        hint(
            l(
                "Use a fine-grained token for one repository with Issues write access. Chrona checks repository metadata without sending task details. The token is not saved.",
                "Use um token de acesso granular limitado a um repositório, com escrita em Issues. A consulta de metadados não envia dados da tarefa. O token não é salvo."
            ))
        TextField(l("Repository", "Repositório"), text: $name, prompt: Text(verbatim: "owner/repository"))
            .accessibilityLabel(l("GitHub repository", "Repositório do GitHub"))
        SecureField(l("Fine-grained token", "Token de acesso granular"), text: $token)
            .accessibilityLabel(l("Fine-grained token", "Token de acesso granular"))
        HStack {
            Text(l("Title to share", "Título a compartilhar")).font(.headline)
            Spacer()
            Text("\(clean.count) / 175").monospacedDigit().foregroundStyle(
                clean.count > 175 ? Color.rose : Color.quiet)
        }
        TextField(l("Issue title", "Título da issue"), text: $title, axis: .vertical)
            .lineLimit(1...4).accessibilityLabel(l("Issue title", "Título da issue"))
        hint(l("Editing here keeps your local title unchanged.", "A edição aqui preserva o título local."))
    }

    @ViewBuilder private func confirmation(_ draft: GitHubIssueDraft) -> some View {
        let visibility = draft.repo.visibility
        let isPublic = visibility == "public"
        let label =
            isPublic
            ? l("Public", "Público")
            : visibility == "internal" ? l("Internal", "Interno") : l("Private", "Privado")
        HStack {
            Text(verbatim: draft.repo.name).font(.headline).textSelection(.enabled)
            Spacer()
            Label(label, systemImage: isPublic ? "globe" : "lock").foregroundStyle(
                isPublic ? Color.rose : Color.quiet)
        }
        Text(verbatim: draft.title).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
        if !finished {
            hint(
                l(
                    "Only this title will be posted. GitHub may notify subscribers. Chrona will link the issue to this task. Notes, hours and files stay on this Mac.",
                    "Apenas este título será enviado. O GitHub pode notificar assinantes. O Chrona vai vincular a issue à tarefa. Notas, horas e arquivos ficam neste Mac."
                ))
            Toggle(
                isPublic
                    ? l(
                        "I understand anyone can read this title.",
                        "Entendo que qualquer pessoa pode ler este título.")
                    : l(
                        "Share with everyone who can access this repository.",
                        "Compartilhar com quem tem acesso a este repositório."),
                isOn: $acknowledged
            ).disabled(pending != nil)
        }
    }

    private var buttons: some View {
        HStack {
            Button(
                pending != nil
                    ? l("Stop waiting", "Parar de aguardar")
                    : finished ? l("Done", "Concluir") : l("Cancel", "Cancelar")
            ) {
                if pending != nil {
                    reset()
                    finished = true
                    message = review == nil ? l("Check canceled.", "Consulta cancelada.") : uncertain
                } else {
                    dismiss()
                }
            }.keyboardShortcut(.cancelAction)
            Spacer()
            if pending != nil {
                ProgressView().controlSize(.small)
            } else if !finished {
                if let review {
                    Button(l("Back", "Voltar")) {
                        self.review = nil
                        acknowledged = false
                        message = ""
                    }
                    Button(l("Create on GitHub", "Criar no GitHub")) { run(review) }
                        .buttonStyle(.borderedProminent).disabled(!allowed || !acknowledged || token.isEmpty)
                } else {
                    Button(l("Check repository", "Conferir repositório")) { run(nil) }
                        .disabled(
                            !allowed || name.isEmpty || !token.hasPrefix("github_pat_")
                                || !(1...175).contains(clean.count)
                                || clean.rangeOfCharacter(from: .controlCharacters) != nil)
                }
            }
        }
    }

    private func reset() {
        pending?.cancel()
        pending = nil
        token = ""
        acknowledged = false
    }

    private func run(_ confirmed: GitHubIssueDraft?) {
        guard allowed, pending == nil, !finished, confirmed == nil || acknowledged else { return }
        let key = token
        let repository = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if confirmed != nil { token = "" }
        message = ""
        pending = Task {
            defer { pending = nil }
            guard allowed, !Task.isCancelled else { return }
            do {
                if let confirmed {
                    let receipt = try await confirmed.create(in: model.store, token: key)
                    guard allowed, !Task.isCancelled else { return }
                    finished = true
                    message =
                        "#\(receipt.number) · "
                        + (receipt.linked
                            ? l("Created and linked", "Criada e vinculada")
                            : l(
                                "Created on GitHub. The local link failed.",
                                "Criada no GitHub. Falha ao vincular à tarefa local."))
                    model.revision += 1
                } else {
                    let repo = try await GitHubIssueDraft.check(
                        repository, plan: plan, store: model.store, token: key)
                    guard allowed, !Task.isCancelled else { return }
                    review = try GitHubIssueDraft(plan, repo: repo, title: title)
                }
            } catch {
                guard allowed, !Task.isCancelled else { return }
                finished = confirmed != nil
                switch error {
                case GitHubIssueDraft.Failure.uncertain: message = uncertain
                case GitHubIssueDraft.Failure.changed:
                    message = l(
                        "Check the task, repository and issue settings again.",
                        "Confira a tarefa, o repositório e a configuração de issues.")
                default:
                    message = l(
                        "Check the repository name, token and permissions. No issue was created.",
                        "Confira o nome do repositório, o token e as permissões. Nenhuma issue foi criada.")
                }
            }
        }
    }
}
