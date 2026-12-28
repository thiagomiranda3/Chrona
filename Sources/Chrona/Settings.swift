import ChronaCore
import LocalAuthentication
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct SettingsView: View {
    @ObservedObject var model: Monitor
    @AppStorage("appearance", store: .standard) var appearance = "auto"
    @AppStorage("language", store: .standard) var language = "auto"
    @AppStorage("idleMinutes") var idle = 3
    @AppStorage("label") var label = 0
    @AppStorage("notifications") var notices = false
    @AppStorage("hotkey", store: .standard) var hotkey = false
    @AppStorage("protect") var protect = false
    @AppStorage("startHour") var startHour = 9
    @AppStorage("endHour") var endHour = 18
    @AppStorage("scheduledTracking") var scheduledTracking = false
    @AppStorage("weekly") var weekly = false
    @AppStorage("bedtime") var bedtime = -1
    @AppStorage("restReminder") var restReminder = false
    @AppStorage("breakMinutes") var breaks = 0
    @ObservedObject private var updateService = UpdateService.shared
    @AppStorage("automaticUpdates", store: .standard) var automaticUpdates = false
    @AppStorage("updates", store: .standard) var updates = false
    @AppStorage("web") var web = false
    @AppStorage("excludedHosts") var excludedHosts = ""
    @AppStorage("editor") var editor = false
    @State private var tab = 0
    @State private var menuOptions = false
    @State var login = SMAppService.mainApp.status == .enabled
    @State var confirm = false
    @State private var clearing = false
    @State var pending: Archive?
    @State var password = ""
    @State var transferring = false
    var body: some View {
        VStack(spacing: 0) {
            Picker(l("Settings section", "Seção dos ajustes"), selection: $tab) {
                Text(l("General", "Geral")).tag(0)
                Text(l("Schedule", "Horários")).tag(1)
                Text(l("Privacy", "Privacidade")).tag(2)
                Text(l("Integrations", "Integrações")).tag(3)
                Text(l("Data", "Dados")).tag(4)
                Text(l("Review", "Revisão")).tag(5)
                Text(l("Storage", "Arquivos")).tag(6)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 740).padding(.bottom, 6)
            Form {
                if tab == 0 {
                    ModeSettings(hub: model.hub, model: model)
                    Section(l("Appearance", "Aparência")) {
                        Picker(l("Theme", "Tema"), selection: $appearance) {
                            Text(l("System", "Sistema")).tag("auto")
                            Text(l("Light", "Claro")).tag("light")
                            Text(l("Dark", "Escuro")).tag("dark")
                        }.pickerStyle(.segmented)
                        Picker(l("Language", "Idioma"), selection: $language) {
                            Text(l("System", "Sistema")).tag("auto")
                            Text("Português (Brasil)").tag("pt-BR")
                            Text("English").tag("en")
                        }.onChange(of: language) { model.revision += 1 }
                    }
                    Section(l("Collection", "Coleta")) {
                        Toggle(l("Start at login", "Iniciar com o Mac"), isOn: $login).onChange(of: login) {
                            model.attempt {
                                if login {
                                    try SMAppService.mainApp.register()
                                } else {
                                    try SMAppService.mainApp.unregister()
                                }
                            }
                        }
                        Picker(l("Menu bar", "Barra de menu"), selection: $label) {
                            Text(l("Icon", "Ícone")).tag(0)
                            Text("Total").tag(1)
                            Text(l("Six-hour sparkline", "Gráfico das últimas seis horas")).tag(4)
                            Text(l("Session", "Sessão")).tag(2)
                            Text(l("Focus share", "Foco (%)")).tag(3)
                        }.onChange(of: label) { model.refreshToday() }
                        Button(l("Customize menu and floating panel", "Personalizar menu e painel flutuante")) {
                            menuOptions = true
                        }
                        .sheet(isPresented: $menuOptions) {
                            MenuOptions(model: model).defaultAppStorage(model.defaults)
                        }
                        Stepper(l("Idle timeout", "Inatividade") + " · \(idle) min", value: $idle, in: 1...180)
                            .onChange(
                                of: idle
                            ) { model.sample() }
                        Stepper(
                            l("Focus threshold", "Bloco de foco") + " · \(model.focus) min", value: $model.focus,
                            in: 1...240
                        )
                        .onChange(of: model.focus) {
                            model.attempt {
                                try model.store.set("focus", model.focus)
                                model.revision += 1
                            }
                        }
                        Toggle(
                            l(
                                "Enable notifications for goals, timers and reminders",
                                "Notificações de metas, temporizadores e lembretes"),
                            isOn: $notices
                        ).onChange(of: notices) {
                            if notices {
                                Task {
                                    notices =
                                        (try? await UNUserNotificationCenter.current().requestAuthorization(
                                            options: [
                                                .alert
                                            ])) == true
                                }
                            }
                        }
                    }
                }
                if tab == 1 {
                    if !model.professional {
                        Section(l("Wind-down", "Fim do dia")) {
                            Toggle(
                                l("Review the last hour before bed", "Revisar a última hora antes de dormir"),
                                isOn: Binding(
                                    get: { bedtime >= 0 },
                                    set: {
                                        bedtime = $0 ? 1380 : -1
                                        restReminder = false
                                    }))
                            if bedtime >= 0 {
                                DatePicker(
                                    l("Bedtime", "Hora de dormir"),
                                    selection: Binding(
                                        get: {
                                            Calendar.current.date(
                                                bySettingHour: bedtime / 60, minute: bedtime % 60, second: 0,
                                                of: .now) ?? .now
                                        },
                                        set: {
                                            bedtime =
                                                Calendar.current.component(.hour, from: $0) * 60
                                                + Calendar.current.component(.minute, from: $0)
                                        }
                                    ), displayedComponents: .hourAndMinute)
                                if notices {
                                    Toggle(
                                        l(
                                            "Remind me in the last 15 minutes of use",
                                            "Lembrar se eu usar o Mac nos 15 minutos finais"), isOn: $restReminder)
                                } else {
                                    Text(
                                        l(
                                            "Enable notifications in General for a reminder.",
                                            "Ative as notificações em Geral para receber um lembrete."))
                                }
                            }
                        }
                    }
                    if notices {
                        Section(l("Reminders", "Lembretes")) {
                            Toggle(l("Weekly recap", "Resumo semanal"), isOn: $weekly)
                            Picker(l("Breaks during work hours", "Pausas no expediente"), selection: $breaks) {
                                Text(l("Off", "Desativado")).tag(0)
                                ForEach([25, 45, 60, 90, 120], id: \.self) { Text("\($0) min").tag($0) }
                            }
                        }
                    }
                    Section(l("Work schedule", "Expediente")) {
                        Toggle(
                            l("Track only during this schedule", "Registrar apenas no expediente"),
                            isOn: $scheduledTracking
                        )
                        .onChange(of: scheduledTracking) { model.sample() }
                        .onChange(of: startHour) { model.sample() }.onChange(of: endHour) { model.sample() }
                        .onChange(of: model.workdays) { model.sample() }
                        HStack {
                            ForEach(1...7, id: \.self) { day in
                                Toggle(
                                    uiLocale.calendar.shortWeekdaySymbols[day - 1],
                                    isOn: Binding(
                                        get: { model.workdays.contains(day) },
                                        set: { value in
                                            if value {
                                                model.workdays.insert(day)
                                            } else {
                                                model.workdays.remove(day)
                                            }
                                            model.attempt {
                                                try model.store.set("workdays", model.workdays)
                                                model.revision += 1
                                            }
                                        })
                                ).toggleStyle(.button)
                            }
                        }
                        Stepper(l("Start", "Início") + " · \(startHour)h", value: $startHour, in: 0...23)
                        Stepper(l("End", "Fim") + " · \(endHour)h", value: $endHour, in: 1...24)
                        if startHour > endHour && !model.workdays.isEmpty {
                            Text(
                                l(
                                    "Shifts start on selected days and end the following morning.",
                                    "O expediente começa nos dias selecionados e termina na manhã seguinte.")
                            )
                            .foregroundStyle(Color.quiet)
                        } else if startHour == endHour || model.workdays.isEmpty {
                            Text(
                                l(
                                    "No scheduled hours. Break reminders are inactive.",
                                    "Sem horário de expediente. Os lembretes de pausa estão inativos.")
                            )
                            .foregroundStyle(Color.quiet)
                        }
                    }
                }
                if tab == 2 {
                    PermissionCenter(model: model)
                    SearchControls(model: model)
                    privacy
                    PrecisionSettings(model: model)
                    PrivacyControls(model: model)
                }
                if tab == 5 { Review(model: model) }
                if tab == 3 {
                    if model.professional {
                        ForegroundTimerView(model: model)
                        TimerAutomationView(model: model)
                    }
                    ClientSettings(model: model)
                    BrowserSetup(model: model)
                    if editor && (model.professional || !model.projects.isEmpty) { Workspaces(model: model) }
                    Section(l("Optional integrations", "Integrações opcionais")) {
                        Toggle(
                            l(
                                "Track active domains in Chrome, Edge and Brave",
                                "Registrar domínios ativos no Chrome, Edge e Brave"), isOn: $web
                        )
                        .onChange(of: web) {
                            model.invalidateContext()
                            model.sample()
                        }
                        .onChange(of: excludedHosts) {
                            model.invalidateContext()
                            model.sample()
                        }
                        if web {
                            Text(
                                l(
                                    "Automation permission required. Only normal windows are eligible. Samples every five seconds.",
                                    "Requer Automação. Só janelas normais são elegíveis. Verificação a cada cinco segundos."
                                )
                            ).font(.caption)
                            TextField(
                                l("Excluded domains", "Domínios excluídos"), text: $excludedHosts,
                                prompt: Text("example.org, example.com"))
                        }
                        if model.professional || !model.projects.isEmpty || editor {
                            Toggle(
                                l(
                                    "Match IDE window titles to project names",
                                    "Associar títulos da IDE a projetos"),
                                isOn: $editor
                            )
                            .onChange(of: editor) {
                                model.invalidateContext()
                                if editor && !AXIsProcessTrusted() {
                                    NSWorkspace.shared.open(
                                        URL(
                                            string:
                                                "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
                                        )!)
                                }
                                model.sample()
                            }
                            Text(
                                l(
                                    "Xcode, VS Code, Cursor and JetBrains. Requires Accessibility. Titles are never saved.",
                                    "Xcode, VS Code, Cursor e JetBrains. Requer Acessibilidade. Títulos não são salvos."
                                )
                            ).font(.caption)
                        }
                    }
                }
                if tab == 6 {
                    PortableSettings(model: model)
                    VaultView(model: model)
                    ForEach(StorageJob.allCases, id: \.self) { job in
                        JobView(job: job, model: model, controller: model.storage)
                    }
                }
                if tab == 4 {
                    if !model.professional && !model.projects.isEmpty {
                        Section(l("Earlier projects", "Projetos anteriores")) {
                            Text(
                                l(
                                    "Existing projects remain in Personal. No time was transferred.",
                                    "Seus projetos anteriores permanecem no Personal. Nenhum registro foi transferido."
                                ))
                            ForEach(model.projects) { project in LabeledContent(project.id, value: project.client)
                            }
                        }
                    }
                    StorageDiagnostics(model:model)
                    Section(l("Data", "Dados")) {
                        Text(
                            l(
                                "Daily cleanup deletes older sessions. Enter a password to encrypt or restore a backup. Blank creates a plain JSON file including optional context, habits and experiments.",
                                "A limpeza diária apaga sessões antigas. Use uma senha para criptografar ou restaurar o backup. Em branco gera JSON sem criptografia, incluindo contexto opcional, hábitos e experimentos."
                            )
                        ).font(.caption)
                        if model.professional {
                            hint(
                                l(
                                    "Backups include tasks, plans, invoices and expenses. History cleanup removes time entries and keeps plans and financial records.",
                                    "O backup inclui tarefas, planos, faturas e despesas. A limpeza do histórico apaga lançamentos de horas e mantém planos e dados financeiros."
                                ))
                        } else {
                            hint(l("Backups include the journal and unopened capsules. Cleanup removes entries by start date, even if their opening date is later.",
                                "O backup inclui o diário e as cápsulas fechadas. A limpeza remove registros pela data inicial, mesmo antes da abertura de uma cápsula."))
                        }
                        SecureField(l("Backup password", "Senha do backup"), text: $password)
                        HStack {
                            Button("Backup") { backup() }.disabled(transferring)
                            Button(l("Restore…", "Restaurar…")) { restore() }.disabled(transferring)
                            if transferring { ProgressView().controlSize(.small) }
                            Spacer()
                            Button(l("Clear history…", "Apagar histórico…"), role: .destructive) {
                                pending = nil
                                clearing = true
                                confirm = true
                            }.disabled(transferring)
                        }
                    }
                }
                if tab == 0 {
                    Toggle(
                        l("Check GitHub daily for updates", "Consultar atualizações no GitHub diariamente"),
                        isOn: $updates
                    )
                    .onChange(of: updates) {
                        if !updates { automaticUpdates = false }
                        updateService.resetUpdater()
                    }
                    if updates {
                        if Updater.currentTeam != nil {
                            Toggle(
                                l("Install verified updates on quit", "Instalar atualizações verificadas ao sair"),
                                isOn: $automaticUpdates
                            ).onChange(of: automaticUpdates) { updateService.resetUpdater() }
                        } else {
                            Text(
                                l(
                                    "Manual installation for this build. Automatic installation requires signed releases from the same Developer ID team.",
                                    "Instalação manual nesta versão. A instalação automática exige versões assinadas pela mesma equipe Developer ID."
                                )
                            ).font(.caption)
                        }
                        if !updateService.updateStatus.isEmpty { Text(updateService.updateStatus).font(.caption) }
                    }
                    Link(
                        l("Project and releases", "Projeto e versões"),
                        destination: URL(string: "https://github.com/thiagomiranda3/Chrona/releases")!)
                    Diagnostics(model: model)
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden)
        }
        .onAppear {
            #if DEBUG
                if model.preview, let raw = ProcessInfo.processInfo.environment["CHRONA_SETTINGS"],
                    let selected = Int(raw)
                {
                    tab = selected
                }
            #endif
        }
        .confirmationDialog(
            clearing
                ? (model.professional
                    ? l("Delete all activity and task entries?", "Apagar todas as atividades e tarefas?")
                    : l("Delete all sessions, check-ins and journal entries?", "Apagar todas as sessões, registros de hábitos e o diário?"))
                : (model.professional
                    ? l(
                        "Replace history, tasks, plans, invoices, expenses, rules, goals and projects?",
                        "Substituir histórico, tarefas, planos, faturas, despesas, regras, metas e projetos?")
                    : l(
                        "Replace history, journal, rules, goals and projects?",
                        "Substituir histórico, diário, regras, metas e projetos?")),
            isPresented: $confirm, titleVisibility: .visible
        ) {
            Button(
                clearing ? l("Clear history", "Apagar histórico") : l("Restore backup", "Restaurar backup"),
                role: .destructive
            ) {
                guard clearing || pending != nil else { return }
                let archive = clearing ? nil : pending
                pending = nil
                Task { await model.replaceHistory(with: archive) }
            }
            Button(l("Cancel", "Cancelar"), role: .cancel) { pending = nil }
        } message: {
            Text(
                clearing
                    ? model.professional
                        ? l(
                            "Plans, expenses, invoices, rules and projects will be kept. Deletion cannot be undone.",
                            "Planos, despesas, faturas, regras e projetos serão mantidos. A exclusão é irreversível."
                        )
                        : l(
                            "This cannot be undone. Exclusions, projects, goals and preferences will be kept.",
                            "Esta ação é irreversível. Exclusões, projetos, metas e preferências serão mantidos.")
                    : l(
                        "This cannot be undone. MCP access will be disabled.",
                        "Esta ação é irreversível. O acesso MCP será desativado."))
        }
    }
    var privacy: some View {
        Section(l("Privacy", "Privacidade")) {
            Toggle(l("Global pause / resume · ⌃⌥⌘P", "Pausar ou retomar · ⌃⌥⌘P"), isOn: $hotkey)
                .onChange(of: hotkey) {
                    do { try model.hub.shortcut.enable(hotkey) } catch {
                        hotkey = false
                        model.errorMessage = error.localizedDescription
                    }
                }
            Toggle(
                l("Require Touch ID or password for dashboard", "Exigir Touch ID ou senha para o painel"),
                isOn: $protect
            ).onChange(of: protect) {
                if protect { model.refreshSearch(clear: true) }
                if protect && model.widgetEnabled { model.setWidget(false) }
            }
            Text(
                l(
                    "Hides menu details. Authorized API and MCP access continues. Configure database encryption in Storage.",
                    "Oculta detalhes do menu. Acesso autorizado à API e ao MCP continua. Configure a criptografia em Arquivos.")
            ).font(.caption)
            Toggle(
                l("Allow local MCP queries", "Permitir consultas MCP locais"),
                isOn: Binding(
                    get: { model.mcp },
                    set: { value in
                        model.attempt {
                            try model.store.set("mcp", value)
                            model.mcp = value
                        }
                    }))
            Text(
                l(
                    "Clients you configure can read usage summaries and app names and may send them to their providers.",
                    "Clientes configurados podem ler resumos de uso e nomes de apps e enviá-los aos seus provedores."
                )
            ).font(.caption)
            if model.mcp {
                if model.professional {
                    Text(l("Required argument", "Argumento obrigatório") + " · --professional").textSelection(
                        .enabled)
                }
                Text(Bundle.main.bundleURL.appending(path: "Contents/Helpers/chrona-mcp").path).textSelection(
                    .enabled)
            }
        }
    }
    func backup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = password.isEmpty ? "Chrona-backup.json" : "Chrona-backup.chrona"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let secret = password
        let db = model.store
        password = ""
        transferring = true
        Task {
            defer { transferring = false }
            do {
                try await Task.detached(priority: .utility) {
                    try Backup.encode(db.history(), password: secret).write(to: url, options: .atomic)
                }.value
            } catch { model.errorMessage = error.localizedDescription }
        }
    }
    func restore() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, UTType(filenameExtension: "chrona") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let secret = password
        password = ""
        transferring = true
        Task {
            defer { transferring = false }
            do {
                clearing = false
                let restored = try await Task.detached(priority: .utility) {
                    try Backup.decode(Data(contentsOf: url), password: secret)
                }.value
                try model.mode.validate(restored)
                pending = restored
                confirm = true
            } catch { model.errorMessage = error.localizedDescription }
        }
    }
}

