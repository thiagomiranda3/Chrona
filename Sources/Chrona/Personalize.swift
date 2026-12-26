import ChronaCore
import SwiftUI

struct BoardPreset: Codable, Identifiable {
    var id: String, sections: String, extra: Double, rows: Int, accent: Int, compact: Bool
}
func boardColor(_ hex: Int, _ fallback: Color) -> Color {
    guard hex >= 0 else { return fallback }
    return Color(hex: hex)
}
struct BoardOptions: View {
    @Binding var sections: String
    @AppStorage("chartExtraHeight") var extra = 0.0
    @AppStorage("breakdownExtraRows") var rows = 0
    @AppStorage("boardTint") var accent = -1
    @AppStorage("boardCompact") var compact = false
    @AppStorage("boards") var stored = Data()
    @State private var name = ""
    var presets: [BoardPreset] { (try? JSONDecoder().decode([BoardPreset].self, from: stored)) ?? [] }
    var body: some View {
        HStack {
            Picker(l("Palette", "Paleta"), selection: $accent) {
                Text("Chrona").tag(-1)
                Text("Aqua").tag(0x247bd4)
                Text("Monterey").tag(0xa451d6)
                Text("Sonoma").tag(0x27965a)
                Text("Sequoia").tag(0xd4743a)
                if ![-1, 0x247bd4, 0xa451d6, 0x27965a, 0xd4743a].contains(accent) {
                    Text(l("Custom", "Própria")).tag(accent)
                }
            }
            ColorPicker(
                l("Accent", "Cor"),
                selection: Binding(
                    get: { boardColor(accent, .sea) },
                    set: { new in
                        if let c = NSColor(new).usingColorSpace(.sRGB) {
                            accent =
                                (Int(c.redComponent * 255) << 16) | (Int(c.greenComponent * 255) << 8)
                                | Int(c.blueComponent * 255)
                        }
                    }), supportsOpacity: false
            ).labelsHidden()
        }
        Toggle(l("Compact layout", "Layout compacto"), isOn: $compact)
        HStack {
            TextField(l("Layout name", "Nome do painel"), text: $name).textFieldStyle(.roundedBorder)
            Button(l("Save", "Salvar")) {
                let next =
                    presets.filter { $0.id != name } + [
                        BoardPreset(
                            id: name, sections: sections, extra: extra, rows: rows, accent: accent,
                            compact: compact)
                    ]
                if let encoded = try? JSONEncoder().encode(next) {
                    stored = encoded
                    name = ""
                }
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Menu {
                ForEach(presets) { preset in
                    Button(preset.id) {
                        sections = preset.sections
                        extra = preset.extra
                        rows = preset.rows
                        accent = preset.accent
                        compact = preset.compact
                        name = preset.id
                    }
                }
                Divider()
                Menu(l("Remove", "Excluir")) {
                    ForEach(presets) { preset in
                        Button(preset.id, role: .destructive) {
                            if let encoded = try? JSONEncoder().encode(presets.filter { $0.id != preset.id }) {
                                stored = encoded
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "square.stack")
            }.disabled(presets.isEmpty).fixedSize().help(l("Saved dashboards", "Painéis salvos"))
        }
    }
}
struct ReportDesigner: View {
    @ObservedObject var model: Monitor
    let data: Report
    let title: String
    let masked: Bool
    @State var heading = ""
    @State var includeApps = false
    @State var includeFocus = true
    @State var includeHours = true
    @State var includeCategories = false
    @State var count = 5
    @AppStorage("boardTint") var tint = -1
    var body: some View {
        panel(l("Build a share card", "Montar cartão para compartilhar")) {
            TextField(l("Optional heading", "Título opcional"), text: $heading).textFieldStyle(.roundedBorder)
            HStack {
                Toggle(Page.focus.title, isOn: $includeFocus)
                Toggle(l("Hours", "Horas"), isOn: $includeHours)
                Toggle("Apps", isOn: $includeApps)
                Toggle(Page.categories.title, isOn: $includeCategories).disabled(masked)
                Spacer()
                Stepper("\(count) " + l("rows", "linhas"), value: $count, in: 1...15)
            }
            card
            Button(l("Export 3× PNG", "Exportar PNG 3×")) { model.attempt { try saveCard(card, "Report") } }
        }
    }
    var card: some View {
        let hue = boardColor(tint, model.mode.color)
        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                Brand(size: 22)
                Text(heading.isEmpty ? "Chrona" : heading).font(.headline)
                Spacer()
                if !masked { Text(title) }
            }
            Text(data.total.elapsed).font(.system(size: 36, weight: .bold, design: .rounded))
            if includeFocus { studioValue(Page.focus.title, data.focusSeconds.elapsed, "scope", hue) }
            if includeHours {
                let maxValue = max(1, data.hourly.values.max() ?? 0)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(0..<24, id: \.self) { h in
                        VStack {
                            RoundedRectangle(cornerRadius: 4).fill(hue).frame(
                                height: 2 + 80 * data.hourly[h, default: 0] / maxValue)
                            Text(h % 3 == 0 ? String(h) : " ").font(.caption)
                        }.frame(maxWidth: .infinity)
                    }
                }
            }
            if includeApps {
                ForEach(Array(ranking(data.apps).prefix(count).enumerated()), id: \.offset) { i, row in
                    studioValue(
                        masked ? "App \(i+1)" : model.apps[row.key]?.name ?? row.key, row.value.elapsed,
                        "circle.fill", hue)
                }
            }
            if includeCategories && !masked {
                ForEach(ranking(data.categories).prefix(count), id: \.key) { row in
                    studioValue(categoryName(row.key), row.value.elapsed, "square.fill", shade(row.key))
                }
            }
        }.padding(24).background(hue.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
    }
}
