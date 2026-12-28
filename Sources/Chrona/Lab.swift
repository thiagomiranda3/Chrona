import ChronaCore
import SwiftUI
import UserNotifications

struct LabView: View {
    @ObservedObject var model: Monitor
    @State private var costs = [LicenseCost]()
    @State private var tests = [Experiment]()
    @State private var section = 0
    private var test: Bool { section == 1 }
    @State private var equipment = [Equipment]()
    @State private var removing: LicenseCost?
    @State private var app = ""
    @State private var price = ""
    @State private var cycle = LicenseCost.Cycle.monthly
    @State private var start = Calendar.current.startOfDay(for: Date())
    @State private var name = ""
    @State private var days = 14
    @State private var hour = 12
    @State private var minutes = 0
    @State private var report: CostUsage?
    @AppStorage("lowMinutes") var cutoff = 60
    @AppStorage("lowNotice") var lowNotice = false
    @State private var alternative = 20

    @AppStorage("renewalNotice") var reminders = false
    @AppStorage("notifications") var notices = false
    func title(_ id: String) -> String { model.apps[id]?.name ?? id }
    func money(_ amount: Double) -> String {
        amount.formatted(.currency(code: Locale.current.currency?.identifier ?? "USD").locale(uiLocale))
    }
    var amount: Double? { try? Double(price, format: .number.locale(uiLocale), lenient: false) }
    var body: some View {
        Picker(l("View", "Seção"), selection: $section) {
            Text(l("Software costs", "Assinaturas")).tag(0)
            Text(l("Equipment", "Equipamentos")).tag(2)
            Text(l("Scenarios", "Simulações")).tag(3)
            Text(l("Experiments", "Experimentos")).tag(1)
        }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 580)
            .onAppear {
                #if DEBUG
                    if model.preview {
                        section = Int(ProcessInfo.processInfo.environment["CHRONA_LAB"] ?? "") ?? 0
                    }
                #endif
            }
            .task(id: model.revision) { await load() }
            .confirmationDialog(
                l("Delete this license and its price history?", "Excluir esta licença e o histórico de preços?"),
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                presenting: removing
            ) { item in
                Button(title(item.id), role: .destructive) { saveCosts(costs.filter { $0.id != item.id }) }
            }
        if let report {
            if section == 2 {
                EquipmentView(gear: equipment, seconds: report.computers) { saveCosts(costs, gear: $0) }
            } else if section == 3 {
                TechScenarios(licenses: costs, gear: equipment, apps: model.apps)
            } else {
                forms(report)
            }
        } else {
            ProgressView()
        }
    }
    private func load() async {
        guard !model.professional else { return }
        let db = model.store
        let excluded = model.inventoryExclusions
        let work = Task.detached(priority: .userInitiated) {
            let costs = try db.get("licenses", [LicenseCost]())
            let gear = try db.equipment()
            let report = try CostUsage(store: db, licenses: costs, equipment: gear, excluding: excluded)
            return (costs, try db.get("experiments", [Experiment]()), gear, report)
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, model.unlocked else { return }
            (costs, tests, equipment, report) = result
        } catch { if !Task.isCancelled { model.errorMessage = error.localizedDescription } }
    }
    @ViewBuilder private func forms(_ report: CostUsage) -> some View {
        panel(
            test
                ? l("Try a change", "Teste uma mudança")
                : l("Add or update a license", "Adicionar ou editar licença")
        ) {
            if test {
                TextField(l("Hypothesis or habit", "Hipótese ou hábito"), text: $name)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(l("Hypothesis or habit", "Hipótese ou hábito"))
            }
            HStack {
                Picker(l("App", "App"), selection: $app) {
                    Text(l("Select…", "Selecionar…")).tag("")
                    ForEach(
                        model.apps.values.filter { !$0.ignored && $0.id != Confidential.id }.sorted {
                            $0.name < $1.name
                        }
                    ) { item in
                        Text(item.name).tag(item.id)
                    }
                }
                DatePicker(
                    l("Start", "Início"), selection: $start, in: Date(timeIntervalSince1970: 0)...Date(),
                    displayedComponents: .date)
            }
            if test {
                HStack {
                    Stepper("\(days) " + l("days", "dias"), value: $days, in: 1...90)
                    Spacer()
                    Stepper(l("Before", "Antes de") + " \(hour)h", value: $hour, in: 1...24)
                    Spacer()
                    Stepper(l("Limit", "Limite") + " · \(minutes) min", value: $minutes, in: 0...1440, step: 5)
                    Button(l("Start", "Iniciar")) {
                        let next =
                            tests + [
                                Experiment(
                                    name, app: app, start: start, days: days, hour: hour, limit: minutes)
                            ]
                        model.attempt {
                            try model.store.set("experiments", next)
                            tests = next
                            name = ""
                        }
                    }.disabled(app.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                hint(
                    l(
                        "Compare with the same elapsed portion of the preceding interval. Adherence measures the chosen app limit. Other changes are self-directed. Associations cannot prove a cause.",
                        "Compare com a mesma parte do intervalo anterior. A adesão mede o limite escolhido para o app. Outras mudanças dependem de você. Correlações não comprovam causas."
                    ))
            } else {
                HStack {
                    Picker(l("Billing cycle", "Ciclo de cobrança"), selection: $cycle) {
                        Text(l("Monthly", "Mensal")).tag(LicenseCost.Cycle.monthly)
                        Text(l("Annual", "Anual")).tag(LicenseCost.Cycle.yearly)
                        Text(l("Lifetime", "Vitalícia")).tag(LicenseCost.Cycle.lifetime)
                    }.pickerStyle(.segmented).labelsHidden()
                    Text(Locale.current.currency?.identifier ?? "USD")
                    TextField("0", text: $price)
                        .accessibilityLabel(l("License price", "Preço da licença"))
                        .frame(width: 92).textFieldStyle(.roundedBorder)
                    Button(l("Save", "Salvar")) {
                        guard let amount else { return }
                        var item = LicenseCost(
                            app: app, amount: amount, cycle: cycle, start: Calendar.current.startOfDay(for: start))
                        if let original = costs.first(where: { $0.id == app }) {
                            item.usefulness = original.usefulness
                            item.changes = original.changes
                            if original.changes?.isEmpty == false
                                && (cycle != original.cycle || item.start != original.start)
                            {
                                model.errorMessage = l(
                                    "Remove price changes before changing the cycle or start.",
                                    "Remova os reajustes antes de mudar o ciclo ou o início.")
                                return
                            }
                        }
                        saveCosts(costs.filter { $0.id != app } + [item])
                    }.disabled(app.isEmpty || !(0.01...1e10).contains(amount ?? 0))
                }
            }
        }
        if test {
            ForEach(tests) { item in
                StudyView(model: model, item: item)
                Button(l("Remove experiment", "Excluir experimento"), role: .destructive) {
                    let next = tests.filter { $0.id != item.id }
                    model.attempt {
                        try model.store.set("experiments", next)
                        tests = next
                    }
                }
            }
        } else {
            economics(report)
        }
    }
    func saveCosts(_ next: [LicenseCost], gear: [Equipment]? = nil) {
        model.attempt {
            let newGear = gear ?? equipment
            try model.store.updateSpending(
                licenses: next, equipment: newGear, previous: costs, previousGear: equipment)
            costs = next
            equipment = newGear
            app = ""
            price = ""
            model.revision += 1
        }
    }
    @ViewBuilder func economics(_ report: CostUsage) -> some View {
        let annual = costs.reduce(0) { $0 + $1.annual }
        let times = report.recent
        let savings = costs.filter { times[$0.id, default: 0] < Double(cutoff) * 60 }.reduce(0) { $0 + $1.annual }
        HStack {
            stat(l("Annual spend", "Custo anual"), money(annual), "calendar")
            stat(l("Monthly average", "Média mensal"), money(annual / 12), "creditcard")
            stat(l("Potential savings / yr", "Economia possível/ano"), money(savings), "leaf")
        }
        panel(l("Review renewals", "Revisar renovações")) {
            Stepper(
                l("Flag under", "Sinalizar abaixo de") + " \(cutoff) min / 30 " + l("days", "dias"),
                value: $cutoff, in: 5...600, step: 5)
            Toggle(l("Monthly low-use reminder", "Aviso mensal de pouco uso"), isOn: $lowNotice).disabled(!notices)
            Toggle(l("Notify three days before renewal", "Avisar três dias antes da renovação"), isOn: $reminders)
                .disabled(!notices)
            if !notices {
                hint(l("Enable notifications in Settings first.", "Ative as notificações nos Ajustes primeiro."))
            }
            hint(
                l(
                    "Savings assume cancellation of every flagged recurring plan. Foreground time only. Incomplete history can overstate costs. Compare apps in the same category before deciding.",
                    "A economia supõe cancelar todos os planos recorrentes sinalizados. Só conta uso em primeiro plano. Histórico parcial pode inflar custos. Compare os apps de cada categoria antes de decidir."
                ))
            if costs.contains(where: { $0.cycle == .lifetime }) {
                Stepper(
                    l("Compare lifetime licenses with", "Comparar licenças vitalícias a") + " "
                        + money(Double(alternative)) + "/" + l("month", "mês"), value: $alternative, in: 1...10000)
            }
            ForEach(
                costs.sorted {
                    categoryName(model.apps[$0.id]?.category ?? "")
                        < categoryName(model.apps[$1.id]?.category ?? "")
                }
            ) { item in
                if let period = item.period(now: .now) {
                    let total = report.period[item.id, default: 0]
                    let low = times[item.id, default: 0] < Double(cutoff) * 60
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Label(
                                title(item.id), systemImage: low ? "exclamationmark.triangle" : "checkmark.circle"
                            ).foregroundStyle(low ? Color.apricot : Color.sea).fontWeight(.semibold)
                            Text(
                                categoryName(model.apps[item.id]?.category ?? "") + " · " + money(item.currentRate)
                            )
                            hint(
                                item.cycle == .lifetime
                                    ? l("Lifetime", "Vitalícia")
                                    : l("Next renewal ", "Renovação ") + studioDate(period.end))
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(
                                total.elapsed + " · "
                                    + (item.hourly(seconds: total).map { money($0) + "/h" } ?? "—")
                            ).fontWeight(.medium)
                            Text(l("30 days", "30 dias") + " · " + times[item.id, default: 0].elapsed)
                                .foregroundStyle(Color.quiet)
                        }
                        Button {
                            app = item.id
                            cycle = item.cycle
                            start = item.start
                            price = item.amount.formatted(.number.locale(uiLocale).grouping(.never))
                        } label: {
                            Image(systemName: "pencil")
                        }.accessibilityLabel(l("Edit", "Editar"))
                        Button(role: .destructive) {
                            removing = item
                        } label: {
                            Image(systemName: "trash")
                        }.accessibilityLabel(l("Remove", "Excluir"))
                    }
                    PriceHistory(item: item) { changed in
                        saveCosts(costs.map { $0.id == changed.id ? changed : $0 })
                    }
                    if item.cycle == .lifetime {
                        let n = Calendar.current.dateComponents([.month], from: item.start, to: Date()).month ?? 0
                        let saved = Double(n) * Double(alternative) - item.amount
                        studioValue(
                            l(
                                "Net vs monthly for complete months",
                                "Saldo contra mensalidades em meses completos"), money(saved),
                            "arrow.left.arrow.right", .sky)
                    }
                    let category = model.apps[item.id]?.category
                    let peers = model.apps.values.filter {
                        $0.id != item.id && $0.category == category && !$0.ignored && $0.id != Confidential.id
                    }
                    if !peers.isEmpty {
                        DisclosureGroup(
                            l(
                                "Other known apps in this category · 30 days",
                                "Outros apps conhecidos da categoria · 30 dias")
                        ) {
                            ForEach(peers.sorted { times[$0.id, default: 0] > times[$1.id, default: 0] }) { peer in
                                studioValue(peer.name, times[peer.id, default: 0].elapsed, "circle", .sky)
                            }
                        }
                    }
                }
            }
        }
    }
}
struct StudyView: View {
    @ObservedObject var model: Monitor
    let item: Experiment
    @State private var result: ExperimentComparison?
    private var descriptionText: String {
        let title = model.apps[item.app]?.name ?? item.app
        let unit = l("days", "dias")
        return "\(studioDate(item.start)) · \(item.days) \(unit) · \(title) ≤ \(item.limit) min · < \(item.hour)h"
    }
    var body: some View {
        panel(item.name) {
            Text(descriptionText)
            if let result { comparison(result.before, result.current, result.score) }
        }.task(id: model.revision) { await load() }
    }
    @ViewBuilder private func comparison(
        _ before: ExperimentComparison.Sample, _ current: ExperimentComparison.Sample, _ score: (Int, Int)
    ) -> some View {
        studioValue(
            l("Days within limit", "Dias dentro da meta"), "\(score.0) / \(score.1)", "checkmark.circle")
        hint(l("Before → experiment · days with activity", "Antes → experimento · dias com atividade"))
        studioValue(l("Sample", "Amostra"), "\(before.days) → \(current.days)", "calendar")
        studioValue(
            l("Focus", "Foco"), before.focus.elapsed + " → " + current.focus.elapsed, "scope"
        )
        studioValue(
            l("Context changes", "Trocas de contexto"),
            "\(before.interruptions) → \(current.interruptions)", "arrow.left.arrow.right")
        let original = before.productive.elapsed
        let latest = current.productive.elapsed
        studioValue(l("Productive apps", "Apps produtivos"), "\(original) → \(latest)", "bolt")
    }
    private func load() async {
        guard !model.professional, model.enabled, model.unlocked, !model.changingHistory else { return }
        let db = model.store
        let focus = model.focus
        let revision = model.revision
        let work = Task.detached(priority: .userInitiated) { [item] in
            try ExperimentComparison(store: db, experiment: item, focus: focus)
        }
        do {
            let next = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, model.enabled, model.unlocked, !model.changingHistory,
                revision == model.revision else { return }
            result = next
        } catch {
            guard !Task.isCancelled, model.enabled, model.unlocked, !model.changingHistory,
                revision == model.revision else { return }
            result = nil
            model.errorMessage = error.localizedDescription
        }
    }
}

