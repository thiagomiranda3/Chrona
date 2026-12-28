import ChronaCore
import SwiftUI

extension Monitor {
    func receiveDomain(_ packet: String) {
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
        Section("Safari · Firefox") {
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
