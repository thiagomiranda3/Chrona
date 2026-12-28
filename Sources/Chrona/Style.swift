import ChronaCore
import SwiftUI

extension Color {
    init(hex: Int) {
        self.init(
            .sRGB, red: Double(hex >> 16 & 255) / 255,
            green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: 1)
    }
    static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let v = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                return NSColor(
                    srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                    blue: CGFloat(v & 255) / 255, alpha: 1)
            })
    }
    static let page = adaptive(0xf4f6fa, 0x101318)
    static let rail = adaptive(0xeceff4, 0x171b21)
    static let surface = adaptive(0xffffff, 0x1c2028)
    static let control = adaptive(0xe7ebf1, 0x292e38)
    static let ink = adaptive(0x18202e, 0xf1f5fb)
    static let quiet = adaptive(0x586578, 0xa8b1c1)
    static let faint = adaptive(0x657287, 0x929eaf)
    static let rule = adaptive(0xdfe4eb, 0x303640)
    static let sea = adaptive(0x00786b, 0x54e0c2)
    static let wave = adaptive(0x0aa58d, 0x43d6b6)
    static let lilac = adaptive(0x7753d6, 0xab93fa)
    static let sky = adaptive(0x397ccd, 0x73abfa)
    static let apricot = adaptive(0xc2761d, 0xffb665)
    static let rose = adaptive(0xd35c70, 0xf4889c)
}
let palette: [Color] = [.wave, .sky, .lilac, .apricot, .rose, .cyan, .pink, .indigo, .orange, .green]
func shade(_ category: String) -> Color {
    switch category {
    case "Development": .wave
    case "Browsing": .sky
    case "Design", "AI": .lilac
    case "Communication", "Meetings": .apricot
    case "Productivity", "Music": .rose
    case "System", "Utilities", "Uncategorized": .faint
    default: palette[category.utf8.reduce(0) { ($0 * 31 + Int($1)) % palette.count }]
    }
}
func displayDate(_ value: Date) -> String {
    value.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated).year().hour().minute())
}
func categoryName(_ name: String) -> String {
    let names = [
        "Focus": "Foco", "Technology": "Tecnologia", "Tools": "Ferramentas", "Organization": "Organização",
        "Leisure": "Lazer",
        "Connections": "Conexões", "Learning": "Aprendizado", "Creation": "Criação",
        "Neutral": "Neutro", "Productive": "Produtivo", "Distracting": "Distração",
        "Private": "Privado", "Development": "Desenvolvimento", "Browsing": "Navegação",
        "Communication": "Comunicação",
        "Meetings": "Reuniões", "System": "Sistema", "Utilities": "Utilitários",
        "Infrastructure": "Infraestrutura",
        "AI": "IA", "Music": "Música", "Entertainment": "Entretenimento", "Productivity": "Produtividade",
        "Games": "Jogos", "Uncategorized": "Sem categoria", "Other Apps": "Outros apps",
        "Databases": "Bancos de dados",
        "Education": "Educação", "Finance": "Finanças", "News": "Notícias", "Reference": "Referência",
        "Photo Video": "Foto e vídeo", "Video": "Vídeo", "Weather": "Clima", "Travel": "Viagens",
        "Healthcare Fitness": "Saúde e boa forma", "Food And Drink": "Comida e bebida",
        "Medical": "Medicina", "Sports": "Esportes", "Lifestyle": "Estilo de vida",
        "Business": "Negócios", "Social Networking": "Redes sociais", "Graphics Design": "Design gráfico",
    ]
    return l(name, names[name] ?? name)
}

