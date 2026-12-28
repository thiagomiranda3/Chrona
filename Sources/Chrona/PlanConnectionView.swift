import ChronaCore
import SwiftUI

struct PlanConnectionView: View {
    @ObservedObject var model: Monitor
    let source: PlanImport.Source
    let receive: (PlanImport) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var database = ""
    @State private var pending: Task<Void, Never>?
    @State private var message = ""

    private var allowed: Bool {
        model.enabled && model.professional && !model.preview && model.unlocked && !model.hub.locked
            && !model.changingHistory && source != .tasks
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(
                source == .asana ? "Asana" : source == .notion ? "Notion" : "Todoist",
                systemImage: "arrow.down.circle"
            )
            .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(source == .asana ? "app.asana.com" : source == .notion ? "api.notion.com" : "api.todoist.com")
                .font(.body.monospaced())
            hint(
                l(
                    "Read up to five pages now. Chrona sends the token to this service for this request only. Your history stays on this Mac. Review the results before importing.",
                    "Consulte até cinco páginas agora. O Chrona envia o token a esse serviço só para esta consulta. Seu histórico fica no Mac. Revise os resultados antes de importar."
                ))
            if source == .asana {
                TextField(l("Project ID", "ID do projeto"), text: $database)
                    .accessibilityLabel(l("Asana project ID", "ID do projeto no Asana")).disabled(pending != nil)
                hint(
                    l(
                        "Use a numeric project ID and a token with tasks:read. Chrona requests open tasks and their due dates.",
                        "Use o ID numérico do projeto e um token com tasks:read. O Chrona solicita as tarefas abertas e seus prazos."
                    ))
            } else if source == .notion {
                TextField(l("Data source ID", "ID da fonte de dados"), text: $database)
                    .accessibilityLabel(l("Notion data source ID", "ID da fonte de dados do Notion"))
                    .disabled(pending != nil)
                hint(
                    l(
                        "Use a read-only connection with access to this data source.",
                        "Use uma conexão de leitura com acesso a essa fonte de dados."))
            } else {
                Text(
                    source == .projects
                        ? l("Active projects", "Projetos ativos") : l("Active tasks", "Tarefas ativas"))
            }
            SecureField(l("API token", "Token da API"), text: $token)
                .accessibilityLabel(l("API token", "Token da API"))
                .disabled(pending != nil)
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            HStack {
                Button(l("Cancel", "Cancelar")) {
                    clear()
                    dismiss()
                }.keyboardShortcut(.cancelAction)
                Spacer()
                if pending != nil { ProgressView().controlSize(.small) }
                Button(l("Fetch for review", "Consultar para revisão"), action: fetch)
                    .disabled(
                        !allowed || pending != nil || token.isEmpty
                            || ((source == .notion || source == .asana) && database.isEmpty))
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(22).frame(width: 460).fixedSize(horizontal: false, vertical: true)
        .onChange(of: allowed) {
            if !allowed {
                clear()
                dismiss()
            }
        }
        .onDisappear { clear() }
    }

    private func clear() {
        pending?.cancel()
        pending = nil
        token = ""
        database = ""
    }

    private func fetch() {
        guard pending == nil, allowed else { return }
        message = ""
        let credential = token
        token = ""
        pending = Task {
            defer { pending = nil }
            do {
                guard !Task.isCancelled, allowed else { return }
                try model.store.auditPlanRead(source)
                let result = try await PlanConnection.read(source, token: credential, database: database)
                guard !Task.isCancelled, allowed else { return }
                guard !result.items.isEmpty else {
                    message = l("No eligible items in these results.", "Nenhum item compatível nos resultados.")
                    return
                }
                receive(result)
                dismiss()
            } catch {
                guard !Task.isCancelled, allowed else { return }
                switch error {
                case PlanConnection.Issue.denied, PlanConnection.Issue.invalid:
                    message = l(
                        "Check the token and source permissions.", "Confira o token e as permissões da origem.")
                case PlanConnection.Issue.limited:
                    message = l(
                        "Request limit reached. Try again later.",
                        "Limite de consultas atingido. Tente mais tarde.")
                case PlanImport.Issue.large:
                    message = l(
                        "Results too large. Import smaller JSON files.",
                        "Resultados muito grandes. Importe arquivos JSON menores.")
                default:
                    message = l(
                        "Could not read the results. Nothing was imported.",
                        "Falha ao ler os resultados. Nada foi importado.")
                }
            }
        }
    }
}
