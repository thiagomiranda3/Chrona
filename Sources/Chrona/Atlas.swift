import Charts
import ChronaCore
import SwiftUI

enum AtlasMode: String, CaseIterable, Identifiable, Sendable {
    case galaxy, network, sankey, calendar, replay, river, race, dial, pixels, compare
    var id: Self { self }
    var title: String {
        switch self {
        case .galaxy: l("App galaxy", "Galáxia de apps")
        case .network: l("App network", "Rede de apps")
        case .sankey: l("Transition flow", "Fluxo de trocas")
        case .calendar: l("Activity calendar", "Calendário de uso")
        case .replay: l("Day replay", "Rever o dia")
        case .river: l("Time river", "Rio do tempo")
        case .race: l("App race", "Corrida dos apps")
        case .dial: l("24-hour clock", "Relógio de 24h")
        case .pixels: l("Year in pixels", "Ano em pixels")
        case .compare: l("Compare periods", "Comparar períodos")
        }
    }
    var icon: String {
        [
            "sparkles", "point.3.connected.trianglepath.dotted", "arrow.triangle.branch", "calendar",
            "play.rectangle", "chart.xyaxis.line", "chart.bar", "clock", "square.grid.3x3",
            "arrow.left.arrow.right",
        ][Self.allCases.firstIndex(of: self)!]
    }
}
struct AtlasData: Sendable {
    var ids: [String]
    var categories: [String]
    var daily = [Date: [String: Double]]()
    var start: Date
    var span: Double
    var ticks = [[String: Double]]()
    var hours = [Session]()
    var days = [Date]()
    var month = false
    init(_ r: Report, anchor: Date, mode: AtlasMode, check: () throws -> Void = Task.checkCancellation) throws {
        try check()
        ids = ranking(r.apps).prefix(10).map(\.key)
        categories = ranking(r.categories).prefix(8).map(\.key)
        let cal = Calendar.current
        let day = cal.dateInterval(of: .day, for: anchor)!
        let year = cal.dateInterval(of: .year, for: anchor)!
        start = r.sessions.first?.start ?? day.start
        span = max(1, (r.sessions.last?.end ?? day.end).timeIntervalSince(start))
        month = span > 100 * 86400
        switch mode {
        case .galaxy, .network, .sankey, .compare:
            return
        case .race:
            try prepareRace(r, check: check)
            return
        case .replay, .dial:
            for (index, row) in r.sessions.enumerated() {
                if index.isMultiple(of: 256) { try check() }
                if row.start >= day.end { break }
                if let clipped = row.clipped(to: day) { hours.append(clipped) }
            }
            return
        case .calendar, .pixels:
            var cursor = year.start
            while cursor < year.end {
                days.append(cursor)
                cursor = cal.date(byAdding: .day, value: 1, to: cursor)!
            }
        case .river:
            break
        }

        var window: DateInterval?
        for (index, row) in r.sessions.enumerated() {
            if index.isMultiple(of: 256) { try check() }
            let category = r.appCategories[row.app] ?? "Other"
            var cursor = row.start
            while cursor < row.end {
                if window?.contains(cursor) != true || window?.end == cursor {
                    try check()
                    window = cal.dateInterval(of: .day, for: cursor)
                }
                guard let interval = window, interval.end > cursor else { break }
                let end = min(interval.end, row.end)
                daily[interval.start, default: [:]][category, default: 0] += end.timeIntervalSince(cursor)
                cursor = end
            }
        }
    }

