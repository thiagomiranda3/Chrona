import ChronaCore
import EventKit
import SwiftUI

enum Permission: String, CaseIterable, Identifiable {
    case coachCalendar, mcp, sync, backup, shareWidget, searchLinks, shortcutTotals, spokenTotals, spokenFocus, shortcutEnabled, shortcutProjects
    case handoffClock, domainBridge, timerBridge, web, editor, devInsights, macSignals, focusLabels, reading, detectMedia, gamepadActivity,
        notifications
    var id: String { rawValue }
    var title: String {
        switch self {
        case .coachCalendar: l("Meeting prompts","Lembretes de reunião")
        case .mcp: "MCP"
        case .sync: l("Mac sync", "Sincronização entre Macs")
        case .backup: l("Daily backups", "Backups diários")
        case .shareWidget: l("Widget totals", "Totais do widget")
        case .searchLinks: l("Spotlight links", "Links no Spotlight")
        case .shortcutTotals: l("Shortcut totals", "Totais nos Atalhos")
        case .spokenTotals: l("Siri totals", "Totais pela Siri")
        case .shortcutProjects: l("Project drafts in Shortcuts", "Rascunhos de projetos no Atalhos")
        case .spokenFocus: l("Siri focus timer", "Foco pela Siri")
        case .shortcutEnabled: l("Goal shortcut", "Atalho de meta")
        case .handoffClock: "Handoff"
        case .timerBridge: l("Browser timer","Cronômetro do navegador")
        case .domainBridge: "Safari · Firefox"
        case .web: "Chrome · Edge · Brave"
        case .editor: l("IDE projects", "Projetos do editor")
        case .devInsights: l("Developer context", "Contexto do editor")
        case .macSignals: l("Power and displays", "Energia e telas")
        case .focusLabels: l("Focus labels", "Rótulos de foco")
        case .reading: l("Reading mode", "Modo de leitura")
        case .gamepadActivity: l("Game controller activity", "Atividade do controle de jogos")
        case .detectMedia: l("Media and calls", "Mídia e chamadas")
        case .notifications: l("Notifications", "Notificações")
        }
    }
}

extension Monitor {
    func granted(_ permission: Permission) -> Bool {
        switch permission {
        case .coachCalendar: !professional && !(defaults.string(forKey:"coachCalendar") ?? "").isEmpty
        case .mcp: mcp
        case .sync: storage.folder(.sync) != nil
        case .backup: storage.folder(.backup) != nil
        case .shareWidget: widgetEnabled
        case .searchLinks: !searchChoices.isEmpty
        case .gamepadActivity: !professional && defaults.bool(forKey: permission.rawValue)
        case .shortcutProjects: professional && defaults.bool(forKey: permission.rawValue)
        case .shortcutEnabled: !professional && rules.shortcutEnabled
        default: defaults.bool(forKey: permission.rawValue)
        }
    }
    func revokePermission(_ permission: Permission) throws {
        guard granted(permission), enabled, !changingHistory, !hub.locked, unlocked else {
            throw HistoryError.invalid
        }
        switch permission {
        case .coachCalendar: defaults.removeObject(forKey:"coachCalendar")
        case .mcp:
            try store.set("mcp", false)
            mcp = false
        case .sync: try storage.disable(.sync)
        case .backup: try storage.disable(.backup)
        case .shareWidget: setWidget(false)
        case .searchLinks: refreshSearch(clear: true)
        case .shortcutEnabled:
            var next = rules
            next.shortcutEnabled = false
            try configure(next)
        default:
            defaults.set(false, forKey: permission.rawValue)
            if permission == .timerBridge { resetBrowserTimer() }
            if permission == .domainBridge { defaults.removeObject(forKey: "domainPairing") }
            if permission == .focusLabels { defaults.removeObject(forKey: "focusLabel") }
            if permission == .handoffClock { clock.stopSharing() }
            invalidateContext()
            sample()
        }
    }
}

