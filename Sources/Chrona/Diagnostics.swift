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
    @AppStorage("retention") private var retention = 0
    @State private var days = 0
    @State private var now: Date = .now
    @State private var current: StorageReading?
    @State private var history: [StorageReading] = []
    @State private var effect: RetentionPreview?
    @State private var loadedDays: Int?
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
        if loadedDays == days {
            if let effect {
                LabeledContent(l("App intervals", "Intervalos de apps"), value: result(effect.sessions))
                if let tasks = effect.tasks {
                    LabeledContent(l("Task entries", "Lançamentos"), value: result(tasks))
                } else {
                    LabeledContent(
                        l("Habit entries and rest days", "Registros e folgas"),
                        value: String(effect.habitDays + effect.restDays))
                    LabeledContent(l("Personal ratings", "Avaliações pessoais"), value: String(effect.reflections))
                    LabeledContent(
                        l("Journal entries, including capsules", "Registros do diário, incluindo cápsulas"),
                        value: String(effect.journalEntries))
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
            LabeledContent(l("Current retention", "Retenção atual"), value: description(retention))
            Picker(l("Preview retention", "Simular retenção"), selection: $days) {
                ForEach([0, 30, 90, 180, 365], id: \.self) { count in Text(description(count)).tag(count) }
            }
            preview
            HStack {
                Button(l("Refresh", "Atualizar")) { now = .now }
                Spacer()
                Button(l("Apply retention", "Aplicar retenção")) { retention = days }
                    .disabled(loadedDays != days || days == retention || model.changingHistory || !model.unlocked)
            }
            hint(
                l(
                    "Preview does not delete records. Applying the policy changes the next automatic cleanup.",
                    "A simulação não apaga registros. Aplicar muda a próxima limpeza automática."))
        }
        .onAppear { days = retention }
        .task(id: "\(days)-\(now)-\(model.changingHistory)") { await load() }
    }
    private func load() async {
        loadedDays = nil
        guard model.unlocked, !model.changingHistory else { return }
        let db = model.store
        let selected = days
        let date = now
        errorText = ""
        let job = Task.detached(priority: .utility) {
            try db.sampleStorage(at: date)
            let today = try db.storageReading(at: date)
            let readings = try db.storageTrend()
            var estimate: RetentionPreview?
            if selected > 0, let cutoff = Calendar.current.date(byAdding: .day, value: -selected, to: date) {
                estimate = try db.previewRetention(before: cutoff)
            }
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
            loadedDays = selected
        } catch { if !Task.isCancelled { errorText = error.localizedDescription } }
    }
}
