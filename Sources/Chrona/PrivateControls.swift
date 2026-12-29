import ChronaCore
import SwiftUI
import WidgetKit

struct PrivacyControls: View {
    @ObservedObject var model: Monitor
    @AppStorage("shortcutTotals") var shortcutTotals = false
    @AppStorage("privateHours") var zone = false
    @AppStorage("privateFrom") var from = 22
    @AppStorage("privateTo") var to = 7
    var body: some View {
        Section(l("Private hours", "Horário privado")) {
            Toggle(
                l(
                    "Allow today’s total in Shortcuts and Spotlight",
                    "Permitir total de hoje nos Atalhos e Spotlight"), isOn: $shortcutTotals)
            if !model.professional {
                Toggle(
                    l(
                        "Share today’s totals with the Mac widget",
                        "Compartilhar os totais de hoje com o widget do Mac"),
                    isOn: Binding(get: { model.widgetEnabled }, set: { model.setWidget($0) })
                )
                .disabled(
                    model.preview || (model.needsAuth && !model.widgetEnabled) || DesktopSnapshot.group == nil)
                if DesktopSnapshot.group == nil {
                    hint(
                        l(
                            "Summary sharing requires a signed build with an App Group.",
                            "O resumo exige uma versão assinada com um grupo de apps."))
                } else {
                    hint(
                        l(
                            "Only recorded and focused minutes, including private time, and update time. Refreshes about every 15 minutes. macOS can delay widget changes.",
                            "Apenas os minutos registrados e de foco, incluindo tempo privado, e a hora da atualização. A cada 15 minutos, sujeito ao agendamento do macOS."
                        ))
                }
            }
            Toggle(
                l("Stop automatic tracking every day", "Interromper a coleta automática todos os dias"),
                isOn: $zone)
            if zone {
                Stepper(l("From", "Das") + " \(from)h", value: $from, in: 0...23)
                Stepper(l("Until", "Até") + " \(to)h", value: $to, in: 0...23)
                if from == to { hint(l("Same hour disables the interval.", "Horas iguais desativam a faixa.")) }
            }
            Button(l("Incognito · pause this mode for one hour", "Incógnito · pausar este modo por uma hora")) {
                model.pause(max(model.pausedUntil ?? .distantPast, Date().addingTimeInterval(3600)))
            }
            Button(l("Lock all dashboards now", "Bloquear todos os painéis agora")) {
                model.hub.lockDashboards()
            }
            hint(
                l(
                    "Lock enables macOS authentication for each active dashboard and hides menu details. Collection and existing MCP grants continue. Shortcut in Chrona · ⇧⌘L",
                    "O bloqueio exige autenticação do macOS em cada painel ativo e oculta detalhes do menu. Coleta e permissões MCP continuam. Atalho no Chrona · ⇧⌘L"
                ))
        }.onChange(of: zone) { model.sample() }.onChange(of: from) { model.sample() }.onChange(of: to) {
            model.sample()
        }
        Section(l("Collection audit", "Auditoria de coleta")) {
            LabeledContent(l("Active history", "Histórico atual"), value: model.mode.title)
            LabeledContent(
                l("Ignored apps", "Apps ignorados"), value: String(model.apps.values.filter(\.ignored).count))
            LabeledContent(
                l("Private app rules", "Regras privadas"),
                value: String(model.defaults.stringArray(forKey: "privateApps")?.count ?? 0))
            if !model.professional {
                LabeledContent(
                    Permission.gamepadActivity.title,
                    value: model.granted(.gamepadActivity) ? l("On", "Ativo") : l("Off", "Inativo"))
            }
            ForEach(
                [
                    "notifications", "shortcutTotals", "handoffClock", "renewalNotice", "lowNotice", "web",
                    "editor", "domainBridge", "reading", "detectMedia", "devInsights", "macSignals", "focusLabels",
                    "scheduledTracking", "protect", "privateHours",
                ], id: \.self
            ) { key in
                LabeledContent(
                    title(key), value: model.defaults.bool(forKey: key) ? l("On", "Ativo") : l("Off", "Inativo"))
            }
            LabeledContent("MCP", value: model.mcp ? l("On", "Ativo") : l("Off", "Inativo"))
            ForEach(StorageJob.allCases, id: \.self) { job in
                LabeledContent(
                    job == .backup ? "Backup" : l("Sync", "Sincronização"),
                    value: model.storage.folder(job) == nil ? l("Off", "Inativo") : l("On", "Ativo"))
            }
            hint(
                l(
                    "Automatic capture saves app, start, end and exit reason. Rules may add projects and domains. Private rules group future visits without their app ID. The rule itself stays on this Mac.",
                    "A coleta salva app, início, fim e motivo de saída. Regras podem incluir projeto e domínio. Regras privadas agrupam visitas futuras sem identificar o app. A regra permanece no Mac."
                ))
        }
    }
    func title(_ key: String) -> String {
        let names = [
            "handoffClock": "Handoff", "renewalNotice": l("Renewals", "Renovações"),
            "lowNotice": l("Low usage", "Pouco uso"), "shortcutTotals": "Spotlight",
            "web": l("Web domains", "Domínios web"), "editor": l("IDE titles", "Títulos de IDE"),
            "domainBridge": "Safari / Firefox", "reading": l("Reading", "Leitura"),
            "detectMedia": l("Media", "Mídia"), "devInsights": l("Editor metadata", "Metadados de editores"),
            "macSignals": l("Power and displays", "Energia e telas"),
            "focusLabels": l("Focus labels", "Rótulos de Foco"),
            "scheduledTracking": l("Scheduled capture", "Coleta por horário"),
            "protect": l("Authentication", "Autenticação"), "privateHours": l("Private hours", "Horário privado"),
            "notifications": l("Notifications", "Notificações"),
        ]
        return names[key] ?? key
    }
}
extension ModeHub {
    func lockDashboards() {
        for item in all {
            item.defaults.set(true, forKey: "protect")
            if item.widgetEnabled { item.setWidget(false) }
            item.refreshSearch(clear: true)
            item.hideHistory()
        }
    }
}
struct DataExplorer: View {
    @ObservedObject var model: Monitor
    let data: Report
    @Binding var editing: Session?
    @State private var text = ""
    @State private var index = 0
    @State private var results = [Session]()
    let revision: Int
    var body: some View {
        panel(l("Session records", "Registros de sessão")) {
            HStack {
                TextField(
                    l("App, project, branch, reason or domain", "App, projeto, branch, motivo ou domínio"),
                    text: $text
                ).textFieldStyle(.roundedBorder).accessibilityLabel(l("Search records", "Buscar registros"))
                Button {
                    index = max(0, index - 25)
                } label: {
                    Image(systemName: "chevron.left")
                }.disabled(index == 0)
                Text("\(min(index+1,results.count))–\(min(index+25,results.count)) / \(results.count)")
                    .monospacedDigit()
                Button {
                    index += 25
                } label: {
                    Image(systemName: "chevron.right")
                }.disabled(index + 25 >= results.count)
            }
            ForEach(results.dropFirst(index).prefix(25)) { row in
                DisclosureGroup {
                    LabeledContent("ID", value: row.id)
                    LabeledContent("App", value: row.app)
                    LabeledContent(l("Start", "Início"), value: row.start.formatted(.iso8601))
                    LabeledContent(l("End", "Fim"), value: row.end.formatted(.iso8601))
                    LabeledContent(l("Reason", "Motivo"), value: row.reason)
                    if !row.domain.isEmpty { LabeledContent(l("Domain", "Domínio"), value: row.domain) }
                    if !row.project.isEmpty { LabeledContent(Page.projects.title, value: row.project) }
                    if let c = row.context, let bytes = try? JSONEncoder().encode(c) {
                        Text(String(decoding: bytes, as: UTF8.self)).font(.system(.caption, design: .monospaced))
                    }
                    Button(l("Edit original", "Editar original")) {
                        model.attempt {
                            editing = try model.store.history(DateInterval(start: row.start, end: row.end))
                                .sessions.first { $0.id == row.id }
                        }
                    }.disabled(model.active?.id == row.id)
                } label: {
                    HStack {
                        Text(row.start.formatted(date: .abbreviated, time: .standard))
                        AppBadge(id: row.app, model: model)
                        Spacer()
                        Text(row.seconds.elapsed)
                    }
                }.textSelection(.enabled)
            }
        }.task(id: "\(text)-\(revision)") {
            let apps = model.apps
            let q = text
            if !q.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            let matches = await Task.detached {
                Array(
                    data.sessions.reversed().filter { row in
                        q.isEmpty
                            || [
                                apps[row.app]?.name ?? "", row.app, row.id, row.domain, row.project, row.reason,
                                row.context?.branch ?? "", row.context?.workspace ?? "",
                            ].contains { $0.localizedCaseInsensitiveContains(q) }
                    })
            }.value
            if !Task.isCancelled {
                results = matches
                index = 0
            }
        }
    }
}

