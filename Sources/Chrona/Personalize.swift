import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

struct BoardPreset: Codable, Identifiable {
    var id: String, sections: String, extra: Double, rows: Int, accent: Int, compact: Bool
    var canvas: Data?
    var stacked: Bool?
    var style: Data?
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
    @AppStorage("boardCanvas") var canvas = Data()
    @AppStorage("boardStyle") var style = Data()
    @AppStorage("stack") var stacked = true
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
                            compact: compact, canvas: canvas, stacked: stacked, style: style)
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
                        canvas = preset.canvas ?? Data()
                        stacked = preset.stacked ?? true
                        style = preset.style ?? Data()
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
    @State private var pending: CardTemplate?
    @State var heading = ""
    @State var includeApps = false
    @State var includeFocus = true
    @State var includeHours = true
    @State var includeCategories = false
    @State var count = 5
    @AppStorage("boardTint") var tint = -1
    var body: some View {
        panel(l("Build a share card", "Montar cartão para compartilhar")) {
            HStack {
                TextField(l("Optional heading", "Título opcional"), text: $heading)
                    .accessibilityLabel(l("Report heading", "Título do relatório")).textFieldStyle(.roundedBorder)
                Menu(l("Templates", "Modelos")) {
                    ForEach(CommunityBoard.allCases, id: \.self) { item in
                        Button(item.title) { pending = item.card }
                    }
                    Divider()
                    Button(l("Import template…", "Importar modelo…")) { readCard() }
                    Button(l("Export template…", "Exportar modelo…")) { writeCard() }
                }.fixedSize()
            }
            if let pending {
                HStack {
                    Text(description(pending)).font(.caption)
                    Spacer()
                    Button(l("Cancel", "Cancelar")) { self.pending = nil }
                    Button(l("Apply", "Aplicar")) { apply(pending) }
                }
            }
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
    private func description(_ file: CardTemplate) -> String {
        var labels = [l("Total", "Total")]
        if file.focus { labels.append(Page.focus.title) }
        if file.hours { labels.append(l("Hours", "Horas")) }
        if file.apps {
            labels.append(masked ? l("Anonymous apps", "Apps anônimos") : l("App names", "Nomes dos apps"))
        }
        if file.categories && !masked { labels.append(Page.categories.title) }
        if file.apps || file.categories { labels.append(String(file.rows) + l(" rows", " linhas")) }
        return labels.joined(separator: " · ")
    }
    private func apply(_ file: CardTemplate) {
        includeFocus = file.focus
        includeHours = file.hours
        includeApps = file.apps
        includeCategories = file.categories && !masked
        count = file.rows
        pending = nil
    }
    private func readCard() {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.json]
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        model.attempt {
            let reader = try FileHandle(forReadingFrom: url)
            defer { try? reader.close() }
            pending = try CardTemplate.read(reader.read(upToCount: 1025) ?? Data())
        }
    }
    private func writeCard() {
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [.json]
        dialog.nameFieldStringValue = "Chrona-card.json"
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        model.attempt {
            let template = CardTemplate(
                focus: includeFocus, hours: includeHours, apps: includeApps,
                categories: includeCategories && !masked, rows: count)
            try template.export().write(to: url, options: .atomic)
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

extension Page {
    static func pins(work: Bool) -> [Page] {
        let shared: [Page] = [.daily, .timeline, .applications, .categories, .focus, .settings]
        return shared + (work ? [.tasks, .timesheet, .planning, .projects] : [.routine, .memories, .discover])
    }
}

struct MenuOptions: View {
    @ObservedObject var model: Monitor
    @Environment(\.dismiss) private var dismiss
    @AppStorage("quickTotal") private var total = true
    @AppStorage("quickFocus") private var focus = true
    @AppStorage("quickChart") private var chart = true
    @AppStorage("quickActive") private var active = true
    @AppStorage("quickClock") private var clock = true
    @AppStorage("quickWork") private var work = true
    @AppStorage("quickProjects") private var projects = true
    @AppStorage("quickRows") private var rows = 5
    @AppStorage("quickPins") private var pins = ""
    @AppStorage("floatStyle") private var style = 0
    @AppStorage("floatLabel") private var label = true
    @AppStorage("floatMetric") private var metric = 0
    private var selected: [String] { pins.split(separator: ",").map(String.init) }
    private func binding(_ page: Page) -> Binding<Bool> {
        Binding(
            get: { selected.contains(page.rawValue) },
            set: { on in
                var next = selected.filter { $0 != page.rawValue }
                if on && next.count < 3 { next.append(page.rawValue) }
                pins = next.joined(separator: ",")
            })
    }
    private var metrics: some View {
        Section(l("Menu details", "Detalhes do menu")) {
            Toggle(l("Total today", "Total de hoje"), isOn: $total)
            Toggle(l("Focus time", "Tempo de foco"), isOn: $focus)
            Toggle(l("Activity chart", "Gráfico de atividade"), isOn: $chart)
            Toggle(l("Current session", "Sessão atual"), isOn: $active)
            Toggle(l("Focus controls", "Controles de foco"), isOn: $clock)
            Stepper(l("Top apps", "Apps mais usados") + " · \(rows)", value: $rows, in: 0...5)
            if model.professional {
                Toggle(l("Task timer", "Cronômetro de tarefa"), isOn: $work)
                Toggle(l("Project picker", "Seletor de projeto"), isOn: $projects)
            }
        }
    }
    private var shortcuts: some View {
        Section(l("Pin up to three shortcuts", "Fixe até três atalhos")) {
            LazyVGrid(
                columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                alignment: .leading, spacing: 12
            ) {
                ForEach(Page.pins(work: model.professional)) { page in
                    Toggle(page.title, isOn: binding(page)).toggleStyle(.checkbox)
                        .disabled(!selected.contains(page.rawValue) && selected.count >= 3)
                }
            }.padding(.vertical, 6)
        }
    }
    private var floating: some View {
        Section(l("Floating panel", "Painel flutuante")) {
            Picker(l("Layout", "Disposição"), selection: $style) {
                Text(l("Compact", "Compacto")).tag(0)
                Text(l("Wide", "Largo")).tag(1)
                Text(l("Two rows", "Duas linhas")).tag(2)
            }
            Picker(l("Timer", "Tempo"), selection: $metric) {
                Text(l("Session", "Sessão")).tag(0)
                Text(l("Total today", "Total de hoje")).tag(1)
                Text(l("Focus today", "Foco hoje")).tag(2)
                if model.professional { Text(l("Task", "Tarefa")).tag(3) }
            }
            Toggle(l("Show active app", "Mostrar app ativo"), isOn: $label)
            Button(l("Show floating panel", "Mostrar painel flutuante")) { model.float() }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(l("Menu and floating panel", "Menu e painel flutuante") + " · " + model.mode.title).font(
                .title2.bold())
            Form {
                metrics
                shortcuts
                floating
            }.formStyle(.grouped)
            HStack {
                Button(l("Restore defaults", "Restaurar padrões")) {
                    total = true
                    focus = true
                    chart = true
                    active = true
                    clock = true
                    work = true
                    projects = true
                    rows = 5
                    pins = ""
                    style = 0
                    label = true
                    metric = 0
                }
                Spacer()
                Button(l("Done", "Concluir")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 500, height: 570).background(Color.page)
            .onChange(of: style) { model.resizeFloating(style) }
            .onChange(of: metric) { model.refreshToday() }
    }
}
