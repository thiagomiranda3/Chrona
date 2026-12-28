import ChronaCore
import SwiftUI

struct UsagePlot: View {
    let bins: [TimeBin]
    let stacked: Bool
    var compact = false
    var plot = BoardStyle.Plot.gradient
    var plotTint: Color?
    var metric = BoardStyle.Measure.activity
    var aggregation: Calendar.Component?
    var workdays: Set<Int>?
    private func working(_ bin: TimeBin) -> Bool? {
        workdays?.contains(Calendar.current.component(.weekday, from: bin.start))
    }
    private func kind(_ bin: TimeBin) -> String? {
        working(bin).map { $0 ? l("Workday", "Dia útil") : l("Day off", "Folga") }
    }
    private func duration(_ bin: TimeBin) -> String {
        workdays != nil && bin.values.isEmpty ? l("No record", "Sem registro") : bin.total.elapsed
    }
    var choose: ((DateInterval) -> Void)?
    @GestureState private var drag: ClosedRange<Int>?
    private func brush(pitch: CGFloat) -> some Gesture {
        func index(_ x: CGFloat) -> Int {
            min(bins.count - 1, max(0, Int(x / max(0.1, pitch))))
        }
        return DragGesture(minimumDistance: 5).updating($drag) { event, state, _ in
            guard !compact, !bins.isEmpty else { return }
            let a = index(event.startLocation.x)
            let b = index(event.location.x)
            state = min(a, b)...max(a, b)
        }.onEnded { event in
            guard !compact,
                let span = TimeBin.selection(
                    in: bins, from: index(event.startLocation.x), through: index(event.location.x))
            else { return }
            anchor = nil
            choose?(span)
        }
    }
    @State private var hover: Int?
    @FocusState private var focused: Bool
    @State private var cursor: Int?
    @State private var anchor: Int?
    private var marked: ClosedRange<Int>? {
        guard let anchor, let cursor, bins.indices.contains(anchor), bins.indices.contains(cursor) else {
            return nil
        }
        return min(anchor, cursor)...max(anchor, cursor)
    }
    #if DEBUG
        static var previewRangeReady = false
        private var testingRange: Bool {
            aggregation == .day && ProcessInfo.processInfo.arguments.contains("--preview")
                && ProcessInfo.processInfo.environment["CHRONA_RANGE_KEYS"] == "1"
        }
    #endif
    private var firstActive: Int? { bins.firstIndex { $0.total > 0 } ?? bins.indices.first }
    private func moveCursor(_ offset: Int, extend: Bool = false) {
        guard let start = firstActive else { return }
        let base = selection ?? start
        anchor = extend ? (anchor ?? base) : nil
        cursor = min(bins.count - 1, max(0, base + offset))
        #if DEBUG
            if testingRange { print("chart move", offset, marked?.count ?? 1) }
        #endif
        hover = nil
    }
    private func activate() {
        guard let i = selection ?? firstActive,
            let span = TimeBin.selection(in: bins, from: marked?.lowerBound ?? i, through: marked?.upperBound ?? i)
        else {
            return
        }
        #if DEBUG
            if testingRange {
                print(
                    "chart selected",
                    Calendar.current.dateComponents([.day], from: span.start, to: span.end).day ?? -1)
            }
        #endif
        anchor = nil
        choose?(span)
    }
    private var selection: Int? {
        if let hover, bins.indices.contains(hover) { return hover }
        if let cursor, bins.indices.contains(cursor) { return cursor }
        return nil
    }
    var highest: Double {
        let peak = bins.map(\.total).max() ?? 1
        return [15.0, 30, 60, 120, 180, 300, 600, 900, 1200, 1800, 3600, 7200, 14400, 21600, 28800, 43200, 86400]
            .first { peak <= $0 + 0.001 } ?? ceil(peak / 36000) * 36000
    }
    func axisValue(_ value: Double) -> String {
        if value == 0 { return "0" }
        let divisor = value >= 3600 ? 3600.0 : value >= 60 ? 60.0 : 1.0
        let unit = value >= 3600 ? "h" : value >= 60 ? "m" : "s"
        return (value / divisor).formatted(.number.locale(uiLocale).precision(.fractionLength(0...1))) + unit
    }
    func date(_ d: Date, bin: TimeBin, detail: Bool = false) -> String {
        let span = bin.end.timeIntervalSince(bin.start)
        var fmt = Date.FormatStyle().locale(uiLocale)
        switch aggregation {
        case .year: return d.formatted(fmt.year())
        case .month: return d.formatted(detail ? fmt.month(.abbreviated).year() : fmt.month(.abbreviated))
        case .day:
            if workdays != nil && detail {
                return d.formatted(fmt.day().month(.abbreviated).year())
            }
            return d.formatted(fmt.day().month(.abbreviated))
        case .hour where detail:
            if let first = bins.first, let last = bins.last,
                !Calendar.current.isDate(first.start, inSameDayAs: last.end.addingTimeInterval(-0.001)) {
                fmt = fmt.day().month(.abbreviated)
            }
            return d.formatted(fmt.hour().minute().timeZone(.specificName(.short)))
        case .hour where d == Calendar.current.startOfDay(for: d) && bins.first?.start != d:
            return d.formatted(fmt.day().month(.abbreviated))
        default: break
        }
        if span < 3600 * 20 {
            let c = Calendar.current.dateComponents([.hour, .minute, .second], from: d)
            let base = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
            return span < 60 ? base + String(format: ":%02d", c.second ?? 0) : base
        } else if span <= 90000 {
            fmt = detail || bins.count > 7 ? fmt.month(.abbreviated).day() : fmt.weekday(.abbreviated)
        } else {
            fmt = bins.count > 12 || detail ? fmt.month(.abbreviated).year(.twoDigits) : fmt.month(.abbreviated)
        }
        return d.formatted(fmt)
    }
    var body: some View {
        let range = drag ?? marked
        let maxValue = highest
        let ticks = [120.0, 600, 1200, 7200, 14400, 28800].contains(maxValue) ? 4 : 3
        GeometryReader { box in
            let w = box.size.width
            let h = box.size.height
            let pitch = w / CGFloat(max(1, bins.count))
            let bar = max(1, min(compact ? 9 : 52, pitch * (bins.count > 20 ? 0.72 : 0.58)))
            ZStack(alignment: .topLeading) {
                PlotCanvas { context, size in
                    for i in 0...ticks {
                        let y = h * CGFloat(i) / CGFloat(ticks)
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: w, y: y))
                        context.stroke(
                            path, with: .color(Color.quiet.opacity(i == ticks ? 0.26 : 0.18)),
                            style: StrokeStyle(lineWidth: 0.75, dash: i == ticks ? [] : [3, 4]))
                    }
                    if plot == .line {
                        var path = Path()
                        let hue = plotTint ?? .sea
                        for (i, bin) in bins.enumerated() {
                            let point = CGPoint(x: (CGFloat(i) + 0.5) * pitch, y: h - h * bin.total / maxValue)
                            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                            let r: CGFloat = selection == i ? 5 : 2.5
                            context.fill(
                                Path(
                                    ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r)),
                                with: .color(hue))
                        }
                        context.stroke(
                            path, with: .color(hue),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        return
                    }
                    for (i, bin) in bins.enumerated() {
                        let x = (CGFloat(i) + 0.5) * pitch - bar / 2
                        let height = bin.total > 0 ? max(2, h * bin.total / maxValue) : 0
                        if height == 0 {
                            context.fill(
                                Path(roundedRect: CGRect(x: x, y: h - 2, width: bar, height: 2), cornerRadius: 1),
                                with: .color(.quiet.opacity(0.32)))
                            continue
                        }
                        var layer = context
                        let highlighted = range?.contains(i) ?? (selection == nil || selection == i)
                        layer.opacity = highlighted ? 1 : 0.38
                        layer.clip(
                            to: Path(
                                roundedRect: CGRect(x: x, y: h - height, width: bar, height: height + 4),
                                cornerRadius: min(4, bar / 2)))
                        var y = h
                        let slices = stacked ? ranking(bin.values) : [(key: "Development", value: bin.total)]
                        for part in slices {
                            let amount = height * part.value / bin.total
                            let tint = working(bin).map { $0 ? Color.sky : Color.sea } ?? plotTint
                            let hue = !stacked ? (tint ?? shade(part.key)) : shade(part.key)
                            let fill = PlotContext.Paint.linearGradient(
                                Gradient(colors: [hue, hue.opacity(0.76)]), startPoint: .init(x: x, y: y - amount),
                                endPoint: .init(x: x, y: h))
                            layer.fill(
                                Path(CGRect(x: x, y: y - amount, width: bar, height: amount)),
                                with: plot == .solid ? .color(hue) : fill)
                            y -= amount
                        }
                    }
                }.accessibilityHidden(true)
                if !compact {
                    ForEach(0...ticks, id: \.self) { n in
                        Text(axisValue(maxValue * Double(ticks - n) / Double(ticks))).lineLimit(1)
                            .minimumScaleFactor(0.7).frame(width: 41, alignment: .trailing)
                            .position(x: -30, y: h * CGFloat(n) / CGFloat(ticks))
                    }
                }
                ForEach(TimeBin.axisLabels(bins, limit: max(1, Int(w / (compact ? 57 : 75)))), id: \.self) { n in
                    Text(date(bins[n].start, bin: bins[n])).fixedSize()
                        .position(x: min(w - 14, max(14, (CGFloat(n) + 0.5) * pitch)), y: h + 17)
                }
                if let drag = range, bins.indices.contains(drag.upperBound) {
                    let length = CGFloat(drag.count) * pitch
                    let start = CGFloat(drag.lowerBound) * pitch
                    RoundedRectangle(cornerRadius: 5).fill(Color.sea.opacity(0.11))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.sea.opacity(0.65)))
                        .frame(width: length, height: h)
                        .offset(x: start).allowsHitTesting(false)
                    Text(bins[drag].reduce(0.0) { $0 + $1.total }.elapsed)
                        .fontWeight(.semibold).foregroundStyle(Color.ink).padding(7)
                        .background(Color.control, in: Capsule())
                        .position(x: min(w - 42, max(42, start + length / 2)), y: 12)
                        .allowsHitTesting(false)
                } else if let i = selection, !compact {
                    tooltip(bins[i]).offset(
                        x: min(max(0, w - 174), max(0, (CGFloat(i) + 0.5) * pitch - 84)), y: -18
                    )
                    .allowsHitTesting(false)
                }
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(Color.faint)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point): if anchor == nil { hover = Int(point.x / max(0.1, pitch)) }
                    case .ended: hover = nil
                    }
                }
                .gesture(brush(pitch: pitch))
                .onTapGesture { point in
                    anchor = nil
                    let i = Int(point.x / max(0.1, pitch))
                    if let span = TimeBin.selection(in: bins, from: i, through: i) { choose?(span) }
                }
        }.padding(.leading, compact ? 0 : 43).padding(.bottom, 25).padding(.top, 6)
            .focusable(!compact)
            .focused($focused)
            #if DEBUG
                .onAppear {
                    if testingRange { focused = true }
                }
            #endif
            .onChange(of: focused) {
                #if DEBUG
                    if testingRange { Self.previewRangeReady = focused }
                #endif
                anchor = nil
                cursor = focused ? firstActive : nil
            }
            .onChange(of: bins.first?.start) {
                anchor = nil
                cursor = focused ? firstActive : nil
                hover = nil
            }
            .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { key in
                guard key.modifiers.intersection([.command, .control, .option]).isEmpty else { return .ignored }
                moveCursor(key.key == .leftArrow ? -1 : 1, extend: key.modifiers.contains(.shift))
                return .handled
            }
            .onKeyPress(.escape) {
                guard anchor != nil else { return .ignored }
                anchor = nil
                return .handled
            }
            .onKeyPress(.return) {
                activate()
                return .handled
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(workdays == nil ? metric.title : l("Daily activity", "Atividade diária"))
            .accessibilityValue(accessibleValue)
            .accessibilityHint(
                compact
                    ? ""
                    : l(
                        "Use arrow keys to inspect intervals, Shift and arrows to select a range, Return to open, or Escape to clear the selection.",
                        "Use as setas para navegar, Shift e setas para selecionar um intervalo, Return para abrir ou Esc para limpar a seleção."
                    )
            )
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: moveCursor(1)
                case .decrement: moveCursor(-1)
                @unknown default: break
                }
            }
            .accessibilityAction { activate() }
    }
    private var accessibleValue: String {
        if let marked {
            let first = bins[marked.lowerBound]
            let last = bins[marked.upperBound]
            let total = bins[marked].reduce(0.0) { $0 + $1.total }
            return date(first.start, bin: first, detail: true) + " – " + date(last.start, bin: last, detail: true)
                + ", " + total.elapsed
        }
        guard let i = selection ?? firstActive else { return l("No activity", "Sem atividade") }
        let bin = bins[i]
        var parts = [date(bin.start, bin: bin, detail: true), duration(bin)]
        if let kind = kind(bin) { parts.append(kind) }
        if stacked {
            for pair in ranking(bin.values) where pair.value > 0 {
                parts.append(categoryName(pair.key) + " " + pair.value.elapsed)
            }
        }
        return parts.joined(separator: ", ")
    }
    func tooltip(_ bin: TimeBin) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(date(bin.start, bin: bin, detail: true)).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Text(duration(bin)).bold().fixedSize()
            }.foregroundStyle(Color.ink)
            if let label = kind(bin) {
                Text(label).foregroundStyle(Color.quiet)
            }
            ForEach(ranking(bin.values).prefix(workdays == nil ? 4 : 0), id: \.key) { value in
                HStack(spacing: 4) {
                    Circle().fill(shade(value.key)).frame(width: 6, height: 6)
                    Text(categoryName(value.key)).lineLimit(1)
                    Spacer()
                    Text(value.value.elapsed)
                }.foregroundStyle(Color.quiet)
            }
        }.padding(10).frame(width: 174).background(Color.control, in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.16), radius: 8, y: 4)
    }
}

