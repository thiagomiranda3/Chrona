#!/usr/bin/env swift  // Run after swift build. Read only synthetic Chrona windows created by this process.
import ApplicationServices
import Foundation
import CoreGraphics

func screenLocked() -> Bool {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    return session?["CGSSessionScreenIsLocked"] as? Bool == true
}

guard AXIsProcessTrusted() else {
    print("Accessibility inspection unavailable in this environment.")
    exit(2)
}
let options = CommandLine.arguments.dropFirst()
let pages = options.filter { !$0.hasPrefix("--") }
let common = [
    "overview", "daily", "timeline", "applications", "categories", "calendar", "focus", "insights",
    "ask", "atlas", "intelligence", "context", "records", "goals", "reports", "settings",
]
let personal = ["ratingActivity", "activityEmpty", "ratings", "emptyRatings", "routine", "journal", "discover", "lab", "inventory", "memories", "journey", "journeyReturns", "journeyValues", "weekPairs", "weekCategory", "weeklyReview", "weeklyValues", "wrappedValues", "wrappedReview", "timeMachine", "hourValues", "hourApps", "coach", "outcomes", "openOutcomes", "writtenOutcome", "emptyOutcomes", "weekend", "weekendApps", "weekendCategories", "rules"]
let complete = common + personal + ["wineApps", "wineProfile", "controller", "work.suggestedHours"] + ["profileHours", "profileDates", "work.profileHours", "work.profileDates", "categoryList", "categoryMissing", "categoryConfirm", "work.categoryConfirm", "resources", "work.resources", "work.automation", "work.automationCompare", "work.directory", "work.directoryNames", "work.booksPost", "work.booksReview", "work.extended", "work.protectedSetup", "work.protectedSaved", "work.protectedUnlock", "work.publicTrack", "work.publicSaved", "work.gitlabTrack", "work.gitlabSaved", "work.watchTasks", "work.watchActive", "work.notionTask", "work.notionReview", "work.todoistTask", "work.todoistReview", "work.asanaTask", "work.clickupTask", "work.asanaReview", "work.clickupReview", "work.glIssue", "work.glReview", "work.ghIssue", "work.ghReview", "work.issue", "work.issueTeam", "work.issueReview", "detours", "work.detours", "scenario", "work.scenario", "phases", "phaseApps", "goalHistory", "work.limitHistory", "goalSelection", "goalRows", "newGoal", "goalSubjects", "work.editGoal", "scenarioDays", "work.scenarioDays", "scenarioLimit", "work.scenarioLimit", "balanceDays", "askDates", "recentHours", "work.planChanges", "work.estimates", "work.accuracy", "work.monthlyCapacity", "work.weeklyCapacity", "work.dayEntries", "work.projectEntries", "work.zap", "work.zapReview", "work.planZap", "work.planZapReview", "work.calendarFile", "work.sendTime", "work.confirmTime", "work.glTime", "work.glTimeReview", "work.agenda", "work.agendaWeek", "work.agendaEdit", "work.agendaGaps", "work.agendaCovered", "work.planSearch", "work.routes", "work.projectRanks", "work.projectDetail", "work.projectTag", "answerChart", "tagRanks", "planValues", "work.draft", "work.staff", "work.xero", "work.xeroDraft", "work.draftReview", "work.quickBooks", "work.results", "pixels", "atlasCalendar", "atlasRace", "atlasCompare", "atlasCategories", "atlasCompareValues", "values", "smart", "commits", "experiments", "work.event", "work.eventDay", "work.eventList", "work.notion", "work.todoist", "work.github", "work.gitlab", "work.gitlabReview", "work.jira", "work.jiraReview", "work.clickup", "work.linear", "work.linearProjects", "work.asana", "work.csvUndo", "work.csvIntro", "work.csvSetup", "work.csvZone", "work.csvReview", "work.csvSkipped", "work.profit", "work.rates", "work.split", "work.fee", "work.feed", "work.intake", "work.quitTimer", "work.browserLaunch", "work.appTimer", "work.proxy", "work.temporary", "work.checkout", "work.stripeCLI", "work.match"] + (common + ["tasks", "planning", "timesheet", "projects"]).map { "work." + $0 }
let standard = [
    "overview", "daily", "applications", "timeline", "categories", "settings",
    "work.tasks", "work.planning", "work.timesheet", "work.settings",
]
let roles = [
    "AXButton", "AXMenuButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXLink", "AXIncrementor",
    "AXTextField", "AXTextArea", "AXDateTimeArea", "AXSlider", "AXComboBox",
]
let systemRoles = ["AXCloseButton", "AXZoomButton", "AXMinimizeButton", "AXFullScreenButton"]

func attribute(_ node: AXUIElement, _ key: String) -> AnyObject? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, key as CFString, &result) == .success else { return nil }
    return result
}

