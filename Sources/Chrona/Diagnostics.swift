import ChronaCore
import SwiftUI

struct Diagnostics: View {
    @ObservedObject var model: Monitor
    @State private var running = false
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
        running = true
        let db = model.store
        let samples = model.samples
        Task {
            defer { running = false }
            do {
                let started = ProcessInfo.processInfo.systemUptime
                let ticks = clock()
                try await Task.sleep(for: .seconds(3))
                let elapsed = ProcessInfo.processInfo.systemUptime - started
                let cpu = 100 * Double(clock() - ticks) / Double(CLOCKS_PER_SEC) / elapsed
                let footprint = Self.footprint()
                let query = try await Task.detached(priority: .utility) {
                    let now = Date()
                    let interval = DateInterval(start: Calendar.current.startOfDay(for: now), end: now)
                    let begin = ProcessInfo.processInfo.systemUptime
                    _ = try db.comparison(in: interval)
                    return (ProcessInfo.processInfo.systemUptime - begin) * 1000
                }.value
                values = [
                    String(format: "%.2f%%", cpu),
                    ByteCountFormatter.string(fromByteCount: footprint, countStyle: .memory),
                    String(format: "%.2f ms", query), String(model.samples - samples),
                ]
            } catch { model.errorMessage = error.localizedDescription }
        }
    }
    var body: some View {
        Section(l("Local diagnostics", "Diagnóstico local")) {
            LabeledContent(
                l("Low power mode", "Modo de pouca energia"),
                value: ProcessInfo.processInfo.isLowPowerModeEnabled ? l("On", "Ativo") : l("Off", "Inativo"))
            Text(
                l(
                    "Three-second sample of this process with the window open. CPU is relative to one core. Results stay on this screen.",
                    "Amostra de três segundos deste processo com a janela aberta. CPU relativa a um núcleo. Os resultados ficam nesta tela."
                )
            ).font(.caption)
            Button(running ? l("Measuring…", "Medindo…") : l("Measure now", "Medir agora")) { measure() }.disabled(
                running)
            let labels = [
                "CPU", l("Memory footprint", "Uso de memória"), l("Daily query", "Consulta diária"),
                l("Tracker samples", "Amostras do monitor"),
            ]
            ForEach(values.indices, id: \.self) { i in LabeledContent(labels[i], value: values[i]) }
        }
    }
}
