import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

extension DashboardCanvas.Panel {
    var title: String {
        switch self {
        case .summary: l("Summary", "Resumo")
        case .apps: Page.applications.title
        case .categories: Page.categories.title
        case .hours: l("Peak hours", "Horários de pico")
        default: OverviewSection(rawValue: rawValue)?.title ?? rawValue
        }
    }
}

struct PanelGrid: Layout {
    let canvas: DashboardCanvas
    private func frames(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        let preliminary = canvas.placement(width: width)
        var heights = [DashboardCanvas.Panel: Double]()
        for (tile, view) in zip(canvas.tiles, subviews) {
            guard let rect = preliminary[tile.id] else { continue }
            let fit = view.sizeThatFits(.init(width: rect.width, height: nil))
            heights[tile.id] = fit.height
        }
        let values = canvas.placement(width: width, minimums: heights)
        return canvas.tiles.map { values[$0.id] ?? .zero }
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 960
        return CGSize(width: width, height: frames(width, subviews).map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (rect, view) in zip(frames(bounds.width, subviews), subviews) {
            view.place(
                at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY), anchor: .topLeading,
                proposal: ProposedViewSize(rect.size))
        }
    }
}

struct CanvasEditor: View {
    @Binding var data: Data
    @State private var selection = DashboardCanvas.Panel.activity
    @State private var moving: DashboardCanvas.Panel?
    @State private var offset = CGSize.zero
    private var canvas: DashboardCanvas { DashboardCanvas.read(data) }
    private var active: DashboardCanvas.Tile? { canvas.position(selection) }
    private func edit(_ update: (inout DashboardCanvas) -> Void) {
        var copy = canvas
        update(&copy)
        if copy.valid { data = copy.encoded() }
    }
    private func value(_ key: WritableKeyPath<DashboardCanvas.Tile, Int>) -> Binding<Int> {
        Binding(
            get: { active?[keyPath: key] ?? 0 },
            set: { next in
                guard var tile = active else { return }
                tile[keyPath: key] = next
                if tile.x + tile.width > 12 { tile.x = 12 - tile.width }
                edit { $0.adjust(tile) }
            })
    }
    private var drawing: some View {
        let scale = 0.29
        let width = 380.0
        let frames = canvas.placement(width: width / scale)
        let height = max(340, (frames.values.map(\.maxY).max() ?? 0) * scale + 60)
        return ScrollView {
            ZStack(alignment: .topLeading) {
                ForEach(0..<12, id: \.self) { n in
                    Rectangle().fill(Color.rule.opacity(0.55)).frame(width: 1, height: height)
                        .offset(x: Double(n) * width / 12)
                }
                ForEach(canvas.tiles) { tile in
                    if let rect = frames[tile.id] {
                        let selected = tile.id == selection
                        Text(tile.id.title).font(.caption.bold()).multilineTextAlignment(.center)
                            .frame(width: rect.width * scale, height: rect.height * scale)
                            .background(
                                selected ? Color.sea.opacity(0.2) : Color.control,
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(selected ? Color.sea : Color.rule))
                            .contentShape(Rectangle()).onTapGesture { selection = tile.id }
                            .gesture(drag(tile, scale: scale, width: width))
                            .offset(x: rect.minX * scale, y: rect.minY * scale)
                            .offset(moving == tile.id ? offset : .zero)
                            .zIndex(selected ? 2 : 1)
                    }
                }
            }.frame(width: width, height: height, alignment: .topLeading)
        }.frame(width: 398, height: 342).background(Color.page, in: RoundedRectangle(cornerRadius: 8))
    }
    private func drag(_ tile: DashboardCanvas.Tile, scale: Double, width: Double) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { event in
                selection = tile.id
                moving = tile.id
                offset = event.translation
            }.onEnded { event in
                var next = tile
                next.x = min(
                    12 - tile.width, max(0, tile.x + Int((event.translation.width * 12 / width).rounded())))
                next.y = min(96, max(0, tile.y + Int((event.translation.height / (44 * scale)).rounded())))
                edit { $0.adjust(next) }
                moving = nil
                offset = .zero
            }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(
                l("Use free placement", "Usar posição livre"),
                isOn: Binding(get: { canvas.enabled }, set: { flag in edit { $0.enabled = flag } }))
            HStack(alignment: .top, spacing: 18) {
                drawing
                VStack(alignment: .leading, spacing: 13) {
                    Picker(l("Component", "Componente"), selection: $selection) {
                        ForEach(DashboardCanvas.Panel.allCases, id: \.self) { key in
                            Text(key.title).tag(key)
                        }
                    }.labelsHidden()
                    if let tile = active {
                        Stepper(
                            l("Column", "Coluna") + " · \(tile.x+1)", value: value(\.x), in: 0...(12 - tile.width))
                        Stepper(l("Row", "Linha") + " · \(tile.y+1)", value: value(\.y), in: 0...96)
                        Stepper(l("Width", "Largura") + " · \(tile.width)/12", value: value(\.width), in: 3...12)
                        Stepper(
                            l("Height", "Altura") + " · \(tile.height)", value: value(\.height),
                            in: tile.id.minimumRows...16)
                        Button(l("Remove", "Remover")) { edit { $0.tiles.removeAll { $0.id == selection } } }
                            .disabled(canvas.tiles.count <= 1)
                    } else {
                        Button(l("Add to canvas", "Adicionar à grade")) {
                            edit { board in
                                let y = board.tiles.map { $0.y + $0.height }.max() ?? 0
                                board.adjust(.init(selection, y: min(96, y)))
                            }
                        }
                    }
                    hint(
                        l(
                            "Drag a card or use the controls. Overlaps move down. Narrow windows adapt to the content.",
                            "Arraste um cartão ou use os controles. Sobreposições descem. Janelas estreitas se adaptam ao conteúdo."
                        ))
                }.frame(width: 211, alignment: .leading)
            }
        }
    }
}

