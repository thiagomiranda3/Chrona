import ChronaCore
import SwiftUI

struct PlanConnectionView: View {
    @ObservedObject var model: Monitor
    let source: PlanImport.Source
    let receive: (PlanImport, UUID?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var database = ""
    @State private var issueKeys = ""
    @State private var pending: Task<Void, Never>?
    @State private var message = ""
    @State private var extended = false
    @State private var watching = false
    @State private var remember = false
    @State private var encrypting = false
    @State private var configuring = false

    private var allowed: Bool {
        model.enabled && model.professional && !model.preview && model.unlocked && !model.hub.locked
            && !model.changingHistory && source != .tasks
    }

    private var jira: JiraIssues? {
        guard source == .jira else { return nil }
        return try? JiraIssues(site: database, issues: issueKeys)
    }

    private var jiraFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            entry(l("Jira Cloud site", "Site do Jira Cloud"), example: "example.atlassian.net")
            let label = l("Issue keys", "Chaves das tarefas")
            VStack(alignment: .leading, spacing: 5) {
                Text(label).font(.headline).accessibilityHidden(true)
                TextField("APP-12, APP-38", text: $issueKeys).accessibilityLabel(label)
                    .disabled(pending != nil)
            }
            if let jira {
                Text(l("Requests", "Consultas") + " · " + String(jira.keys.count))
                    .font(.callout.weight(.semibold)).foregroundStyle(Color.sea)
            } else {
                hint(l("Enter a site name and up to 10 distinct keys separated by commas.",
                    "Informe o nome do site e até 10 chaves diferentes separadas por vírgulas."))
            }
            hint(l("Review open issues, due dates and original estimates. Comments and descriptions stay in Jira.",
                "Revise tarefas abertas, prazos e estimativas originais. Comentários e descrições ficam no Jira."))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill").font(.largeTitle).foregroundStyle(Color.lilac)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(source.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(verbatim: source.connectionHost ?? jira?.host ?? "*.atlassian.net").font(.callout.monospaced()).foregroundStyle(
                        Color.quiet)
                }
            }
            if source == .jira {
                hint(l("Read public issues once. Only the keys and requested fields go to the site below. No sign-in or background checks.",
                    "Consulta única de tarefas públicas. Só as chaves e os campos solicitados vão para o site abaixo. Sem login ou consultas em segundo plano."))
            } else if source == .gitlab {
                hint(l(
                    "Review open issues from a public GitLab.com project. Only the numeric project ID and filters go to GitLab. No token is needed.",
                    "Revise issues abertas de um projeto público do GitLab.com. Só o ID numérico e os filtros vão para o GitLab. Não é preciso usar token."
                ))
            } else {
                hint(
                    l(
                        "Review up to 500 items before importing. The token goes only to this service. Your history stays on this Mac.",
                        "Revise até 500 itens antes de importar. O token vai só para este serviço. Seu histórico fica no Mac."
                    ))
            }
            Divider()
            if source == .jira {
                jiraFields
            } else if source == .gitlab {
                entry(l("GitLab project ID", "ID do projeto no GitLab"), example: "12345678")
                hint(l(
                    "Review issue numbers, titles, due dates and estimates. Confidential issues, comments and descriptions are excluded.",
                    "Revise números, títulos, prazos e estimativas. Issues confidenciais, comentários e descrições ficam de fora."
                ))
            } else if source == .github {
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
            if source != .gitlab && source != .jira {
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
            }
            if source != .jira && source != .clickup && !watching && !remember && !encrypting {
                Picker(l("Page limit", "Limite de páginas"), selection: $extended) {
                    Text(l("5 pages", "5 páginas")).tag(false)
                    Text(l("10 pages", "10 páginas")).tag(true)
                }.pickerStyle(.segmented).disabled(pending != nil)
            }
            if source != .jira && model.planWatch == nil && model.savedPlanGrant == nil && !extended {
                Toggle(
                    l("Check every 15 minutes for two hours", "Consultar a cada 15 minutos por duas horas"),
                    isOn: $watching
                )
                .disabled(!model.canRegister || pending != nil || remember || encrypting)
                if source.supportsPublicIssues && !watching && !encrypting && token.isEmpty {
                    Toggle(
                        source == .gitlab
                            ? l("Remember public project on this Mac", "Lembrar projeto público neste Mac")
                            : l("Remember public repository on this Mac", "Lembrar repositório público neste Mac"),
                        isOn: $remember
                    )
                    .disabled(!model.canRegister || pending != nil || !token.isEmpty)
                    if remember && source == .gitlab {
                        hint(l(
                            "Save the project ID. Check hourly when tracking and the dashboard are active, even after restart. Review before saving tasks. Disconnect in Planner or Permissions.",
                            "Salve o ID do projeto. Consulte a cada hora com o painel e o registro ativos, mesmo após reiniciar. Revise antes de salvar. Desconecte no planejamento ou em Permissões."
                        ))
                    } else if remember {
                        hint(
                            l(
                                "Save the repository path. Check hourly without credentials while this dashboard is open and tracking is active, even after restart. Review before saving tasks. Disconnect in Planner or Permissions.",
                                "Salve o caminho do repositório. Consulte a cada hora sem credenciais com o painel aberto e o registro ativo, mesmo após reiniciar. Revise antes de salvar tarefas. Desconecte no planejamento ou em Permissões."
                            ))
                    }
                }
                if source != .gitlab && !watching && !remember && (!token.isEmpty || source != .github || encrypting) {
                    Toggle(
                        l("Encrypt connection on this Mac", "Criptografar conexão neste Mac"), isOn: $encrypting
                    )
                    .disabled(!model.canRegister || pending != nil)
                }
                if watching && source == .gitlab {
                    hint(l(
                        "Close the dashboard, pause or lock to disconnect. Changes require review.",
                        "Feche o painel, pause ou bloqueie para desconectar. Revise as alterações antes de salvar."
                    ))
                } else if watching {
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
                        : actionTitle
                ) {
                    if encrypting { configuring = true } else { fetch() }
                }
                .disabled(
                    !allowed || pending != nil || ((watching || remember || encrypting) && !model.canRegister)
                        || (source == .jira ? jira == nil : (source != .gitlab && (source != .github || encrypting) && token.isEmpty))
                        || ([.notion, .asana, .clickup, .github, .gitlab].contains(source)
                            && database.isEmpty)
                )
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(22).frame(width: 460).fixedSize(horizontal: false, vertical: true)
        .background(Color.surface)
        .sheet(isPresented: $configuring) {
            PlanSourcePassword(model: model, source: source, grant: nil) { password in
                fetch(password: password)
            }
        }
        #if DEBUG
            .onAppear {
                if model.preview && source == .jira {
                    database = "example.atlassian.net"
                    issueKeys = "APP-12, APP-38"
                }
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_EXTENDED"] != nil {
                    extended = true
                }
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_PROTECTED_SOURCE"] == "setup" {
                    encrypting = true
                    configuring = true
                }
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_WATCH_TASKS"] != nil {
                    watching = true
                }
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_PUBLIC_TRACK"] != nil {
                    database = source == .gitlab ? "12345678" : "sample/repository"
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
        issueKeys = ""
    }

    private var actionTitle: String {
        if encrypting { return l("Set password…", "Definir senha…") }
        if remember { return l("Save and check hourly", "Salvar e consultar a cada hora") }
        if extended { return l("Fetch up to 10 pages", "Consultar até 10 páginas") }
        return l("Fetch for review", "Consultar para revisão")
    }

    private func fetch(password: String? = nil) {
        guard pending == nil, allowed,
            source != .jira || (jira != nil && token.isEmpty && !watching && !extended && !remember && !encrypting),
            !remember || (!watching && source.supportsPublicIssues && token.isEmpty),
            !extended || (source != .clickup && !watching && !remember && !encrypting),
            encrypting == (password != nil), !encrypting || (!token.isEmpty && !watching && !remember),
            !(watching || remember || encrypting)
                || (model.planWatch == nil && model.savedPlanGrant == nil && model.canRegister)
        else { return }
        guard password != token else {
            message = l("Use a different password from the API token.", "Use uma senha diferente do token da API.")
            return
        }
        message = ""
        let current = model.store
        let credential = token
        let destination = jira?.destination ?? database
        token = ""
        pending = Task {
            defer { pending = nil }
            do {
                guard !Task.isCancelled, allowed else { return }
                try model.store.auditPlanRead(source)
                let result = try await PlanConnection.read(
                    source, token: credential, database: destination, extended: extended)
                guard !Task.isCancelled, allowed else { return }
                guard model.store === current else { throw HistoryError.disabled }
                if let password {
                    try await model.followProtectedSource(
                        first: result, token: credential, path: database, password: password)
                }
                guard !Task.isCancelled, allowed else { return }
                if watching {
                    guard model.canRegister, model.planWatch == nil else { throw HistoryError.disabled }
                    try model.beginPlanWatch(first: result, token: credential, database: database)
                }
                if remember {
                    guard credential.isEmpty else { throw HistoryError.disabled }
                    try model.followPublicIssues(first: result, path: database)
                }
                guard !result.items.isEmpty || watching || remember || encrypting else {
                    message = l("No eligible items in these results.", "Nenhum item compatível nos resultados.")
                    return
                }
                receive(result, (watching || remember || encrypting) ? model.planWatch?.id : nil)
                dismiss()
            } catch {
                guard !Task.isCancelled, allowed else { return }
                switch error {
                case PlanConnection.Issue.denied, PlanConnection.Issue.invalid:
                    if source == .jira {
                        message = l("Check the site, keys and public access for every issue.",
                            "Confira o site, as chaves e o acesso público a cada tarefa.")
                        return
                    }
                    if source == .gitlab {
                        message = l("Check the public project ID and Issues access.",
                            "Confira o ID do projeto público e o acesso a Issues.")
                        return
                    }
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

struct PlanSourcePassword: View {
    @ObservedObject var model: Monitor
    let source: PlanImport.Source
    let grant: SavedPlanSource?
    let confirm: @MainActor (String) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var repeatPassword = ""
    @State private var pending: Task<Void, Never>?
    @State private var failed = false

    private var allowed: Bool {
        model.professional && model.enabled && !model.preview && model.canRegister && !model.changingHistory
            && model.unlocked && !model.hub.locked && model.savedPlanGrant == grant && model.planWatch == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(source.name, systemImage: "lock").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(source.connectionHost ?? "").font(.callout.monospaced()).foregroundStyle(Color.quiet)
            if grant == nil {
                hint(
                    l(
                        "Save the encrypted token and destination in this Mac’s Professional history. The service name stays visible. Use a separate password of 12 or more characters. Chrona cannot recover it.",
                        "Salve o token e o destino criptografados no histórico Profissional deste Mac. O nome do serviço fica visível. Use uma senha separada de pelo menos 12 caracteres. O Chrona não poderá recuperá-la."
                    ))
            }
            hint(
                l(
                    "Read now or when due, then hourly during active tracking. Closing the dashboard, pausing or locking ends access until you unlock again. Review results before importing.",
                    "Consulte agora ou no horário previsto e depois a cada hora durante o registro ativo. Fechar o painel, pausar ou bloquear exige novo desbloqueio. Revise os resultados antes de importar."
                ))
            field(l("Connection password", "Senha da conexão"), $password)
            if grant == nil { field(l("Repeat password", "Repita a senha"), $repeatPassword) }
            if failed {
                Text(
                    l(
                        "Could not unlock this connection. Check the password.",
                        "Não foi possível desbloquear a conexão. Confira a senha.")
                ).foregroundStyle(Color.rose)
            }
            HStack {
                Button(l("Cancel", "Cancelar")) {
                    clear()
                    dismiss()
                }.keyboardShortcut(.cancelAction)
                Spacer()
                if pending != nil { ProgressView().controlSize(.small) }
                Button(
                    grant == nil
                        ? l("Save and check hourly", "Salvar e consultar a cada hora")
                        : l("Unlock and resume", "Desbloquear e retomar")
                ) {
                    submit()
                }.buttonStyle(.borderedProminent)
                    .disabled(
                        !allowed || pending != nil || !SavedPlanSource.accepts(password)
                            || (grant == nil && password != repeatPassword))
            }
        }.padding(20).frame(width: 460).background(Color.page)
            .onDisappear { clear() }
            .onChange(of: allowed) {
                if !allowed {
                    clear()
                    dismiss()
                }
            }
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.headline).accessibilityHidden(true)
            SecureField("", text: text).accessibilityLabel(label).disabled(pending != nil)
        }
    }

    private func clear() {
        pending?.cancel()
        pending = nil
        password = ""
        repeatPassword = ""
    }

    private func submit() {
        guard allowed, pending == nil, SavedPlanSource.accepts(password),
            grant != nil || repeatPassword == password
        else { return }
        let key = password
        password = ""
        repeatPassword = ""
        failed = false
        pending = Task {
            defer { pending = nil }
            guard !Task.isCancelled, allowed else { return }
            do {
                try await confirm(key)
                if !Task.isCancelled { dismiss() }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
