import AppIntents
import ChronaCore
import CoreSpotlight
import SwiftUI

enum SpokenRange {
    case today, yesterday, week

    func interval(at now: Date, calendar: Calendar = .current) -> DateInterval {
        let start = calendar.startOfDay(for: now)
        switch self {
        case .today: return DateInterval(start: start, end: now)
        case .yesterday:
            return DateInterval(start: calendar.date(byAdding: .day, value: -1, to: start)!, end: start)
        case .week: return DateInterval(start: calendar.dateInterval(of: .weekOfYear, for: now)!.start, end: now)
        }
    }
    @MainActor func answer() async throws -> String {
        let hub = ModeHub.shared
        guard let m = hub.current, m.spokenAllowed else {
            return l(
                "Check Siri permissions in Chrona Privacy.",
                "Confira as permissões da Siri na privacidade do Chrona.")
        }
        let generation = hub.generation
        let db = m.store
        let interval = interval(at: .now)
        let seconds = try await Task.detached { try db.comparison(in: interval).total }.value
        guard hub.current === m, hub.generation == generation, m.spokenAllowed else { throw HistoryError.disabled }
        m.logUse(.siri)
        let formatter = DateComponentsFormatter()
        formatter.calendar = Calendar.current
        formatter.unitsStyle = .full
        formatter.allowedUnits = seconds < 60 ? [.second] : [.hour, .minute]
        formatter.maximumUnitCount = 2
        return m.mode.title + " · " + (formatter.string(from: seconds) ?? seconds.elapsed)
    }
}

struct SpokenToday: AppIntent {
    static let title: LocalizedStringResource = "Read today's time aloud"
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = try await SpokenRange.today.answer()
        return .result(dialog: "\(answer)")
    }
}
struct SpokenYesterday: AppIntent {
    static let title: LocalizedStringResource = "Read yesterday's time aloud"
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = try await SpokenRange.yesterday.answer()
        return .result(dialog: "\(answer)")
    }
}
struct SpokenWeek: AppIntent {
    static let title: LocalizedStringResource = "Read this week's time aloud"
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = try await SpokenRange.week.answer()
        return .result(dialog: "\(answer)")
    }
}
struct SpokenFocus: AppIntent {
    static let title: LocalizedStringResource = "Start a Chrona focus session"
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let hub = ModeHub.shared
        guard let m = hub.current, m.systemActionAllowed, m.defaults.bool(forKey: "spokenFocus"),
            !m.clock.running, m.canRegister, !m.outsideSchedule
        else {
            let message = l(
                "Focus unavailable. Check your timer and privacy settings.",
                "Foco indisponível. Confira o temporizador e os ajustes de privacidade.")
            return .result(dialog: "\(message)")
        }
        m.clock.start(m, seconds: 1500)
        guard m.clock.running else { throw HistoryError.disabled }
        m.logUse(.focus)
        let message = l("Started 25 minutes of focus.", "Iniciei 25 minutos de foco.")
        return .result(dialog: "\(message)")
    }
}

extension Monitor {
    var systemActionAllowed: Bool { enabled && !preview && !needsAuth && !hub.locked && !changingHistory }
    var spokenAllowed: Bool { systemActionAllowed && defaults.bool(forKey: "spokenTotals") }
    var searchDomain: String { ownID + ".search." + mode.rawValue }
    var searchPages: [Page] {
        [.overview, .timeline, .applications, .focus, .categories, .reports]
            + (professional ? [.tasks, .timesheet] : [.daily, .routine, .journal, .lab])
    }
    var searchChoices: [String: String] { defaults.dictionary(forKey: "searchLinks") as? [String: String] ?? [:] }
    func searchTitle(_ key: String) -> String? {
        if let page = searchPages.first(where: { $0.rawValue == key }) { return page.title }
        guard key.hasPrefix("app/") else { return nil }
        let id = String(key.dropFirst(4))
        guard !inventoryExclusions.contains(id) else { return nil }
        return apps[id]?.name
    }
    func setSearch(_ key: String, enabled: Bool) {
        var items = searchChoices
        if enabled {
            guard !needsAuth, searchTitle(key) != nil else { return }
            items[key] = UUID().uuidString
        } else {
            items[key] = nil
        }
        defaults.set(items, forKey: "searchLinks")
        refreshSearch(force: true)
    }
    func refreshSearch(clear: Bool = false, force: Bool = false) {
        let choices = searchChoices
        guard force || !choices.isEmpty || defaults.bool(forKey: "searchPending") else { return }
        let active = clear || needsAuth || !enabled ? [:] : choices.filter { searchTitle($0.key) != nil }
        defaults.set(active, forKey: "searchLinks")
        searchGeneration &+= 1
        guard !preview else { return }
        defaults.set(true, forKey: "searchPending")
        let domain = searchDomain
        let entries = active.compactMap { key, id -> (String, String)? in
            guard let title = searchTitle(key) else { return nil }
            return (domain + "." + id, "Chrona · " + mode.title + " · " + title)
        }
        SearchIndex.replace(domain: domain, entries: entries, model: self)
    }
    func searchRoute(_ identifier: String) -> (Page, String?)? {
        guard !needsAuth, enabled, !changingHistory, !hub.locked,
            let key = searchChoices.first(where: { searchDomain + "." + $0.value == identifier })?.key,
            searchTitle(key) != nil
        else { return nil }
        if let page = Page(rawValue: key) { return (page, nil) }
        return (.applications, String(key.dropFirst(4)))
    }
}