extension Monitor {
    var widgetEnabled: Bool { !professional && !preview && defaults.bool(forKey: "shareWidget") }

    func setWidget(_ value: Bool) {
        guard !professional, !preview else { return }
        if value {
            guard enabled, unlocked, !needsAuth, DesktopSnapshot.sharedFile() != nil else {
                errorMessage = l(
                    "The shared widget container is unavailable.",
                    "O contêiner compartilhado do widget não está disponível.")
                return
            }
        }
        defaults.set(value, forKey: "shareWidget")
        lastWidget = .distantPast
        if value { refreshToday() } else { clearWidget() }
        revision += 1
    }
    func clearWidget() {
        guard !professional, !preview else { return }
        lastWidget = .distantPast
        if let file = DesktopSnapshot.sharedFile() {
            attempt { try DesktopSnapshot.publish(nil, to: file) }
            WidgetCenter.shared.reloadTimelines(ofKind: DesktopSnapshot.kind)
        }
    }
    func widgetDue(_ now: Date) -> Bool {
        guard !professional, !preview, !needsAuth, enabled, !changingHistory, !hub.locked,
            pausedUntil == nil, zone?.includes(now) != true, !outsideSchedule,
            now.timeIntervalSince(lastWidget) >= 900 || !Calendar.current.isDate(now, inSameDayAs: lastWidget)
        else { return false }
        return widgetEnabled
    }
    func publishWidget(_ now: Date) {
        guard widgetDue(now), let file = DesktopSnapshot.sharedFile() else { return }
        let summary = DesktopSnapshot(timestamp: now, recorded: today.total, focus: today.focusSeconds)
        do {
            try DesktopSnapshot.publish(summary, to: file)
            logUse(.widget)
            lastWidget = now
            WidgetCenter.shared.reloadTimelines(ofKind: DesktopSnapshot.kind)
        } catch {
            errorMessage = error.localizedDescription
            setWidget(false)
        }
    }
}