struct Surface: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(
                    Color.rule.opacity(0.84), lineWidth: 1))
    }
}
extension View {
    func surface() -> some View { modifier(Surface()) }
    func sectionTitle() -> some View {
        accessibilityAddTraits(.isHeader).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.ink)
    }
}
struct HoverButton: ButtonStyle {
    var radius: CGFloat = 8
    var hover: Color = .control
    func makeBody(configuration: Configuration) -> some View {
        HoverContent(configuration: configuration, radius: radius, hover: hover)
    }
    struct HoverContent: View {
        let configuration: ButtonStyleConfiguration
        let radius: CGFloat
        let hover: Color
        @State private var hovered = false
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label.contentShape(Rectangle())
                .background(
                    hover.opacity(hovered && enabled ? 0.8 : 0), in: RoundedRectangle(cornerRadius: radius)
                )
                .overlay {
                    if focused && enabled {
                        RoundedRectangle(cornerRadius: radius).strokeBorder(Color.sea, lineWidth: 2)
                            .allowsHitTesting(false)
                    }
                }
                .opacity(!enabled ? 0.38 : configuration.isPressed ? 0.65 : 1)
                .onHover { hovered = $0 }
        }
    }
}
@MainActor func panel<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 16) {
        Text(title).sectionTitle()
        content()
    }.padding(20).surface()
}
@MainActor func stat(_ name: String, _ value: String, _ icon: String, minHeight: CGFloat? = nil) -> some View {
    VStack(alignment: .leading, spacing: 10) {
        Label(name, systemImage: icon).foregroundStyle(Color.quiet).lineLimit(1)
        Text(value).font(.system(size: 25, weight: .semibold, design: .rounded)).monospacedDigit()
            .minimumScaleFactor(0.6).lineLimit(1)
    }.padding(18).frame(minHeight: minHeight).surface().accessibilityElement(children: .combine)
}