extension Monitor {
    func renewals() async throws {
        guard !professional, enabled, defaults.bool(forKey: "renewalNotice") || defaults.bool(forKey: "lowNotice")
        else { return }
        let now = Date()
        let plans = try store.get("licenses", [LicenseCost]())
        if !plans.isEmpty, defaults.bool(forKey: "lowNotice"),
            let month = Calendar.current.dateInterval(of: .month, for: now)?.start,
            defaults.object(forKey: "lastLowNotice") as? Date != month
        {
            let db = store
            let start = Calendar.current.date(byAdding: .day, value: -30, to: now)!
            let recent = try await Task.detached { try db.comparison(in: DateInterval(start: start, end: now)) }
                .value
            let limit = Double(defaults.object(forKey: "lowMinutes") as? Int ?? 60) * 60
            let low = plans.filter {
                $0.cycle != .lifetime && $0.start <= start && recent.apps[$0.id, default: 0] < limit
            }
            if !low.isEmpty && canNotify && defaults.bool(forKey: "lowNotice")
                && defaults.bool(forKey: "notifications")
            {
                let note = UNMutableNotificationContent()
                note.title = l("Review software costs", "Revise seus gastos com software")
                note.body =
                    needsAuth
                    ? l("Open Chrona", "Abra o Chrona")
                    : l("Low use in the last 30 days", "Pouco uso nos últimos 30 dias") + " · " + String(low.count)
                try await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: "lowUsage", content: note, trigger: nil))
            }
            defaults.set(month, forKey: "lastLowNotice")
        }
        guard canNotify, defaults.bool(forKey: "renewalNotice") else { return }
        for item in plans where item.cycle != .lifetime {
            guard let edge = item.period(now: now)?.end, edge.timeIntervalSince(now) <= 3 * 86400 else { continue }
            guard canNotify else { return }
            let key = "renew." + item.id
            if defaults.object(forKey: key) as? Date == edge { continue }
            let note = UNMutableNotificationContent()
            note.title = l("Renewal coming up", "Renovação próxima")
            note.body =
                needsAuth
                ? l("Open Chrona", "Abra o Chrona") : (apps[item.id]?.name ?? item.id) + " · " + studioDate(edge)
            try await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: key, content: note, trigger: nil))
            defaults.set(edge, forKey: key)
        }
    }
}
