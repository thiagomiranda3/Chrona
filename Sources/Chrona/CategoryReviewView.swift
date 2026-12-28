import ChronaCore
import SwiftUI

extension CategoryReview {
    func summary(adding selected: Set<String> = []) -> String {
        let value = coverage(adding: selected)
        let count = "\(value.count)/\(apps.count) apps"
        guard let share = value.timeShare else { return count }
        let percent = share.formatted(.percent.precision(.fractionLength(0...1)).locale(uiLocale))
        return count + " · " + percent + l(" of time", " do tempo")
    }
}

extension CategorySuggestion.Source {
    fileprivate var confidence: String {
        switch self {
        case .catalog, .declaration, .spotlight: l("High", "Alta")
        case .name, .capabilities, .learned: l("Review", "Revisar")
        case .manual, .fallback: ""
        }
    }

    fileprivate var title: String {
        switch self {
        case .learned: l("Your past choices", "Suas escolhas anteriores")
        case .manual: l("Manual choice", "Escolha manual")
        case .capabilities: l("Supported formats", "Formatos aceitos")
        case .fallback: l("Other apps", "Outros apps")
        case .catalog: l("Chrona catalog", "Catálogo do Chrona")
        case .declaration: l("App metadata", "Metadados do app")
        case .spotlight: "Spotlight"
        case .name: l("App name", "Nome do app")
        }
    }
}

struct CategoryReviewView: View {
    @ObservedObject var model: Monitor
    let review: CategoryReview
    @Environment(\.dismiss) private var dismiss
    @State private var loading = true
    @State private var suggestions: [String: CategorySuggestion] = [:]
    @State private var manual: [String: CategorySuggestion] = [:]
    @State private var selected = Set<String>()
    @State private var failure = ""