struct ReportsView: View {
    @ObservedObject var model: Monitor
    let data: Report
    let title: String
    @State private var exporting = false
    @AppStorage("hideExport") var hideExport = true
    @State private var saved: URL?

    var body: some View {
        if data.sessions.isEmpty {
            ContentUnavailableView(
                l("No sessions to export", "Sem sessões para exportar"), systemImage: "doc.text.magnifyingglass",
                description: Text(
                    l("Choose another period or remove filters.", "Escolha outro período ou remova os filtros."))
            )
            .frame(maxWidth: .infinity, minHeight: 280).surface()
        } else {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(title).sectionTitle().accessibilityAddTraits(.isHeader)
                    Spacer()
                    if exporting { ProgressView().controlSize(.small) }
                    if let saved {
                        Button(l("Show in Finder", "Mostrar no Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([saved])
                        }.buttonStyle(.plain).foregroundStyle(Color.sea)
                    }
                }
                HStack(spacing: 16) {
                    Metric(
                        title: l("Active time", "Tempo ativo"), value: data.total.elapsed,
                        detail: "\(data.sessions.count) " + l("sessions", "sessões"), icon: "clock", hue: .sea)
                    Metric(
                        title: Page.focus.title, value: data.focusSeconds.elapsed,
                        detail: l("Minimum block", "Bloco mínimo") + " · \(model.focus) min", icon: "scope",
                        hue: .lilac)
                    Metric(
                        title: Page.applications.title, value: String(data.apps.count),
                        detail: "\(data.categories.count) " + l("categories", "categorias"),
                        icon: "square.grid.2x2", hue: .sky)
                }
                Divider()
                HStack(spacing: 12) {
                    formatButton("pdf", "doc.richtext", l("Summary", "Resumo"), .sea)
                    formatButton("csv", "tablecells", l("Spreadsheet", "Planilha"), .sky)
                    formatButton("json", "curlybraces", l("Session data", "Dados das sessões"), .lilac)
                }.disabled(exporting)
                Toggle(
                    l(
                        "Replace app identities and omit domains and projects",
                        "Ocultar identidade dos apps, domínios e projetos"), isOn: $hideExport)
                if hideExport {
                    hint(
                        l(
                            "Session times remain visible. Share cards also hide app names, categories and the period title.",
                            "Os horários continuam visíveis. Os cartões também ocultam nomes de apps, categorias e o título do período."))
                } else {
                    Label(
                        l(
                            "CSV and JSON include session times, projects and recorded domains.",
                            "CSV e JSON incluem horários das sessões, projetos e domínios registrados."),
                        systemImage: "lock.open"
                    )
                    .font(.callout).foregroundStyle(Color.quiet)
                }
            }.padding(20).surface().onChange(of: title) { saved = nil }

            panel(l("iPhone and Apple Watch", "iPhone e Apple Watch")) {
                hint(
                    l(
                        "Export the selected days, total focus and switch count. No names, projects or domains. Import this JSON file in Chrona for iPhone.",
                        "Exporte dias, foco total e número de trocas da seleção. Sem nomes, projetos ou domínios. Importe o arquivo JSON no Chrona para iPhone."
                    ))
                Button(l("Save mobile summary…", "Salvar resumo móvel…")) {
                    let dialog = NSSavePanel()
                    dialog.allowedContentTypes = [.json]
                    dialog.nameFieldStringValue = "Chrona-\(model.mode.rawValue).json"
                    if dialog.runModal() == .OK, let url = dialog.url {
                        model.attempt {
                            let bytes = try JSONEncoder().encode(data.summary(mode: model.mode))
                            _ = try Portable.read(bytes)
                            try bytes.write(to: url, options: .atomic)
                            saved = url
                        }
                    }
                }
            }
            ReportDesigner(model: model, data: data, title: title, masked: hideExport)
            panel(l("Time by app", "Tempo por aplicativo")) {
                ForEach(ranking(data.apps), id: \.key) { item in
                    let ratio = item.value / max(data.total, 0.001)
                    HStack(spacing: 14) {
                        AppBadge(id: item.key, model: model).frame(maxWidth: 192, alignment: .leading)
                        Track(ratio: ratio, color: shade(data.appCategories[item.key] ?? ""))
                        Text(ratio, format: .percent.precision(.fractionLength(1))).foregroundStyle(Color.quiet)
                            .frame(width: 66, alignment: .trailing)
                        Text(item.value.elapsed).fontWeight(.medium).frame(width: 80, alignment: .trailing)
                    }.monospacedDigit().accessibilityElement(children: .combine)
                }
            }
        }
    }

    func formatButton(_ ext: String, _ icon: String, _ detail: String, _ hue: Color) -> some View {
        Button {
            export(ext)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.title2).foregroundStyle(hue)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ext.uppercased()).fontWeight(.semibold)
                    Text(detail).font(.caption).foregroundStyle(Color.quiet)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.down.to.line").foregroundStyle(Color.quiet)
            }.lineLimit(1).minimumScaleFactor(0.8).padding(13).background(
                hue.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(HoverButton(radius: 10)).accessibilityLabel(
            l("Export ", "Exportar ") + detail + " · " + ext.uppercased())
    }

    func export(_ ext: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Chrona." + ext
        if let type = UTType(filenameExtension: ext) { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let snapshot = hideExport ? data.redacted() : data
        saved = nil
        exporting = true
        Task {
            defer { exporting = false }
            do {
                if ext == "pdf" {
                    try writePDF(to: url, data: snapshot)
                } else {
                    try await Task.detached(priority: .userInitiated) {
                        try snapshot.writeSessions(to: url, asCSV: ext == "csv")
                    }.value
                }
                saved = url
            } catch { model.errorMessage = error.localizedDescription }
        }
    }

    func writePDF(to url: URL, data: Report) throws {
        let buffer = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: buffer),
            let context = CGContext(consumer: consumer, mediaBox: &box, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        func label(
            _ value: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 12, bold: Bool = false,
            width: CGFloat = 500
        ) {
            let font = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attributes))
            let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
            context.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(CTLineCreateTruncatedLine(line, Double(width), .end, token) ?? line, context)
        }
        let items = ranking(data.apps)
        for offset in stride(from: 0, to: items.count, by: 23) {
            context.beginPDFPage(nil)
            label("Chrona", 42, 775, size: 25, bold: true)
            label("\(offset/23 + 1) / \((items.count + 22)/23)", 493, 778)
            label(hideExport ? "Chrona" : title, 42, 744, size: 15, bold: true)
            label(
                "Total   " + data.total.elapsed + "       " + Page.focus.title + "   " + data.focusSeconds.elapsed
                    + "       Apps   \(items.count)", 42, 714)
            for (index, item) in items.dropFirst(offset).prefix(23).enumerated() {
                let y = CGFloat(665 - index * 27)
                let share = item.value / max(data.total, 0.001)
                label(hideExport ? item.key : model.apps[item.key]?.name ?? item.key, 42, y, width: 200)
                context.setFillColor(CGColor(srgbRed: 0.04, green: 0.55, blue: 0.48, alpha: 1))
                context.fill(CGRect(x: 253, y: y + 2, width: 150 * share, height: 6))
                label(share.formatted(.percent.precision(.fractionLength(1)).locale(uiLocale)), 415, y)
                label(item.value.elapsed, 486, y, bold: true)
            }
            context.endPDFPage()
        }
        context.closePDF()
        try (buffer as Data).write(to: url, options: .atomic)
    }
}
