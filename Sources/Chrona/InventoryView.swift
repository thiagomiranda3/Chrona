import ChronaCore
import SwiftUI

struct InventoryView: View {
    @ObservedObject var model: Monitor
    @State private var report: InventoryReport?
    @State private var log: InventoryLog?
    @State private var failure = ""
    @State private var request: UUID?
    @State private var measure = false
    @State private var confirm = false
    @State private var section = 0
    @State private var query = ""
    @State private var category = ""
    @State private var order = 0
    @State private var limit = 25
    private var versions: [String: String] {
        let excluded = model.inventoryExclusions
        var values = [String: String]()
        for item in report?.items ?? [] where item.app.copies == 1 && !excluded.contains(item.id) {
            values[item.id] = item.app.version
        }
        return values
    }
    private func start(_ sizes: Bool) {
        measure = sizes
        failure = ""
        request = UUID()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            controls
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
            if let report {
                overview(report)
                Picker(l("View", "Exibir"), selection: $section) {
                    Text(l("Installed", "Instalados")).tag(0)
                    Text(l("No records", "Sem registros")).tag(1)
                    Text(l("Review", "Revisar")).tag(2)
                    Text(l("Shifts", "Mudanças")).tag(3)
                    Text(l("Versions", "Versões")).tag(4)
                }.labelsHidden().pickerStyle(.segmented)
                switch section {
                case 3: shifts(report)
                case 4: events
                default: listing(report)
                }
            }
        }
        .onAppear {
            if model.inventoryEnabled || model.preview { start(model.preview) }
        }
        .onChange(of: model.changingHistory) { _, _ in
            request = nil
            report = nil
            log = nil
        }
        .onChange(of: model.unlocked) { _, _ in
            request = nil
            report = nil
            log = nil
        }
        .onChange(of: model.inventoryExclusions) { _, _ in
            request = nil
            report = nil
            log = nil
        }
        .task(id: request) { [id = request] in
            guard let id, id == request, model.unlocked, !model.professional else { return }
            await scan(id)
        }
        .confirmationDialog(
            l(
                "Stop tracking versions and erase the local log?",
                "Parar de acompanhar versões e apagar o histórico local de versões?"), isPresented: $confirm
        ) {
            Button(l("Stop and erase versions", "Parar e apagar versões"), role: .destructive) {
                model.attempt {
                    try model.store.setInventory(nil)
                    model.inventoryEnabled = false
                    log = nil
                }
            }
        }
    }

    private var controls: some View {
        panel(l("Applications on this Mac", "Aplicativos deste Mac")) {
            HStack {
                if request != nil {
                    ProgressView().controlSize(.small)
                    Text(measure ? l("Measuring bundles…", "Medindo aplicativos…") : l("Scanning…", "Buscando…"))
                    Spacer()
                    Button(l("Cancel", "Cancelar")) { request = nil }
                } else {
                    Button(report == nil ? l("Scan apps", "Buscar apps") : l("Refresh", "Atualizar")) {
                        start(false)
                    }
                    Button(l("Measure disk usage", "Medir espaço em disco")) { start(true) }
                    Spacer()
                    if model.inventoryEnabled {
                        Button(l("Stop version history…", "Parar histórico de versões…")) { confirm = true }
                    } else if report != nil {
                        Button(l("Track versions", "Acompanhar versões")) {
                            model.attempt {
                                try model.store.setInventory(versions)
                                log = try model.store.inventoryLog()
                                model.inventoryEnabled = log != nil
                            }
                        }.disabled(versions.isEmpty || !model.canRegister)
                    }
                }
            }
            hint(
                l(
                    "Checks the user, shared and system Applications folders locally. Optional history stores bundle IDs, versions and detection dates on scans and app launches. Disk measurement runs only on request.",
                    "Consulta local das pastas Aplicativos do usuário, do Mac e do sistema. O histórico opcional guarda IDs, versões e datas de detecção nas buscas e aberturas de apps. O espaço só é medido a pedido."
                ))
        }
    }
    @ViewBuilder private func overview(_ data: InventoryReport) -> some View {
        HStack {
            stat(l("Installed", "Instalados"), String(data.items.count), "square.grid.2x2")
            stat(l("No records", "Sem registros"), String(data.items.filter { $0.last == nil }.count), "clock")
            stat(l("Review", "Revisar"), String(data.items.filter(\.review).count), "magnifyingglass")
        }
        if let first = data.earliest {
            hint(
                l("Retained activity", "Atividade disponível") + " · " + studioDate(first) + " – "
                    + studioDate(data.asOf))
        } else {
            hint(l("No retained activity.", "Nenhuma atividade disponível."))
        }
    }

    private func filtered(_ data: InventoryReport) -> [InventoryReport.Item] {
        let rows = data.items.filter { item in
            if section == 1 && item.last != nil { return false }
            if section == 2 && !item.review { return false }
            if !category.isEmpty && item.app.info.category != category { return false }
            return query.isEmpty || item.app.info.name.localizedStandardContains(query)
                || item.id.localizedStandardContains(query)
        }
        switch order {
        case 1: return rows.sorted { ($0.app.bytes ?? -1) > ($1.app.bytes ?? -1) }
        case 2: return rows.sorted { $0.visits > $1.visits }
        case 3: return rows.sorted { ($0.cost ?? -1) > ($1.cost ?? -1) }
        default: return rows
        }
    }

    private func listing(_ data: InventoryReport) -> some View {
        let groups = Set(data.items.map { $0.app.info.category }).sorted { categoryName($0) < categoryName($1) }
        let rows = filtered(data)
        return panel(l("Compare tools", "Comparar ferramentas")) {
            HStack {
                TextField(l("Find app", "Buscar app"), text: $query)
                    .accessibilityLabel(l("Find app", "Buscar app")).textFieldStyle(.roundedBorder)
                Picker(l("Function", "Função"), selection: $category) {
                    Text(l("All categories", "Todas as categorias")).tag("")
                    ForEach(groups, id: \.self) { value in Text(categoryName(value)).tag(value) }
                }.labelsHidden().frame(maxWidth: 200)
                Picker(l("Sort", "Ordenar"), selection: $order) {
                    Text(l("Name", "Nome")).tag(0)
                    Text(l("Size", "Tamanho")).tag(1)
                    Text(l("Visits", "Visitas")).tag(2)
                    Text(l("Cost", "Custo")).tag(3)
                }.labelsHidden().frame(maxWidth: 112)
            }
            if section == 2 {
                hint(
                    l(
                        "At least 30 days of history and no recent use, or two visits or fewer under 30 minutes combined. Review manually. Chrona never removes apps.",
                        "Com pelo menos 30 dias de histórico, sem uso recente ou até duas visitas somando menos de 30 minutos. A revisão é manual. O Chrona nunca apaga apps."
                    ))
            } else if section == 1 {
                hint(
                    l(
                        "No visible record in this period. This does not establish that an app was never used.",
                        "Não há registro visível no período. O app pode ter sido usado antes ou durante uma pausa."
                    ))
            }
            if rows.isEmpty { hint(l("No matching apps.", "Nenhum app encontrado.")) }
            ForEach(rows.prefix(limit)) { item in
                InventoryRow(item: item)
                Divider()
            }
            if rows.count > limit {
                Button(l("Show more", "Mostrar mais")) { limit += 25 }
            }
            hint(
                l(
                    "Size estimates allocated bundle files, excluding app data. Costs use Personal lab prices from each start date, assuming uninterrupted billing.",
                    "O tamanho estima os arquivos do app em disco, sem os dados do usuário. Custos usam os preços do Laboratório desde a data inicial, supondo cobranças contínuas."
                ))
        }
    }

    private func shifts(_ data: InventoryReport) -> some View {
        panel(l("Changes within a category", "Mudanças na mesma categoria")) {
            hint(
                l(
                    "Two consecutive 30-day periods through yesterday. Opposite changes of at least 30 minutes suggest a possible shift. Gaps can affect either side.",
                    "Dois períodos seguidos de 30 dias até ontem. Mudanças opostas de pelo menos 30 minutos podem indicar uma troca. Lacunas afetam a comparação."
                ))
            if data.shifts.isEmpty {
                hint(
                    l(
                        "No qualifying pair or less than 60 days of history.",
                        "Nenhum par encontrado ou histórico inferior a 60 dias."))
            }
            ForEach(data.shifts) { shift in
                Text(categoryName(shift.id)).font(.headline)
                ForEach([shift.falling, shift.rising]) { item in
                    studioValue(
                        item.app.info.name, item.previous.elapsed + " → " + item.recent.elapsed,
                        item.delta > 0 ? "chart.line.uptrend.xyaxis" : "chart.line.downtrend.xyaxis")
                }
            }
        }
    }

    private var events: some View {
        panel(l("Version history", "Histórico de versões")) {
            if let log {
                hint(l("Baseline", "Referência") + " · " + studioDate(log.start))
                hint(
                    l(
                        "The latest 250 detections. First seen can reflect a move or a newly visible app. Dates indicate observation, not installation.",
                        "Últimas 250 detecções. Uma novidade pode ser um app movido ou recém-visível. As datas indicam a detecção, não a instalação."
                    ))
                if log.events.isEmpty { hint(l("No changes observed yet.", "Nenhuma mudança observada ainda.")) }
                ForEach(log.events.reversed()) { event in
                    let app = report?.items.first { $0.id == event.app }?.app.info.name ?? event.app
                    studioValue(
                        app, studioDate(event.date), event.previous == nil ? "plus.circle" : "arrow.up.circle")
                    hint((event.previous ?? l("First seen", "Primeira detecção")) + " → " + event.version)
                }
            } else {
                hint(l("Version history is off.", "Histórico de versões desativado."))
            }
        }
    }

    private func scan(_ id: UUID) async {
        let db = model.store
        let known = model.apps
        let excluded = model.inventoryExclusions
        let sizes = measure
        let preview = model.preview
        let work = Task.detached(priority: .utility) {
            let apps: [InstalledApp]
            if preview {
                let sample = Array(known.values) + [AppInfo("example.paper", "Paper", category: "Design")]
                apps = sample.sorted { $0.id < $1.id }.enumerated().map { i, app in
                    InstalledApp(app, version: "1.\(i)", bytes: sizes ? Int64(156_000_000 + i * 78_000_000) : nil)
                }
            } else {
                let roots = FileManager.default.urls(
                    for: .applicationDirectory, in: [.localDomainMask, .userDomainMask, .systemDomainMask])
                let extra = URL(fileURLWithPath: "/System/Applications", isDirectory: true)
                apps = try InstalledApp.scan(
                    roots: roots + [extra], known: known, excluding: excluded, measure: sizes)
            }
            try Task.checkCancellation()
            return try InventoryReport(store: db, installed: apps, excluding: excluded)
        }
        defer { if request == id { request = nil } }
        do {
            let data = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, id == request, model.unlocked, !model.changingHistory,
                excluded == model.inventoryExclusions
            else { return }
            model.logUse(.inventory)
            report = data
            category = ""
            limit = 25
            if sizes { order = 1 } else if order == 1 { order = 0 }
            if model.inventoryEnabled {
                log = try db.observeVersions(
                    model.canRegister && !model.hub.locked ? versions : [:], excluding: excluded)
                model.inventoryEnabled = log != nil
            }
        } catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }
}

private struct InventoryRow: View {
    let item: InventoryReport.Item
    private var size: String {
        guard let bytes = item.app.bytes else { return "—" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "square.stack.3d.up").foregroundStyle(shade(item.app.info.category))
                Text(item.app.info.name).font(.headline).lineLimit(1)
                Text(item.app.version).foregroundStyle(Color.quiet).lineLimit(1)
                if item.app.copies > 1 { Text("×\(item.app.copies)") }
                Spacer()
                Text(size).monospacedDigit()
                if let value = item.cost {
                    Text(
                        value.formatted(
                            .currency(code: Locale.current.currency?.identifier ?? "USD").locale(uiLocale))
                    )
                    .foregroundStyle(Color.sea)
                }
            }
            HStack {
                Text(categoryName(item.app.info.category)).lineLimit(1)
                Spacer()
                Text("\(item.visits) " + l("visits", "visitas") + " · " + item.seconds.elapsed)
                Text(item.last.map(studioDate) ?? l("No records", "Sem registros"))
            }.font(.callout).foregroundStyle(Color.quiet)
        }.help(item.id).accessibilityElement(children: .combine)
    }
}