    private var available: Set<String> { Set(suggestions.keys).union(manual.keys) }
    private var categories: [String] {
        let existing = model.apps.values.filter { !$0.needsCategory && $0.id != Confidential.id }.map(\.category)
        return CategorySuggestion.standardCategories.union(existing).sorted {
            categoryName($0).localizedStandardCompare(categoryName($1)) == .orderedAscending
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l("Review categories", "Revisar categorias") + " · " + review.mode.title).font(.title2.bold())
            Text(
                l(
                    "Review apps without a specific category. Changes apply to their entire history in this mode.",
                    "Revise os apps sem categoria específica. As mudanças valem para todo o histórico deles neste modo."
                )
            ).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 20) {
                metric(l("Current list", "Lista atual"), review.summary())
                Image(systemName: "arrow.right").foregroundStyle(Color.quiet)
                metric(l("With selection", "Com a seleção"), review.summary(adding: selected))
            }.padding(14).surface()
            if loading {
                ProgressView(l("Checking local categories…", "Verificando categorias locais…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let options = categories
                HStack {
                    Text(l("Selected", "Selecionados") + " · \(selected.count)/\(review.candidates.count)").font(
                        .headline)
                    Spacer()
                    let all = !available.isEmpty && selected == available
                    Button(all ? l("Clear selection", "Limpar seleção") : l("Select all", "Selecionar tudo")) {
                        selected = all ? [] : available
                    }.disabled(available.isEmpty)
                }
                List(review.candidates) { app in
                    row(app, options: options).padding(.vertical, 3)
                }.listStyle(.inset).clipShape(RoundedRectangle(cornerRadius: 10))
                Text(
                    l(
                        "Pick a category to keep it fixed. Edit rules lets you create a new one.",
                        "Escolha uma categoria para fixá-la. Para criar outra, use Editar regras.")
                )
                .font(.callout).foregroundStyle(Color.quiet)
            }
            if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
            HStack {
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Apply", "Aplicar") + " (\(selected.count))", action: apply)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(
                        selected.isEmpty || model.changingHistory)
            }
        }.padding(22).frame(width: 600, height: 540).background(Color.page).task { await lookup() }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.callout).foregroundStyle(Color.quiet)
            Text(value).font(.headline).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ app: AppInfo, options: [String]) -> some View {
        let suggestion = manual[app.id] ?? suggestions[app.id]
        return HStack(spacing: 10) {
            Toggle(
                isOn: Binding(
                    get: { selected.contains(app.id) },
                    set: { checked in
                        if checked { selected.insert(app.id) } else { selected.remove(app.id) }
                    }
                )
            ) {
                Text(app.name).lineLimit(1).truncationMode(.middle)
            }.toggleStyle(.checkbox).disabled(suggestion == nil).help(app.id)
            Spacer()
            Text((review.seconds[app.id] ?? 0).elapsed).monospacedDigit().foregroundStyle(Color.quiet)
            VStack(alignment: .leading, spacing: 2) {
                Menu {
                    if manual[app.id] != nil {
                        Button(l("Return to automatic", "Voltar à automática")) {
                            manual[app.id] = nil
                            if suggestions[app.id] == nil { selected.remove(app.id) }
                        }
                        Divider()
                    }
                    ForEach(options, id: \.self) { option in
                        Button {
                            manual[app.id] = CategorySuggestion.manual(option)
                            selected.insert(app.id)
                        } label: {
                            if manual[app.id]?.category == option {
                                Label(categoryName(option), systemImage: "checkmark")
                            } else {
                                Text(categoryName(option))
                            }
                        }
                    }
                } label: {
                    Text(suggestion.map { categoryName($0.category) } ?? l("Choose…", "Escolher…"))
                        .lineLimit(1)
                }
                .accessibilityLabel(l("Category for ", "Categoria de ") + app.name)
                Text(
                    suggestion.map {
                        [$0.source.title, $0.source.confidence].filter { !$0.isEmpty }.joined(separator: " · ")
                    } ?? l("No match", "Sem sugestão")
                )
                .font(.caption).foregroundStyle(Color.quiet).padding(.leading, 6)
            }.frame(width: 180, alignment: .leading)
        }
    }

    private func lookup() async {
        let apps = review.candidates
        let known = Array(model.apps.values)
        let preview = model.preview
        let work = Task.detached(priority: .userInitiated) {
            var matches = [String: CategorySuggestion]()
            let learned = CategorySuggestion.learnedSuggestions(for: apps, from: known)
            for app in apps {
                if Task.isCancelled { break }
                matches[app.id] =
                    CategorySuggestion.lookup(
                        app.id, app.name,
                        url: preview ? nil : NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id))
                    ?? learned[app.id]
            }
            return matches
        }
        let result = await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
        guard !Task.isCancelled else { return }
        suggestions = result
        selected = Set(result.keys)
        loading = false
    }

    private func apply() {
        guard model.enabled, model.unlocked, !model.changingHistory else { return }
        let choices = suggestions.merging(manual) { _, override in override }.filter { selected.contains($0.key) }
        do {
            try model.store.applyCategories(choices, review: review)
            var apps = model.apps
            for (id, match) in choices {
                apps[id]?.category = match.category
                apps[id]?.automaticCategory = match.source != .manual
            }
            model.apps = apps
            model.revision += 1
            model.refreshToday()
            dismiss()
        } catch HistoryError.invalid {
            failure = l("The app list changed. Reopen the review.", "A lista mudou. Abra a revisão novamente.")
        } catch { failure = error.localizedDescription }
    }
}

