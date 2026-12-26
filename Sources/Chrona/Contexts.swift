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
    static func commits(_ path: String, since: Date, until: Date) throws -> [Date] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        task.arguments = [
            "--no-pager", "--no-optional-locks", "-c", "core.fsmonitor=false", "-C", path, "log",
            "--no-show-signature", "--format=%ct", "--since=@\(Int(since.timeIntervalSince1970))",
            "--until=@\(Int(until.timeIntervalSince1970))", "--max-count=5000", "HEAD", "--",
        ]
        task.environment = [
            "PATH": "/usr/bin:/bin", "GIT_TERMINAL_PROMPT": "0", "GIT_NO_LAZY_FETCH": "1",
            "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
        ]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap {
            Double($0).map { Date(timeIntervalSince1970: $0) }
        }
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
    @State private var inspecting = false
    @State private var alias = ""
    func invalidate() {
        model.invalidateContext()
        model.sample()
    }
    func update(_ folders: [String: String]) {
        model.defaults.set(folders, forKey: "developerRoots")
        roots = folders
        feedback = ""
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
                invalidate()
            }
            hint(
                l(
                    "Only future sessions. Labels are stored locally and in backups. Standard exports, MCP and folder sync omit this context.",
                    "Apenas sessões futuras. Rótulos ficam no Mac e nos backups. Exportações comuns, MCP e sincronização omitem esse contexto."
                ))
        }.onAppear { roots = model.repositories }
            .task(id: revision) {
                let result = await Task.detached { ContextTotals(data) }.value
                if !Task.isCancelled {
                    totals = result
                    feedback = ""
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
        guard let root = roots[id], let runs = totals.runs[id], let first = runs.first, let last = runs.last else {
            return
        }
        inspecting = true
        Task {
            defer { inspecting = false }
            do {
                let result = try await Task.detached {
                    let times = try DeveloperReader.commits(root, since: first.start, until: last.end).sorted()
                    var n = 0
                    var index = 0
                    for t in times {
                        while index < runs.count && runs[index].end <= t { index += 1 }
                        if index < runs.count && runs[index].start <= t { n += 1 }
                    }
                    return (n, times.count)
                }.value
                if roots[id] == root && enabled {
                    feedback =
                        id + " · \(result.0) / \(result.1) "
                        + l("commits during editor activity", "commits durante uso do editor")
                }
            } catch { feedback = l("Git metadata unavailable.", "Metadados do Git indisponíveis.") }
        }
    }
}
