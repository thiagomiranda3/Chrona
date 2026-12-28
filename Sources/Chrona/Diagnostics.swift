import ChronaCore
import IOKit.ps
import SwiftUI

struct Diagnostics: View {
    @ObservedObject var model: Monitor
    @AppStorage("batterySaver") private var batterySaver = true
    @State private var measurement: Task<Void, Never>?
    @State private var duration = 3
    private var running: Bool { measurement != nil }

    private static func battery() -> String {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return "—" }
        for source in sources {
            guard
                let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let charge = details[kIOPSCurrentCapacityKey] as? Double,
                let capacity = details[kIOPSMaxCapacityKey] as? Double, capacity > 0
            else { continue }
            let ac = details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return (ac ? l("AC ", "Tomada ") : "") + (charge / capacity).formatted(.percent.locale(uiLocale))
        }
        return "—"
    }
    @State private var values: [String] = []
    private static func footprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let capacity = Int(count)
        let result = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }
    func measure() {
        values = []
        let db = model.store
        let samples = model.samples
        measurement = Task {
            defer { measurement = nil }
            do {
                let initialBattery = Self.battery()
                let initialMemory = Self.footprint()
                let started = ProcessInfo.processInfo.systemUptime
                let ticks = clock()
                try await Task.sleep(for: .seconds(duration), tolerance: .milliseconds(100))
                let elapsed = ProcessInfo.processInfo.systemUptime - started
                let cpu = 100 * Double(clock() - ticks) / Double(CLOCKS_PER_SEC) / elapsed
                let footprint = Self.footprint()
                let battery = Self.battery()
                let count = model.samples - samples
                let query = try await Task.detached(priority: .utility) {
                    let now = Date()
                    let interval = DateInterval(start: Calendar.current.startOfDay(for: now), end: now)
                    let begin = ProcessInfo.processInfo.systemUptime
                    _ = try db.comparison(in: interval)
                    return (ProcessInfo.processInfo.systemUptime - begin) * 1000
                }.value
                try Task.checkCancellation()
                values = [
                    String(format: "%.2f%%", cpu),
                    ByteCountFormatter.string(fromByteCount: initialMemory, countStyle: .memory) + " → "
                        + ByteCountFormatter.string(fromByteCount: footprint, countStyle: .memory),
                    String(format: "%.2f ms", query), String(count), initialBattery + " → " + battery,
                ]
            } catch is CancellationError { return } catch { model.errorMessage = error.localizedDescription }
        }
    }
    var body: some View {
        Section(l("Local diagnostics", "Diagnóstico local")) {
            Toggle(
                l("Reduce background checks on battery", "Reduzir verificações na bateria"), isOn: $batterySaver
            )
            .onChange(of: batterySaver) { model.sample() }
            LabeledContent(
                l("Sampling", "Amostragem"),
                value: model.hub.conservesPower(model.defaults)
                    ? l("Economy", "Econômica") : l("Standard", "Padrão"))
            hint(
                l(
                    "App changes still register immediately. Economy mode checks idle, media and optional context less often. Low Power Mode and thermal pressure always enable it.",
                    "As trocas de app continuam imediatas. A economia reduz consultas de inatividade, mídia e contexto opcional. Pouca energia ou aquecimento também ativam a economia."
                ))
            LabeledContent(
                l("Low power mode", "Modo de pouca energia"),
                value: ProcessInfo.processInfo.isLowPowerModeEnabled ? l("On", "Ativo") : l("Off", "Inativo"))
            Text(
                l(
                    "CPU is relative to one core. Battery charge covers the whole Mac. Results stay on this screen.",
                    "CPU relativa a um núcleo. A carga da bateria corresponde ao Mac inteiro. Os resultados ficam nesta tela."
                )
            ).font(.caption)
            Picker(l("Sample duration", "Duração da amostra"), selection: $duration) {
                Text("3 s").tag(3)
                Text("1 min").tag(60)
                Text("5 min").tag(300)
            }.disabled(running)
            if running {
                Button(l("Cancel measurement", "Cancelar medição")) { measurement?.cancel() }
            } else {
                Button(l("Measure now", "Medir agora")) { measure() }
            }
            let labels = [
                "CPU", l("Memory footprint", "Uso de memória"), l("Daily query", "Consulta diária"),
                l("Tracker samples", "Amostras do monitor"), l("Battery", "Bateria"),
            ]
            ForEach(values.indices, id: \.self) { i in LabeledContent(labels[i], value: values[i]) }
        }.onDisappear { measurement?.cancel() }
    }
}

