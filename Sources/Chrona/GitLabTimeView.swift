import ChronaCore
import SwiftUI

struct GitLabTimeView: View {
    @ObservedObject var model: Monitor
    let entry: WorkEntry
    @State private var project = ""
    @State private var number = ""
    @State private var token = ""
    @State private var review: GitLabTime.Review?
    @State private var consent = false
    @State private var pending: Task<Void, Never>?
    @State private var result = ""
    @State private var finished = false
    @Environment(\.dismiss) private var dismiss

    private var allowed: Bool {
        model.professional && model.enabled && model.unlocked && !model.hub.locked && !model.changingHistory
            && !model.preview && model.workTimer?.id != entry.id
    }
    private var draft: GitLabTime? { try? GitLabTime(entry, project: project, number: number) }
    private var uncertain: String {
        l(
            "Check GitLab before logging this time again. The request may have succeeded.",
            "Confira o GitLab antes de registrar o tempo de novo. O envio pode ter dado certo.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(l("Log time in GitLab", "Registrar tempo no GitLab"), systemImage: "clock")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(verbatim: "gitlab.com").font(.callout.monospaced()).foregroundStyle(.secondary)
            }
            Text(entry.title).font(.headline).lineLimit(1).help(entry.title)
            let time = Date.FormatStyle.dateTime.locale(uiLocale).day().month().year().hour().minute().second()
                .timeZone(.iso8601(.long))
            LabeledContent(l("Start", "Início"), value: (draft?.start ?? entry.start).formatted(time))
            LabeledContent(l("Duration", "Duração"), value: entry.seconds.rounded(.down).preciseElapsed)
            Divider()
            if let review {
                details(review)
            } else if !finished {
                fields.disabled(pending != nil)
                if entry.seconds < 1 || entry.seconds > 30 * 86400 {
                    hint(
                        l(
                            "Choose an entry from 1 second to 30 days.",
                            "Escolha um lançamento de 1 segundo a 30 dias."))
                } else {
                    hint(
                        l(
                            "Use a personal token with api access. Chrona checks the project, issue and account before sending any time. The token stays in memory only.",
                            "Use um token pessoal com acesso api. O Chrona confere projeto, issue e conta antes de enviar qualquer duração. O token fica só na memória."
                        ))
                }
            }
            if !result.isEmpty {
                Text(result).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            actions
        }
        .textFieldStyle(.roundedBorder).padding(20).frame(width: 540)
        .fixedSize(horizontal: false, vertical: true).background(Color.surface)
        .interactiveDismissDisabled(pending != nil)
        .onChange(of: allowed) {
            if !allowed {
                clear()
                dismiss()
            }
        }
        .onDisappear { clear() }
        #if DEBUG
            .onAppear {
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_GL_TIME"] == "review" {
                    project = "42"
                    number = "17"
                    review = draft?.preview
                }
            }
        #endif
    }

    private var fields: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            let projectTitle = l("Project ID", "ID do projeto")
            let issueTitle = l("Issue number", "Número da issue")
            let tokenTitle = l("Personal token", "Token pessoal")
            GridRow {
                Text(projectTitle).accessibilityHidden(true)
                TextField("42", text: $project).accessibilityLabel(projectTitle)
            }
            GridRow {
                Text(issueTitle).accessibilityHidden(true)
                TextField("17", text: $number).accessibilityLabel(issueTitle)
            }
            GridRow {
                Text(tokenTitle).accessibilityHidden(true)
                SecureField("", text: $token).accessibilityLabel(tokenTitle)
            }
        }
    }

    @ViewBuilder private func details(_ review: GitLabTime.Review) -> some View {
        let name = review.project.name + " · " + project
        let label = "#" + number + " " + review.title
        LabeledContent(l("Account", "Conta"), value: "@" + review.account.username).lineLimit(1)
        LabeledContent(l("Project", "Projeto"), value: name).lineLimit(1).truncationMode(.middle).help(name)
        Text(verbatim: label).lineLimit(2).help(label).font(.headline)
        if !finished {
            hint(
                l(
                    "GitLab receives the issue ID, start and duration in whole seconds, and the summary “Chrona”. Local titles, tags and billing stay private.",
                    "O GitLab recebe o ID da issue, início e duração em segundos inteiros e o resumo “Chrona”. Títulos locais, etiquetas e cobrança ficam privados."
                ))
            let visibility = review.project.visibility
            let share =
                visibility == "public"
                ? l("Share this time on a public issue.", "Compartilhar este tempo em uma issue pública.")
                : (visibility == "internal"
                    ? l(
                        "Share this time in an internal project.", "Compartilhar este tempo em um projeto interno."
                    )
                    : l("Share this time in a private project.", "Compartilhar este tempo em um projeto privado."))
            Toggle(share, isOn: $consent).disabled(pending != nil)
        }
    }

    private var actions: some View {
        HStack {
            Button(
                pending != nil
                    ? l("Stop waiting", "Parar de aguardar")
                    : finished ? l("Done", "Concluir") : l("Cancel", "Cancelar")
            ) {
                if let pending {
                    pending.cancel()
                    self.pending = nil
                    finished = true
                    token = ""
                    result = review == nil ? l("Check canceled.", "Consulta cancelada.") : uncertain
                } else {
                    clear()
                    dismiss()
                }
            }.keyboardShortcut(.cancelAction)
            Spacer()
            if pending != nil {
                ProgressView().controlSize(.small)
            } else if !finished {
                if review != nil {
                    Button(l("Back", "Voltar")) {
                        review = nil
                        consent = false
                        result = ""
                    }
                }
                Button(
                    review == nil
                        ? l("Check in GitLab", "Conferir no GitLab")
                        : l("Create time entry", "Criar lançamento")
                ) { run() }
                .buttonStyle(.borderedProminent)
                .disabled(!allowed || draft == nil || token.isEmpty || (review != nil && !consent))
            }
        }
    }

    private func clear() {
        pending?.cancel()
        pending = nil
        review = nil
        token = ""
        consent = false
    }

    private func run() {
        guard allowed, !finished, pending == nil, !token.isEmpty, let draft, review == nil || consent else {
            return
        }
        let key = token
        let confirmed = review
        if confirmed != nil { token = "" }
        result = ""
        pending = Task {
            defer { pending = nil }
            guard allowed, !Task.isCancelled else { return }
            do {
                if let confirmed {
                    try await draft.create(in: model.store, token: key, confirmed: confirmed)
                    guard allowed, !Task.isCancelled else { return }
                    finished = true
                    result = l("Time logged in GitLab.", "Tempo registrado no GitLab.")
                } else {
                    let target = try await draft.review(in: model.store, token: key)
                    guard allowed, !Task.isCancelled else { return }
                    review = target
                }
            } catch {
                guard allowed, !Task.isCancelled else { return }
                finished = confirmed != nil
                switch error {
                case GitLabTime.Failure.duplicate:
                    token = ""
                    finished = true
                    result = l(
                        "This entry was already submitted from this history. Check GitLab for the result.",
                        "Este histórico já registrou uma tentativa de envio. Confira o resultado no GitLab.")
                case GitLabTime.Failure.uncertain: result = uncertain
                case GitLabTime.Failure.mismatch:
                    result = l(
                        "Check the original issue, project and account. No time sent.",
                        "Confira a issue original, o projeto e a conta. Nenhum tempo enviado.")
                case WorkError.stale: result = workMessage(error)
                default:
                    result = l(
                        "Check the token, IDs and access to the open issue. No time sent.",
                        "Confira o token, os IDs e o acesso à issue aberta. Nenhum tempo enviado.")
                }
            }
        }
    }
}
