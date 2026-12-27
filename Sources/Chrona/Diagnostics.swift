import ChronaCore
import IOKit.ps
import SwiftUI

struct Diagnostics: View {
    @ObservedObject var model: Monitor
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