struct StorageDiagnostics: View {
    @ObservedObject var model: Monitor
    @State private var applied = RetentionPolicy()
    @State private var draft = RetentionPolicy()
    @State private var confirm = false
    private struct Request: Equatable {
        let policy: RetentionPolicy
        let date: Date
        let changing: Bool
    }
    @State private var now: Date = .now
    @State private var current: StorageReading?
    @State private var history: [StorageReading] = []
    @State private var effect: RetentionPreview?
    @State private var loaded: RetentionPolicy?
    @State private var errorText = ""
    private func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
    private func description(_ days: Int) -> String {
        days == 0 ? l("Forever", "Sempre") : "\(days) " + l("days", "dias")
    }
    private func result(_ impact: RetentionPreview.Impact) -> String {
        let a = "\(impact.removed) " + l("removed", "removidos")
        let b = "\(impact.clipped) " + l("shortened", "encurtados")
        return [a, b, impact.seconds.elapsed].joined(separator: " · ")
    }
    @ViewBuilder private var trend: some View {
        if let current {
            LabeledContent(l("Database", "Banco de dados"), value: size(current.allocated))
            LabeledContent(l("Reusable space", "Espaço reutilizável"), value: size(current.reusable))
            if let first = history.first, first.date < current.date,
                !Calendar.current.isDate(first.date, inSameDayAs: current.date)
            {
                let change = current.occupied - first.occupied
                let delta = (change > 0 ? "+" : "") + size(change)
                LabeledContent(l("Used space since ", "Uso desde ") + studioDate(first.date), value: delta)
                DisclosureGroup(l("Recent readings", "Medições recentes")) {
                    ForEach(history.reversed(), id: \.date) { row in
                        LabeledContent(studioDate(row.date), value: size(row.occupied))
                    }
                }
            }
            hint(
                l(
                    "Up to 30 daily readings, taken when this page opens. Cleanup can free SQLite pages without shrinking the file.",
                    "Até 30 medições diárias, ao abrir esta tela. A limpeza pode liberar espaço dentro do SQLite sem reduzir o arquivo."
                ))
        }
    }

