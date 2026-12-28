import ChronaCore
import IOKit.ps
import SwiftUI

enum DeveloperReader {
    static func read(_ pid: pid_t, folders: [String: String]) -> ActivityContext {
        var context = ActivityContext()
        guard AXIsProcessTrusted() else { return context }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.25)
        var window: CFTypeRef?
        var document: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
            let window, CFGetTypeID(window) == AXUIElementGetTypeID(),
            AXUIElementCopyAttributeValue(window as! AXUIElement, kAXDocumentAttribute as CFString, &document)
                == .success,
            let url = document as? String
        else { return context }
        context.language = ActivityContext.language(for: url)
        if let workspace = ContextPolicy.workspace(document: url, folders: folders, projects: Array(folders.keys)),
            let root = folders[workspace]
        {
            context.workspace = workspace
            let head = URL(fileURLWithPath: root).appending(path: ".git/HEAD")
            if let info = try? head.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                info.isRegularFile == true, info.isSymbolicLink == false, (info.fileSize ?? 0) < 1024,
                let text = try? String(contentsOf: head, encoding: .utf8), text.hasPrefix("ref: refs/heads/")
            {
                context.branch = String(text.dropFirst(16)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return context
    }

}

extension Monitor {
    var repositories: [String: String] {
        defaults.dictionary(forKey: "developerRoots") as? [String: String] ?? [:]
    }
    var zone: WorkSchedule? {
        guard defaults.bool(forKey: "privateHours") else { return nil }
        return WorkSchedule(
            workdays: Set(1...7), start: defaults.object(forKey: "privateFrom") as? Int ?? 22,
            end: defaults.object(forKey: "privateTo") as? Int ?? 7)
    }
    func environment(_ app: AppInfo?) -> ActivityContext? {
        guard let app, app.id != Confidential.id else { return nil }
        var c = defaults.bool(forKey: "devInsights") && contextApp == app.id ? developer : ActivityContext()
        if defaults.bool(forKey: "macSignals") {
            if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
                let source = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue()
            {
                c.power = source as String
            }
            c.displays = String(NSScreen.screens.count)
        }
        if defaults.bool(forKey: "devInsights") { c.activity = defaults.string(forKey: "devActivity") ?? "" }
        if defaults.bool(forKey: "focusLabels") { c.focus = defaults.string(forKey: "focusLabel") ?? "" }
        return c.value
    }
    func privateApp(_ app: AppInfo?) -> AppInfo? {
        guard let app else { return nil }
        let result = Confidential.anonymized(app, hidden: Set(defaults.stringArray(forKey: "privateApps") ?? []))
        if result.id == Confidential.id {
            if apps[result.id] == nil { update(result, resample: false) }
            guard apps[result.id]?.ignored == false else { return nil }
        }
        return result
    }
}

struct ContextView: View {
    @ObservedObject var model: Monitor
    let data: Report
    let revision: Int
    @AppStorage("devInsights") var enabled = false
    @AppStorage("macSignals") var signals = false
    @AppStorage("devActivity") var activity = ""
    @AppStorage("focusLabels") var labels = false
    @AppStorage("focusLabel") var focus = ""
    @State private var totals = ContextTotals(Report(Archive(apps: [], sessions: [])))
    @State private var roots = [String: String]()
    @State private var feedback = ""
    @State private var inspection: UUID?
    @State private var comparison: GitComparison?
    private var inspecting: Bool { inspection != nil }
    private func clearComparison() {
        inspection = nil
        comparison = nil
        feedback = ""
    }
    @State private var alias = ""
    func invalidate() {
        model.invalidateContext()
        model.sample()
    }
    func update(_ folders: [String: String]) {
        model.defaults.set(folders, forKey: "developerRoots")
        roots = folders
        clearComparison()
        invalidate()
    }
    var body: some View {
        panel(l("Local context", "Contexto local")) {
            Toggle(
                l("Record power source and display count", "Registrar fonte de energia e número de telas"),
                isOn: $signals
            ).onChange(of: signals) { model.sample() }
            Toggle(
                l(
                    "Record a focus label manually or via Shortcuts",
                    "Registrar rótulo de Foco manualmente ou pelos Atalhos"), isOn: $labels
            ).onChange(of: labels) { model.sample() }
            if labels {
                TextField(l("Focus name · Return to apply", "Nome do Foco · Return para aplicar"), text: $focus)
                    .onSubmit { model.sample() }
                hint(
                    l(
                        "Set this label with the Chrona shortcut in a Focus automation. Clear it when Focus ends.",
                        "Use o atalho do Chrona na automação de Foco. Limpe o rótulo ao encerrar o Foco."))
            }
            Toggle(l("Developer insights", "Análise de desenvolvimento"), isOn: $enabled).onChange(of: enabled) {
                clearComparison()
                invalidate()
            }
            hint(
                l(
                    "Only future sessions. Labels are stored locally and in backups. Standard exports, MCP and folder sync omit this context.",
                    "Apenas sessões futuras. Rótulos ficam no Mac e nos backups. Exportações comuns, MCP e sincronização omitem esse contexto."
                ))
        }.onAppear { roots = model.repositories }
            .onDisappear { clearComparison() }
            .onChange(of: model.unlocked) { if !model.unlocked { clearComparison() } }
            .sheet(item: $comparison) { GitActivityView(name: $0.id, result: $0.result) }
            .task(id: revision) {
                clearComparison()
                let result = await Task.detached { ContextTotals(data) }.value
                if !Task.isCancelled {
                    totals = result
                    #if DEBUG
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_GIT"] != nil {
                        let origin = Calendar.current.startOfDay(for: .now).addingTimeInterval(-9 * 86400)
                        var intervals = [DateInterval]()
                        var stamps = [Date]()
                        for i in 0..<9 {
                            let start = origin.addingTimeInterval(Double(i * 86400 + 36000))
                            let block = DateInterval(start: start, duration: Double(1800 + i % 5 * 1500))
                            intervals.append(block)
                            stamps += [start, block.end, block.end.addingTimeInterval(1200)]
                        }
                        if let demo = try? GitActivity(runs: intervals, commits: stamps) {
                            comparison = GitComparison(id: "Orbit", result: demo)
                        }
                    }
                    #endif
                }
            }
        if enabled {
            panel(l("Editors and repositories", "Editores e repositórios")) {
                hint(
                    l(
                        "With Accessibility, read the file extension in Xcode, VS Code, Cursor and JetBrains. Selected folders also record a local alias and Git branch. No code, file names or commands are logged.",
                        "Com Acessibilidade, lê a extensão do documento em Xcode, VS Code, Cursor e JetBrains. Pastas escolhidas registram apelido e branch Git. Não registra código, nomes de arquivos ou comandos."
                    ))
                if !AXIsProcessTrusted() {
                    Button(l("Open Accessibility settings", "Abrir ajustes de Acessibilidade")) {
                        NSWorkspace.shared.open(
                            URL(
                                string:
                                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
                            )!)
                    }
                }
                Picker(l("Current activity", "Atividade atual"), selection: $activity) {
                    Text(l("No label", "Sem rótulo")).tag("")
                    ForEach(["Debugging", "Research", "Implementation", "Maintenance"], id: \.self) {
                        Text(display($0)).tag($0)
                    }
                }.onChange(of: activity) { model.sample() }
                HStack {
                    TextField(l("Workspace alias", "Apelido do projeto"), text: $alias)
                        .accessibilityLabel(l("Workspace alias", "Apelido do projeto"))
                    Button(l("Choose folder…", "Selecionar pasta…")) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let url = panel.url {
                            var next = roots
                            next[alias] = url.standardizedFileURL.path
                            update(next)
                            alias = ""
                        }
                    }.disabled(
                        alias.trimmingCharacters(in: .whitespaces).isEmpty || roots[alias] != nil || model.preview)
                }
                ForEach(roots.keys.sorted(), id: \.self) { id in
                    HStack {
                        Text(id)
                        Spacer()
                        Button(l("Compare commits", "Comparar commits")) { check(id) }.disabled(
                            inspecting || totals.runs[id] == nil)
                        Button(l("Remove", "Remover")) {
                            var next = roots
                            next[id] = nil
                            update(next)
                        }
                    }
                }
                if !feedback.isEmpty { Text(feedback) }
                hint(
                    l(
                        "Compare up to 5,000 commit timestamps from local HEAD with time in this workspace. Includes all authors. No source files are opened.",
                        "Compara até 5.000 horários de commits do HEAD local com o uso desse projeto. Inclui todos os autores. Não abre arquivos de código."
                    ))
            }
        }
        HStack {
            stat(l("Workspace switches", "Trocas de projeto"), String(totals.changes), "arrow.triangle.swap")
            stat(l("Repositories", "Repositórios"), String(totals.workspace.count), "folder")
            stat(
                l("Languages", "Linguagens"), String(totals.language.count),
                "chevron.left.forwardslash.chevron.right")
        }
        breakdown(l("Power source", "Fonte de energia"), totals.power)
        breakdown(l("Number of displays", "Número de telas"), totals.displays)
        breakdown(l("Focus modes", "Modos de Foco"), totals.focus)
        breakdown(l("Languages", "Linguagens"), totals.language)
        breakdown(l("Workspaces", "Projetos"), totals.workspace)
        breakdown("Branches", totals.branch)
        breakdown(l("Activity labels", "Rótulos de atividade"), totals.activity)
        breakdown(l("Editors", "Editores"), totals.editors)
    }
    func display(_ key: String) -> String {
        let translated = [
            "Research": "Pesquisa", "Implementation": "Implementação", "Maintenance": "Manutenção",
            "Debugging": "Depuração", "AC Power": "Tomada", "Battery Power": "Bateria",
        ]
        return model.apps[key]?.name ?? l(key, translated[key] ?? key)
    }
    @ViewBuilder func breakdown(_ title: String, _ values: [String: Double]) -> some View {
        if !values.isEmpty {
            panel(title) {
                ForEach(ranking(values), id: \.key) { row in
                    HStack {
                        Text(display(row.key)).frame(width: 198, alignment: .leading)
                        Track(ratio: row.value / max(1, data.total), color: .sky)
                        Text(row.value.elapsed).frame(width: 95, alignment: .trailing)
                    }
                }
            }
        }
    }
    func check(_ id: String) {
        guard !inspecting, !model.preview, model.enabled, enabled, model.unlocked, !model.changingHistory,
            let root = roots[id], let runs = totals.runs[id], !runs.isEmpty else { return }
        let request = UUID()
        inspection = request
        feedback = ""
        model.logUse(.git)
        Task {
            defer { if inspection == request { inspection = nil } }
            guard inspection == request, roots[id] == root, model.enabled, enabled, model.unlocked,
                !model.changingHistory else { return }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try GitActivity(root: root, runs: runs)
                }.value
                guard inspection == request, roots[id] == root, model.enabled, enabled, model.unlocked,
                    !model.changingHistory else { return }
                comparison = GitComparison(id: id, result: result)
            } catch {
                guard inspection == request, model.enabled, enabled, model.unlocked, !model.changingHistory else { return }
                feedback = l("Git metadata unavailable.", "Metadados do Git indisponíveis.")
            }
        }
    }
}