struct Brand: View {
    @AppStorage("chronaSymbol", store: .standard) private var symbol = ""
    var size: CGFloat = 30
    var body: some View {
        if !symbol.isEmpty, ChronaSymbols.choices.contains(symbol) {
            Image(systemName: symbol).resizable().scaledToFit().foregroundStyle(Color.sea)
                .frame(width: size, height: size).accessibilityHidden(true)
        } else {
            original
        }
    }
    private var original: some View {
        ZStack {
            Circle().trim(from: 0.02, to: 0.85).stroke(
                Color.sea, style: StrokeStyle(lineWidth: size * 0.09, lineCap: .round)
            )
            .rotationEffect(.degrees(-48))
            Circle().trim(from: 0.02, to: 0.68).stroke(
                Color.sea.opacity(0.65), style: StrokeStyle(lineWidth: size * 0.085, lineCap: .round)
            )
            .rotationEffect(.degrees(-5)).padding(size * 0.19)
            Capsule().fill(Color.sea).frame(width: size * 0.09, height: size * 0.41)
                .offset(y: -size * 0.16).rotationEffect(.degrees(41))
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct AppGlyph: View {
    var id: String
    let model: Monitor
    var size: CGFloat = 26
    @State private var icon: NSImage?
    var body: some View {
        Group {
            if let image = model.icons[id] ?? icon {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                let app = model.apps[id]
                let hue = shade(app?.category ?? id)
                RoundedRectangle(cornerRadius: size * 0.24).fill(hue.opacity(0.16))
                    .overlay(
                        Text(String((app?.name ?? id).prefix(1)).uppercased())
                            .font(.system(size: size * 0.53, weight: .bold, design: .rounded)).foregroundStyle(hue)
                    )
                    .padding(2)
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
            .task(id: id) {
                icon = nil
                guard model.icons[id] == nil,
                    let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                else { return }
                icon = NSWorkspace.shared.icon(forFile: url.path)
            }
    }
}
struct Track: View {
    let ratio: Double
    var color: Color = .wave
    var body: some View {
        GeometryReader { box in
            Capsule().fill(Color.control)
                .overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: box.size.width * min(1, max(0, ratio)))
                }
        }.frame(height: 6)
    }
}
struct Heading: View {
    let title: String
    let action: String
    let open: () -> Void
    var body: some View {
        HStack {
            Text(title).sectionTitle()
            Spacer()
            Button(action, action: open).buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.sea)
        }
    }
}
struct Sidebar: View {
    @ObservedObject var model: Monitor
    @Binding var page: Page?
    @Binding var jump: Bool
    let collapse: () -> Void
    @AppStorage("boardCompact") var dense = false
    @AppStorage("boardTint") var accent = -1
    @State private var compact = false
    func group(_ title: String, _ pages: [Page]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased()).accessibilityAddTraits(.isHeader).font(.system(size: 10, weight: .semibold))
                .tracking(1.1)
                .foregroundStyle(Color.faint).padding(.leading, 12).padding(.bottom, 5)
            ForEach(pages) { item in row(item).id(item) }
        }
    }
    func row(_ item: Page) -> some View {
        let selected = item == page
        return Button {
            page = item
        } label: {
            HStack(spacing: 11) {
                Image(systemName: item.icon).font(.system(size: 14, weight: .medium))
                    .symbolVariant(selected ? .fill : .none).frame(width: 19)
                    .foregroundStyle(selected ? boardColor(accent, model.mode.color) : Color.quiet)
                Text(item.title).font(.system(size: 13, weight: selected ? .semibold : .medium)).lineLimit(1)
                    .minimumScaleFactor(0.86).foregroundStyle(
                        selected ? boardColor(accent, model.mode.color) : Color.ink.opacity(0.87))
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").font(.caption.bold()).accessibilityHidden(true) }
                if item == .tasks && model.workTimer != nil {
                    Image(systemName: "timer").accessibilityLabel(l("Timer running", "Cronômetro ativo"))
                }
            }.padding(.horizontal, 11).frame(height: dense ? 24 : compact ? 29 : 34)
                .background(
                    selected ? boardColor(accent, model.mode.color).opacity(0.125) : .clear,
                    in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(HoverButton()).accessibilityAddTraits(selected ? .isSelected : [])
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Button(action: collapse) { Brand(size: 27) }
                    .buttonStyle(HoverButton())
                    .keyboardShortcut("s", modifiers: [.command, .option])
                    .accessibilityLabel(l("Collapse sidebar", "Recolher barra lateral"))
                    .help(l("Collapse sidebar", "Recolher barra lateral") + " (⌥⌘S)")
                Text("Chrona").font(.system(size: 21, weight: .bold, design: .rounded)).tracking(-0.6)
                Spacer()
                Button {
                    jump = true
                } label: {
                    Image(systemName: "magnifyingglass").frame(width: 28, height: 28)
                }.buttonStyle(HoverButton()).keyboardShortcut("k")
                    .accessibilityLabel(l("Find a page", "Buscar uma página"))
                    .help(l("Find a page", "Buscar uma página") + " (⌘K)")
            }.padding(.leading, 24).padding(.trailing, 15).padding(.top, 38).padding(.bottom, compact ? 12 : 20)
            ModeLink(hub: model.hub, model: model)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: compact ? 13 : 21) {
                        ForEach(Page.groups(professional: model.professional), id: \.title) { item in
                            group(item.title, item.pages)
                        }
                    }.padding(.horizontal, 13)
                }.scrollIndicators(.automatic)
                    .onChange(of: page, initial: true) {
                        if let page, page != .settings { reader.scrollTo(page) }
                    }
            }
            VStack(spacing: 9) {
                row(.settings)
                Divider()
                HStack(spacing: 10) {
                    let paused = model.pausedUntil != nil || model.outsideSchedule
                    Circle().fill(paused ? Color.apricot : Color.wave).frame(width: 7, height: 7)
                        .padding(4).background((paused ? Color.apricot : Color.wave).opacity(0.14), in: Circle())
                    Text(
                        model.preview
                            ? l("Preview", "Prévia")
                            : model.pausedUntil != nil
                                ? l("Paused", "Pausado")
                                : model.outsideSchedule
                                    ? l("Off hours", "Fora do horário") : l("Tracking on", "Monitorando")
                    )
                    .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Button {
                        model.pause(paused ? nil : .distantFuture)
                    } label: {
                        Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: 11))
                            .frame(width: 26, height: 26).foregroundStyle(Color.quiet)
                    }.buttonStyle(HoverButton()).help(paused ? l("Resume", "Retomar") : l("Pause", "Pausar"))
                        .accessibilityLabel(paused ? l("Resume", "Retomar") : l("Pause", "Pausar"))
                        .disabled(model.preview || (model.outsideSchedule && model.pausedUntil == nil))
                }.padding(.horizontal, 9).frame(height: 31)
            }.padding(.horizontal, 13).padding(.top, 8).padding(.bottom, 13)
        }.frame(width: 208).background(Color.rail)
            .onGeometryChange(for: Bool.self) {
                $0.size.height < 750
            } action: {
                compact = $0
            }
            .overlay(alignment: .trailing) { Color.rule.frame(width: 1) }
    }
}

