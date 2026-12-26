import ChronaCore
import LocalAuthentication
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct SettingsView: View {
    @ObservedObject var model: Monitor
    @AppStorage("appearance") var appearance = "auto"
    @AppStorage("language") var language = "auto"
    @AppStorage("idleMinutes") var idle = 3
    @AppStorage("label") var label = 0
    @AppStorage("retention") var retention = 0
    @AppStorage("notifications") var notices = false
    @AppStorage("hotkey") var hotkey = false
    @AppStorage("protect") var protect = false
    @AppStorage("startHour") var startHour = 9
    @AppStorage("endHour") var endHour = 18
    @AppStorage("weekly") var weekly = false
    @AppStorage("breakMinutes") var breaks = 0
    @AppStorage("updates") var updates = false
    @AppStorage("web") var web = false
    @AppStorage("excludedHosts") var excludedHosts = ""
    @AppStorage("editor") var editor = false
    @State private var tab = 0
    @State var login = SMAppService.mainApp.status == .enabled
    @State var confirm = false
    @State private var clearing = false
    @State var pending: Archive?
    @State var password = ""
    @State var transferring = false
    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text(l("General", "Geral")).tag(0)
                Text(l("Schedule", "Horários")).tag(1)
                Text(l("Privacy", "Privacidade")).tag(2)
                Text(l("Integrations", "Integrações")).tag(3)
                Text(l("Data", "Dados")).tag(4)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 600).padding(.bottom, 6)
            Form {
                if tab == 0 {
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
                            Text(l("Session", "Sessão")).tag(2)
                            Text(l("Focus share", "Foco (%)")).tag(3)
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
                            l("Notify when a goal or limit is reached", "Avisar ao atingir meta ou limite"),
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
                if tab == 2 { privacy }
                if tab == 3 {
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
                        Toggle(
                            l("Match IDE window titles to project names", "Associar títulos da IDE a projetos"),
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
                if tab == 4 {
                    Section(l("Data", "Dados")) {
                        Picker(l("Keep history", "Manter histórico"), selection: $retention) {
                            Text(l("Forever", "Sempre")).tag(0)
                            ForEach([30, 90, 180, 365], id: \.self) { Text("\($0) " + l("days", "dias")).tag($0) }
                        }
                        Text(
                            l(
                                "Daily cleanup deletes older sessions. Enter a password to encrypt or restore a backup. Blank creates a plain JSON file.",
                                "A limpeza diária apaga sessões antigas. Use uma senha para criptografar ou restaurar o backup. Em branco gera JSON sem criptografia."
                            )
                        ).font(.caption)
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
                    .onChange(of: updates) { model.checkForUpdates() }
                    Link(
                        l("Project and releases", "Projeto e versões"),
                        destination: URL(string: "https://github.com/thiagomiranda3/Chrona/releases")!)
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden)
        }
        .confirmationDialog(
            clearing
                ? l("Delete all recorded sessions?", "Apagar todas as sessões registradas?")
                : l(
                    "Replace history, rules, goals and projects?",
                    "Substituir histórico, regras, metas e projetos?"),
            isPresented: $confirm, titleVisibility: .visible
        ) {
            Button(
                clearing ? l("Delete sessions", "Apagar sessões") : l("Restore backup", "Restaurar backup"),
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
                    ? l(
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
                    do { try model.shortcut.enable(hotkey) } catch {
                        hotkey = false
                        model.errorMessage = error.localizedDescription
                    }
                }
            Toggle(
                l("Require Touch ID or password for dashboard", "Exigir Touch ID ou senha para o painel"),
                isOn: $protect)
            Text(
                l(
                    "Hides menu details. This does not encrypt the database or restrict authorized MCP clients.",
                    "Oculta detalhes no menu. O banco não é criptografado e o MCP autorizado continua acessível.")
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
                pending = try await Task.detached(priority: .utility) {
                    try Backup.decode(Data(contentsOf: url), password: secret)
                }.value
                confirm = true
            } catch { model.errorMessage = error.localizedDescription }
        }
    }
}

struct ReportsView: View {
    @ObservedObject var model: Monitor
    let data: Report
    let title: String
    var body: some View {
        panel(title) {
            Text(
                l("Active", "Ativo") + " · " + data.total.elapsed + "     " + Page.focus.title + " · "
                    + data.focusSeconds.elapsed)
            HStack {
                ForEach(["csv", "json", "pdf"], id: \.self) { ext in
                    Button(l("Export ", "Exportar ") + ext.uppercased()) { export(ext) }
                }
            }
            ForEach(ranking(data.apps), id: \.key) { item in
                HStack {
                    AppBadge(id: item.key, model: model)
                    Spacer()
                    Text(item.value.elapsed)
                }
            }
        }
    }
    func export(_ ext: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Chrona." + ext
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.attempt {
            switch ext {
            case "csv":
                let time = ISO8601DateFormatter()
                func cell(_ text: String) -> String {
                    let safe = "=+-@\t\r".contains(text.first ?? " ") ? "'" + text : text
                    return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                }
                let rows = data.sessions.map { s in
                    [
                        s.app, time.string(from: s.start), time.string(from: s.end), String(s.seconds), s.project,
                        s.domain,
                    ].map(cell).joined(separator: ",")
                }
                try ("bundleID,start,end,seconds,project,domain\n" + rows.joined(separator: "\n")).write(
                    to: url, atomically: true, encoding: .utf8)
            case "json":
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                try encoder.encode(data.sessions).write(to: url, options: .atomic)
            default:
                var box = CGRect(x: 0, y: 0, width: 595, height: 842)
                guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let lines =
                    ["Chrona", title, "Total   " + data.total.elapsed, "Focus   " + data.focusSeconds.elapsed, ""]
                    + ranking(data.apps).map { (model.apps[$0.key]?.name ?? $0.key) + "     " + $0.value.elapsed }
                for (index, line) in lines.enumerated() {
                    if index % 30 == 0 {
                        if index > 0 { context.endPDFPage() }
                        context.beginPDFPage(nil)
                    }
                    let string = NSAttributedString(
                        string: line,
                        attributes: [
                            .font: NSFont.systemFont(ofSize: index == 0 ? 23 : 13),
                            .foregroundColor: NSColor.black,
                        ])
                    context.textPosition = CGPoint(x: 42, y: 780 - (index % 30) * 24)
                    CTLineDraw(CTLineCreateWithAttributedString(string), context)
                }
                context.endPDFPage()
                context.closePDF()
            }
        }
    }
}
