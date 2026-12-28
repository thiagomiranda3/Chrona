import ChronaCore
import SwiftUI

struct ZapierEntryView: View {
    @ObservedObject var model: Monitor
    enum Item {
        case time(WorkEntry)
        case plan(WorkPlan)

        var name: String {
            switch self {
            case .time(let entry): entry.title
            case .plan(let plan): plan.title
            }
        }
        var project: String {
            switch self {
            case .time(let entry): entry.project
            case .plan(let plan): plan.project
            }
        }
        var isPlan: Bool {
            if case .plan = self { return true }
            return false
        }
    }

    let item: Item
    @Environment(\.dismiss) private var dismiss
    @State private var hook = ""
    @State private var title = false
    @State private var project = false
    @State private var due = false
    @State private var estimate = false
    @State private var review: ZapierEntry?
    @State private var approved = false
    @State private var operation: Task<Void, Never>?
    @State private var result = ""

    private var allowed: Bool {
        if case .time(let entry) = item, model.workTimer?.id == entry.id { return false }
        return model.professional && model.enabled && model.unlocked && !model.hub.locked
            && !model.changingHistory && !model.preview
    }

    private var draft: ZapierEntry? {
        guard !hook.isEmpty else { return nil }
        switch item {
        case .time(let entry):
            return try? ZapierEntry(entry, hook: hook, title: title, project: project)
        case .plan(let plan):
            return try? ZapierEntry(plan, hook: hook, title: title, project: project, due: due, estimate: estimate)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                let heading =
                    item.isPlan
                    ? l("Share a task with Zapier", "Enviar tarefa ao Zapier")
                    : l("Share time with Zapier", "Enviar tempo ao Zapier")
                Label(heading, systemImage: "arrow.up.right.square")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("hooks.zapier.com").font(.caption.monospaced()).foregroundStyle(Color.quiet)
            }
            if !result.isEmpty {
                Text(result).fixedSize(horizontal: false, vertical: true)
            } else if let review {
                Text(
                    item.isPlan
                        ? l("Exact JSON for one task", "JSON a enviar para uma tarefa")
                        : l("Exact JSON for one entry", "JSON a enviar para um lançamento")
                ).font(.headline)
                ScrollView {
                    Text(verbatim: review.preview).font(.callout.monospaced())
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 177).padding(10).surface()
                hint(
                    l(
                        "This can trigger every action in the connected Zap. Check the destination and downstream apps before sending.",
                        "O envio pode disparar todas as ações do Zap. Confira o destino e os apps conectados antes de enviar."
                    ))
                Toggle(l("I checked the Zap and the data", "Conferi o Zap e os dados"), isOn: $approved)
                    .disabled(operation != nil)
            } else {
                editor
            }
            Divider()
            controls
        }
        .padding(20).frame(width: 550).fixedSize(horizontal: false, vertical: true).background(Color.surface)
        .interactiveDismissDisabled(operation != nil)
        .onChange(of: allowed) {
            if !allowed {
                clear()
                dismiss()
            }
        }
        .onDisappear { clear() }
        #if DEBUG
            .onAppear {
                guard model.preview, ProcessInfo.processInfo.environment["CHRONA_ZAP"] == "review" else { return }
                hook = "https://hooks.zapier.com/hooks/catch/0/preview/"
                title = true
                project = !item.project.isEmpty
                due = true
                estimate = true
                review = draft
            }
        #endif
    }

    @ViewBuilder private var editor: some View {
        Text(verbatim: item.name).font(.headline).lineLimit(2).help(item.name)
        if case .time(let entry) = item {
            Text(
                entry.start.formatted(.dateTime.locale(uiLocale).day().month().year().hour().minute()) + " · "
                    + entry.seconds.preciseElapsed
            ).monospacedDigit()
        }
        Divider()
        SecureField(l("Catch Hook URL", "URL do Catch Hook"), text: $hook)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel(l("Zapier Catch Hook URL", "URL do Catch Hook do Zapier"))
        if !hook.isEmpty && draft == nil {
            Text(l("Check the Zapier Catch Hook URL.", "Confira a URL do Catch Hook do Zapier."))
                .foregroundStyle(Color.rose)
        }
        Toggle(l("Include task title", "Incluir título da tarefa"), isOn: $title)
        if !item.project.isEmpty {
            Toggle(isOn: $project) {
                Text(l("Include project", "Incluir projeto") + " · " + item.project).lineLimit(2)
            }
        }
        if case .plan(let plan) = item {
            let date = plan.due.formatted(.dateTime.locale(uiLocale).day().month().year())
            Toggle(l("Include due date", "Incluir prazo") + " · " + date, isOn: $due)
            Toggle(l("Include estimate", "Incluir previsão") + " · \(plan.minutes) min", isOn: $estimate)
            let status = plan.done ? l("Done", "Concluída") : l("Open", "Aberta")
            hint(l("Shares task status", "Envia o estado da tarefa") + " · " + status)
        } else {
            hint(
                l(
                    "Includes start in UTC, duration and billing flag.",
                    "Inclui início em UTC, duração e indicação de cobrança."))
        }
        hint(
            l(
                "Review is local. The URL is used once and never saved.",
                "A revisão é local. A URL é usada uma vez e não fica salva."))
    }

    private var controls: some View {
        HStack {
            Button(result.isEmpty ? l("Cancel", "Cancelar") : l("Close", "Fechar")) { dismiss() }
                .keyboardShortcut(.cancelAction).disabled(operation != nil)
            Spacer()
            if operation != nil {
                ProgressView().controlSize(.small)
            } else if result.isEmpty {
                if let review {
                    Button(l("Back", "Voltar")) {
                        self.review = nil
                        approved = false
                    }
                    Button(l("Send once", "Enviar uma vez")) { send(review) }
                        .buttonStyle(.borderedProminent).disabled(!approved || !allowed)
                } else {
                    Button(l("Review JSON", "Revisar JSON")) { review = draft }
                        .keyboardShortcut(.defaultAction).disabled(draft == nil || !allowed)
                }
            }
        }
    }

    private func clear() {
        operation?.cancel()
        operation = nil
        review = nil
        hook = ""
        approved = false
    }

    private func send(_ item: ZapierEntry) {
        guard approved, allowed, operation == nil, result.isEmpty else { return }
        operation = Task { @MainActor in
            guard !Task.isCancelled, allowed else {
                clear()
                dismiss()
                return
            }
            defer {
                hook = ""
                review = nil
                approved = false
                operation = nil
            }
            do {
                try await item.send(in: model.store)
                result = l(
                    "Zapier accepted the request. Check Zap History for the result of each action.",
                    "O Zapier aceitou a solicitação. Confira o resultado das ações no histórico do Zap.")
            } catch ZapierEntry.Failure.uncertain {
                result = l(
                    "Delivery is uncertain. Check Zap History before sending again to avoid duplicates.",
                    "Entrega incerta. Confira o histórico do Zap antes de repetir para evitar duplicatas.")
            } catch {
                result = l(
                    "Unable to send. Reopen the item to check it.",
                    "Não foi possível enviar. Reabra o item para conferir.")
            }
        }
    }
}