// Check the order exposed by the preview's AX tree, independently of keyboard traversal.
// This does not simulate spoken VoiceOver output or the user's navigation preferences.
func reviewOrder(_ page: String, _ language: String) -> [String] {
    func title(_ english: String, _ portuguese: String) -> String { language == "en" ? english : portuguese }
    let cancel = title("Cancel", "Cancelar")
    let back = title("Back", "Voltar")
    let customer = title("Customer ID", "ID do cliente")
    switch page {
    case "wineApps":
        return [title("SkyRacers.exe, 3 identifiers grouped", "SkyRacers.exe, 3 identificadores agrupados"),
                title("Explore usage", "Explorar uso") + " · SkyRacers.exe",
                title("Edit rules", "Editar regras") + " · SkyRacers.exe"]
    case "wineProfile":
        return [title("Back to applications", "Voltar aos aplicativos"), "SkyRacers.exe",
                title("View sessions", "Ver sessões"), title("Wine and CrossOver grouped by executable", "Wine e CrossOver agrupados por executável")
                    + " · SkyRacers.exe, wine, wineloader"]
    case "controller":
        return [title("Recognize playback and calls", "Reconhecer reprodução e chamadas"),
                title("Count controller activity in games", "Contar atividade do controle em jogos"),
                title("Allow 12 minutes for reading", "Permitir 12 minutos para leitura")]
    case "work.suggestedHours":
        return [title("Previous week", "Semana anterior"), title("Next week", "Próxima semana"),
                title("Select visible projects", "Selecionar com projeto"), title("Log selected", "Registrar seleção")]
    case "work.csvUndo":
        return [title("Imported entries · 2 · 02:15:00", "Lançamentos importados · 2 · 02:15:00"),
                title("Undo import…", "Desfazer importação…"), title("Dismiss import summary", "Fechar resumo da importação")]
    case "work.csvZone":
        return [title("Source time zone", "Fuso de origem"), title("City or region", "Cidade ou região"),
                title("Time zones", "Fusos horários"), back, title("Use time zone", "Usar fuso")]
    case "work.csvIntro", "work.csvSetup":
        var fields = [title("Import time", "Importar horas"), title("Choose CSV…", "Escolher CSV…")]
        if page == "work.csvSetup" {
            fields += [title("Source time zone", "Fuso de origem"), title("Default project", "Projeto padrão"),
                       title("Keep billable status", "Manter indicação de horas faturáveis")]
        }
        return fields + [cancel, title("Review", "Revisar")]
    case "work.csvReview", "work.csvSkipped":
        return [title("Import time", "Importar horas"),
                page == "work.csvReview" ? title("Available records", "Registros disponíveis") : title("Skipped records", "Registros ignorados"),
                cancel, back, title("Import selected", "Importar seleção")]
    case "work.profit", "work.split":
        return [title("Profit and margin", "Lucro e margem"), title("Group by", "Agrupar por"),
                title("Fixed fee", "Preço fechado"), title("Hourly rates", "Tarifas por hora"),
                title("Sort by", "Ordenar por")]
    case "categoryList", "categoryMissing":
        return [title("App, ID, tag or category", "App, ID, tag ou categoria"), title("Suggestions", "Sugestões"),
                title("Category suggestions", "Sugestões de categoria"),
                title("Clear all selections", "Limpar toda a seleção"), cancel]
    case "categoryConfirm", "work.categoryConfirm":
        return [title("All selected apps", "Todos os apps selecionados"), title("Category changes", "Alterações de categoria"),
                cancel, back, page == "work.categoryConfirm" ? title("Apply (3)", "Aplicar (3)") : title("Apply (4)", "Aplicar (4)")]
    case "resources", "work.resources":
        return [title("Local diagnostics", "Diagnóstico local"), title("Copy metrics", "Copiar métricas"),
                title("Done", "Concluir"), title("Duration", "Duração"), "CPU",
                title("Chrona power estimate", "Potência estimada do Chrona"),
                title("Interrupt wakeups", "Despertares por interrupção"),
                title("Memory", "Memória"), title("Power", "Alimentação")]
    case "ratingActivity", "activityEmpty":
        return [title("Rating history", "Histórico de avaliações"), title("Show ratings", "Ver avaliações"),
                title("Done", "Concluir"), title("Current", "Atual"), title("Mood", "Humor"),
                title("Energy", "Energia"), page == "ratingActivity" ? title("Category", "Categoria") :
                title("No matching activity", "Sem atividade correspondente")]
    case "ratings", "emptyRatings":
        return [title("Rating history", "Histórico de avaliações"), title("Done", "Concluir"),
                title("All day", "Dia todo"), title("Evening", "Noite"), title("90 days", "90 dias"),
                title("Previous", "Anterior"), title("Current", "Atual"),
                page == "ratings" ? title("Date", "Data") : title("No ratings in this period", "Sem avaliações neste período")]
    case "outcomes", "openOutcomes", "writtenOutcome":
        return [title("Past outcomes", "Objetivos anteriores"), title("Saved outcomes", "Objetivos salvos"),
                title("Close", "Fechar"), title("Reuse", "Reutilizar")]
    case "emptyOutcomes":
        return [title("Past outcomes", "Objetivos anteriores"), title("No outcomes in this period", "Nenhum objetivo neste período"),
                title("Close", "Fechar"), title("Reuse", "Reutilizar")]
    case "profileHours", "work.profileHours":
        return [title("Back to applications", "Voltar aos aplicativos"), title("View sessions", "Ver sessões"),
                title("Usage by hour", "Uso por hora"), title("Explore peak hour", "Detalhar horário de pico")]
    case "profileDates", "work.profileDates":
        return [title("Usage by date", "Uso por data"), title("Done", "Concluir"),
                title("Most recent", "Mais recentes"), title("Most time", "Maior tempo")]
    case "hourValues":
        return [title("Hourly details", "Detalhes por hora"), title("Category", "Categoria"),
                title("Hourly totals", "Totais por hora"), title("Close", "Fechar"), title("Compare apps", "Comparar apps")]
    case "hourApps":
        return [title("Category", "Categoria"), title("Apps by change", "Apps por variação"),
                title("All hours", "Todas as horas"), title("Close", "Fechar")]
    case "weekPairs", "weekCategory":
        return [title("Compare weeks", "Comparar semanas"), title("Category", "Categoria"),
                title("Change", "Variação"), title("Close", "Fechar")]
    case "weeklyValues", "wrappedValues":
        return [page == "weeklyValues" ? title("Your week", "Sua semana") : title("Recorded activity", "Atividade registrada"),
                title("Category", "Categoria"), title("Only intervals with activity", "Só intervalos com atividade"),
                title("Chart values", "Valores do gráfico"), cancel, title("Open in Timeline", "Abrir na linha do tempo")]
    case "journeyValues":
        return ["Safari", title("Only intervals with activity", "Só intervalos com atividade"),
                title("Chart values", "Valores do gráfico"), cancel, title("Open in Timeline", "Abrir na linha do tempo")]
    case "journeyReturns":
        return [title("App, category or tag", "App, categoria ou tag"), title("Clear search", "Limpar busca"),
                title("Sort by", "Ordenar por"), "Safari", title("Values", "Valores"), title("Profile", "Perfil"), title("Explore", "Explorar"),
                title("Activity · Safari", "Atividade · Safari"), title("Return dates", "Datas de retorno")]
    case "weekendApps", "weekendCategories":
        return [title("Weekend analysis", "Análise de folgas"), title("Daily averages", "Médias diárias"),
                page == "weekendApps" ? title("Search apps", "Buscar apps") : title("Search categories", "Buscar categorias"),
                title("Usage on days off", "Uso nas folgas"), title("Per active day", "Por dia ativo"),
                title("Difference", "Diferença")]
    case "work.browserLaunch":
        return ["com.apple.Safari", title("Start a work session on launch", "Iniciar sessão de trabalho ao abrir"),
                title("Project", "Projeto"), title("Task name", "Nome da tarefa"), cancel,
                title("Enable timer", "Ativar cronômetro")]
    case "work.quitTimer":
        return [title("Control the work timer from the browser", "Controlar cronômetro de trabalho pelo navegador"),
                title("Stop new browser timers when the browser quits", "Parar novos cronômetros ao sair do navegador"),
                title("Show timer key", "Mostrar chave do cronômetro")]
    case "work.calendarFile":
        return [title("Use task title", "Usar título da tarefa"), title("Event name", "Nome do evento"),
                title("Scheduled blocks", "Blocos planejados"), title("Select all", "Selecionar todos"),
                title("Clear", "Limpar"), cancel, title("Save .ics…", "Salvar .ics…")]
    case "work.jira":
        return ["Jira Cloud", title("Jira Cloud site", "Site do Jira Cloud"), title("Issue keys", "Chaves das tarefas"),
                cancel, title("Fetch for review", "Consultar para revisão")]
    case "work.jiraReview":
        return [title("Source · Jira Cloud", "Origem · Jira Cloud"), title("Default project", "Projeto padrão"),
                title("Title or project", "Título ou projeto"), title("APP-12 Calendar export, Source · APP", "APP-12 Calendar export, Origem · APP"), "90 min",
                title("APP-38 Accessibility review, Source · APP", "APP-38 Accessibility review, Origem · APP"), "30 min", cancel]
    case "work.gitlabReview":
        return [title("Source · GitLab Issues", "Origem · GitLab Issues"), title("Default project", "Projeto padrão"),
                title("Title or project", "Título ou projeto"), "#32 Calendar export", "90 min",
                "#41 Review accessibility across the planning dashboard", "30 min", cancel]
    case "work.gitlab":
        return ["gitlab.com", title("GitLab project ID", "ID do projeto no GitLab"),
                title("Page limit", "Limite de páginas"), cancel, title("Fetch for review", "Consultar para revisão")]
    case "work.planZap":
        return ["hooks.zapier.com", title("Zapier Catch Hook URL", "URL do Catch Hook do Zapier"),
                title("Include task title", "Incluir título da tarefa"), cancel, title("Review JSON", "Revisar JSON")]
    case "work.planZapReview":
        return ["hooks.zapier.com", title("Exact JSON for one task", "JSON a enviar para uma tarefa"),
                title("I checked the Zap and the data", "Conferi o Zap e os dados"), cancel, back,
                title("Send once", "Enviar uma vez")]
    case "work.zap":
        return ["hooks.zapier.com", title("Zapier Catch Hook URL", "URL do Catch Hook do Zapier"),
                title("Include task title", "Incluir título da tarefa"), title("Include project · Mobile", "Incluir projeto · Mobile"),
                cancel, title("Review JSON", "Revisar JSON")]
    case "work.zapReview":
        return ["hooks.zapier.com", title("Exact JSON for one entry", "JSON a enviar para um lançamento"),
                title("I checked the Zap and the data", "Conferi o Zap e os dados"), cancel, back,
                title("Send once", "Enviar uma vez")]
    case "work.protectedSetup":
        return ["api.todoist.com", title("Connection password", "Senha da conexão"),
                title("Repeat password", "Repita a senha"), cancel,
                title("Save and check hourly", "Salvar e consultar a cada hora")]
    case "work.protectedUnlock":
        return ["api.todoist.com", title("Connection password", "Senha da conexão"),
                cancel, title("Unlock and resume", "Desbloquear e retomar")]
    case "work.protectedSaved":
        return [title("Todoist tasks · Locked", "Tarefas do Todoist · Bloqueada"), title("Unlock…", "Desbloquear…"),
                title("Disconnect", "Desconectar"), cancel]
    case "work.gitlabTrack":
        return ["gitlab.com", title("GitLab project ID", "ID do projeto no GitLab"),
                title("Remember public project on this Mac", "Lembrar projeto público neste Mac"),
                cancel, title("Save and check hourly", "Salvar e consultar a cada hora")]
    case "work.gitlabSaved":
        return ["GitLab · 12345678", title("Disconnect", "Desconectar"), cancel]
    case "work.publicSaved":
        return ["GitHub · sample/repository", title("Disconnect", "Desconectar"), cancel]
    case "work.extended":
        return ["api.github.com", title("GitHub repository", "Repositório do GitHub"),
                title("API token (optional)", "Token da API (opcional)"), title("Page limit", "Limite de páginas"),
                title("5 pages", "5 páginas"), title("10 pages", "10 páginas"), cancel,
                title("Fetch up to 10 pages", "Consultar até 10 páginas")]
    case "work.watchTasks":
        return ["api.github.com", title("GitHub repository", "Repositório do GitHub"),
                title("API token (optional)", "Token da API (opcional)"),
                title("Check every 15 minutes for two hours", "Consultar a cada 15 minutos por duas horas"),
                cancel, title("Connect for two hours", "Conectar por duas horas")]
    case "work.planSearch":
        return [title("Title or project", "Título ou projeto"), title("Clear search", "Limpar busca"),
                title("Results · 1/3", "Resultados · 1/3"), title("Select results", "Marcar resultados"),
                title("Uncheck", "Desmarcar"), cancel, title("Reveal hidden selections · 2", "Mostrar seleção oculta · 2"),
                title("Import selected · 3", "Importar seleção · 3")]
    case "work.planChanges":
        return [title("Import type", "Tipo de importação"), title("Changes · 1/3", "Alterações · 1/3"),
                title("Title or project", "Título ou projeto"), title("Results · 1/1", "Resultados · 1/1"),
                "Initial review", cancel, title("Apply selection · 1", "Aplicar seleção · 1")]
    case "atlasCategories":
        return [title("Compare with period ending", "Comparar ao período que termina em"),
                title("Group by", "Agrupar por"), "Apps", title("Categories", "Categorias"), title("Order", "Ordem")]
    case "atlasCompareValues":
        return [title("Compare periods", "Comparar períodos"), title("Search values", "Buscar valores"),
                title("Chart values", "Valores do gráfico"), title("Done", "Concluir")]
    case "askDates":
        return [title("Question about app time", "Pergunta sobre o tempo em apps"),
                title("Choose dates", "Escolher datas"), title("From", "De"), title("Through", "Até"),
                title("Insert dates", "Inserir datas")]
    case "work.directory":
        return [title("Personal API key", "Chave pessoal da API"), cancel, title("Check names", "Consultar nomes")]
    case "work.directoryNames":
        return [title("Find a person", "Buscar pessoa"), cancel, title("Add selected", "Adicionar seleção")]
    case "work.booksPost":
        return [title("Sandbox", "Ambiente de testes"), title("Company ID", "ID da empresa"), customer,
                title("Service item ID", "ID do serviço"), title("OAuth access token", "Token de acesso OAuth"),
                cancel, title("Check in QuickBooks", "Conferir no QuickBooks")]
    case "work.booksReview":
        return [title("Sandbox", "Ambiente de testes"), title("Company", "Empresa"), customer,
                title("Service", "Serviço"), title("Issued and due", "Emissão e vencimento"),
                title("Create a test invoice only.", "Criar apenas uma fatura de teste."),
                cancel, back, title("Create test invoice", "Criar fatura de teste")]
    case "work.agendaGaps":
        return [title("Review scheduled time", "Revisar tempo agendado"), title("Select all", "Selecionar tudo"),
                title("Available intervals", "Intervalos disponíveis"), title("Non-billable", "Não faturável"),
                title("Close", "Fechar"), title("Save selected", "Salvar selecionados")]
    case "work.agendaCovered":
        return [title("Review scheduled time", "Revisar tempo agendado"),
                title("No open intervals", "Sem intervalos disponíveis"), title("Close", "Fechar"), title("Refresh", "Atualizar")]
    case "work.agenda":
        return [title("Previous month", "Mês anterior"),title("Next month", "Próximo mês"),
                title("Find a task", "Buscar tarefa"), title("Previous day", "Dia anterior"), title("Next day", "Próximo dia")]
    case "work.agendaEdit":
        return [title("Edit time", "Editar lançamento"), title("Task", "Tarefa"), title("Team", "Equipe"),
                title("Tags, comma separated", "Etiquetas separadas por vírgulas"), title("Start", "Início"),
                title("End", "Fim"), title("Plan", "Plano"),
                title("Billable", "Faturável"), cancel, title("Save", "Salvar")]
    case "work.glTime":
        return [title("Start", "Início"), title("Duration", "Duração"), title("Project ID", "ID do projeto"),
                title("Issue number", "Número da issue"), title("Personal token", "Token pessoal"),
                cancel, title("Check in GitLab", "Conferir no GitLab")]
    case "work.glTimeReview":
        return [title("Account", "Conta"), title("Project", "Projeto"), "#17 Accessibility review",
                title("Share this time on a public issue.", "Compartilhar este tempo em uma issue pública."),
                cancel, back, title("Create time entry", "Criar lançamento")]
    case "work.confirmTime":
        return [title("Start", "Início"), title("End", "Fim"), "Workspace", title("Task ID", "ID da tarefa"),
                cancel, back, title("Create time entry", "Criar lançamento")]
    case "work.notionReview":
        return ["api.notion.com", "b986c023-e303-4b20-85ec-9ab12afade43", "Design · 8891ef2a-f013-458c-b622-d7a46830a34e", "Task name",
            "Interface audit", cancel, back, title("Create page", "Criar página")]
    case "work.todoistReview":
        return ["api.todoist.com", title("Shared project", "Projeto compartilhado"), "Design · 123",
            "Interface audit", cancel, back, title("Create task", "Criar tarefa")]
    case "work.asanaReview", "work.clickupReview":
        return [page == "work.asanaReview" ? "app.asana.com" : "api.clickup.com", "Studio · 100", "Design · 123",
            "Interface audit", cancel, back, title("Create task", "Criar tarefa")]
    case "work.glIssue":
        return ["gitlab.com", title("GitLab project ID", "ID do projeto no GitLab"),
                title("Project access token", "Token de acesso do projeto"), title("Issue title", "Título da issue"),
                cancel, title("Check project", "Conferir projeto")]
    case "work.glReview":
        return ["gitlab.com", "studio/design · 42", "Interface audit", cancel, back, title("Create on GitLab", "Criar no GitLab")]
    case "work.ghReview":
        return ["api.github.com", "studio/design", "Interface audit", cancel, back, title("Create on GitHub", "Criar no GitHub")]
    case "work.issueReview":
        return ["api.linear.app", title("Team", "Equipe"), cancel, back, title("Create in Linear", "Criar no Linear")]
    default: return []
    }
}