struct NavigationRail: View {
    @ObservedObject var model: Monitor
    @Binding var page: Page?
    @Binding var jump: Bool
    let expand: () -> Void
    @AppStorage("boardTint") var accent = -1

    private func destination(_ item: Page) -> some View {
        let selected = page == item
        let active = item == .tasks && model.workTimer != nil
        let label = active ? item.title + l(", timer running", ", cronômetro ativo") : item.title
        let color = boardColor(accent, model.mode.color)
        return Button {
            page = item
        } label: {
            Image(systemName: item.icon).font(.system(size: 15, weight: .medium))
                .symbolVariant(selected ? .fill : .none)
                .foregroundStyle(selected ? color : Color.quiet)
                .frame(width: 48, height: 32)
                .background(selected ? color.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 9))
                .overlay(alignment: .leading) { if selected { Capsule().fill(color).frame(width: 3, height: 14) } }
                .overlay(alignment: .topTrailing) { if active { Image(systemName: "timer").font(.caption) } }
        }.buttonStyle(HoverButton()).help(label).accessibilityLabel(label)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var pause: some View {
        let paused = model.pausedUntil != nil || model.outsideSchedule
        let label = paused ? l("Resume tracking", "Retomar registro") : l("Pause tracking", "Pausar registro")
        return Button {
            model.pause(paused ? nil : .distantFuture)
        } label: {
            Image(systemName: paused ? "play.circle" : "pause.circle").font(.title2)
                .foregroundStyle(paused ? Color.apricot : Color.sea).frame(width: 48, height: 33)
        }.buttonStyle(HoverButton()).help(label).accessibilityLabel(label)
            .disabled(model.preview || (model.outsideSchedule && model.pausedUntil == nil))
    }

    var body: some View {
        VStack(spacing: 7) {
            Button(action: expand) {
                Image(systemName: "sidebar.left").font(.title3).frame(width: 48, height: 28)
            }.buttonStyle(HoverButton()).keyboardShortcut("s", modifiers: [.option, .command])
                .help(l("Show sidebar", "Mostrar barra lateral") + " (⌥⌘S)")
                .accessibilityLabel(l("Show sidebar", "Mostrar barra lateral"))
            Button {
                jump = true
            } label: {
                Image(systemName: "magnifyingglass").frame(width: 48, height: 28)
            }.buttonStyle(HoverButton()).keyboardShortcut("k")
                .help(l("Find a page", "Buscar uma página") + " (⌘K)")
                .accessibilityLabel(l("Find a page", "Buscar uma página"))
            ModeLink(hub: model.hub, model: model, rail: true).help(model.mode.title)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(Page.groups(professional: model.professional), id: \.title) { group in
                            Divider().padding(.vertical, 4)
                            ForEach(group.pages) { item in destination(item).id(item) }
                        }
                    }.frame(width: 48).frame(maxWidth: .infinity)
                }.onChange(of: page, initial: true) {
                    if let page, page != .settings { proxy.scrollTo(page) }
                }
            }
            Divider().frame(width: 48)
            destination(.settings)
            pause
        }.padding(.top, 32).padding(.bottom, 8)
            .frame(width: 88).background(Color.rail)
            .overlay(alignment: .trailing) { Color.rule.frame(width: 1) }
    }
}
