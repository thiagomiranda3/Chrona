import ChronaCore
import SwiftUI

extension BoardStyle.Theme {
    var title: String {
        switch self {
        case .automatic: l("Default", "Padrão")
        case .tide: l("Tide", "Maré")
        case .orchid: l("Orchid", "Orquídea")
        case .amber: l("Amber", "Âmbar")
        case .forest: l("Forest", "Floresta")
        case .sky: l("Sky", "Céu")
        case .slate: l("Slate", "Ardósia")
        }
    }
}
extension BoardStyle.Measure {
    var title: String {
        switch self {
        case .activity: l("Activity", "Atividade")
        case .focus: l("Focus time", "Tempo de foco")
        case .short: l("Visits under 1 min", "Visitas abaixo de 1 min")
        }
    }
}

struct StyleLibrary: View {
    @AppStorage("boardStyle") private var stored = Data()
    @AppStorage("boardMenuSymbol") private var menu = ""
    @AppStorage("chronaSymbol", store: .standard) private var brand = ""
    private var style: BoardStyle { BoardStyle.read(stored) }
    private func option<T>(_ key: WritableKeyPath<BoardStyle, T>) -> Binding<T> {
        Binding(
            get: { style[keyPath: key] },
            set: { next in
                var draft = style
                draft[keyPath: key] = next
                if draft.start == draft.end { draft.end = (draft.start + 1) % 24 }
                stored = draft.encoded()
            })
    }
    private func tile(_ theme: BoardStyle.Theme) -> some View {
        let tint = boardColor(theme.accent ?? -1, .sea)
        let base: Color = theme.dark == true ? Color(hex: 0x181c24) : .white
        return Button {
            option(\.theme).wrappedValue = theme
        } label: {
            VStack(spacing: 7) {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach([17, 28, 21, 34, 23], id: \.self) { h in
                        RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 7, height: CGFloat(h))
                    }
                }.frame(width: 79, height: 57).background(base, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10).stroke(
                            style.theme == theme ? Color.sea : Color.rule, lineWidth: style.theme == theme ? 2 : 1)
                    )
                Text(theme.title).font(.callout)
            }
        }.buttonStyle(.plain).accessibilityAddTraits(style.theme == theme ? .isSelected : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) { ForEach(BoardStyle.Theme.allCases, id: \.self) { tile($0) } }
            Toggle(
                l("Schedule a second dashboard theme", "Agendar um segundo tema para o painel"),
                isOn: option(\.scheduled))
            if style.scheduled {
                HStack {
                    Stepper(
                        style.theme.title + String(format: " · %02d:00", style.start), value: option(\.start),
                        in: 0...23)
                    Spacer()
                    Picker(l("Second", "Segundo"), selection: option(\.second)) {
                        ForEach(BoardStyle.Theme.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.frame(width: 195)
                    Stepper(String(format: "%02d:00", style.end), value: option(\.end), in: 0...23)
                }
            }
            Divider()
            Picker(l("Chart", "Gráfico"), selection: option(\.plot)) {
                Text(l("Gradient", "Gradiente")).tag(BoardStyle.Plot.gradient)
                Text(l("Solid", "Sólido")).tag(BoardStyle.Plot.solid)
                Text(l("Line", "Linha")).tag(BoardStyle.Plot.line)
            }.pickerStyle(.segmented)
            Picker(l("Measure", "Medida"), selection: option(\.measure)) {
                ForEach(BoardStyle.Measure.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Divider()
            iconBar(l("App icon", "Ícone do app"), symbol: $brand)
            iconBar(l("Menu bar", "Barra de menus"), symbol: $menu)
            hint(
                l(
                    "The app icon changes inside Chrona and for the running process. The signed app in Finder stays unchanged.",
                    "O ícone muda dentro do Chrona e no processo em execução. O app assinado no Finder mantém o original."
                ))
        }.onChange(of: brand) { _, _ in ChronaSymbols.apply() }
    }
    private func iconBar(_ title: String, symbol: Binding<String>) -> some View {
        HStack(spacing: 12) {
            Text(title).frame(width: 134, alignment: .leading)
            ForEach(ChronaSymbols.choices, id: \.self) { icon in
                Button {
                    symbol.wrappedValue = icon
                } label: {
                    Image(systemName: icon.isEmpty ? "arrow.counterclockwise" : icon)
                        .font(.system(size: 17)).frame(width: 38, height: 32)
                        .background(
                            symbol.wrappedValue == icon ? Color.sea.opacity(0.24) : Color.control,
                            in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).accessibilityLabel(icon.isEmpty ? l("Default", "Padrão") : icon)
                    .accessibilityAddTraits(symbol.wrappedValue == icon ? .isSelected : [])
            }
        }
    }
}

@MainActor enum ChronaSymbols {
    static let choices = ["", "clock", "hourglass", "timer", "leaf", "moon.stars", "chart.bar", "scope"]
    static func apply() {
        let symbol = UserDefaults.standard.string(forKey: "chronaSymbol") ?? ""
        guard !symbol.isEmpty, choices.contains(symbol) else {
            NSApp.applicationIconImage = nil
            return
        }
        let drawing = ZStack {
            RoundedRectangle(cornerRadius: 96).fill(Color(hex: 0x11392f).gradient)
            Image(systemName: symbol).font(.system(size: 232, weight: .medium)).foregroundStyle(
                Color(hex: 0x67ead4))
        }.frame(width: 420, height: 420).padding(46)
        let renderer = ImageRenderer(content: drawing)
        renderer.scale = 2
        NSApp.applicationIconImage = renderer.nsImage
    }
}

private struct VisualProfile: Codable {
    var layout: LayoutFile
    var round: Int
    var rest: Int
    var symbol: String
}

struct PersonalProfiles: View {
    @Binding var sections: String
    @AppStorage("boardCanvas") private var canvas = Data()
    @AppStorage("boardTint") private var accent = -1
    @AppStorage("stack") private var stacked = true
    @AppStorage("boardCompact") private var compact = false
    @AppStorage("chartExtraHeight") private var extra = 0.0
    @AppStorage("breakdownExtraRows") private var rows = 0
    @AppStorage("boardStyle") private var visual = Data()
    @AppStorage("boardMenuSymbol") private var menu = ""
    @AppStorage("roundLength") private var minutes = 25
    @AppStorage("restLength") private var rest = 5
    @AppStorage("visualProfiles") private var storage = Data()
    @State private var note = ""
    @State private var pending: Kind?
    private enum Kind: String, CaseIterable, Identifiable {
        case study, work, leisure, travel
        var id: Self { self }
        var title: String {
            switch self {
            case .study: l("Study", "Estudo")
            case .work: l("Work", "Trabalho")
            case .leisure: l("Leisure", "Lazer")
            case .travel: l("Travel", "Viagem")
            }
        }
        var icon: String {
            switch self {
            case .study: "book"
            case .work: "briefcase"
            case .leisure: "leaf"
            case .travel: "airplane"
            }
        }
        var initial: VisualProfile {
            var style = BoardStyle()
            let time: Int
            let sections: [String]
            switch self {
            case .study:
                time = 25
                style.theme = .forest
                style.measure = .focus
                sections = ["timer", "activity", "sessions", "breakdown"]
            case .work:
                time = 50
                style.theme = .sky
                sections = ["activity", "comparison", "breakdown", "timer"]
            case .leisure:
                time = 20
                style.theme = .orchid
                style.plot = .line
                sections = ["breakdown", "activity", "rhythm"]
            case .travel:
                time = 15
                style.theme = .amber
                style.plot = .solid
                sections = ["rhythm", "activity", "breakdown"]
            }
            let layout = LayoutFile(
                canvas: DashboardCanvas(), sections: sections, compact: self == .travel,
                accent: -1, extra: 0, rows: 0, stacked: true, style: style)
            return VisualProfile(
                layout: layout, round: time, rest: self == .work ? 10 : 5, symbol: self == .leisure ? "leaf" : "")
        }
    }
    private var profiles: [String: VisualProfile] {
        (try? JSONDecoder().decode([String: VisualProfile].self, from: storage)) ?? [:]
    }
    private var current: VisualProfile {
        let layout = LayoutFile(
            canvas: .read(canvas), sections: OverviewSection.visible(sections).map(\.rawValue),
            compact: compact, accent: accent, extra: extra, rows: rows, stacked: stacked, style: .read(visual))
        return VisualProfile(layout: layout, round: minutes, rest: rest, symbol: menu)
    }
    private func apply(_ value: VisualProfile) {
        let item = value.layout
        guard (try? item.export()) != nil, ChronaSymbols.choices.contains(value.symbol),
            (1...180).contains(value.round), (1...60).contains(value.rest)
        else { return }
        sections = item.sections.joined(separator: ",")
        canvas = item.canvas.encoded()
        stacked = item.stacked
        compact = item.compact
        rows = item.rows
        extra = item.extra
        accent = item.accent
        visual = (item.style ?? BoardStyle()).encoded()
        minutes = value.round
        rest = value.rest
        menu = value.symbol
    }
    private func update(_ key: String, _ profile: VisualProfile?) {
        var next = profiles
        next[key] = profile
        if let data = try? JSONEncoder().encode(next) { storage = data }
    }
    private func row(_ kind: Kind) -> some View {
        let item = profiles[kind.rawValue] ?? kind.initial
        return HStack(spacing: 12) {
            Image(systemName: kind.icon).font(.title2).foregroundStyle(Color.sea).frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(kind.title).font(.headline)
                let title = item.layout.style?.theme.title ?? ""
                Text(title + " · \(item.round) + \(item.rest) min").font(.caption).foregroundStyle(Color.quiet)
            }
            Spacer()
            Button(l("Apply", "Aplicar")) {
                update("previous", current)
                apply(item)
                note = l("Applied", "Aplicado") + " · " + kind.title
            }
            Button(l("Save current", "Salvar atual")) { pending = kind }
            Button {
                update(kind.rawValue, nil)
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .disabled(profiles[kind.rawValue] == nil)
            .help(l("Reset this profile", "Restaurar este perfil"))
        }.padding(12).surface()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            hint(
                l(
                    "Personal profiles change the dashboard, menu icon and future focus and break lengths. Your history, active timer, rules and Professional workspace are unchanged.",
                    "Perfis pessoais mudam o painel, o ícone do menu e a duração dos próximos focos e pausas. Mantêm histórico, timer em curso, regras e modo Profissional."
                ))
            ForEach(Kind.allCases) { row($0) }
            HStack {
                if let previous = profiles["previous"] {
                    Button(l("Undo switch", "Desfazer troca")) {
                        apply(previous)
                        update("previous", nil)
                        note = ""
                    }
                }
                if !note.isEmpty { hint(note) }
            }
        }.confirmationDialog(
            l("Replace this profile with the current settings?", "Substituir o perfil pelos ajustes atuais?"),
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending
        ) { kind in
            Button(l("Save", "Salvar") + " · " + kind.title) {
                update(kind.rawValue, current)
                note = kind.title + l(" saved", " salvo")
            }
        }
    }
}