extension CommunityBoard {
    var title: String {
        switch self {
        case .concentration: l("Concentration", "Concentração")
        case .balance: l("App balance", "Equilíbrio entre apps")
        case .rhythm: l("Daily rhythm", "Ritmo diário")
        }
    }
}

struct LayoutTransfer: View {
    @Binding var sections: String
    @AppStorage("boardCanvas") private var data = Data()
    @AppStorage("boardStyle") private var style = Data()
    @AppStorage("stack") private var stacked = true
    @AppStorage("chartExtraHeight") private var extra = 0.0
    @AppStorage("breakdownExtraRows") private var rows = 0
    @AppStorage("boardTint") private var accent = -1
    @AppStorage("boardCompact") private var compact = false
    @State private var feedback = ""
    @State private var previous: LayoutFile?
    private var current: LayoutFile {
        LayoutFile(
            canvas: .read(data), sections: OverviewSection.visible(sections).map(\.rawValue),
            compact: compact, accent: accent, extra: extra, rows: rows, stacked: stacked, style: .read(style))
    }
    private func apply(_ config: LayoutFile) {
        previous = current
        sections = config.sections.joined(separator: ",")
        stacked = config.stacked
        style = (config.style ?? BoardStyle()).encoded()
        extra = config.extra
        rows = config.rows
        compact = config.compact
        accent = config.accent
        data = config.canvas.encoded()
    }
    var body: some View {
        HStack {
            Menu {
                ForEach(CommunityBoard.allCases, id: \.self) { item in
                    Button(item.title) {
                        apply(item.layout)
                        feedback = item.title
                    }
                }
            } label: {
                Label(l("Community", "Comunidade"), systemImage: "square.grid.2x2").foregroundStyle(Color.ink)
            }.menuStyle(.borderlessButton).fixedSize()
            if let previous {
                Button(l("Undo", "Desfazer")) {
                    apply(previous)
                    self.previous = nil
                    feedback = ""
                }
            }
            Button(l("Import…", "Importar…")) { read() }
            Button(l("Export…", "Exportar…")) { write() }
            if !feedback.isEmpty { Text(feedback).font(.caption).lineLimit(2).help(feedback) }
        }
    }
    private func read() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            let config = try LayoutFile.read(handle.read(upToCount: 32769) ?? Data())
            apply(config)
            feedback = l("Imported", "Importado")
        } catch { feedback = l("Invalid layout", "Layout inválido") }
    }
    private func write() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Chrona-layout.json"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            try current.export().write(to: file, options: .atomic)
        } catch { feedback = error.localizedDescription }
    }
}