@MainActor enum SearchIndex {
    static var tasks: [String: Task<Void, Never>] = [:]
    static func replace(domain: String, entries: [(String, String)], model: Monitor) {
        let previous = tasks[domain]
        previous?.cancel()
        tasks[domain] = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            defer { if !Task.isCancelled { tasks[domain] = nil } }
            do {
                let index = CSSearchableIndex.default()
                try await index.deleteSearchableItems(withDomainIdentifiers: [domain])
                guard !Task.isCancelled else { return }
                if !entries.isEmpty {
                    let items = entries.map { id, title in
                        let attributes = CSSearchableItemAttributeSet(contentType: .item)
                        attributes.title = title
                        return CSSearchableItem(
                            uniqueIdentifier: id, domainIdentifier: domain, attributeSet: attributes)
                    }
                    try await index.indexSearchableItems(items)
                    model.logUse(.spotlight)
                }
                if !Task.isCancelled { model.defaults.removeObject(forKey: "searchPending") }
            } catch {
                if !Task.isCancelled {
                    model.errorMessage = l(
                        "Spotlight update failed. Retry in Privacy.",
                        "Falha ao atualizar o Spotlight. Tente novamente em Privacidade.")
                }
            }
        }
    }
}

struct SearchControls: View {
    @ObservedObject var model: Monitor
    @AppStorage("spokenTotals") var spoken = false
    @AppStorage("spokenFocus") var start = false
    @AppStorage("shortcutProjects") var projects = false
    @AppStorage("searchPending") var pending = false
    @State private var selection = [String: String]()
    @State private var query = ""
    var matches: [AppInfo] {
        let excluded = model.inventoryExclusions
        return model.apps.values.filter {
            !excluded.contains($0.id) && $0.name.localizedCaseInsensitiveContains(query)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    var body: some View {
        Section("Siri & Spotlight") {
            Toggle(
                l("Speak totals for today, yesterday and this week", "Ler totais de hoje, ontem e desta semana"),
                isOn: $spoken)
            Toggle(l("Start 25 minutes of focus with Siri", "Iniciar 25 minutos de foco pela Siri"), isOn: $start)
            hint(
                l(
                    "Uses the selected menu mode. Spoken totals include private time. Dashboard protection blocks these actions.",
                    "Usa o modo selecionado no menu. Os totais falados incluem tempo privado. A proteção do painel bloqueia essas ações."
                ))
            if model.professional {
                Toggle(l("Review project names from Shortcuts", "Revisar nomes de projetos do Atalhos"),
                       isOn: $projects)
                hint(l("Opens a Professional draft for approval. Pauses, private hours and dashboard protection block this action.",
                       "Abre um rascunho no Profissional para aprovação. Pausas, horários privados e a proteção do painel bloqueiam a ação."))
            }
            DisclosureGroup(l("Searchable links", "Links pesquisáveis") + " · \(selection.count)") {
                hint(
                    l(
                        "Spotlight can show the mode and selected names. No durations or notes. Disabling this mode or enabling protection removes the links.",
                        "O Spotlight pode mostrar o modo e os nomes escolhidos, sem tempos nem notas. Desativar o modo ou ativar a proteção remove os links."
                    ))
                ForEach(model.searchPages) { page in option(page.rawValue, page.title) }
                ForEach(selection.keys.filter { $0.hasPrefix("app/") }.sorted(), id: \.self) { key in
                    if let name = model.searchTitle(key) { option(key, name) }
                }
                TextField(l("Find an app to add", "Buscar app para adicionar"), text: $query)
                if !query.isEmpty {
                    ForEach(matches.filter { selection["app/" + $0.id] == nil }.prefix(6)) { app in
                        option("app/" + app.id, app.name + " · " + app.id)
                    }
                }
                Button(l("Remove all links", "Remover todos os links")) {
                    model.refreshSearch(clear: true)
                    selection = model.searchChoices
                }.disabled(selection.isEmpty)
            }
            if pending {
                Button(l("Retry Spotlight update", "Tentar atualizar o Spotlight")) {
                    model.refreshSearch(force: true)
                }
            }
        }.disabled(model.preview || model.needsAuth)
            .onAppear { selection = model.searchChoices }
            .onChange(of: model.searchGeneration) { selection = model.searchChoices }
            .onChange(of: model.needsAuth) { selection = model.searchChoices }
    }
    func option(_ key: String, _ name: String) -> some View {
        Toggle(
            name,
            isOn: Binding(
                get: { selection[key] != nil },
                set: {
                    model.setSearch(key, enabled: $0)
                    selection = model.searchChoices
                }))
    }
}