struct CategoryDetails: View {
    @ObservedObject var model: Monitor
    let report: Report
    let revision: Int
    let families: Bool
    let select: (String) -> Void
    @AppStorage("web") private var web = false
    @AppStorage("domainBridge") private var bridge = false
    @AppStorage("excludedHosts") private var exclusions = ""
    @State private var result: CategoryBreakdown?
    @State private var ready = ""
    private var key: String { "\(revision)-\(web)-\(bridge)-\(exclusions)" }
    var body: some View {
        Group {
            if let result, ready == key {
                if families { editions(result) } else { breakdown(result) }
            } else {
                ProgressView()
            }
        }.task(id: key) {
            let apps = model.apps
            let input = report
            let enabled = Set((web ? ContextReader.browsers : []) + (bridge ? DomainSignal.browsers : []))
            let excluded = exclusions
            let requested = key
            let task = Task.detached(priority: .utility) {
                CategoryBreakdown(report: input, apps: apps, browsers: enabled, exclusions: excluded)
            }
            let data = await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
            guard !Task.isCancelled, model.unlocked, requested == key else { return }
            result = data
            ready = requested
        }
    }
    private func editions(_ data: CategoryBreakdown) -> some View {
        panel(l("App families", "Famílias de apps")) {
            hint(
                l(
                    "Combines matching editions from the same publisher for this period. App rules stay separate.",
                    "Agrupa edições do mesmo produto e fornecedor no período. Cada app mantém suas regras."))
            if data.families.isEmpty {
                ContentUnavailableView(
                    l("No matching editions in this period", "Sem edições relacionadas no período"),
                    systemImage: "square.stack")
            }
            ForEach(data.families) { family in
                DisclosureGroup {
                    ForEach(ranking(family.members), id: \.key) { row in
                        Button {
                            select(row.key)
                        } label: {
                            HStack {
                                AppBadge(id: row.key, model: model)
                                Spacer()
                                Text(row.value.elapsed).monospacedDigit()
                                Image(systemName: "chevron.right")
                            }.padding(.vertical, 5).contentShape(Rectangle())
                        }.buttonStyle(HoverButton()).help(row.key)
                    }
                } label: {
                    HStack {
                        Text(family.name).bold()
                        Text("· \(family.members.count)").foregroundStyle(Color.quiet)
                        Spacer()
                        Text(family.seconds.elapsed).monospacedDigit()
                    }
                }
            }
        }
    }
    @ViewBuilder private func breakdown(_ data: CategoryBreakdown) -> some View {
        let totals = data.groups.mapValues { $0.values.reduce(0.0, +) }
        HStack {
            stat(l("Visible time", "Tempo visível"), data.total.elapsed, "clock")
            stat(l("By purpose", "Por finalidade"), data.manual.elapsed, "tag")
            stat(l("By website", "Por site"), data.classifiedWeb.elapsed, "globe")
        }
        panel(l("Categories and subcategories", "Categorias e subcategorias")) {
            hint(
                l(
                    "Each interval counts once. A purpose set in Timeline comes first, then recognized sites from enabled browsers, then app categories. Private and ignored apps are excluded.",
                    "Cada intervalo conta uma vez. A finalidade escolhida na Linha do tempo tem prioridade, seguida pelo site reconhecido nos navegadores autorizados e pela categoria do app. Intervalos privados e apps ignorados ficam de fora."
                ))
            if totals.isEmpty { hint(l("No visible time in this period.", "Sem tempo visível neste período.")) }
            ForEach(ranking(totals), id: \.key) { group in
                DisclosureGroup {
                    ForEach(ranking(data.groups[group.key] ?? [:]), id: \.key) { child in
                        studioValue(categoryName(child.key), child.value.elapsed, "circle.fill", shade(child.key))
                            .padding(.vertical, 4)
                    }
                } label: {
                    HStack {
                        Text(categoryName(group.key)).font(.headline).frame(minWidth: 140, alignment: .leading)
                        Track(ratio: group.value / max(0.001, data.total), color: shade(group.key))
                        Text(group.value.elapsed).monospacedDigit().frame(width: 90, alignment: .trailing)
                    }
                }
            }
            hint(
                l(
                    "Use a slash with spaces for custom groups, such as Projects / Research.",
                    "Use uma barra entre espaços para criar grupos, como Projetos / Pesquisa."))
        }
        if !data.domains.isEmpty {
            panel(l("Categories from sites", "Categorias por site")) {
                ForEach(ranking(data.domains), id: \.key) { row in
                    studioValue(categoryName(row.key), row.value.elapsed, "globe", shade(row.key))
                }
                hint(
                    l(
                        "Already counted above. Only recognized domains are used.",
                        "O tempo já está incluído acima. Apenas os domínios reconhecidos são usados."))
            }
        }
    }
}