    private mutating func prepareRace(_ r: Report, check: () throws -> Void) throws {
        var cumulative = [String: Double]()
        var index = 0
        for i in 0...180 {
            try check()
            let t = start.addingTimeInterval(span * Double(i) / 180)
            while index < r.sessions.count, r.sessions[index].end <= t {
                if index.isMultiple(of: 256) { try check() }
                let row = r.sessions[index]
                cumulative[row.app, default: 0] += row.seconds
                index += 1
            }
            var frame = cumulative
            if index < r.sessions.count && r.sessions[index].start < t {
                let row = r.sessions[index]
                frame[row.app, default: 0] += max(0, t.timeIntervalSince(row.start))
            }
            ticks.append(Dictionary(uniqueKeysWithValues: ranking(frame).prefix(8).map { ($0.key, $0.value) }))
        }
    }
}
struct AtlasView: View {
    @ObservedObject var model: Monitor
    let data: Report
    let revision: Int
    let anchor: Date
    let range: DateInterval?
    let filter: UsageFilter?
    @Binding var period: Period
    @AppStorage("hideExport") private var hiddenExport = true
    var exporting = false
    @State private var kind = AtlasMode.galaxy
    @State private var frame = 0.0
    @State private var selected = ""
    @State private var snapshot: AtlasSnapshot?
    @State private var playing = false
    private struct Request: Equatable, Sendable {
        let mode: AtlasMode
        let revision: Int
        let anchor: Date
        let range: DateInterval?
        let filter: UsageFilter?
    }
    private struct Reference: Equatable {
        let request: Request
        let ending: Date
    }
    private var request: Request {
        Request(mode: kind, revision: revision, anchor: anchor, range: range, filter: filter)
    }
    private var reference: Reference? {
        kind == .compare ? Reference(request: request, ending: other) : nil
    }
    @State private var chart: (Request, AtlasData)?
    private var prepared: AtlasData? { chart?.0 == request ? chart?.1 : nil }
    @State private var other = Date().addingTimeInterval(-30 * 86400)
    @State private var breakdown = AtlasComparison()
    @State private var baseline: (Reference, Report, DateInterval)?
    @State private var failedReference: Reference?
    private var comparison: Report? { baseline?.0 == reference ? baseline?.1 : nil }
    @State private var day: Date?
    @Environment(\.accessibilityReduceMotion) var reduce
    func name(_ id: String) -> String {
        if exporting && hiddenExport {
            if let n = prepared?.ids.firstIndex(of: id) { return "App \(n+1)" }
            return l("Other", "Outro")
        }
        return model.apps[id]?.name ?? id
    }
    func color(_ id: String, _ a: AtlasData) -> Color {
        let idx = Int(model.apps[id]?.color ?? "") ?? (a.ids.firstIndex(of: id) ?? 8)
        return palette[abs(idx % palette.count)]
    }
    var lastStep: Double { kind == .replay ? Double(max(1, prepared?.hours.count ?? 1)) : 180 }
    func instant(_ a: AtlasData) -> Date {
        if kind == .replay, !a.hours.isEmpty {
            let n = Int(frame)
            return n < a.hours.count ? a.hours[n].start : a.hours.last!.end
        }
        return a.start.addingTimeInterval(a.span * frame / 180)
    }
    private func readValues(_ chart: AtlasData) {
        playing = false
        snapshot = AtlasSnapshot(kind: kind, report: data, chart: chart, apps: model.apps,
            frame: Int(frame), center: selected, reference: comparison, breakdown: breakdown)
    }
    private var canRead: Bool {
        guard let prepared else { return false }
        if kind == .compare { return comparison != nil && (data.total > 0 || (comparison?.total ?? 0) > 0) }
        return !prepared.ids.isEmpty && !data.sessions.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Menu {
                    ForEach(AtlasMode.allCases) { k in
                        Button {
                            kind = k
                        } label: {
                            Label(k.title, systemImage: k.icon)
                        }
                    }
                } label: {
                    Label(kind.title, systemImage: kind.icon)
                }.frame(width: 210)
                Spacer()
                Button {
                    if let prepared { readValues(prepared) }
                } label: {
                    Label(l("Values", "Valores"), systemImage: "list.bullet.rectangle")
                }.disabled(!canRead)
                Button {
                    if let a = prepared {
                        model.attempt {
                            var copy = self
                            copy.exporting = true
                            try saveCard(copy.render(a), kind.rawValue)
                        }
                    }
                } label: {
                    Label(l("Export PNG", "Exportar PNG"), systemImage: "square.and.arrow.up")
                }.disabled(prepared == nil || (kind == .compare && comparison == nil))
            }
            Toggle(
                kind == .compare && breakdown.group == .categories
                    ? l("Mask category names on PNG exports", "Ocultar nomes das categorias ao exportar PNG")
                    : l("Mask app names on PNG exports", "Ocultar nomes dos apps ao exportar PNG"), isOn: $hiddenExport
            ).font(.callout)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(AtlasMode.allCases) { k in
                        Button {
                            kind = k
                        } label: {
                            Image(systemName: k.icon).font(.title3).frame(width: 46, height: 34).foregroundStyle(
                                kind == k ? Color.sea : Color.quiet
                            ).background(
                                kind == k ? Color.sea.opacity(0.14) : Color.control,
                                in: RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain).help(k.title).accessibilityLabel(k.title).accessibilityAddTraits(
                            kind == k ? .isSelected : [])
                    }
                }
            }
            if kind == .compare {
                DatePicker(
                    l("Compare with period ending", "Comparar ao período que termina em"), selection: $other,
                    in: ...Date(), displayedComponents: .date)
                comparisonControls
            }
            if let a = prepared {
                if (kind == .race || kind == .replay) && !a.ids.isEmpty {
                    HStack {
                        Button {
                            if frame >= lastStep { frame = 0 }
                            playing.toggle()
                        } label: {
                            Image(systemName: playing ? "pause.fill" : "play.fill")
                        }.accessibilityLabel(l("Play or pause", "Reproduzir ou pausar"))
                        Slider(
                            value: Binding(get: { min(lastStep, frame) }, set: { frame = $0 }), in: 0...lastStep
                        ).accessibilityLabel(l("Position", "Posição"))
                        Text(
                            instant(a).formatted(.dateTime.locale(uiLocale).day().month().hour().minute().second())
                        ).monospacedDigit()
                    }
                }
                render(a)
                    #if DEBUG
                        .task(id: "\(kind)-\(revision)") {
                            if model.preview, !a.ids.isEmpty,
                                let path = ProcessInfo.processInfo.environment["CHRONA_CARD"]
                            {
                                try? await Task.sleep(for: .milliseconds(350))
                                if Task.isCancelled { return }
                                var copy = self
                                copy.exporting = true
                                model.attempt {
                                    try cardData(copy.render(a)).write(
                                        to: URL(fileURLWithPath: path), options: .atomic)
                                }
                            }
                        }
                    #endif
            } else {
                ProgressView()
            }
        }.padding(20).surface()
            .sheet(item: $snapshot) { AtlasValues(snapshot: $0) }
            .onChange(of: kind) { setPeriod() }
            .onChange(of: period) {
                if (kind == .replay || kind == .dial) && period != .day { kind = .galaxy }
                if (kind == .calendar || kind == .pixels) && period != .year { kind = .galaxy }
            }
            .onAppear {
                #if DEBUG
                    if model.preview, let arg = ProcessInfo.processInfo.environment["CHRONA_ATLAS"],
                        let k = AtlasMode(rawValue: arg)
                    {
                        if let group = ProcessInfo.processInfo.environment["CHRONA_COMPARE_GROUP"] {
                            breakdown.group = AtlasComparison.Group(rawValue: group) ?? .apps
                            let order = ProcessInfo.processInfo.environment["CHRONA_COMPARE_ORDER"] ?? ""
                            breakdown.order = AtlasComparison.Order(rawValue: order) ?? .duration
                        }
                        kind = k
                    }
                #endif
            }
            .task(id: request) { await prepare(request) }
            .task(id: playing) {
                guard playing else { return }
                while !Task.isCancelled && frame < lastStep {
                    do {
                        try await Task.sleep(for: .milliseconds(reduce ? 600 : (kind == .replay ? 320 : 90)))
                    } catch { return }
                    frame = min(lastStep, floor(frame) + (reduce && kind == .race ? 5 : 1))
                }
                playing = false
            }
            .task(id: reference) { await comparePeriods(reference) }
    }

    private func prepare(_ key: Request) async {
        guard !Task.isCancelled else { return }
        playing = false
        chart = nil
        frame = 0
        selected = ""
        day = nil
        let job = Task.detached(priority: .userInitiated) { [data] in
            try AtlasData(data, anchor: key.anchor, mode: key.mode)
        }
        do {
            let values = try await withTaskCancellationHandler {
                try await job.value
            } onCancel: { job.cancel() }
            guard !Task.isCancelled, key == request else { return }
            chart = (key, values)
            frame = kind == .race ? 180 : 0
            #if DEBUG
                previewValues()
            #endif
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled, key == request { model.errorMessage = error.localizedDescription }
        }
    }

    private func comparePeriods(_ key: Reference?) async {
        guard !Task.isCancelled else { return }
        baseline = nil
        failedReference = nil
        guard let key else { return }
        let cal = Calendar.current
        let end = cal.dateInterval(of: .day, for: key.ending)!.end
        let count = max(
            1,
            cal.dateComponents(
                [.day], from: cal.startOfDay(for: range?.start ?? data.sessions.first?.start ?? anchor),
                to: cal.startOfDay(for: range?.displayEnd ?? data.sessions.last?.end ?? anchor)
            ).day! + 1)
        let interval = DateInterval(start: cal.date(byAdding: .day, value: -count, to: end)!, end: end)
        let db = model.store
        let job = Task.detached(priority: .utility) { [filter] in
            try Task.checkCancellation()
            return try db.comparison(in: interval, filter: filter)
        }
        do {
            let totals = try await withTaskCancellationHandler {
                try await job.value
            } onCancel: { job.cancel() }
            guard !Task.isCancelled, key == reference else { return }
            baseline = (key, totals, interval)
            #if DEBUG
                previewValues()
            #endif
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled, key == reference {
                failedReference = key
                model.errorMessage = error.localizedDescription
            }
        }
    }

    #if DEBUG
        private func previewValues() {
            if model.preview, let values = prepared, !values.ids.isEmpty, snapshot == nil,
                kind != .compare || comparison != nil,
                ProcessInfo.processInfo.environment["CHRONA_VALUES"] == "1",
                ProcessInfo.processInfo.environment["CHRONA_ATLAS"] == kind.rawValue
            {
                readValues(values)
            }
        }
    #endif

    func setPeriod() {
        playing = false
        frame = kind == .race ? 180 : 0
        day = nil
        selected = ""
        switch kind {
        case .calendar, .pixels: period = .year
        case .replay, .dial: period = .day
        case .river, .race: if period == .day { period = .thirty }
        default: break
        }
    }
    func render(_ a: AtlasData) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(kind.title).sectionTitle()
                Spacer()
                if kind == .compare {
                    Text(breakdown.group == .apps ? l("Apps", "Apps") : l("Categories", "Categorias"))
                        .foregroundStyle(Color.quiet)
                } else {
                    Text(data.total.elapsed).monospacedDigit().foregroundStyle(Color.quiet)
                }
            }
            if kind != .compare && (data.sessions.isEmpty || a.ids.isEmpty) {
                hint(l("No activity in this period.", "Sem atividade neste período."))
            } else {
                switch kind {
                case .galaxy, .network: network(a)
                case .sankey: flow(a)
                case .calendar, .pixels: pixels(a)
                case .river: river(a)
                case .race: race(a)
                case .replay, .dial: clock(a)
                case .compare: compare()
                }
            }
        }
    }
    func links(_ x: String, _ y: String) -> Int { (data.edges[x]?[y] ?? 0) + (data.edges[y]?[x] ?? 0) }
    private func coordinates(_ size: CGSize, center: String, outer: [String]) -> [CGPoint] {
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)
        let peak = max(1, outer.map { links(center, $0) }.max() ?? 0)
        var result = [mid]
        for (i, key) in outer.enumerated() {
            let angle = 2 * CGFloat.pi * CGFloat(i) / CGFloat(outer.count)
            let ratio = CGFloat(links(center, key)) / CGFloat(peak)
            let factor: CGFloat = kind == .network ? 1 : 1 - 0.28 * ratio
            let x = mid.x + cos(angle) * (mid.x - 66) * factor
            let y = mid.y + sin(angle) * (mid.y - 52) * factor
            result.append(CGPoint(x: x, y: y))
        }
        return result
    }
    private func connections(_ a: AtlasData, ids: [String], points: [CGPoint]) -> some View {
        PlotCanvas { ctx, size in
            let w = size.width
            let h = size.height
            if kind == .galaxy {
                for factor: CGFloat in [0.52, 0.76, 1.0] {
                    let rect = CGRect(x: 0, y: 0, width: w, height: h).insetBy(
                        dx: w / 2 - (w / 2 - 66) * factor, dy: h / 2 - (h / 2 - 52) * factor)
                    ctx.stroke(
                        Path(ellipseIn: rect), with: .color(Color.quiet.opacity(0.25)),
                        style: StrokeStyle(lineWidth: 1, dash: [3, 6]))
                }
            }
            for i in ids.indices where i == 0 || kind == .network {
                for j in ids.indices where j > i {
                    let count = links(ids[i], ids[j])
                    if count > 0 {
                        var path = Path()
                        path.move(to: points[i])
                        path.addLine(to: points[j])
                        ctx.stroke(
                            path, with: .color(color(ids[j], a).opacity(i == 0 ? 0.48 : 0.2)),
                            lineWidth: CGFloat(min(7, 1 + log(Double(count)))))
                    }
                }
            }
        }

    }
    private func planet(_ id: String, _ a: AtlasData, center: String, peak: Double) -> some View {
        let shade = color(id, a)
        let seconds = data.apps[id, default: 0]
        let size: CGFloat = 22 + 38 * CGFloat(sqrt(seconds / peak))
        let label = "\(name(id)) · \(seconds.elapsed)"
        let note = "\(label) · \(links(id,center)) ↔"
        return Button {
            selected = id
        } label: {
            ZStack {
                Circle().fill(
                    RadialGradient(
                        colors: [shade, shade.opacity(0.66)], center: .topLeading, startRadius: 1,
                        endRadius: size)
                ).frame(width: size, height: size)
                    .shadow(color: shade.opacity(0.24), radius: 9)
                if id == center { Image(systemName: "scope").foregroundStyle(.white) }
            }.overlay(alignment: .bottom) {
                Text(name(id)).lineLimit(1).font(.caption.bold()).padding(.horizontal, 5).background(
                    Color.surface.opacity(0.93), in: Capsule()
                ).frame(width: 114).offset(y: 18)
            }
        }.buttonStyle(.plain).help(note).accessibilityLabel(label)
    }
    func network(_ a: AtlasData) -> some View {
        let center = selected.isEmpty ? a.ids[0] : selected
        let outer = a.ids.filter { $0 != center }.sorted { links($0, center) > links($1, center) }
        let ids = [center] + outer
        let peakTime = max(1, data.apps[a.ids[0]] ?? 1)
        let count = outer.reduce(0) { $0 + links(center, $1) }
        let total = data.apps[center, default: 0].elapsed
        let summary = "\(name(center)) · \(total) · \(count) " + l("switches shown", "trocas exibidas")
        return VStack(alignment: .leading, spacing: 12) {
            GeometryReader { box in
                let points = coordinates(box.size, center: center, outer: outer)
                connections(a, ids: ids, points: points)
                ForEach(ids.indices, id: \.self) { i in
                    planet(ids[i], a, center: center, peak: peakTime).position(points[i])
                }
            }.frame(height: 370)
            Text(summary).fontWeight(.medium)
            hint(
                kind == .galaxy
                    ? l(
                        "Select a planet to center it. Larger means more time. Closer means more switches with the center.",
                        "Selecione um planeta para centralizar. Tamanho indica tempo e proximidade indica mais trocas com o centro."
                    )
                    : l(
                        "Thicker links indicate more switches in either direction between the top ten apps.",
                        "Linhas mais grossas indicam mais trocas nos dois sentidos entre os dez apps principais."))
        }
    }
    func flow(_ a: AtlasData) -> some View {
        let ids = a.ids
        let total = ids.reduce(0) { sum, x in sum + ids.reduce(0) { $0 + (data.edges[x]?[$1] ?? 0) } }
        return VStack(alignment: .leading) {
            PlotCanvas { ctx, box in
                let w = box.width
                let h = box.height
                let gap = 12.0
                let scale = (h - gap * Double(ids.count)) / Double(max(1, total))
                var left = 0.0
                var right = 0.0
                var offsets = [String: Double]()
                for id in ids {
                    let outgoing = ids.reduce(0) { $0 + (data.edges[id]?[$1] ?? 0) }
                    let incoming = ids.reduce(0) { $0 + (data.edges[$1]?[id] ?? 0) }
                    offsets[id] = right
                    for (x, y, count) in [(109.0, left, outgoing), (w - 114, right, incoming)] {
                        let dy = Double(count) * scale
                        ctx.fill(Path(CGRect(x: x, y: y, width: 5, height: dy)), with: .color(color(id, a)))
                        if count > 0 {
                            ctx.draw(
                                Text(String(name(id).prefix(14))).font(.caption),
                                at: CGPoint(x: x < 120 ? 50 : w - 50, y: y + dy / 2))
                        }
                    }
                    left += Double(outgoing) * scale + gap
                    right += Double(incoming) * scale + gap
                }
                left = 0
                for id in ids {
                    for target in ids {
                        let width = Double(data.edges[id]?[target] ?? 0) * scale
                        if width == 0 { continue }
                        let top = offsets[target]!
                        var path = Path()
                        path.move(to: CGPoint(x: 114, y: left + width / 2))
                        path.addCurve(
                            to: CGPoint(x: w - 114, y: top + width / 2),
                            control1: CGPoint(x: w * 0.47, y: left + width / 2),
                            control2: CGPoint(x: w * 0.53, y: top + width / 2))
                        ctx.stroke(path, with: .color(color(id, a).opacity(0.42)), lineWidth: width)
                        left += width
                        offsets[target] = top + width
                    }
                    left += gap
                }
            }.frame(height: 350)
            hint(
                "\(total) "
                    + l(
                        "directed switches among the top ten apps. Read from left to right.",
                        "trocas entre os dez apps principais. Leia da esquerda para a direita."))
            if !exporting || !hiddenExport {
                ForEach(
                    data.transitions.keys.sorted { data.transitions[$0]! > data.transitions[$1]! }.prefix(5),
                    id: \.self
                ) { key in studioValue(key, "\(data.transitions[key]!)×", "arrow.right", .sky) }
            }
        }
    }
    func pixel(_ date: Date, _ a: AtlasData, _ d: CGFloat, _ top: Double) -> some View {
        let activity = data.daily[date, default: 0]
        let cat = a.leadingCategory(date)
        let hue = kind == .calendar ? Color.sea.opacity(0.18 + 0.82 * activity / top) : shade(cat)
        return RoundedRectangle(cornerRadius: 2).fill(activity > 0 ? hue : Color.control)
            .frame(width: max(1, d - 2), height: 16).overlay(
                RoundedRectangle(cornerRadius: 2).stroke(date == self.day ? Color.ink : Color.clear))
    }
    func pixels(_ a: AtlasData) -> some View {
        let top = max(1, data.daily.values.max() ?? 0)
        let cal = Calendar.current
        let offset = (cal.component(.weekday, from: a.days[0]) - cal.firstWeekday + 7) % 7
        let columns = Int(ceil(Double(offset + a.days.count) / 7))
        return VStack(alignment: .leading, spacing: 14) {
            Text(String(cal.component(.year, from: anchor))).font(.title.bold())
            if exporting {
                YearGrid.months(from: a.days[0], year: anchor)
                // Static shapes also render in ImageRenderer on Intel.
                GeometryReader { box in
                    let d = box.size.width / CGFloat(columns)
                    ForEach(a.days.indices, id: \.self) { n in
                        let x = CGFloat((offset + n) / 7) * d + d / 2
                        let y = CGFloat((offset + n) % 7) * 19 + 9
                        pixel(a.days[n], a, d, top).position(x: x, y: y)
                    }
                }.frame(height: 133)
            } else {
                let leading = Dictionary(uniqueKeysWithValues: a.days.compactMap { date -> (Date, String)? in
                    let category = a.leadingCategory(date)
                    return category.isEmpty ? nil : (date, category)
                })
                YearGrid(daily: data.daily, year: anchor, categories: leading, colorByCategory: kind == .pixels) {
                    day = $0
                }
            }
            if let day {
                studioValue(
                    l("Selected · ", "Seleção · ") + studioDate(day),
                    data.daily[day, default: 0].elapsed + " · "
                        + categoryName(a.leadingCategory(day)), "calendar")
            }
            if kind == .pixels {
                legend(a)
            } else if exporting {
                hint(l("Each column is a week. Stronger color means more use.",
                       "Cada coluna é uma semana. A intensidade indica o uso."))
            } else {
                hint(
                    l(
                        "Each column is a week. Darker squares indicate more use. Select a day.",
                        "Cada coluna é uma semana. A intensidade indica o uso. Selecione um dia."))
            }
        }
    }
    func legend(_ a: AtlasData) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)]) {
            ForEach(a.categories, id: \.self) { id in
                Label(categoryName(id), systemImage: "circle.fill").foregroundStyle(shade(id)).font(.callout)
            }
        }
    }
    func river(_ a: AtlasData) -> some View {
        let dates = a.riverDates
        let axis = dates.keys.sorted()
        return VStack(alignment: .leading) {
            Chart {
                ForEach(a.categories, id: \.self) { key in
                    ForEach(axis, id: \.self) { date in
                        let seconds = a.riverSeconds(key, days: dates[date] ?? [])
                        AreaMark(
                            x: .value(l("Date", "Data"), date), y: .value("h", seconds / 3600),
                            series: .value(l("Group", "Grupo"), categoryName(key))
                        ).foregroundStyle(shade(key).opacity(0.85)).interpolationMethod(.monotone)
                    }
                }
            }.frame(height: 290)
            hint(
                a.month
                    ? l("Hours by month · top categories", "Horas por mês · principais categorias")
                    : l("Hours by active day · top categories", "Horas por dia ativo · principais categorias"))
            legend(a)
        }
    }
    func race(_ a: AtlasData) -> some View {
        let rows = ranking(a.ticks[min(Int(frame), a.ticks.count - 1)])
        return VStack(spacing: 16) {
            ForEach(rows, id: \.key) { row in
                HStack {
                    Text(name(row.key)).frame(width: 140, alignment: .leading)
                    Track(ratio: row.value / max(1, rows.first?.value ?? 0), color: color(row.key, a))
                    Text(row.value.elapsed).frame(width: 95, alignment: .trailing)
                }
            }
        }.animation(reduce ? nil : .linear(duration: 0.09), value: frame).frame(minHeight: 310, alignment: .top)
    }
    func clock(_ a: AtlasData) -> some View {
        let interval = Calendar.current.dateInterval(of: .day, for: anchor)!
        let instant = instant(a)
        let row = a.hours.first { $0.start <= instant && $0.end > instant }
        return HStack {
            ZStack {
                PlotCanvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    for s in a.hours {
                        if kind == .replay && s.start > instant { break }
                        let end = kind == .replay ? min(s.end, instant) : s.end
                        let rotation = 360 / interval.duration
                        var path = Path()
                        path.addArc(
                            center: c, radius: 115,
                            startAngle: .degrees(s.start.timeIntervalSince(interval.start) * rotation - 90),
                            endAngle: .degrees(end.timeIntervalSince(interval.start) * rotation - 90),
                            clockwise: false)
                        ctx.stroke(path, with: .color(color(s.app, a)), lineWidth: 31)
                    }
                    for hour in stride(from: 0, to: 24, by: 3) {
                        if let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: anchor)
                        {
                            let angle = date.timeIntervalSince(interval.start) / interval.duration * 2 * Double.pi
                            ctx.draw(
                                Text("\(hour)").font(.caption),
                                at: CGPoint(x: c.x + sin(angle) * 149, y: c.y - cos(angle) * 149))
                        }
                    }
                }
                Text(
                    kind == .dial
                        ? a.hours.reduce(0) { $0 + $1.seconds }.elapsed
                        : row.map { name($0.app) } ?? l("End", "Fim")
                ).font(.title2.bold()).frame(width: 165)
            }.frame(width: 330, height: 330)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(a.ids, id: \.self) { id in
                    studioValue(name(id), data.apps[id, default: 0].elapsed, "circle.fill", color(id, a))
                }
            }
        }
    }
    private var comparisonControls: some View {
        HStack {
            Picker(l("Group by", "Agrupar por"), selection: $breakdown.group) {
                Text(l("Apps", "Apps")).tag(AtlasComparison.Group.apps)
                Text(l("Categories", "Categorias")).tag(AtlasComparison.Group.categories)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 225)
                .accessibilityLabel(l("Group by", "Agrupar por"))
            Spacer()
            Picker(l("Order", "Ordem"), selection: $breakdown.order) {
                Text(l("Most time", "Mais tempo")).tag(AtlasComparison.Order.duration)
                Text(l("Largest increases", "Maiores aumentos")).tag(AtlasComparison.Order.increase)
                Text(l("Largest decreases", "Maiores quedas")).tag(AtlasComparison.Order.decrease)
            }.frame(width: 230)
        }
    }

    private func comparisonDates(_ interval: DateInterval?) -> String {
        guard let interval else { return l("All time", "Todo o período") }
        let end = interval.displayEnd
        if Calendar.current.isDate(interval.start, inSameDayAs: end) {
            return interval.start.formatted(.dateTime.locale(uiLocale).day().month().year())
        }
        return (interval.start..<end).formatted(.interval.year().month().day().locale(uiLocale))
    }

    @ViewBuilder private func compare() -> some View {
        if let comparison {
            let total = AtlasComparison.Change(id: "", selected: data.total, baseline: comparison.total)
            let rows = breakdown.rows(data, comparison)
            if let interval = baseline?.2 {
                HStack {
                    Circle().fill(Color.wave).frame(width: 8, height: 8)
                    Text(l("Selected", "Seleção") + " · " + comparisonDates(range))
                    Circle().fill(Color.lilac).frame(width: 8, height: 8)
                    Text(l("Comparison", "Comparação") + " · " + comparisonDates(interval))
                }.font(.callout).foregroundStyle(Color.quiet)
            }
            HStack {
                stat(l("Selected", "Seleção"), total.selected.preciseElapsed, "calendar")
                stat(l("Comparison", "Comparação"), total.baseline.preciseElapsed, "calendar.badge.clock")
                stat(l("Total change", "Variação total"), total.precise, "plusminus")
            }
            if data.total == 0 || comparison.total == 0 {
                hint(l("An empty period means no recorded activity.", "Um período vazio indica ausência de registros."))
            }
            if rows.isEmpty {
                hint(l("No matching changes.", "Nenhuma variação para este filtro."))
            } else {
                ForEach(Array(rows.prefix(12).enumerated()), id: \.element.id) { index, row in
                    comparisonRow(row, number: index + 1)
                }
                if rows.count > 12 && !exporting {
                    hint(l("Open Values for all results.", "Abra Valores para ver todos os resultados."))
                }
            }
        } else if failedReference == reference {
            hint(l("Unable to load the comparison.", "Não foi possível carregar a comparação."))
        } else {
            ProgressView().controlSize(.small)
        }
    }

    private func comparisonRow(_ row: AtlasComparison.Change, number: Int) -> some View {
        let title: String
        if exporting && hiddenExport {
            title = (breakdown.group == .apps ? "App " : l("Category ", "Categoria ")) + String(number)
        } else {
            title = breakdown.group == .apps ? name(row.id) : categoryName(row.id)
        }
        let scale = max(1, row.selected, row.baseline)
        return HStack {
            Text(verbatim: title).lineLimit(1).frame(width: 128, alignment: .leading).help(title)
            VStack(spacing: 4) {
                Track(ratio: row.selected / scale)
                Track(ratio: row.baseline / scale, color: .lilac)
            }
            Text(row.selected.elapsed + " / " + row.baseline.elapsed)
                .frame(width: 154, alignment: .trailing)
            Text(row.difference).fontWeight(.semibold).frame(width: 87, alignment: .trailing)
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(row.accessibleDescription)
    }
}
