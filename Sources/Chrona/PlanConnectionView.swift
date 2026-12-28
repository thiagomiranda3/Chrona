import ChronaCore
import SwiftUI

struct PlanConnectionView: View {
    @ObservedObject var model: Monitor
    let source: PlanImport.Source
    let receive: (PlanImport, UUID?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var database = ""
    @State private var pending: Task<Void, Never>?
    @State private var message = ""
    @State private var watching = false
    @State private var remember = false

    private var allowed: Bool {
        model.enabled && model.professional && !model.preview && model.unlocked && !model.hub.locked
            && !model.changingHistory && source != .tasks
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill").font(.largeTitle).foregroundStyle(Color.lilac)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(source.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(verbatim: source.connectionHost ?? "").font(.callout.monospaced()).foregroundStyle(
                        Color.quiet)
                }
            }
            hint(
                l(
                    "Review up to five pages before importing. The token goes only to the service above. Your history stays on this Mac.",
                    "Revise até cinco páginas antes de importar. O token vai só para o serviço acima. Seu histórico fica no Mac."
                ))
            Divider()
            if source == .github {
                entry(l("GitHub repository", "Repositório do GitHub"), example: "owner/repository")
                hint(
                    l(
                        "For public issues, leave the token blank. For a private repository, use a fine-grained token with read access to Issues. Pull requests are skipped.",
                        "Para issues públicas, deixe o token em branco. Para repositório privado, use um token de acesso refinado com leitura de Issues. Pull requests são ignorados."
                    ))
            } else if source.isLinear {
                hint(
                    source.importsProjects
                        ? l(
                            "Review open projects visible to your Linear account. Only project names are imported.",
                            "Revise projetos em aberto visíveis na sua conta do Linear. Só os nomes serão importados."
                        )
                        : l(
                            "Review your assigned open issues with their codes, titles, projects and due dates. Comments and descriptions stay in Linear.",
                            "Revise suas tarefas abertas com código, título, projeto e prazo. Comentários e descrições ficam no Linear."
                        ))
                hint(
                    l(
                        "Use a personal API key limited to reading the teams you need.",
                        "Use uma chave pessoal de API com acesso de leitura só às equipes necessárias."))
            } else if source == .clickup {
                entry(l("ClickUp list ID", "ID da lista do ClickUp"), example: "123456789")
                hint(
                    l(
                        "Use a personal token for open tasks in this list. Check dates in your Mac’s time zone. Chrona skips subtasks and ignores descriptions and tracked hours.",
                        "Use um token pessoal para as tarefas abertas desta lista. Confira os prazos no fuso do Mac. O Chrona ignora subtarefas, descrições e horas registradas."
                    ))
            } else if source == .asana {
                entry(l("Asana project ID", "ID do projeto no Asana"), example: "123456789")
                hint(
                    l(
                        "Use a numeric project ID and a token with tasks:read. Chrona requests open tasks and their due dates.",
                        "Use o ID numérico do projeto e um token com tasks:read. O Chrona solicita as tarefas abertas e seus prazos."
                    ))
            } else if source == .notion {
                entry(
                    l("Notion data source ID", "ID da fonte de dados do Notion"),
                    example: "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx")
                hint(
                    l(
                        "Use a read-only connection with access to this data source.",
                        "Use uma conexão de leitura com acesso a essa fonte de dados."))
            } else {
                Text(
                    source == .projects
                        ? l("Active projects", "Projetos ativos") : l("Active tasks", "Tarefas ativas"))
            }
            let field =
                source.isLinear
                ? l("Personal API key", "Chave pessoal da API")
                : source == .github
                    ? l("API token (optional)", "Token da API (opcional)") : l("API token", "Token da API")
            VStack(alignment: .leading, spacing: 5) {
                Text(field).font(.headline).accessibilityHidden(true)
                SecureField("", text: $token)
                    .accessibilityLabel(field)
                    .disabled(pending != nil || remember)
            }
            if model.planWatch == nil && model.savedRepository == nil {
                Toggle(
                    l("Check every 15 minutes for two hours", "Consultar a cada 15 minutos por duas horas"),
                    isOn: $watching
                )
                .disabled(!model.canRegister || pending != nil || remember)
                if source == .github && !watching {
                    Toggle(
                        l("Remember public repository on this Mac", "Lembrar repositório público neste Mac"),
                        isOn: $remember
                    )
                    .disabled(!model.canRegister || pending != nil || !token.isEmpty)
                    if remember {
                        hint(
                            l(
                                "Save the repository path. Check hourly without credentials while this dashboard is open and tracking is active, even after restart. Review before saving tasks. Disconnect in Planner or Permissions.",
                                "Salve o caminho do repositório. Consulte a cada hora sem credenciais com o painel aberto e o registro ativo, mesmo após reiniciar. Revise antes de salvar tarefas. Desconecte no planejamento ou em Permissões."
                            ))
                    }
                }
                if watching {
                    hint(
                        l(
                            "Keep the key in memory while this dashboard is open. Closing, locking or pausing disconnects. Review changes before saving.",
                            "A chave fica na memória até fechar o painel, bloquear o Mac ou pausar o registro. Revise as alterações antes de salvar."
                        ))
                }
            }
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            HStack {
                Button(l("Cancel", "Cancelar")) {
                    clear()
                    dismiss()
                }.keyboardShortcut(.cancelAction)
                Spacer()
                if pending != nil { ProgressView().controlSize(.small) }
                Button(
                    watching
                        ? l("Connect for two hours", "Conectar por duas horas")
                        : remember
                            ? l("Save and check hourly", "Salvar e consultar a cada hora")
                            : l("Fetch for review", "Consultar para revisão"), action: fetch
                )
                .disabled(
                    !allowed || pending != nil || ((watching || remember) && !model.canRegister)
                        || (source != .github && token.isEmpty)
                        || ((source == .notion || source == .asana || source == .clickup || source == .github)
                            && database.isEmpty)
                )
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(22).frame(width: 460).fixedSize(horizontal: false, vertical: true)
        .background(Color.surface)
        #if DEBUG
            .onAppear {
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_WATCH_TASKS"] != nil {
                    watching = true
                }
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_PUBLIC_TRACK"] != nil {
                    database = "sample/repository"
                    remember = true
                }
            }
        #endif
        .onChange(of: allowed) {
            if !allowed {
                clear()
                dismiss()
            }
        }
        .onDisappear { clear() }
    }

    private func entry(_ label: String, example: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.headline).accessibilityHidden(true)
            TextField(example, text: $database)
                .accessibilityLabel(label)
                .disabled(pending != nil)
        }
    }

    private func clear() {
        pending?.cancel()
        pending = nil
        token = ""
        database = ""
    }

    private func fetch() {
        guard pending == nil, allowed,
            !remember || (!watching && source == .github && token.isEmpty),
            !(watching || remember)
                || (model.planWatch == nil && model.savedRepository == nil && model.canRegister)
        else { return }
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
                if watching {
                    guard model.canRegister, model.planWatch == nil else { throw HistoryError.disabled }
                    try model.beginPlanWatch(first: result, token: credential, database: database)
                }
                if remember {
                    guard credential.isEmpty else { throw HistoryError.disabled }
                    try model.followPublicIssues(first: result, path: database)
                }
                guard !result.items.isEmpty || watching || remember else {
                    message = l("No eligible items in these results.", "Nenhum item compatível nos resultados.")
                    return
                }
                receive(result, (watching || remember) ? model.planWatch?.id : nil)
                dismiss()
            } catch {
                guard !Task.isCancelled, allowed else { return }
                switch error {
                case PlanConnection.Issue.denied, PlanConnection.Issue.invalid:
                    message =
                        source == .github
                        ? l(
                            "Check owner/repository and Issues access.",
                            "Confira o repositório e o acesso a Issues.")
                        : l(
                            "Check the token and source permissions.", "Confira o token e as permissões da origem."
                        )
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