struct PermissionCenter: View {
    @ObservedObject var model: Monitor
    @State private var reviewers = [ReviewContact]()
    @State private var log = [AccessEvent]()
    @State private var grants = [LocalGrant]()
    @State private var active = [Permission]()
    @State private var confirm: Permission?
    @State private var expanded = false
    @State private var section = 0
    @State private var query = ""
    @State private var error = ""
    private var grantCount: Int {
        let extra = model.foregroundRules.count + model.timerAutomations.count + model.deliveries.count
            + (model.planWatch == nil && model.savedPlanGrant == nil ? 0 : 1)
        return active.count + grants.count + reviewers.count + extra + (model.planFeed == nil ? 0 : 1)
    }
    private var matches: [AccessEvent] {
        guard !query.isEmpty else { return log }
        return log.filter { row in
            ([row.client, row.operation] + row.permissions).joined(separator: " ")
                .localizedCaseInsensitiveContains(query)
        }
    }
    private func refresh() {
        do {
            active = Permission.allCases.filter { model.granted($0) }
            reviewers = model.professional ? try model.store.reviewContacts() : []
            grants = try model.store.clients().filter { $0.expires > .now }
            log = try model.store.accesses()
        } catch { self.error = error.localizedDescription }
    }
    private func change(_ update: () throws -> Void) {
        error = ""
        do { try update() } catch { self.error = error.localizedDescription }
        refresh()
    }
    var body: some View {
        Section(l("Permission center", "Central de permissões")) {
            DisclosureGroup(isExpanded: $expanded) {
                Picker(l("Review", "Revisar"), selection: $section) {
                    Text(l("Enabled", "Ativas")).tag(0)
                    Text(l("Access log", "Acessos")).tag(1)
                    Text("macOS").tag(2)
                }.pickerStyle(.segmented)
                if section == 0 { permissions }
                if section == 1 { history }
                if section == 2 { system }
                if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
                Button(l("Refresh", "Atualizar")) { refresh() }
            } label: {
                Label(
                    model.mode.title + " · \(grantCount) "
                        + l("active grants", "permissões ativas"),
                    systemImage: "checkmark.shield")
            }
        }
        .onAppear {
            refresh()
            #if DEBUG
                if model.preview, let raw = ProcessInfo.processInfo.environment["CHRONA_AUDIT"],
                    let page = Int(raw)
                {
                    expanded = true
                    section = page
                    active = [.mcp, .spokenTotals, .sync]
                    log = [AccessEvent.sample()]
                }
            #endif
        }
        .onChange(of: expanded) { if expanded && !model.preview { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification, object: model.defaults)) { _ in
            if !model.preview { active = Permission.allCases.filter { model.granted($0) } }
        }
        .onChange(of: model.mcp) { refresh() }
        .onChange(of: model.searchGeneration) { refresh() }
    }
    @ViewBuilder private var permissions: some View {
        if grantCount == 0 {
            hint(l("No continuing grants for this mode.", "Nenhuma permissão contínua para este modo."))
        }
        ForEach(active) { item in
            HStack {
                Text(item.title)
                Spacer()
                Button(l("Revoke…", "Revogar…")) { confirm = item }
                    .disabled(model.preview || model.changingHistory)
            }
        }
        .confirmationDialog(
            l(
                "Revoke access? Previously shared files and results remain.",
                "Revogar acesso? Arquivos e resultados já compartilhados permanecem."),
            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
            titleVisibility: .visible, presenting: confirm
        ) { item in
            Button(l("Revoke", "Revogar") + " · " + item.title, role: .destructive) {
                change { try model.revokePermission(item) }
            }
        }
        ForEach(model.foregroundRules) { rule in
            HStack {
                VStack(alignment: .leading) {
                    Text((model.apps[rule.id]?.name ?? rule.id) + " → " + rule.title)
                    if rule.spansApps { hint(l("Browser work session", "Sessão de trabalho pelo navegador")) }
                }
                Spacer()
                Button(l("Revoke", "Revogar"), role: .destructive) {
                    change { try model.changeForegroundRule(rule, remove: true) }
                }.disabled(model.preview || model.changingHistory)
            }
        }
        ForEach(model.timerAutomations) { action in
            HStack {
                Text(action.event.label + " → " + action.name)
                Spacer()
                Button(l("Revoke", "Revogar"), role: .destructive) {
                    change { try model.changeTimerAutomation(action, authorize:false) }
                }.disabled(model.preview || model.changingHistory)
            }
        }
        if let repo = model.savedPlanGrant {
            HStack {
                let name = repo.needsUnlock
                    ? repo.source.name + l(" · Encrypted", " · Criptografada") : repo.publicLabel
                Text(verbatim: name).lineLimit(1).help(name)
                Spacer()
                Button(l("Revoke", "Revogar")) { change { try model.revokePlanSource(repo) } }
                    .disabled(model.preview || model.changingHistory)
            }
        } else if let watch = model.planWatch {
            HStack {
                Text(l("Temporary checks", "Consultas temporárias") + " · " + watch.source.name)
                Spacer()
                Button(l("Revoke", "Revogar")) { model.endPlanWatch() }
            }
        }
        if let feed = model.planFeed {
            HStack {
                VStack(alignment: .leading) {
                    Text(l("Automatic import", "Importação automática") + " · " + feed.source.name)
                    hint(feed.filename)
                }
                Spacer()
                Button(l("Revoke", "Revogar")) {
                    change { try model.changePlanFeed(feed, remove: true) }
                }.disabled(model.preview || model.changingHistory)
            }
        }
        ForEach(model.deliveries) { report in
            HStack {
                VStack(alignment: .leading) {
                    Text("CSV · " + report.client)
                    hint(report.folder.path)
                }
                Spacer()
                Button(l("Revoke", "Revogar"), role: .destructive) {
                    change { try model.scheduleReport(report, remove: true) }
                }.disabled(model.preview || model.changingHistory)
            }
        }
        ForEach(reviewers) { person in
            HStack {
                Text(l("Reviews","Revisões") + " · " + person.name + " · " + (person.workspace.isEmpty ? l("Default","Padrão") : person.workspace))
                Spacer()
                Button(l("Revoke","Revogar"),role:.destructive) {
                    change { try model.store.authorizeReview(person,removing:true) }
                }.disabled(model.preview || model.changingHistory || !model.unlocked || !model.enabled)
            }
        }
        ForEach(grants) { grant in
            HStack {
                VStack(alignment: .leading) {
                    Text("API · " + grant.name)
                    hint(grant.scopes.map(\.label).sorted().joined(separator: " · "))
                }
                Spacer()
                Button(l("Revoke", "Revogar"), role: .destructive) { change { try model.store.revoke(grant.id) } }
                    .disabled(model.preview)
            }
        }
        hint(
            l(
                "This list covers Chrona integrations for this mode. Local version history is managed in App inventory. macOS controls system-wide permissions.",
                "Esta lista cobre as integrações do Chrona neste modo. Gerencie versões locais no Inventário. O macOS controla as permissões do sistema."
            ))
    }
    @ViewBuilder private var history: some View {
        TextField(l("Filter by integration or scope", "Filtrar por integração ou permissão"), text: $query)
        hint(
            l(
                "Last 100 records. Frequent browser and editor reads are grouped every 15 minutes. No query, URL or event title is logged.",
                "Últimos 100 registros. Leituras frequentes de navegador e editor são agrupadas a cada 15 minutos. Consultas, URLs e títulos de eventos ficam de fora."
            ))
        if matches.isEmpty { hint(l("No matching accesses.", "Nenhum acesso encontrado.")) }
        ForEach(matches) { entry in
            VStack(alignment: .leading, spacing: 3) {
                let prefix = entry.grantID == nil ? "" : "API · "
                Text(prefix + entry.client + " · " + entry.operation).fontWeight(.medium)
                hint(displayDate(entry.date) + " · " + entry.permissions.joined(separator: " · "))
            }
        }
        Button(l("Clear log", "Limpar registro"), role: .destructive) {
            change { try model.store.set("access.v1", [AccessEvent]()) }
        }.disabled(model.preview || log.isEmpty)
    }
    @ViewBuilder private var system: some View {
        if model.preview {
            hint(l("System permissions are hidden in preview.", "Permissões do sistema ocultas na prévia."))
        } else {
            LabeledContent(
                l("Calendar", "Calendário"),
                value: label(EKEventStore.authorizationStatus(for: .event) == .fullAccess))
            LabeledContent(
                l("Reminders", "Lembretes"),
                value: label(EKEventStore.authorizationStatus(for: .reminder) == .fullAccess))
            LabeledContent(l("Accessibility", "Acessibilidade"), value: label(AXIsProcessTrusted()))
            hint(
                l(
                    "Review or revoke macOS permissions for both modes in System Settings.",
                    "Revise ou revogue permissões do macOS para os dois modos nos Ajustes do Sistema."))
            Button(l("Open Privacy & Security", "Abrir Privacidade e Segurança")) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security")!)
            }
        }
    }
    private func label(_ granted: Bool) -> String {
        granted ? l("Allowed", "Permitido") : l("No read access", "Sem acesso de leitura")
    }
}