    @ViewBuilder private var preview: some View {
        if loaded == draft {
            if let effect {
                LabeledContent(l("App intervals", "Intervalos de apps"), value: result(effect.sessions))
                if let tasks = effect.tasks {
                    LabeledContent(l("Task entries", "Lançamentos"), value: result(tasks))
                    if let count = effect.other["reported"] {
                        LabeledContent(l("Reported team days", "Dias informados pela equipe"), value: String(count))
                    }
                } else {
                    LabeledContent(
                        l("Habit entries and rest days", "Registros e folgas"),
                        value: String(effect.habitDays + effect.restDays))
                    LabeledContent(l("Personal ratings", "Avaliações pessoais"), value: String(effect.reflections))
                    LabeledContent(
                        l("Journal entries, including capsules", "Registros do diário, incluindo cápsulas"),
                        value: String(effect.journalEntries))
                }
                ForEach(RetentionPolicy.Kind.available(model.mode), id: \.self) { kind in
                    if let count = effect.other[kind.rawValue], count > 0 {
                        LabeledContent(kind.title, value: "\(count)")
                    }
                }
                hint(l("Estimate as of ", "Estimativa em ") + displayDate(now))
            } else {
                hint(l("All history stays on this Mac.", "O histórico permanece neste Mac."))
            }
        } else if errorText.isEmpty {
            ProgressView().controlSize(.small)
        }
        if !errorText.isEmpty { Text(errorText).foregroundStyle(Color.rose) }
    }
    var body: some View {
        Section(l("Storage and retention", "Armazenamento e retenção")) {
            trend
            LabeledContent(l("Current default", "Padrão atual"), value: description(applied.base))
            RetentionOptions(model: model, draft: $draft)
            if draft != applied {
                Button(l("Discard changes", "Descartar alterações")) { draft = applied }
            }
            preview
            HStack {
                Button(l("Refresh", "Atualizar")) { now = .now }
                Spacer()
                Button(l("Apply retention…", "Aplicar retenção…")) { confirm = true }
                    .disabled(
                        loaded != draft || draft == applied || model.changingHistory || !model.unlocked
                            || model.preview
                    )
                    .confirmationDialog(
                        l(
                            "Use these limits during daily cleanup? Deleted records cannot be recovered without a backup.",
                            "Usar estes prazos na limpeza diária? Registros apagados só podem ser recuperados com backup."
                        ), isPresented: $confirm, titleVisibility: .visible
                    ) {
                        Button(l("Apply", "Aplicar"), role: .destructive) {
                            guard loaded == draft, !model.changingHistory, model.unlocked else { return }
                            model.retentionPolicy = draft
                            applied = model.retentionPolicy
                        }
                    }
            }
            hint(
                l(
                    "Preview does not delete records. Applying the policy changes the next automatic cleanup.",
                    "A simulação não apaga registros. Aplicar muda a próxima limpeza automática."))
        }
        .onAppear {
            applied = model.retentionPolicy
            draft = applied
            #if DEBUG
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_RETAIN"] == "1" {
                    draft.base = 30
                    draft.categories["Development"] = 90
                    draft.periods["journal"] = 0
                }
            #endif
        }
        .task(id: Request(policy: draft, date: now, changing: model.changingHistory)) { await load() }
    }
    private func load() async {
        loaded = nil
        guard model.unlocked, !model.changingHistory else { return }
        let db = model.store
        let selected = draft
        let date = now
        errorText = ""
        let job = Task.detached(priority: .utility) {
            try db.sampleStorage(at: date)
            let today = try db.storageReading(at: date)
            let readings = try db.storageTrend()
            var estimate: RetentionPreview?
            if selected.active { estimate = try db.retention(selected, at: date) }
            return (today, readings, estimate)
        }
        do {
            let values = try await withTaskCancellationHandler {
                try await job.value
            } onCancel: {
                job.cancel()
            }
            guard !Task.isCancelled, model.unlocked else { return }
            (current, history, effect) = values
            loaded = selected
        } catch { if !Task.isCancelled { errorText = error.localizedDescription } }
    }
}