struct Metric: View {
    let title: String
    let value: String
    let detail: String
    let icon: String
    let hue: Color
    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 16, weight: .medium)).foregroundStyle(hue)
                .frame(width: 35, height: 35).background(hue.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
                Text(value).font(.system(size: 26, weight: .semibold, design: .rounded))
                    .tracking(-0.6).monospacedDigit().foregroundStyle(Color.ink)
                Text(detail).font(.system(size: 11)).foregroundStyle(Color.faint)
            }.lineLimit(1).minimumScaleFactor(0.77)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityRepresentation {
                Text([title, value, detail].filter { !$0.isEmpty }.joined(separator: ", "))
            }
    }
}
struct CategoryRing: View {
    let report: Report
    @Binding var filter: UsageFilter?
    @State private var hover: String?
    @State private var narrow = false
    var stats: [(key: String, value: Double)] { ranking(report.categories) }
    var body: some View {
        HStack(spacing: narrow ? 10 : 20) {
            ZStack {
                PlotCanvas { context, size in
                    let diameter = min(size.height, size.width)
                    let thickness = diameter * 0.128
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    var angle = -90.0
                    for item in stats {
                        let end = angle + item.value * 360 / max(report.total, 0.00001)
                        let gap = stats.count > 1 ? min(1.2, (end - angle) / 5) : 0
                        var path = Path()
                        path.addArc(
                            center: center, radius: (diameter - thickness) / 2 - 3,
                            startAngle: .degrees(angle + gap), endAngle: .degrees(end - gap), clockwise: false)
                        let hue = shade(item.key)
                        context.stroke(
                            path, with: .color(hue.opacity(hover == nil || hover == item.key ? 1 : 0.48)),
                            lineWidth: thickness + (item.key == hover ? 5 : 0))
                        angle = end
                    }
                }
                VStack(spacing: 3) {
                    Text((hover.flatMap { report.categories[$0] } ?? report.total).elapsed)
                        .font(.system(size: 20, weight: .semibold, design: .rounded)).minimumScaleFactor(0.6)
                    Text(hover.map(categoryName) ?? "Total").font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.quiet)
                }.lineLimit(1).padding(.horizontal, 19)
            }.aspectRatio(1, contentMode: .fit).frame(minWidth: 98, maxWidth: narrow ? 114 : 164)
            VStack(spacing: 5) {
                ForEach(stats.prefix(6), id: \.key) { item in
                    Button {
                        filter = filter == .category(item.key) ? nil : .category(item.key)
                    } label: {
                        HStack(spacing: 8) {
                            Circle().fill(shade(item.key)).frame(width: 8, height: 8)
                            Text(categoryName(item.key)).lineLimit(1).minimumScaleFactor(0.85)
                            Spacer(minLength: 3)
                            Text(
                                (item.value / max(0.00001, report.total)).formatted(
                                    .percent.precision(.fractionLength(0)))
                            )
                            .foregroundStyle(Color.quiet).monospacedDigit()
                        }.padding(.horizontal, 5).frame(height: 26)
                    }.buttonStyle(HoverButton(radius: 6)).onHover { over in hover = over ? item.key : nil }
                        .help(item.value.elapsed)
                }
            }.frame(minWidth: 145, maxWidth: .infinity)
        }.onGeometryChange(for: Bool.self) {
            $0.size.width < 350
        } action: {
            narrow = $0
        }
    }
}
extension Dashboard {
    var summary: some View {
        let first = data.sessions.first?.start
        let text =
            period == .day
            ? (first.map { l("Since ", "Desde ") + $0.formatted(date: .omitted, time: .shortened) } ?? "—")
            : "\(data.daily.count) " + l("active days", "dias ativos")
        let blocks =
            data.focus.count == 1
            ? l("1 focus block", "1 bloco") : String(data.focus.count) + l(" focus blocks", " blocos")
        let unique =
            data.categories.count == 1
            ? l("1 category", "1 categoria") : String(data.categories.count) + l(" categories", " categorias")
        let switches =
            data.returns == 1 ? l("1 return", "1 retorno") : String(data.returns) + l(" returns", " retornos")
        return HStack(spacing: 16) {
            Metric(
                title: l("Active time", "Tempo ativo"), value: data.total.elapsed, detail: text, icon: "clock",
                hue: .sea)
            Color.rule.frame(width: 1, height: 46)
            Metric(
                title: l("Focus time", "Foco"), value: data.focusSeconds.elapsed, detail: blocks, icon: "scope",
                hue: .lilac)
            Color.rule.frame(width: 1, height: 46)
            Metric(
                title: Page.applications.title, value: String(data.apps.count), detail: unique,
                icon: "square.grid.2x2", hue: .sky)
            Color.rule.frame(width: 1, height: 46)
            Metric(
                title: l("App switches", "Trocas de app"), value: String(data.switches), detail: switches,
                icon: "arrow.left.arrow.right", hue: .apricot)
        }.padding(.horizontal, 21).padding(.vertical, compact ? 12 : 19).frame(minHeight: tileHeight(.summary))
            .surface()
    }
    var chartPanel: some View {
        VStack(spacing: 17) {
            HStack(spacing: 12) {
                Text(boardStyle.measure.title).sectionTitle()
                if let bin = bins.first, period == .day {
                    let seconds = Int(bin.end.timeIntervalSince(bin.start))
                    Text(
                        (seconds >= 60 ? "\(seconds/60) min" : "\(seconds) s") + l(" intervals", " por intervalo")
                    )
                    .font(.system(size: 11)).foregroundStyle(Color.faint)
                }
                Spacer()
                if boardStyle.plot != .line && boardStyle.measure != .focus {
                    HStack(spacing: 2) {
                        ForEach([false, true], id: \.self) { mode in
                            Button {
                                stack = mode
                            } label: {
                                Text(mode ? l("By category", "Por categoria") : "Total").font(
                                    .system(size: 11, weight: .medium)
                                )
                                .foregroundStyle(mode == stack ? Color.ink : Color.quiet)
                                .padding(.horizontal, 10).frame(height: 23)
                                .background(
                                    mode == stack ? Color.control : .clear, in: RoundedRectangle(cornerRadius: 6))
                            }.buttonStyle(.plain).accessibilityAddTraits(mode == stack ? .isSelected : [])
                        }
                    }.padding(2).background(Color.page, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            UsagePlot(
                bins: bins, stacked: stack && boardStyle.plot != .line && boardStyle.measure != .focus,
                plot: boardStyle.plot, plotTint: chosenTint < 0 ? nil : Color(hex: chosenTint),
                metric: boardStyle.measure
            ) { span in
                let cal = Calendar.current
                if period == .day {
                    timelineTarget = span
                    page = .timeline
                } else if span == cal.dateInterval(of: .day, for: span.start) {
                    anchor = span.start
                    period = .day
                } else if span == cal.dateInterval(of: .month, for: span.start) {
                    anchor = span.start
                    period = .month
                } else {
                    first = span.start
                    last = span.displayEnd
                    period = .custom
                }
            }.frame(height: plotHeight)
                .help(
                    l(
                        "Click or drag across the chart to explore a range.",
                        "Clique ou arraste sobre o gráfico para explorar um intervalo."))
        }.padding(20).surface()
    }
    var breakdownHeight: CGFloat {
        CGFloat(compact ? 239 : 266) + CGFloat(min(5, max(0, breakdownExtraRows))) * CGFloat(compact ? 34 : 40)
    }
    var topApps: some View {
        VStack(spacing: compact ? 6 : 12) {
            Heading(title: l("Top applications", "Apps mais usados"), action: l("View all", "Ver todos")) {
                page = .applications
            }
            let rows = ranking(data.apps)
            ForEach(Array(rows.prefix(5 + min(5, max(0, breakdownExtraRows)))), id: \.key) { row in
                Button {
                    filter = filter == .app(row.key) ? nil : .app(row.key)
                } label: {
                    HStack(spacing: 9) {
                        AppGlyph(id: row.key, model: model, size: 25)
                        Text(model.apps[row.key]?.name ?? row.key).font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                            .frame(minWidth: 78, maxWidth: .infinity, alignment: .leading)
                        Track(
                            ratio: row.value / max(rows.first?.value ?? 1, 0.001),
                            color: shade(data.appCategories[row.key] ?? "")
                        )
                        .frame(maxWidth: 148)
                        Text(row.value.elapsed).font(.system(size: 12, weight: .medium)).monospacedDigit()
                            .frame(width: 68, alignment: .trailing)
                    }.frame(height: 28).padding(.horizontal, 3)
                }.buttonStyle(HoverButton()).help(l("Filter by app", "Filtrar por app"))
                    .contextMenu {
                        Button(l("Open app profile", "Abrir perfil do app")) {
                            profileID = row.key
                            page = .applications
                        }
                        Button(l("Edit rules", "Editar regras")) { editing = model.apps[row.key] }
                    }
            }
            Spacer(minLength: 0)
        }.padding(20).frame(height: cardHeight(.apps)).surface()
    }
    private var busiestHours: some View {
        let hours = data.hourly.keys.sorted { a, b in
            let first = data.hourly[a, default: 0]
            let second = data.hourly[b, default: 0]
            return first == second ? a < b : first > second
        }
        let peak = max(1, data.hourly.values.max() ?? 0)
        let limit = 5 + min(5, max(0, breakdownExtraRows))
        return VStack(alignment: .leading, spacing: compact ? 6 : 12) {
            Text(l("Busiest hours", "Horários de maior uso")).sectionTitle()
            ForEach(Array(hours.prefix(limit)), id: \.self) { hour in
                let value = data.hourly[hour, default: 0]
                let label = String(format: "%02d:00 – %02d:00", hour, (hour + 1) % 24)
                HStack(spacing: 10) {
                    Text(label).font(.system(size: 12, weight: .medium))
                    Track(ratio: value / peak, color: .lilac)
                    Text(value.elapsed).font(.system(size: 12, weight: .medium))
                        .frame(minWidth: 68, alignment: .trailing)
                }.monospacedDigit().frame(height: 28)
                    .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }.padding(20).frame(maxWidth: .infinity).frame(height: cardHeight(.hours)).surface()
    }
    private var emptyOverview: some View {
        let filtered = filter != nil
        let today = range?.contains(.now) ?? true
        let paused = model.pausedUntil.map { $0 > Date.now } ?? false
        return VStack(spacing: 16) {
            if filtered {
                Image(systemName: "line.3.horizontal.decrease.circle").font(.largeTitle).foregroundStyle(Color.sea)
                Text(l("No activity matches this filter", "Sem atividade para este filtro")).sectionTitle()
                Button(l("Clear filter", "Limpar filtro")) { filter = nil }
            } else if !today {
                Image(systemName: "calendar").font(.largeTitle).foregroundStyle(Color.sea)
                Text(l("No activity in this period", "Sem atividade neste período")).sectionTitle()
                Button(l("Go to today", "Ir para hoje")) {
                    anchor = Date()
                    period = .day
                }
            } else if paused {
                Image(systemName: "pause.circle").font(.largeTitle).foregroundStyle(Color.lilac)
                Text(l("Tracking paused", "Registro pausado")).sectionTitle()
                Button(l("Resume tracking", "Retomar registro")) { model.pause(nil) }
            } else {
                Brand(size: 54)
                Text(l("Use an app to start your timeline", "Use um app para iniciar sua linha do tempo"))
                    .font(.system(size: 19, weight: .semibold))
                Text(
                    l(
                        "Switch to another app, use it for a moment, then come back to see your first session.",
                        "Abra outro aplicativo, use-o por alguns instantes e volte aqui para ver sua primeira sessão."
                    )
                )
                .foregroundStyle(Color.quiet).multilineTextAlignment(.center).frame(maxWidth: 420)
                HStack(spacing: 24) {
                    Label(l("Foreground only", "Só o app em primeiro plano"), systemImage: "macwindow")
                    Label(l("Stored on this Mac", "Dados neste Mac"), systemImage: "internaldrive")
                }.font(.callout).foregroundStyle(Color.sea)
                Button(l("Open settings", "Abrir ajustes")) { page = .settings }
            }
        }.frame(maxWidth: .infinity, minHeight: 286).padding(18).surface()
    }

    @ViewBuilder var overview: some View {
        if data.sessions.isEmpty {
            if !loading { emptyOverview }
        } else if arrangement.enabled {
            let canvas = arrangement
            PanelGrid(canvas: canvas) {
                ForEach(canvas.tiles) { tile in
                    canvasPanel(tile.id).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        } else {
            summary
            ForEach(OverviewSection.visible(overviewSections), id: \.self) { section in
                overviewPanel(section)
            }
        }
    }
    private var arrangement: DashboardCanvas { DashboardCanvas.read(canvasBytes) }
    private func tileHeight(_ id: DashboardCanvas.Panel) -> CGFloat? {
        let config = arrangement
        guard config.enabled, let tile = config.position(id) else { return nil }
        return CGFloat(tile.height * 44 - 12)
    }
    private var plotHeight: CGFloat {
        if arrangement.enabled, let tile = arrangement.position(.activity) {
            return CGFloat(tile.height * 44 - 100)
        }
        return (compact ? 120 : 158) + min(240, max(-32, chartExtraHeight))
    }
    private func cardHeight(_ id: DashboardCanvas.Panel) -> CGFloat {
        if arrangement.enabled, let tile = arrangement.position(id) {
            return max(breakdownHeight, CGFloat(tile.height * 44 - 12))
        }
        return breakdownHeight
    }
    @ViewBuilder private func canvasPanel(_ panel: DashboardCanvas.Panel) -> some View {
        switch panel {
        case .summary: summary
        case .apps: topApps
        case .hours: busiestHours
        case .categories:
            VStack(alignment: .leading, spacing: 12) {
                Heading(title: Page.categories.title, action: l("Details", "Detalhes")) { page = .categories }
                CategoryRing(report: data, filter: $filter).frame(maxHeight: .infinity)
            }.padding(20).frame(height: cardHeight(.categories)).surface()
        default:
            if let section = OverviewSection(rawValue: panel.rawValue) { overviewPanel(section) }
        }
    }
    @ViewBuilder private func overviewPanel(_ section: OverviewSection) -> some View {
        switch section {
        case .rhythm:
            HStack {
                stat(
                    l("Active days", "Dias ativos"), String(data.daily.count), "calendar",
                    minHeight: tileHeight(.rhythm))
                stat(
                    l("Switches", "Trocas"), String(data.switches), "arrow.triangle.swap",
                    minHeight: tileHeight(.rhythm))
                stat(
                    l("After midnight", "Madrugada"),
                    (0..<6).reduce(0.0) { $0 + data.hourly[$1, default: 0] }.elapsed, "moon",
                    minHeight: tileHeight(.rhythm))
            }
        case .timer: FocusControls(model: model, clock: model.clock)
        case .activity: chartPanel
        case .breakdown:
            HStack(spacing: 16) {
                topApps
                VStack(alignment: .leading, spacing: 12) {
                    Heading(title: Page.categories.title, action: l("Details", "Detalhes")) {
                        page = .categories
                    }
                    CategoryRing(report: data, filter: $filter).frame(maxHeight: .infinity)
                }.padding(20).frame(height: breakdownHeight).surface()
                if wide { busiestHours }
            }
        case .sessions:
            HStack {
                stat(
                    l("Longest session", "Maior sessão"), data.longest.elapsed, "timer",
                    minHeight: tileHeight(.sessions))
                stat(
                    l("Average session", "Sessão média"),
                    (data.total / Double(max(1, data.sessions.count))).elapsed, "hourglass",
                    minHeight: tileHeight(.sessions))
                stat(
                    l("Sessions", "Sessões"), String(data.sessions.count), "rectangle.stack",
                    minHeight: tileHeight(.sessions))
            }
        case .comparison: comparison
        }
    }
}

enum OverviewSection: String, CaseIterable {
    case activity, breakdown, sessions, comparison, rhythm, timer
    static let defaults = allCases.prefix(4).map(\.rawValue).joined(separator: ",")
    static func visible(_ saved: String) -> [Self] {
        var seen = Set<Self>()
        let values = saved.split(separator: ",").compactMap { Self(rawValue: String($0)) }
            .filter { seen.insert($0).inserted }
        return values.isEmpty && !saved.isEmpty ? allCases : values
    }
    var title: String {
        switch self {
        case .timer: l("Focus timer", "Temporizador de foco")
        case .rhythm: l("Daily rhythm", "Ritmo diário")
        case .activity: l("Activity chart", "Gráfico de atividade")
        case .breakdown: l("Apps and categories", "Apps e categorias")
        case .sessions: l("Session statistics", "Estatísticas das sessões")
        case .comparison: l("Period comparison", "Comparar períodos")
        }
    }
}

private struct OverviewEditorContent: View {
    @Binding var saved: String
    private var visible: [OverviewSection] { OverviewSection.visible(saved) }
    private var rows: [OverviewSection] { visible + OverviewSection.allCases.filter { !visible.contains($0) } }
    private func save(_ enabled: [OverviewSection]) {
        saved = enabled.map(\.rawValue).joined(separator: ",")
    }
    private func reorder(_ row: OverviewSection, by offset: Int) -> some View {
        let index = visible.firstIndex(of: row) ?? -10
        let target = index + offset
        return Button {
            var next = visible
            guard next.indices.contains(index), next.indices.contains(target) else { return }
            next.swapAt(index, target)
            save(next)
        } label: {
            Image(systemName: offset < 0 ? "chevron.up" : "chevron.down")
                .font(.system(size: 11, weight: .semibold)).frame(width: 24, height: 24)
        }.buttonStyle(HoverButton()).disabled(!visible.indices.contains(target))
            .accessibilityLabel(
                (offset < 0 ? l("Move up", "Mover para cima") : l("Move down", "Mover para baixo")) + " · "
                    + row.title)
    }
    var body: some View {
        ForEach(rows, id: \.self) { row in
            HStack(spacing: 4) {
                Toggle(
                    row.title,
                    isOn: Binding(
                        get: { visible.contains(row) },
                        set: { shown in
                            var enabled = visible.filter { $0 != row }
                            if shown { enabled.append(row) }
                            save(enabled)
                        })
                ).toggleStyle(.checkbox)
                Spacer()
                reorder(row, by: -1)
                reorder(row, by: 1)
                Image(systemName: "line.3.horizontal").foregroundStyle(Color.quiet).draggable(row.rawValue)
            }.dropDestination(for: String.self) { values, _ in
                guard let value = values.first, let source = OverviewSection(rawValue: value), source != row else {
                    return false
                }
                var next = visible.filter { $0 != source }
                next.insert(source, at: next.firstIndex(of: row) ?? next.count)
                save(next)
                return true
            }
        }
    }
}

struct OverviewEditor: View {
    let professional: Bool
    @AppStorage("chartExtraHeight") var extra = 0.0
    @AppStorage("breakdownExtraRows") var rows = 0
    @Binding var saved: String
    @Environment(\.dismiss) private var dismiss
    @AppStorage("boardCanvas") private var canvas = Data()
    @State private var tab = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(l("Customize overview", "Personalizar visão geral")).sectionTitle()
                Spacer()
                Button(l("Done", "Concluir")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Picker(l("Layout", "Layout"), selection: $tab) {
                Text(l("Sections", "Seções")).tag(0)
                Text(l("Free placement", "Posição livre")).tag(1)
                Text(l("Presets", "Painéis")).tag(2)
                Text(l("Appearance", "Aparência")).tag(3)
                if !professional { Text(l("Profiles", "Perfis")).tag(4) }
            }.pickerStyle(.segmented).labelsHidden()
            if tab == 4 && !professional {
                PersonalProfiles(sections: $saved)
            } else if tab == 3 {
                StyleLibrary()
            } else if tab == 1 {
                CanvasEditor(data: $canvas)
            } else if tab == 2 {
                BoardOptions(sections: $saved)
                Divider()
                hint(
                    l(
                        "Export a layout without apps, history or preset names. Import replaces the current layout.",
                        "Exporte sem apps, histórico ou nomes dos painéis. Importar substitui o layout atual."))
                LayoutTransfer(sections: $saved)
            } else {
                Toggle(
                    l("Use the section list", "Usar a lista de seções"),
                    isOn: Binding(
                        get: { !DashboardCanvas.read(canvas).enabled },
                        set: { flag in
                            var value = DashboardCanvas.read(canvas)
                            value.enabled = !flag
                            canvas = value.encoded()
                        }))
                OverviewEditorContent(saved: $saved).disabled(DashboardCanvas.read(canvas).enabled)
                Divider()
                HStack {
                    Label(l("Chart height", "Altura do gráfico"), systemImage: "arrow.up.and.down")
                    Slider(value: $extra, in: -32...240, step: 8).accessibilityLabel(
                        l("Chart height", "Altura do gráfico"))
                }.disabled(DashboardCanvas.read(canvas).enabled)
                Stepper(l("App rows", "Linhas de apps") + " · " + String(5 + rows), value: $rows, in: 0...5)
                Button(l("Restore defaults", "Restaurar padrão")) {
                    saved = OverviewSection.defaults
                    extra = 0
                    rows = 0
                    canvas = Data()
                }
            }
            Spacer(minLength: 0)
        }.frame(width: 632, height: 500, alignment: .topLeading).padding(22)
            .foregroundStyle(Color.ink).background(Color.page)
            .onAppear {
                #if DEBUG
                    if CommandLine.arguments.contains("--preview") {
                        tab = Int(ProcessInfo.processInfo.environment["CHRONA_CANVAS"] ?? "") ?? 0
                    }
                #endif
            }
    }
}