private struct RecentApplication: Identifiable, Sendable {
    let app: AppInfo
    let added: Date?
    let first: Date?
    var id: String { app.id }
    var latest: Date { max(added ?? .distantPast, first ?? .distantPast) }
    static func recent(_ db: Store, known: [String: AppInfo], preview: Bool, exclude: Set<String>) throws -> [Self]
    {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: .now)!
        let activity = try db.firstActivity()
        var records = [String: Self]()
        for (id, date) in activity where date >= cutoff {
            if let app = known[id], !app.ignored, !exclude.contains(id), id != Confidential.id {
                records[id] = Self(app: app, added: nil, first: date)
            }
        }
        if !preview {
            let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .isSymbolicLinkKey]
            let manager = FileManager.default
            let roots = manager.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
            for root in roots {
                let files =
                    (try? manager.contentsOfDirectory(
                        at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []
                for url in files where url.pathExtension.lowercased() == "app" {
                    try Task.checkCancellation()
                    guard let attributes = try? url.resourceValues(forKeys: keys),
                        attributes.isSymbolicLink != true,
                        let added = attributes.addedToDirectoryDate, added >= cutoff, added <= Date(),
                        let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                        !exclude.contains(id), id != Confidential.id, known[id]?.ignored != true,
                        (records[id]?.added ?? .distantPast) < added
                    else { continue }
                    let name =
                        (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                        ?? url.deletingPathExtension().lastPathComponent
                    var app: AppInfo
                    if let saved = known[id] {
                        app = saved
                    } else {
                        app = AppInfo(
                            id, name,
                            category: CategorySuggestion.lookup(id, name, url: url)?.category ?? AppInfo.otherApps)
                        app.automaticCategory = true
                    }
                    records[id] = Self(app: app, added: added, first: activity[id])
                }
            }
        }
        return records.values.sorted { $0.latest == $1.latest ? $0.id < $1.id : $0.latest > $1.latest }
    }
}

struct AppAudit: View {
    @ObservedObject var model: Monitor
    @Environment(\.dismiss) private var dismiss
    @State private var items: [RecentApplication]?
    @State private var editing: AppInfo?
    @State private var current: CategoryCheckpoint?
    @State private var prior: CategoryCheckpoint?
    @State private var failure = ""
    private func label(_ sample: CategoryCheckpoint) -> String {
        let ratio = sample.timeShare?.formatted(.percent.precision(.fractionLength(1)).locale(uiLocale)) ?? "—"
        return "\(sample.classified)/\(sample.apps) apps · " + ratio + l(" of time", " do tempo")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(l("New apps", "Novos apps") + " · " + model.mode.title).font(.title2.bold())
                Spacer()
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let current {
                panel(l("Coverage over 30 days", "Cobertura em 30 dias")) {
                    if let prior { studioValue(studioDate(prior.date), label(prior), "calendar", .quiet) }
                    studioValue(l("Now", "Agora"), label(current), "tag")
                    hint(
                        l(
                            "Weekly snapshots of used apps. Ignored and private intervals are excluded.",
                            "Amostras semanais dos apps usados. Apps ignorados e intervalos privados ficam de fora."
                        ))
                }
            }
            hint(
                l(
                    "Added to Applications or first recorded in the last 30 days. A move or update can change the date added. It does not prove when an app was installed.",
                    "Adicionados a Aplicativos ou registrados pela primeira vez nos últimos 30 dias. Uma atualização ou mudança de pasta pode alterar a data de adição. Ela não confirma a data de instalação."
                ))
            if let items {
                if items.isEmpty {
                    ContentUnavailableView(l("No new apps", "Nenhum app novo"), systemImage: "square.stack")
                } else {
                    List(items) { item in
                        itemRow(item)
                    }.listStyle(.inset).clipShape(RoundedRectangle(cornerRadius: 10))
                }
            } else if failure.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
        }.padding(20).frame(width: 620, height: 570).background(Color.page)
            .sheet(item: $editing) { app in AppEditor(model: model, app: app) }
            .task(id: model.revision) { await refresh() }
    }
    private func itemRow(_ item: RecentApplication) -> some View {
        let app = model.apps[item.id] ?? item.app
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name).fontWeight(.medium).lineLimit(1)
                if let added = item.added {
                    Text(l("Added", "Adicionado") + " · " + studioDate(added)).font(.callout).foregroundStyle(
                        Color.quiet)
                }
                Text(l("First record", "Primeiro registro") + " · " + (item.first.map(studioDate) ?? "—")).font(
                    .callout
                ).foregroundStyle(Color.quiet)
            }
            Spacer()
            Text(categoryName(app.category)).lineLimit(1)
            Button(l("Review", "Revisar")) { editing = app }.disabled(model.changingHistory)
        }.padding(.vertical, 5).help(item.id)
    }
    private func refresh() async {
        guard model.unlocked else { return }
        let db = model.store
        let known = model.apps
        let preview = model.preview
        let excluded = Set(model.defaults.stringArray(forKey: "privateApps") ?? []).union([
            Bundle.main.bundleIdentifier ?? ""
        ])
        let work = Task.detached(priority: .utility) {
            let records = try RecentApplication.recent(db, known: known, preview: preview, exclude: excluded)
            let prior = try db.categoryCheckpoints().last
            let latest = try db.measureCategories()
            return (records, prior, latest)
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, model.unlocked else { return }
            (items, prior, current) = result
            failure = ""
        } catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }
}