extension RetentionPolicy.Kind {
    var title: String {
        switch self {
        case .sessions: l("App intervals", "Intervalos de apps")
        case .domains: l("Web domains", "Domínios web")
        case .context: l("Activity context", "Contexto de atividade")
        case .purpose: l("Purpose labels", "Rótulos de finalidade")
        case .tasks: l("Tasks and team totals", "Tarefas e totais da equipe")
        case .journal: l("Journal & capsules", "Diário e cápsulas")
        case .habits: l("Habit entries", "Registros de hábitos")
        case .ratings: l("Ratings & feedback", "Avaliações e feedback")
        case .versions: l("App version changes", "Mudanças de versão")
        case .recap: l("Weekly recap", "Resumo semanal")
        case .access: l("Access log", "Registro de acessos")
        }
    }
}
private struct RetentionOptions: View {
    @ObservedObject var model: Monitor
    @Binding var draft: RetentionPolicy
    @State private var query = ""
    @State private var expanded = false
    @State private var details = false
    private func labels(_ value: Int) -> String {
        value == 0 ? l("Forever", "Sempre") : "\(value)" + l(" days", " dias")
    }
    private var options: [Int] { [0, 7, 14, 30, 60, 90, 180, 365, 730, 1825] }
    private func rule(
        _ name: String, _ key: String, _ group: WritableKeyPath<RetentionPolicy, [String: Int]>,
        fallback: String? = nil
    ) -> some View {
        let selection = Binding<Int>(
            get: { draft[keyPath: group][key] ?? -1 },
            set: { value in
                draft[keyPath: group][key] = value < 0 ? nil : value
            })
        return Picker(selection: selection) {
            Text(fallback ?? l("Inherit", "Herdar")).tag(-1)
            ForEach(options, id: \.self) { value in Text(labels(value)).tag(value) }
        } label: {
            Text(name).lineLimit(1).help(name)
        }
    }
    private var results: [AppInfo] {
        guard !query.isEmpty else { return [] }
        return model.apps.values.filter {
            draft.apps[$0.id] == nil
                && ($0.name.localizedCaseInsensitiveContains(query)
                    || $0.id.localizedCaseInsensitiveContains(query))
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    @ViewBuilder private var exceptions: some View {
        hint(
            l(
                "App rules override category rules. Current categories apply to past visits. Select Inherit to remove an exception.",
                "A regra do app prevalece sobre a categoria. A categoria atual vale para visitas antigas. Selecione Herdar para remover uma exceção."
            ))
        let categories = Set(model.apps.values.map(\.category)).subtracting(draft.categories.keys)
        Menu {
            ForEach(categories.sorted(), id: \.self) { key in
                Button(categoryName(key)) { draft.categories[key] = draft.days(.sessions) }
            }
        } label: {
            Label(l("Add category", "Adicionar categoria"), systemImage: "plus").foregroundStyle(Color.sea)
        }.menuStyle(.borderlessButton).fixedSize().disabled(categories.isEmpty)
        ForEach(draft.categories.keys.sorted(), id: \.self) { key in
            rule(categoryName(key), key, \.categories)
        }
        TextField(l("Find an app", "Buscar app"), text: $query)
        ForEach(results.prefix(5)) { app in
            Button {
                draft.apps[app.id] = draft.duration(for: app)
                query = ""
            } label: {
                Label(app.name + " · " + app.id, systemImage: "plus")
            }
        }
        ForEach(draft.apps.keys.sorted(), id: \.self) { id in
            rule((model.apps[id]?.name ?? id) + " · " + id, id, \.apps)
        }
    }
    var body: some View {
        Picker(l("Preview default", "Simular padrão"), selection: $draft.base) {
            ForEach(options, id: \.self) { count in Text(labels(count)).tag(count) }
        }
        DisclosureGroup(
            l("By record type", "Por tipo de registro") + " · \(draft.periods.count)", isExpanded: $details
        ) {
            ForEach(RetentionPolicy.Kind.available(model.mode), id: \.self) { kind in
                let field = [RetentionPolicy.Kind.context, .domains, .purpose].contains(kind)
                rule(
                    kind.title, kind.rawValue, \.periods,
                    fallback: field ? l("With interval", "Com intervalo") : nil)
            }
            hint(
                l(
                    "Fields disappear with the interval. Shorter limits remove fields from completed intervals. Journal cleanup uses the start date even for unopened capsules.",
                    "Campos somem com o intervalo. Prazos menores limpam campos de intervalos concluídos. O diário usa a data inicial, inclusive para cápsulas fechadas."
                ))
        }
        DisclosureGroup(
            l("By app or category", "Por app ou categoria") + " · \(draft.apps.count + draft.categories.count)",
            isExpanded: $expanded
        ) {
            exceptions
        }
        .onAppear {
            #if DEBUG
                expanded = model.preview && ProcessInfo.processInfo.environment["CHRONA_RETAIN"] == "1"
            #endif
        }
    }
}