func check(_ page: String, _ language: String) throws -> Bool {
    if screenLocked() {
        print("Accessibility inspection unavailable while the macOS session is locked.")
        exit(2)
    }
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let app = Process()
    app.executableURL = URL(fileURLWithPath: ".build/debug/Chrona").standardizedFileURL
    let professional = page.hasPrefix("work.")
    app.arguments =
        ["--preview", "--check-runtime", "-language", language] + (professional ? ["--professional"] : [])
    var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CHRONA_") }
    env["HOME"] = folder.path
    env["CFFIXED_USER_HOME"] = folder.path
    env["TMPDIR"] = folder.path + "/"
    env["CHRONA_PAGE"] = String(page.split(separator: ".").last ?? "overview")
    if ["wineApps", "wineProfile"].contains(page) {
        env["CHRONA_PAGE"] = "applications"
        env["CHRONA_WINDOWS"] = "1"
        if page == "wineProfile" { env["CHRONA_PROFILE"] = "SkyRacers.exe" }
    }
    if page == "controller" {
        env["CHRONA_PAGE"] = "settings"
        env["CHRONA_SETTINGS"] = "2"
    }
    if page == "work.suggestedHours" {
        env["CHRONA_PAGE"] = "timesheet"
        env["CHRONA_SHEET"] = "4"
    }
    if ["weekPairs", "weekCategory"].contains(page) {
        env["CHRONA_PAGE"] = "discover"
        env["CHRONA_DISCOVER"] = "1"
        env["CHRONA_WEEK_PAIRS"] = "1"
        if page == "weekCategory" { env["CHRONA_VALUE_CATEGORY"] = "Development" }
    }
    if ["profileHours", "profileDates", "work.profileHours", "work.profileDates"].contains(page) {
        env["CHRONA_PAGE"] = "applications"
        env["CHRONA_PROFILE"] = "com.apple.dt.Xcode"
        if page.hasSuffix("Dates") { env["CHRONA_PROFILE_HOUR"] = "1" }
    }
    if ["hourValues", "hourApps"].contains(page) {
        env["CHRONA_PAGE"] = "discover"
        env["CHRONA_DISCOVER"] = "2"
        env["CHRONA_HOUR_VALUES"] = page == "hourApps" ? "apps" : "hours"
        if page == "hourApps" { env["CHRONA_VALUE_CATEGORY"] = "Development" }
    }
    if ["weeklyReview", "weeklyValues", "wrappedValues", "wrappedReview", "timeMachine"].contains(page) {
        env["CHRONA_PAGE"] = "discover"
        env["CHRONA_DISCOVER"] = page == "timeMachine" ? "2" : page.hasPrefix("weekly") ? "1" : "3"
        if page.hasSuffix("Values") { env["CHRONA_DISCOVER_VALUES"] = "1" }
        if page == "weeklyValues" { env["CHRONA_VALUE_CATEGORY"] = "Development" }
    }
    if page == "ratingActivity" || page == "activityEmpty" {
        env["CHRONA_PAGE"] = "daily"
        env["CHRONA_RATINGS"] = page == "ratingActivity" ? "activity" : "activityEmpty"
    }
    if page == "ratings" || page == "emptyRatings" {
        env["CHRONA_PAGE"] = "daily"
        env["CHRONA_RATINGS"] = page == "ratings" ? "history" : "empty"
    }
    let outcomes = ["outcomes": "all", "openOutcomes": "open", "writtenOutcome": "written", "emptyOutcomes": "empty"]
    if page == "coach" || outcomes[page] != nil {
        env["CHRONA_PAGE"] = "daily"
        env["CHRONA_COACH"] = "1"
        env["CHRONA_OUTCOMES"] = outcomes[page]
    }
    if page == "journeyValues" {
        env["CHRONA_PAGE"] = "journey"
        env["CHRONA_JOURNEY"] = "streak"
        env["CHRONA_JOURNEY_SEARCH"] = "Safari"
        env["CHRONA_JOURNEY_VALUES"] = "1"
    }
    if page == "journeyReturns" {
        env["CHRONA_PAGE"] = "journey"
        env["CHRONA_JOURNEY"] = "returns"
        env["CHRONA_JOURNEY_SEARCH"] = "Safari"
        env["CHRONA_JOURNEY_RETURNS"] = "1"
    }
    if page == "weekendApps" || page == "weekendCategories" {
        env["CHRONA_PAGE"] = "weekend"
        env["CHRONA_WEEKEND"] = page == "weekendApps" ? "1" : "2"
    }
    if ["work.planFields", "work.planDetails", "work.planFiles"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = String(page.dropFirst("work.plan".count)).lowercased()
    }
    if ["work.booksPost","work.booksReview","work.xero","work.xeroDraft","work.draftReview","work.quickBooks","work.results","work.account"].contains(page) {
        env["CHRONA_PAGE"] = "timesheet"
        env["CHRONA_SHEET"] = "2"
        env["CHRONA_ACCOUNT"] = page == "work.account" ? "export" : String(page.dropFirst("work.".count))
    }
    if page == "pixels" || page == "atlasCalendar" {
        env["CHRONA_PAGE"] = "atlas"
        env["CHRONA_ATLAS"] = page == "pixels" ? "pixels" : "calendar"
    }
    if page == "values" {
        env["CHRONA_PAGE"] = "atlas"
        env["CHRONA_ATLAS"] = "river"
        env["CHRONA_VALUES"] = "1"
    }
    if ["atlasRace", "atlasCompare", "atlasCategories", "atlasCompareValues"].contains(page) {
        env["CHRONA_PAGE"] = "atlas"
        env["CHRONA_ATLAS"] = page == "atlasRace" ? "race" : "compare"
        if page == "atlasCategories" {
            env["CHRONA_COMPARE_GROUP"] = "categories"
            env["CHRONA_COMPARE_ORDER"] = "decrease"
        }
        if page == "atlasCompareValues" { env["CHRONA_VALUES"] = "1" }
    }
    if page == "smart" {
        env["CHRONA_PAGE"] = "rules"
        env["CHRONA_RULES"] = "4"
        env["CHRONA_SMART"] = "1"
    }
    if page == "commits" {
        env["CHRONA_PAGE"] = "context"
        env["CHRONA_GIT"] = "1"
    }
    if page == "experiments" {
        env["CHRONA_PAGE"] = "lab"
        env["CHRONA_LAB"] = "1"
    }
    if page == "work.projectTag" {
        env["CHRONA_PAGE"] = "ask"
        env["CHRONA_ASK"] = "Tag Studio in project Atlas last week"
        env["CHRONA_ASK_CHART"] = "1"
    }
    if page == "work.projectRanks" || page == "work.projectDetail" {
        env["CHRONA_PAGE"] = "ask"
        env["CHRONA_ASK"] = page == "work.projectRanks" ? "Top projects last week" : "Time in project Atlas last week"
    }
    if page == "detours" || page == "work.detours" {
        env["CHRONA_PAGE"] = "intelligence"
        env["CHRONA_DETOURS"] = "1"
    }
    if page == "scenarioDays" || page == "work.scenarioDays" {
        env["CHRONA_PAGE"] = "intelligence"
        env["CHRONA_SCENARIO"] = page == "scenarioDays" ? "tag" : "all"
        env["CHRONA_DAY_REVIEW"] = "1"
    }
    if page == "scenarioLimit" || page == "work.scenarioLimit" {
        env["CHRONA_PAGE"] = "intelligence"
        env["CHRONA_SCENARIO"] = page == "scenarioLimit" ? "tag" : "all"
        env["CHRONA_LIMIT"] = "1"
    }
    if let option = ["goalHistory":"history", "work.limitHistory":"weekly", "goalSelection":"filtered", "goalRows":"list", "newGoal":"new", "goalSubjects":"subjects", "work.editGoal":"edit"][page] {
        env["CHRONA_PAGE"] = "goals"
        env["CHRONA_GOALS"] = option
    }
    if page == "phases" || page == "phaseApps" {
        env["CHRONA_PAGE"] = "journal"
        env["CHRONA_JOURNAL"] = "3"
        if page == "phaseApps" { env["CHRONA_PHASE_APPS"] = "1" }
    }
    if page == "scenario" || page == "work.scenario" {
        env["CHRONA_PAGE"] = "intelligence"
        env["CHRONA_SCENARIO"] = page == "scenario" ? "tag" : "all"
    }
    if page == "balanceDays" {
        env["CHRONA_PAGE"] = "memories"
        env["CHRONA_BALANCE"] = "1"
    }
    if page == "askDates" {
        env["CHRONA_PAGE"] = "ask"
        env["CHRONA_ASK_DATES"] = "1"
    }
    if page == "recentHours" {
        env["CHRONA_PAGE"] = "ask"
        env["CHRONA_ASK"] = language == "en" ? "Total last 48 hours" : "Tempo total nas últimas 48 horas"
        env["CHRONA_ASK_CHART"] = "1"
    }
    if let step = ["work.notionTask":"notion", "work.notionReview":"notionReview", "work.todoistTask":"todoist", "work.todoistReview":"todoistReview", "work.asanaTask":"asana", "work.clickupTask":"clickup",
        "work.asanaReview":"asanaReview", "work.clickupReview":"clickupReview"][page] {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_TASK_DESTINATION"] = step
    }
    if ["work.glIssue", "work.glReview"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_GL_ISSUE"] = page == "work.glIssue" ? "setup" : "review"
    }
    if ["work.ghIssue", "work.ghReview"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_GH_ISSUE"] = page == "work.ghIssue" ? "setup" : "review"
    }
    if ["work.issue", "work.issueTeam", "work.issueReview"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_NEW_ISSUE"] = page == "work.issue" ? "team" : page == "work.issueTeam" ? "choose" : "review"
    }
    if ["work.watchTasks", "work.watchActive"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "intake"
        if page == "work.watchTasks" {
            env["CHRONA_WATCH_TASKS"] = "1"
            env["CHRONA_CONNECT"] = "github"
        } else {
            env["CHRONA_WATCH_ACTIVE"] = "1"
        }
    }
    if ["work.estimates", "work.accuracy"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = page == "work.estimates" ? "estimates" : "accuracy"
    }
    if ["categoryList", "categoryMissing", "categoryConfirm", "work.categoryConfirm"].contains(page) {
        env["CHRONA_PAGE"] = "applications"
        env["CHRONA_CATEGORIES"] = "review"
        if page == "categoryMissing" { env["CHRONA_CATEGORY_STEP"] = "filtered" }
        if page.hasSuffix("Confirm") { env["CHRONA_CATEGORY_STEP"] = "confirm" }
    }
    if page == "resources" || page == "work.resources" {
        env["CHRONA_PAGE"] = "settings"
        env["CHRONA_RESOURCE"] = page == "resources" ? "single" : "compare"
    }
    if page == "work.extended" {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "intake"
        env["CHRONA_CONNECT"] = "github"
        env["CHRONA_EXTENDED"] = "1"
    }
    if let step = ["work.protectedSetup":"setup", "work.protectedSaved":"saved", "work.protectedUnlock":"unlock"][page] {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "intake"
        env["CHRONA_PROTECTED_SOURCE"] = step
        if step == "setup" { env["CHRONA_CONNECT"] = "todoist" }
    }
    if ["work.gitlabTrack", "work.gitlabSaved"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "intake"
        env["CHRONA_PUBLIC_TRACK"] = page == "work.gitlabTrack" ? "enable" : "saved"
        if page == "work.gitlabTrack" { env["CHRONA_CONNECT"] = "gitlab" }
        if page == "work.gitlabSaved" { env["CHRONA_GITLAB_SAVED"] = "1" }
    }
    if ["work.publicTrack", "work.publicSaved"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "intake"
        env["CHRONA_PUBLIC_TRACK"] = page == "work.publicTrack" ? "enable" : "saved"
        if page == "work.publicTrack" { env["CHRONA_CONNECT"] = "github" }
    }
    if page == "work.planChanges" {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "intake"
        env["CHRONA_PLAN_CHANGES"] = "1"
    }
    if ["work.dayEntries", "work.projectEntries"].contains(page) {
        env["CHRONA_PAGE"] = "timesheet"
        env["CHRONA_ENTRIES"] = page == "work.dayEntries" ? "day" : "project"
    }
    if page == "work.calendarFile" {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "calendarFile"
    }
    if ["work.planZap", "work.planZapReview"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_ZAP"] = page == "work.planZap" ? "edit" : "review"
    }
    if ["work.zap", "work.zapReview"].contains(page) {
        env["CHRONA_PAGE"] = "tasks"
        env["CHRONA_ZAP"] = page == "work.zap" ? "edit" : "review"
    }
    if ["work.agenda", "work.agendaWeek", "work.agendaEdit", "work.agendaGaps", "work.agendaCovered"].contains(page) {
        if page == "work.agendaGaps" { env["CHRONA_AGENDA_GAPS"] = "review" }
        if page == "work.agendaCovered" { env["CHRONA_AGENDA_GAPS"] = "empty" }
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "calendar"
        env["CHRONA_WEEK"] = page == "work.agendaWeek" ? "1" : "0"
        if page == "work.agendaEdit" { env["CHRONA_AGENDA_EDIT"] = "1" }
    }
    if ["work.glTime", "work.glTimeReview"].contains(page) {
        env["CHRONA_PAGE"] = "tasks"
        env["CHRONA_GL_TIME"] = page == "work.glTime" ? "edit" : "review"
    }
    if ["work.sendTime", "work.confirmTime"].contains(page) {
        env["CHRONA_PAGE"] = "tasks"
        env["CHRONA_SEND_TIME"] = page == "work.sendTime" ? "edit" : "review"
    }
    if page == "answerChart" {
        env["CHRONA_PAGE"] = "ask"
        env["CHRONA_ASK"] = "Total last 30 days"
        env["CHRONA_ASK_CHART"] = "1"
    }
    if page == "tagRanks" {
        env["CHRONA_PAGE"] = "ask"
        env["CHRONA_ASK"] = "Top tags last week"
    }
    if page == "planValues" {
        env["CHRONA_PAGE"] = "routine"
        env["CHRONA_PLAN_VALUES"] = "1"
    }
    if page == "work.jiraReview" {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "intake"
        env["CHRONA_JIRA_REVIEW"] = "1"
    }
    if page == "work.gitlabReview" {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "intake"
        env["CHRONA_GITLAB_REVIEW"] = "1"
    }
    if page == "work.planSearch" { env["CHRONA_IMPORT_QUERY"] = "atlas" }
    if page == "work.routes" || page == "work.planSearch" {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "intake"
        env["CHRONA_DESTINATIONS"] = "1"
    }
    if page == "work.draft" {
        env["CHRONA_PAGE"] = "projects"
        env["CHRONA_PROJECT_DRAFT"] = "1"
    }
    if ["work.directory", "work.directoryNames"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "capacity"
        env["CHRONA_DIRECTORY"] = page == "work.directory" ? "check" : "review"
    }
    if ["work.monthlyCapacity", "work.weeklyCapacity"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "capacity"
        env["CHRONA_CAPACITY"] = page == "work.monthlyCapacity" ? "month" : "week"
        if page == "work.weeklyCapacity" { env["CHRONA_DAILY_LOAD"] = "1" }
    }
    if page == "work.staff" {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "capacity"
        env["CHRONA_STAFF"] = "review"
    }
    if ["work.event", "work.eventList", "work.eventDay"].contains(page) {
        env["CHRONA_PAGE"] = "tasks"
        env["CHRONA_EVENTS"] = "1"
        env["CHRONA_QUEUE"] = page == "work.eventDay" ? "day" : (page == "work.eventList" ? "list" : "1")
    }
    if ["work.notion", "work.todoist", "work.github", "work.gitlab", "work.jira", "work.clickup", "work.linear", "work.linearProjects", "work.asana"].contains(page) {
        env["CHRONA_CONNECT"] = String(page.dropFirst("work.".count))
    }
    if ["work.feed", "work.intake", "work.notion", "work.todoist", "work.github", "work.gitlab", "work.jira", "work.clickup", "work.linear", "work.linearProjects", "work.asana"].contains(page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "intake"
    }
    if page == "work.feed" { env["CHRONA_FEED"] = "1" }
    if page == "work.quitTimer" {
        env["CHRONA_PAGE"] = "settings"
        env["CHRONA_SETTINGS"] = "3"
        env["CHRONA_QUIT_TIMER"] = "1"
    }
    if page == "work.browserLaunch" {
        env["CHRONA_PAGE"] = "settings"
        env["CHRONA_SETTINGS"] = "3"
        env["CHRONA_AUTO_TIMER"] = "browser"
    }
    if page == "work.appTimer" {
        env["CHRONA_PAGE"] = "settings"
        env["CHRONA_SETTINGS"] = "3"
        env["CHRONA_AUTO_TIMER"] = "1"
    }
    if page == "work.temporary" || page == "work.proxy" {
        env["CHRONA_PAGE"] = "timesheet"
        env["CHRONA_SHEET"] = "2"
        env["CHRONA_TEMP"] = page == "work.proxy" ? "proxy" : "1"
    }
    if page == "work.stripeCLI" {
        env["CHRONA_PAGE"] = "timesheet"
        env["CHRONA_SHEET"] = "2"
        env["CHRONA_MATCH"] = "cli"
    }
    if ["work.match", "work.checkout"].contains(page) {
        env["CHRONA_PAGE"] = "timesheet"
        env["CHRONA_SHEET"] = "2"
        env[page == "work.match" ? "CHRONA_MATCH" : "CHRONA_LINKS"] = "1"
    }
    if page == "work.copies" {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "files"
        env["CHRONA_COPIES"] = "1"
    }
    if let index = ["work.month", "work.week", "work.team", "work.stacked"].firstIndex(of: page) {
        env["CHRONA_PAGE"] = "planning"
        env["CHRONA_PLANNER"] = "calendar"
        env["CHRONA_WEEK"] = String(index)
    }
    if page == "work.automation" || page == "work.automationCompare" {
        env["CHRONA_PAGE"] = "timesheet"
        env["CHRONA_AUTOMATE"] = page == "work.automation" ? "1" : "compare"
    }
    if page == "work.csvUndo" {
        env["CHRONA_PAGE"] = "timesheet"
        env["CHRONA_WORK_UNDO"] = "1"
    }
    let csv = ["work.csvIntro": "empty", "work.csvSetup": "setup", "work.csvZone": "zone", "work.csvReview": "review", "work.csvSkipped": "skipped"]
    if let state = csv[page] {
        env["CHRONA_PAGE"] = "timesheet"
        env["CHRONA_WORK_CSV"] = state
    }
    if ["work.profit", "work.rates", "work.fee", "work.split"].contains(page) {
        env["CHRONA_PAGE"] = "timesheet"
        env["CHRONA_SHEET"] = "1"
        let codes = ["work.rates": "rate", "work.fee": "fee", "work.split": "task"]
        env["CHRONA_PROFIT"] = codes[page] ?? "client"
        if page == "work.split" { env["CHRONA_PROFIT_SORT"] = "losses" }
    }
    env["CHRONA_SMALL"] = "narrow"
    env["CHRONA_PERIOD"] = "seven"
    app.environment = env
    app.standardOutput = FileHandle.nullDevice
    try app.run()
    defer {
        if app.isRunning { app.terminate() }
        app.waitUntilExit()
    }
    let preview = AXUIElementCreateApplication(app.processIdentifier)
    func windows() -> [AXUIElement] {
        attribute(preview, "AXWindows") as? [AXUIElement] ?? []
    }
    for _ in 0..<60 where app.isRunning && windows().isEmpty {
        Thread.sleep(forTimeInterval: 0.1)
    }
    Thread.sleep(forTimeInterval: 1)
    guard app.isRunning, let window = windows().first(where: {
        ["AXWindow", "AXSheet"].contains(attribute($0, "AXRole") as? String ?? "")
    }) else {
        print("Missing preview for \(page)")
        return false
    }
    let reviewingBlocks = page == "work.agendaGaps" || page == "work.agendaCovered"
    if reviewingBlocks {
        // The day, selected blocks and free intervals load in separate passes.
        func children(_ node: AXUIElement) -> [AXUIElement] {
            attribute(node, "AXChildren") as? [AXUIElement] ?? []
        }
        let readyLabel = page == "work.agendaGaps"
            ? (language == "en" ? "Select all" : "Selecionar tudo")
            : (language == "en" ? "No open intervals" : "Sem intervalos disponíveis")
        for _ in 0..<30 where app.isRunning {
            if let sheet = children(window).first(where: { attribute($0, "AXRole") as? String == "AXSheet" }),
                let host = children(sheet).first,
                children(host).contains(where: { node in
                    ["AXTitle", "AXDescription", "AXValue"].contains { attribute(node, $0) as? String == readyLabel }
                }) {
                break
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }
    var gaps = 0
    var count = 0
    var unnamed = 0
    var total = 0
    var secure = false
    var draftName = false
    var yearSelections = 0
    var valueRows = 0
    var hoursRead = 0
    var comparisonDays = 0
    var filteredValues = false
    var agendaDates = 0
    var agendaBlocks = 0
    var activeSummary = false
    var dayTypes = 0
    let order = reviewOrder(page, language)
    var reuseEnabled: Bool?
    var activityRows = 0
    var ratingRows = 0
    var profileRows = 0
    var csvEntries = 0
    var profitRows = 0
    var matched = 0
    func walk(_ node: AXUIElement, _ depth: Int) {
        guard depth < 50, total < 2500, app.isRunning else { return }
        total += 1
        func text(_ key: String) -> String { attribute(node, key) as? String ?? "" }
        let role = text("AXRole")
        guard role != "AXApplication" else { return }
        let subrole = text("AXSubrole")
        if subrole == "AXSecureTextField" { secure = true }
        guard role != "AXScrollBar", !systemRoles.contains(subrole) else { return }
        var label = ["AXTitle", "AXDescription", "AXHelp"].map(text).filter { !$0.isEmpty }
        if label.isEmpty, let related = attribute(node, "AXTitleUIElement"),
            CFGetTypeID(related) == AXUIElementGetTypeID(),
            let linked = attribute(related as! AXUIElement, "AXValue") as? String, !linked.isEmpty
        {
            label.append(linked)
        }
        let value = text("AXValue")
        if role == "AXSheet" { matched = 0 }
        if page == "ratingActivity", role == "AXStaticText",
            value.contains(language == "en" ? "Rating 1–2," : "Nota 1–2,"),
            value.contains(language == "en" ? "Rating 4–5," : "Nota 4–5,") {
            activityRows += 1
        }
        if ["ratings", "emptyRatings"].contains(page), role == "AXButton",
            label.contains(language == "en" ? "Open Daily review" : "Abrir Revisão diária"),
            label.contains(where: { $0.contains(language == "en" ? "Mood " : "Humor ") && $0.contains(language == "en" ? "Energy " : "Energia ") }) {
            ratingRows += 1
        }
        if role == "AXButton" {
            if page.hasSuffix("profileHours"), label.contains(language == "en" ? "Show dates for this hour" : "Ver uso por data") { profileRows += 1 }
            if page.hasSuffix("profileDates"), label.contains(language == "en" ? "Open this hour in Timeline" : "Abrir esta hora na linha do tempo") { profileRows += 1 }
        }
        if reviewingBlocks, role == "AXCheckBox", label.contains(where: { $0.hasSuffix("00:15:00") }) {
            gaps += 1
        }
        if page == "work.agenda" && role == "AXButton" {
            if value.contains(language == "en" ? ", logged " : ", registrado ") { agendaDates += 1 }
            if label.contains(where: { $0.hasPrefix(language == "en" ? "Scheduled, " : "Agendado, ") }) {
                agendaBlocks += 1
            }
        }
        if ["hourValues", "hourApps"].contains(page), role == "AXStaticText", value.contains(", A "),
            value.contains(", B "), value.contains(language == "en" ? ", Change " : ", Variação ") {
            hoursRead += 1
        }
        if ["weekPairs", "weekCategory"].contains(page), role == "AXStaticText",
           label.contains(where: { $0.hasPrefix(language == "en" ? "Difference · " : "Diferença · ") }) {
            comparisonDays += 1
        }
        if ["weeklyValues", "weekCategory", "hourApps"].contains(page), label.contains(language == "en" ? "Category" : "Categoria"),
           value == (language == "en" ? "Development" : "Desenvolvimento") { filteredValues = true }
        if ["work.profit", "work.split"].contains(page), role == "AXStaticText",
           value.contains(language == "en" ? ", Profit " : ", Lucro "),
           value.contains(language == "en" ? ", Margin " : ", Margem "),
           value.contains(language == "en" ? ", Expenses " : ", Despesas ") {
            profitRows += 1
        }
        if matched < order.count,
            label.contains(order[matched]) || (role == "AXStaticText" && value == order[matched])
        {
            matched += 1
        }
        if role == "AXTextField", value == (language == "en" ? "Website redesign" : "Redesign do site") {
            draftName = true
        }
        if role == "AXButton", label.contains(language == "en" ? "Daily activity" : "Atividade diária"),
           value.contains(" · ") { yearSelections += 1 }
        if role == "AXButton", label.contains(language == "en" ? "Daily activity" : "Atividade diária"),
           value.hasSuffix(language == "en" ? ", Workday" : ", Dia útil")
               || value.hasSuffix(language == "en" ? ", Day off" : ", Folga") { dayTypes += 1 }
        if page == "work.csvReview", role == "AXCheckBox", label.contains(where: { $0.hasPrefix("#") }) { csvEntries += 1 }
        if page == "work.csvZone", role == "AXStaticText", value.hasPrefix("America/Sao_Paulo") { csvEntries += 1 }
        if page == "work.csvSkipped", role == "AXStaticText", value.hasPrefix("#") { csvEntries += 1 }
        if outcomes[page] != nil {
            if role == "AXRow" { valueRows += 1 }
            if role == "AXButton", label.contains(language == "en" ? "Reuse" : "Reutilizar") {
                reuseEnabled = attribute(node, "AXEnabled") as? Bool
            }
        }
        if role == "AXRow" && ["values", "journeyValues", "weeklyValues", "wrappedValues", "planValues", "atlasCompareValues"].contains(page) { valueRows += 1 }
        if role == "AXStaticText", ["weekendApps", "weekendCategories"].contains(page),
           value.contains(language == "en" ? ", Workdays " : ", Dias úteis "),
           value.contains(language == "en" ? ", Days off " : ", Folgas "),
           value.contains(language == "en" ? ", Difference " : ", Diferença ") { valueRows += 1 }
        if role == "AXStaticText", value.hasPrefix(language == "en" ? "Active time, " : "Tempo ativo, ") {
            activeSummary = true
        }
        let action = roles.contains(role)
        let missing = action && label.isEmpty && (role != "AXButton" || value.isEmpty)
        if action { count += 1 }
        if missing { unnamed += 1 }
        if options.contains("--verbose") || missing {
            print(
                String(repeating: " ", count: depth), role, subrole, label, value, text("AXIdentifier"),
                text("AXPlaceholderValue"),
                missing ? "UNNAMED" : "")
        }
        // Named steppers and date pickers own the standard increment buttons.
        if role == "AXIncrementor" || role == "AXDateTimeArea" { return }
        for child in attribute(node, "AXChildren") as? [AXUIElement] ?? [] { walk(child, depth + 1) }
    }
    walk(window, 0)
    print("\(page) \(language) · \(total) nodes · \(count) controls · \(unnamed) unnamed")
    if (page.hasSuffix("profileHours") && profileRows != 24) || (page.hasSuffix("profileDates") && profileRows == 0) {
        print("Unexpected app hour count", profileRows)
        return false
    }
    if (page == "ratings" && ratingRows < 2) || (page == "emptyRatings" && ratingRows > 0) {
        print("Unexpected number of ratings", ratingRows)
        return false
    }
    if page == "ratingActivity" && activityRows < 2 {
        print("Unexpected number of activity comparisons", activityRows)
        return false
    }
    if matched < order.count {
        print("Missing or out of order in \(page) \(language) after \(matched) checks · \(order[matched])")
        return false
    }
    if ["work.extended","work.protectedSetup","work.protectedUnlock","work.directory","work.booksPost","work.watchTasks","work.notionTask","work.todoistTask","work.asanaTask","work.clickupTask","work.glIssue","work.ghIssue","work.issue","work.glTime","work.sendTime","work.zap","work.planZap","work.xero","work.xeroDraft","work.quickBooks","work.notion","work.todoist","work.github", "work.clickup", "work.linear", "work.linearProjects", "work.asana"].contains(page) && !secure {
        print("Missing secure field")
        return false
    }
    if ["work.jira", "work.jiraReview", "work.gitlab", "work.gitlabTrack", "work.gitlabSaved", "work.glReview", "work.glTimeReview"].contains(page) && secure {
        print("Unexpected credential field on public project")
        return false
    }
    if page == "work.draft" && !draftName {
        print("Missing editable project draft")
        return false
    }
    if ["pixels", "atlasCalendar"].contains(page) && yearSelections != 1 {
        print("Expected a single accessible day selector")
        return false
    }
    if reviewingBlocks && gaps != (page == "work.agendaGaps" ? 3 : 0) {
        print("Unexpected available intervals", gaps)
        return false
    }
    if page == "work.agenda" && (agendaDates < 28 || agendaBlocks < 1) {
        print("Missing accessible calendar dates or blocks", agendaDates, agendaBlocks)
        return false
    }
    if ["work.profit", "work.split"].contains(page) && profitRows < 2 {
        print("Missing profit and margin values", profitRows)
        return false
    }
    if (page == "work.csvZone" && csvEntries != 1) || (page == "work.csvReview" && csvEntries != 3) || (page == "work.csvSkipped" && csvEntries != 2) {
        print("Unexpected CSV review records", csvEntries)
        return false
    }
    if let scenario = outcomes[page] {
        let required = scenario == "empty" ? 0 : scenario == "open" ? 2 : 6
        if valueRows != required || reuseEnabled != (scenario == "all" || scenario == "open") {
            print("Unexpected outcome count or reuse state", valueRows, reuseEnabled as Any)
            return false
        }
    }
    if (page == "hourValues" && hoursRead != 24) || (page == "hourApps" && hoursRead < 2) {
        print("Missing hour comparison rows", hoursRead)
        return false
    }
    if ["weekPairs", "weekCategory"].contains(page) && comparisonDays != 7 {
        print("Missing weekday changes", comparisonDays)
        return false
    }
    if ["weeklyValues", "weekCategory", "hourApps"].contains(page) && !filteredValues {
        print("Missing selected category")
        return false
    }
    let today = Date()
    let firstOfYear = Calendar.current.ordinality(of: .day, in: .year, for: today) == 1
    let requiredRows = page == "wrappedValues" && firstOfYear ? 1 : 2
    if ["values", "journeyValues", "weeklyValues", "wrappedValues", "planValues", "atlasCompareValues", "weekendApps", "weekendCategories"].contains(page) && valueRows < requiredRows {
        print("Missing chart values")
        return false
    }
    if ["weekend", "weekendApps", "weekendCategories"].contains(page) && dayTypes != 1 {
        print("Missing day type in chart selection")
        return false
    }
    if page == "overview" && !activeSummary {
        print("Missing combined activity summary")
        return false
    }
    return count > 0 && unnamed == 0 && total < 2500
}
var ok = true
let defaults = options.contains("--all") ? complete : standard
for page in pages.isEmpty ? defaults : pages {
    for language in options.contains("--english") ? ["en"] : ["en", "pt-BR"] {
        if try !check(page, language) { ok = false }
    }
}
exit(ok ? 0 : 1)
