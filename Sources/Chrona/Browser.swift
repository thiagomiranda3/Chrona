import ChronaCore
import SwiftUI

extension Monitor {
    func resetBrowserTimer() {
        defaults.set(false, forKey: "timerBridge")
        defaults.removeObject(forKey: "timerPairing")
        defaults.removeObject(forKey: "timerLast")
        browserTimer = nil
    }
    func browserCommand(_ packet: String, front: String, now: Date) {
        guard professional, canRegister, !hub.locked, !changingHistory, !needsAuth || unlocked,
            defaults.bool(forKey: "timerBridge"), let key = defaults.string(forKey: "timerPairing"),
            let signal = try? BrowserTimerSignal.read(
                packet, key: key, now: now, after: defaults.double(forKey: "timerLast"), front: front)
        else { return }
        defaults.set(signal.timestamp, forKey: "timerLast")
        switch signal.action {
        case .start:
            guard workTimer == nil, signal.project.isEmpty || projects.contains(where: { $0.id == signal.project })
            else { return }
            beginWork(signal.title, project: signal.project, at: now)
            guard let timer = workTimer else { return }
            browserTimer = (timer.id, front)
        case .stop:
            guard let started = browserTimer, started.app == front, workTimer?.id == started.id else { return }
            saveTimer(at: now)
        }
        logUse(.timerBridge)
    }
    func receiveDomain(_ packet: String) {
        if packet.hasPrefix("timer.") {
            guard !preview, let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return }
            browserCommand(packet, front: front, now: Date())
            return
        }
        guard !preview, pausedUntil == nil, defaults.bool(forKey: "domainBridge"),
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, front == contextApp,
            let key = defaults.string(forKey: "domainPairing"),
            let item = try? DomainSignal.read(packet, key: key, now: Date(), after: lastPacket, front: front)
        else { return }
        logUse(.domainBridge, frequent: true)
        lastPacket = item.timestamp
        browserSignal = item
        sample()
    }
}
struct BrowserSetup: View {
    @ObservedObject var model: Monitor
    @AppStorage("domainBridge") private var enabled = false
    @AppStorage("domainPairing") private var pairing = ""
    @AppStorage("excludedHosts") var exclusions = ""
    @State private var reveal = false
    var body: some View {
        Section(model.professional ? l("Browser extensions","Extensões de navegador") : "Safari · Firefox") {
            if model.professional { BrowserTimerSetup(model: model) }
            Toggle(l("Accept domains from Chrona Domains", "Receber domínios pelo Chrona Domains"), isOn: $enabled)
                .disabled(model.preview)
                .onChange(of: enabled) {
                    pairing = enabled ? DomainSignal.newKey() : ""
                    reveal = false
                    model.invalidateContext()
                    model.sample()
                }
            if enabled {
                Text(
                    l(
                        "Paste this local key in the extension on this Mac. Disabling this integration revokes the key. Private and unknown windows are skipped.",
                        "Insira esta chave local na extensão deste Mac. Desativar revoga a chave. Janelas privadas e desconhecidas são ignoradas."
                    )
                ).font(.caption)
                Button(reveal ? l("Hide key", "Ocultar chave") : l("Show pairing key", "Mostrar chave")) {
                    reveal.toggle()
                }
                if reveal { Text(pairing).textSelection(.enabled).font(.system(.caption, design: .monospaced)) }
                TextField(l("Excluded domains (all browsers)", "Domínios excluídos (todos)"), text: $exclusions)
                    .onChange(of: exclusions) {
                        model.invalidateContext()
                        model.sample()
                    }
                Link(
                    l("Install the extension", "Instalar extensão"),
                    destination: URL(
                        string: "https://github.com/thiagomiranda3/Chrona/blob/main/docs/BROWSERS.md")!)
            }
        }
    }
}

private struct BrowserTimerSetup: View {
    @ObservedObject var model: Monitor
    @AppStorage("timerBridge") private var enabled = false
    @AppStorage("timerPairing") private var pairing = ""
    @State private var reveal = false
    var body: some View {
        Toggle(
            l("Control the work timer from the browser", "Controlar cronômetro de trabalho pelo navegador"),
            isOn: $enabled
        )
        .disabled(model.preview)
        .onChange(of: enabled) {
            reveal = false
            if enabled { pairing = DomainSignal.newKey() } else { model.resetBrowserTimer() }
        }
        if enabled {
            Text(
                l(
                    "Use a separate timer key. Safari, Firefox, Chrome, Brave or Edge can start a non-billable task and stop its own timer. No domain access needed. Disabling keeps the current timer in Chrona.",
                    "Use uma chave separada para o cronômetro. Safari, Firefox, Chrome, Brave ou Edge podem iniciar uma tarefa não faturável e parar o próprio cronômetro. Domínios são opcionais. Ao desativar, a tarefa atual continua no Chrona."
                )
            ).font(.caption)
            Button(
                reveal
                    ? l("Hide timer key", "Ocultar chave do cronômetro")
                    : l("Show timer key", "Mostrar chave do cronômetro")
            ) { reveal.toggle() }
            if reveal { Text(pairing).textSelection(.enabled).font(.system(.caption, design: .monospaced)) }
            Link(l("Set up the timer extension", "Configurar extensão do cronômetro"),
                destination: URL(string: "https://github.com/thiagomiranda3/Chrona/blob/main/docs/BROWSERS.md#professional-timer")!)
        }
    }
}
