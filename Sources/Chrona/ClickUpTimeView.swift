import ChronaCore
import SwiftUI

struct ClickUpTimeView: View {
    @ObservedObject var model: Monitor
    let entry: WorkEntry
    @Environment(\.dismiss) private var dismiss
    @State private var workspace = ""
    @State private var task = ""
    @State private var token = ""
    @State private var destination: String?
    @State private var pending: Task<Void, Never>?
    @State private var message = ""
    @State private var finished = false

    private var allowed: Bool {
        model.professional && model.enabled && model.unlocked && !model.hub.locked && !model.changingHistory
            && !model.preview && model.workTimer?.id != entry.id
    }
    private var draft: ClickUpTime? { try? ClickUpTime(entry, workspace: workspace, task: task) }
    private var timestamp: Date.FormatStyle {
        .dateTime.locale(uiLocale).day().month().year().hour().minute().second().secondFraction(.fractional(3))
            .timeZone(.iso8601(.long))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(l("Log time in ClickUp", "Registrar tempo no ClickUp"), systemImage: "clock")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(verbatim: "api.clickup.com").font(.callout.monospaced()).foregroundStyle(.secondary)
            }
            Text(entry.title).font(.headline).lineLimit(2).help(entry.title)
            LabeledContent(l("Start", "Início"), value: entry.start.formatted(timestamp)).monospacedDigit()
            LabeledContent(l("End", "Fim"), value: entry.end.formatted(timestamp)).monospacedDigit()
            LabeledContent(
                entry.billable == true ? l("Billable", "Faturável") : l("Non-billable", "Não faturável"),
                value: entry.seconds.preciseElapsed
            ).monospacedDigit()
            Divider()
            if let destination {
                LabeledContent(l("Workspace", "Workspace"), value: workspace)
                LabeledContent(l("Task ID", "ID da tarefa"), value: task)
                Text(verbatim: destination).font(.headline).fixedSize(horizontal: false, vertical: true)
                if !finished {
                    hint(
                        l(
                            "Creates one entry for your ClickUp account with this task ID, start, duration and billing flag. The local title, tags and notes stay on this Mac.",
                            "Cria um lançamento na sua conta do ClickUp com ID da tarefa, início, duração e indicação de cobrança. Título local, etiquetas e notas ficam neste Mac."
                        ))
                }
            } else if !finished {
                fields.disabled(pending != nil)
                hint(
                    l(
                        "To check for overlaps, Chrona sends the IDs, token and time range to ClickUp. Use the original task ID for imported plans. Chrona does not save the token.",
                        "Para conferir sobreposições, o Chrona envia IDs, token e intervalo ao ClickUp. Use o ID original da tarefa em planos importados. O token não é salvo."
                    ))
            }
            if !message.isEmpty { Text(message).textSelection(.enabled) }
            Divider()
            controls
        }
        .textFieldStyle(.roundedBorder)
        .padding(20).frame(width: 540).fixedSize(horizontal: false, vertical: true).background(Color.surface)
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
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_SEND_TIME"] == "review" {
                    workspace = "123456"
                    task = "abc123"
                    destination = "Accessibility review"
                }
            }
        #endif
    }

    private var fields: some View {
        Grid(alignment: .leading, verticalSpacing: 10) {
            GridRow {
                Text(l("Workspace ID", "ID do Workspace")).accessibilityHidden(true)
                TextField("123456", text: $workspace).accessibilityLabel(l("Workspace ID", "ID do Workspace"))
            }
            GridRow {
                Text(l("Task ID", "ID da tarefa")).accessibilityHidden(true)
                TextField("abc123", text: $task).accessibilityLabel(l("Task ID", "ID da tarefa"))
            }
            GridRow {
                Text(l("Personal token", "Token pessoal")).accessibilityHidden(true)
                SecureField("", text: $token).accessibilityLabel(l("Personal token", "Token pessoal"))
            }
        }
    }

    private var controls: some View {
        HStack {
            Button(
                pending != nil
                    ? l("Stop waiting", "Parar de aguardar")
                    : (finished ? l("Done", "Concluir") : l("Cancel", "Cancelar"))
            ) {
                if let pending {
                    pending.cancel()
                    self.pending = nil
                    token = ""
                    finished = true
                    message = destination == nil ? l("Check canceled.", "Consulta cancelada.") : uncertain
                } else {
                    clear()
                    dismiss()
                }
            }.keyboardShortcut(.cancelAction)
            Spacer()
            if pending != nil {
                ProgressView().controlSize(.small)
            } else if !finished {
                if destination != nil {
                    Button(l("Back", "Voltar")) {
                        destination = nil
                        message = ""
                    }
                }
                Button(
                    destination == nil
                        ? l("Check in ClickUp", "Conferir no ClickUp") : l("Create time entry", "Criar lançamento")
                ) { run() }
                .buttonStyle(.borderedProminent)
                .disabled(!allowed || draft == nil || token.isEmpty)
            }
        }
    }

    private var uncertain: String {
        l(
            "Check ClickUp before retrying. The entry may already exist.",
            "Confira o ClickUp antes de tentar novamente. O lançamento pode já existir.")
    }

    private func clear() {
        pending?.cancel()
        pending = nil
        token = ""
        destination = nil
    }

    private func run() {
        guard allowed, !finished, pending == nil, !token.isEmpty, let draft else { return }
        message = ""
        let key = token
        let name = destination
        if name != nil { token = "" }
        pending = Task {
            defer { pending = nil }
            guard allowed, !Task.isCancelled else { return }
            do {
                if let name {
                    let id = try await draft.create(in: model.store, token: key, confirmedName: name)
                    guard allowed, !Task.isCancelled else { return }
                    finished = true
                    message = l("Created in ClickUp", "Criado no ClickUp") + " · " + id
                } else {
                    let remote = try await draft.review(in: model.store, token: key)
                    guard allowed, !Task.isCancelled else { return }
                    destination = remote
                }
            } catch {
                guard allowed, !Task.isCancelled else { return }
                finished = name != nil
                switch error {
                case ClickUpTime.Failure.uncertain: message = uncertain
                case ClickUpTime.Failure.busy:
                    message = l(
                        "Check for overlapping entries or a running timer. Nothing was created.",
                        "Confira se há sobreposição ou cronômetro ativo. Nada foi criado.")
                case ClickUpTime.Failure.mismatch:
                    message = l(
                        "Check the original task and workspace. Nothing was created.",
                        "Confira a tarefa e o espaço de origem. Nada foi criado.")
                case WorkError.stale:
                    message = workMessage(error)
                default:
                    message = l(
                        "Check your token, permissions and IDs. Nothing was created.",
                        "Confira token, permissões e IDs. Nada foi criado.")
                }
            }
        }
    }
}
