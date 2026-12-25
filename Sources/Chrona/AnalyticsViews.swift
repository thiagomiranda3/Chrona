import Charts
import ChronaCore
import SwiftUI

let palette: [Color] = [.teal, .indigo, .orange, .blue, .pink, .green, .purple, .cyan, .yellow, .mint]
func panel<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 14) {
        Text(title).font(.headline)
        content()
    }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.quaternary))
}
func stat(_ name: String, _ value: String, _ icon: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
        Label(name, systemImage: icon).foregroundStyle(.secondary).lineLimit(1)
        Text(value).font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
            .minimumScaleFactor(0.6).lineLimit(1)
    }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(
        .background, in: RoundedRectangle(cornerRadius: 14))
}
func ranking(_ map: [String: Double]) -> [(key: String, value: Double)] {
    map.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
}

extension Dashboard {
    func bars(_ values: [String: Double], limit: Int = 12, selectable: Bool = true) -> some View {
        let top = ranking(values)
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(top.prefix(limit)), id: \.key) { item in
                Button {
                    if selectable { filter = filter == item.key ? "" : item.key }
                } label: {
                    HStack {
                        if model.apps[item.key] != nil {
                            AppBadge(id: item.key, model: model)
                        } else {
                            Text(item.key.isEmpty ? "—" : item.key).lineLimit(1)
                        }
                        Spacer()
                        ProgressView(value: item.value, total: max(1, top.first?.value ?? 1)).tint(.teal).frame(
                            maxWidth: 120)
                        Text(item.value.elapsed).monospacedDigit().frame(width: 85, alignment: .trailing)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
    var overview: some View {
        Group {
            HStack {
                stat(l("Active time", "Tempo ativo"), data.total.elapsed, "clock")
                stat(l("Focus", "Concentração"), data.focusSeconds.elapsed, "scope")
                stat(l("Switches", "Trocas"), "\(data.switches)", "arrow.left.arrow.right")
                stat(l("Apps", "Apps"), "\(data.apps.count)", "square.stack")
            }
            if data.sessions.isEmpty && !loading {
                ContentUnavailableView(
                    l("No activity in this period", "Sem atividade neste período"), systemImage: "clock",
                    description: Text(
                        l(
                            "Use another app and return here. Chrona excludes itself.",
                            "Use outro aplicativo e volte. O Chrona se exclui da contagem.")))
            } else {
                panel(l("Activity · minutes", "Atividade · minutos")) {
                    if period == .day {
                        Chart(Array(0..<24), id: \.self) { hour in
                            BarMark(x: .value("Hour", hour), y: .value("Minutes", (data.hourly[hour] ?? 0) / 60))
                                .foregroundStyle(.teal.gradient).cornerRadius(4)
                        }.frame(height: 165)
                    } else {
                        trends
                    }
                }
                HStack(alignment: .top, spacing: 16) {
                    panel(l("Top applications", "Aplicativos principais")) { bars(data.apps, limit: 7) }
                    panel(Page.categories.title) { donut }
                }
                HStack {
                    stat(l("Longest visit", "Maior sessão"), data.longest.elapsed, "timer")
                    stat(
                        l("Average visit", "Sessão média"),
                        (data.total / Double(max(1, data.sessions.count))).elapsed, "hourglass")
                    stat(l("Active days", "Dias ativos"), "\(data.daily.count)", "calendar")
                }
                comparison
            }
        }
    }
    var trends: some View {
        Chart(data.daily.keys.sorted(), id: \.self) { day in
            let y = (data.daily[day] ?? 0) / 60
            AreaMark(x: .value("Day", day), y: .value("Minutes", y)).foregroundStyle(
                .linearGradient(
                    colors: [.teal.opacity(0.4), .teal.opacity(0.03)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Day", day), y: .value("Minutes", y)).foregroundStyle(.teal).symbol(.circle)
        }.frame(height: 165)
    }
    var donut: some View {
        VStack {
            Chart(ranking(data.categories), id: \.key) { item in
                SectorMark(angle: .value("Duration", item.value), innerRadius: .ratio(0.68), angularInset: 1.4)
                    .cornerRadius(3).foregroundStyle(by: .value("Category", item.key))
            }.chartLegend(position: .trailing).frame(height: 160)
            bars(data.categories, limit: 4)
        }
    }
    var applications: some View {
        panel(l("Select an app to edit its rules", "Selecione um app para editar as regras")) {
            ForEach(
                model.apps.values.sorted { data.apps[$0.id, default: 0] > data.apps[$1.id, default: 0] }, id: \.id
            ) { app in
                HStack {
                    Button {
                        editing = app
                    } label: {
                        AppBadge(id: app.id, model: model)
                    }.buttonStyle(.plain)
                    if app.ignored { Image(systemName: "eye.slash") }
                    Text(app.category).foregroundStyle(.secondary)
                    Spacer()
                    Text(data.apps[app.id, default: 0].elapsed).monospacedDigit()
                    Button {
                        filter = app.id
                        page = .overview
                    } label: {
                        Image(systemName: "chart.bar")
                    }
                    Button {
                        editing = app
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }.help(app.id)
                Divider()
            }
        }
    }
    var journey: some View {
        Group {
            Text(
                l(
                    "First and last recorded use within the selected dates. A return follows at least one full day away.",
                    "Primeiro e último uso no período. Um retorno ocorre após pelo menos um dia inteiro sem uso.")
            ).foregroundStyle(.secondary)
            ForEach(ranking(data.apps), id: \.key) { item in
                if let j = data.journeys[item.key] {
                    panel(model.apps[item.key]?.name ?? item.key) {
                        HStack {
                            Text(j.first.formatted())
                            Image(systemName: "arrow.right")
                            Text(j.last.formatted())
                            Spacer()
                            Text(j.seconds.elapsed).bold()
                            Button(l("Explore", "Explorar")) {
                                filter = item.key
                                page = .overview
                            }
                        }
                        HStack(spacing: 18) {
                            Text("\(j.days) " + l("active days", "dias ativos"))
                            Text("\(j.visits) " + l("visits", "sessões"))
                            Text("\(j.gaps.count) " + l("returns", "retornos"))
                            Text(l("Longest gap", "Maior pausa") + " · \(j.longestAbsence)d")
                            Text(l("Last used", "Último uso") + " · \(j.daysSinceUse)d")
                        }.foregroundStyle(.secondary)
                        if !j.gaps.isEmpty {
                            DisclosureGroup(l("Return dates", "Datas de retorno")) {
                                ForEach(j.gaps, id: \.self) { Text($0.formatted()) }
                            }
                        }
                    }
                }
            }
        }
    }
    func dayGroup(_ title: String, _ group: DayGroup) -> some View {
        let dayCount: String = String(group.days) + l(" days", " dias")
        let share: String = group.share.formatted(.percent.precision(.fractionLength(1)))
        let caption: String = [dayCount, group.seconds.elapsed, share].joined(separator: " · ")
        return panel(title) {
            Text(group.average.elapsed).font(.largeTitle).monospacedDigit()
            Text(l("per active day", "por dia ativo")).foregroundStyle(.secondary)
            Text(caption)
            Divider()
            bars(group.apps, limit: 10)
        }
    }
    var weekend: some View {
        Group {
            Text(
                l(
                    "Averages exclude days without recorded activity. Configure workdays in Settings.",
                    "As médias excluem dias sem atividade registrada. Configure os dias úteis em Ajustes.")
            ).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 16) {
                dayGroup(l("Workdays", "Dias úteis"), data.weekdays)
                dayGroup(l("Days off", "Folgas"), data.weekends)
            }
            if data.weekdays.days > 0 && data.weekends.days > 0 {
                let change = data.weekends.average / data.weekdays.average - 1
                stat(
                    l("Days off vs workdays · daily average", "Folgas vs dias úteis · média diária"),
                    change.formatted(.percent.precision(.fractionLength(1))), "arrow.up.arrow.down")
            }
            panel(l("Daily activity · minutes", "Atividade diária · minutos")) { trends }
        }
    }
    var categories: some View {
        Group {
            panel(Page.categories.title) { donut }
            if !data.apps.isEmpty {
                panel(l("App share · top 20", "Participação · 20 principais")) {
                    Tiles(values: data.apps, model: model, selection: $filter)
                }
            }
            panel(l("Categories by hour · minutes", "Categorias por hora · minutos")) { CategoryHours(data: data) }
            panel("Tags") { bars(data.tags) }
            panel(l("Productivity", "Produtividade")) { bars(data.ratings, selectable: false) }
            if !data.domains.isEmpty { panel(l("Domains", "Domínios")) { bars(data.domains, selectable: false) } }
        }
    }
    var activity: some View {
        Group {
            panel(l("Activity calendar", "Calendário de atividade")) {
                HStack {
                    Text(String(Calendar.current.component(.year, from: anchor)))
                    Spacer()
                    if period != .year { Button(l("Show full year", "Mostrar ano inteiro")) { period = .year } }
                }
                YearGrid(daily: data.daily, year: anchor) { day in
                    anchor = day
                    period = .day
                    page = .timeline
                }
            }
            panel(l("Activity by hour", "Atividade por hora")) {
                HStack(spacing: 3) {
                    Color.clear.frame(width: 108, height: 1)
                    ForEach(0..<24, id: \.self) { hour in
                        Text(hour % 4 == 0 ? "\(hour)" : "").font(.caption.monospaced()).frame(maxWidth: .infinity)
                    }
                }
                let peak = data.heat.values.flatMap { $0.values }.max() ?? 1
                ForEach(data.daily.keys.sorted(by: >), id: \.self) { day in
                    HStack(spacing: 3) {
                        Text(day.formatted(date: .abbreviated, time: .omitted)).frame(
                            width: 108, alignment: .leading)
                        ForEach(0..<24, id: \.self) { hour in
                            let seconds = data.heat[day]?[hour] ?? 0
                            RoundedRectangle(cornerRadius: 3).fill(.teal.opacity(0.07 + 0.93 * seconds / peak))
                                .frame(height: 18)
                                .help("\(hour)h · " + seconds.elapsed)
                        }
                    }.onTapGesture {
                        anchor = day
                        period = .day
                        page = .timeline
                    }
                }
            }
        }
    }
    var focusView: some View {
        Group {
            HStack {
                stat(l("Focus blocks", "Blocos"), "\(data.focus.count)", "scope")
                stat(l("Context changes", "Mudanças de contexto"), "\(data.interruptions)", "arrow.triangle.swap")
                stat(l("Quick returns", "Retornos"), "\(data.returns)", "arrow.uturn.backward")
            }
            panel(l("Uninterrupted blocks", "Blocos contínuos")) {
                Text(
                    l(
                        "Consecutive sessions in one app or focus group, at least ",
                        "Sessões consecutivas no mesmo app ou grupo, mínimo de ") + "\(model.focus) min"
                ).foregroundStyle(.secondary)
                ForEach(data.focus, id: \.start) { item in
                    HStack {
                        Text(item.start.formatted())
                        Spacer()
                        Text(item.duration.elapsed)
                    }
                }
            }
            if data.switches > 0 {
                panel(l("App transitions · top seven", "Transições · sete principais")) {
                    TransitionFlow(data: data, model: model)
                }
            }
            panel(l("Most frequent switches", "Trocas frequentes")) {
                Chart(data.transitions.sorted { $0.value > $1.value }.prefix(8), id: \.key) { entry in
                    BarMark(x: .value("Count", entry.value), y: .value("Transition", entry.key)).foregroundStyle(
                        .teal.gradient)
                }.frame(height: 160)
                ForEach(data.transitions.sorted { $0.value > $1.value }.prefix(15), id: \.key) { item in
                    HStack {
                        Text(item.key)
                        Spacer()
                        Text("\(item.value)")
                    }
                }
            }
            panel(l("Session lengths", "Duração das sessões")) {
                Chart(0..<5, id: \.self) { n in
                    BarMark(
                        x: .value("Range", ["<10s", "10–59s", "1–5m", "5–25m", "25m+"][n]),
                        y: .value("Count", data.histogram[n])
                    ).foregroundStyle(.teal)
                }.frame(height: 140)
            }
        }
    }
    var comparison: some View {
        panel(l("Period comparison", "Comparar períodos")) {
            if range != nil {
                HStack {
                    Toggle(l("Custom start", "Início personalizado"), isOn: $customCompare)
                    if customCompare {
                        DatePicker("", selection: $compareDate, displayedComponents: .date).labelsHidden()
                    }
                    Spacer()
                    Text(prior.total.elapsed + " → " + data.total.elapsed).bold()
                }
                ForEach(ranking(data.categories), id: \.key) { item in
                    let old = prior.categories[item.key, default: 0]
                    HStack {
                        Text(item.key)
                        Spacer()
                        Text(old.elapsed + " → " + item.value.elapsed)
                        if old > 0 {
                            Text((item.value / old - 1).formatted(.percent.precision(.fractionLength(1))))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Text(l("Choose a shorter range to compare.", "Escolha um intervalo para comparar."))
            }
        }
    }
    var insights: some View {
        Group {
            comparison
            panel(l("Patterns in this period", "Padrões neste período")) {
                if let hour = data.peak {
                    Text(
                        l("Peak activity", "Pico de uso") + " · \(hour)h · "
                            + data.hourly[hour, default: 0].elapsed)
                }
                if let day = data.daily.max(by: { $0.value < $1.value }) {
                    Text(
                        l("Most active day", "Dia mais ativo") + " · "
                            + day.key.formatted(date: .abbreviated, time: .omitted) + " · " + day.value.elapsed)
                }
                Text(l("Visits under 10 seconds", "Visitas abaixo de 10 segundos") + " · \(data.histogram[0])")
                Text(
                    l("Average per active day", "Média por dia ativo") + " · "
                        + (data.total / Double(max(1, data.daily.count))).elapsed)
                if let s = data.sessions.first, let e = data.sessions.last {
                    Text(s.start.formatted() + " → " + e.end.formatted())
                    Text(
                        l("Time without tracked sessions", "Tempo sem sessões registradas") + " · "
                            + (data.span - data.total).elapsed)
                }
            }
        }
    }
}

struct Tiles: View {
    let values: [String: Double]
    @ObservedObject var model: Monitor
    @Binding var selection: String
    struct Tile: Identifiable {
        let id: String
        let rect: CGRect
        let color: Color
    }
    func layout(_ size: CGSize) -> [Tile] {
        var result: [Tile] = []
        func split(_ rows: ArraySlice<(key: String, value: Double)>, _ rect: CGRect) {
            guard let first = rows.first else { return }
            if rows.count == 1 {
                let index = Int(model.apps[first.key]?.color ?? "") ?? result.count
                result.append(Tile(id: first.key, rect: rect, color: palette[max(0, index) % palette.count]))
                return
            }
            let sum = rows.reduce(0) { $0 + $1.value }
            var part = 0.0
            var n = 0
            for item in rows.dropLast() {
                part += item.value
                n += 1
                if part >= sum / 2 { break }
            }
            let wide = rect.width >= rect.height
            let (a, b) = rect.divided(
                atDistance: (wide ? rect.width : rect.height) * part / sum, from: wide ? .minXEdge : .minYEdge)
            split(rows.prefix(n), a)
            split(rows.dropFirst(n), b)
        }
        split(ranking(values).prefix(20), CGRect(origin: .zero, size: size))
        return result
    }
    var body: some View {
        GeometryReader { proxy in
            ForEach(layout(proxy.size)) { tile in
                let name = model.apps[tile.id]?.name ?? tile.id
                let duration = values[tile.id, default: 0].elapsed
                Button {
                    selection = selection == tile.id ? "" : tile.id
                } label: {
                    RoundedRectangle(cornerRadius: 8).fill(tile.color.opacity(0.35))
                        .overlay {
                            if tile.rect.width > 65 && tile.rect.height > 42 {
                                VStack {
                                    Text(name).bold().lineLimit(1)
                                    Text(duration).font(.caption)
                                }.padding(4)
                            }
                        }
                }.buttonStyle(.plain)
                    .frame(width: max(0, tile.rect.width - 3), height: max(0, tile.rect.height - 3))
                    .position(x: tile.rect.midX, y: tile.rect.midY)
                    .help(name + " · " + duration).accessibilityLabel(name + " " + duration)
            }
        }.frame(height: 230)
    }
}

struct YearGrid: View {
    let daily: [Date: Double]
    let year: Date
    let choose: (Date) -> Void
    var body: some View {
        let cal = Calendar.current
        let bounds = cal.dateInterval(of: .year, for: year)!
        let start = cal.dateInterval(of: .weekOfYear, for: bounds.start)!.start
        let peak = daily.values.max() ?? 1
        let count = (cal.dateComponents([.day], from: start, to: bounds.end).day! + 6) / 7
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { column in
                VStack(spacing: 2) {
                    ForEach(0..<7, id: \.self) { row in
                        let day = cal.date(byAdding: .day, value: column * 7 + row, to: start)!
                        let seconds = daily[day, default: 0]
                        let valid = day >= bounds.start && day < bounds.end
                        Button {
                            choose(day)
                        } label: {
                            RoundedRectangle(cornerRadius: 2).fill(
                                .teal.opacity(valid ? 0.09 + 0.9 * seconds / peak : 0)
                            ).aspectRatio(1, contentMode: .fit)
                        }.buttonStyle(.plain).disabled(!valid)
                            .help(day.formatted(date: .abbreviated, time: .omitted) + " · " + seconds.elapsed)
                    }
                }
            }
        }
    }
}

struct CategoryHours: View {
    let data: Report
    struct Point: Identifiable {
        let hour: Int
        let category: String
        let minutes: Double
        var id: String { String(hour) + category }
    }
    var points: [Point] {
        var result = [Point]()
        for hour in 0..<24 {
            for pair in ranking(data.categoryHours[hour] ?? [:]) {
                result.append(Point(hour: hour, category: pair.key, minutes: pair.value / 60))
            }
        }
        return result
    }
    var body: some View {
        Chart(points) { p in
            BarMark(x: .value("Hour", p.hour), y: .value("Minutes", p.minutes))
                .foregroundStyle(by: .value("Category", p.category))
        }.chartXScale(domain: 0...23).frame(height: 225)
    }
}

struct TransitionFlow: View {
    let data: Report
    @ObservedObject var model: Monitor
    var body: some View {
        let nodes = ranking(data.apps).prefix(7).map(\.key)
        let height = CGFloat(nodes.count) * 34
        HStack {
            labels(nodes)
            Canvas { context, size in
                let peak = Double(data.transitions.values.max() ?? 1)
                for (i, from) in nodes.enumerated() {
                    for (j, to) in nodes.enumerated() where from != to {
                        guard let count = data.edges[from]?[to] else { continue }
                        let y1 = (CGFloat(i) + 0.5) * 34
                        let y2 = (CGFloat(j) + 0.5) * 34
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: y1))
                        path.addCurve(
                            to: CGPoint(x: size.width, y: y2), control1: CGPoint(x: size.width * 0.5, y: y1),
                            control2: CGPoint(x: size.width * 0.5, y: y2))
                        context.stroke(
                            path, with: .color(palette[i].opacity(0.65)), lineWidth: 1 + 12 * Double(count) / peak)
                    }
                }
            }.frame(height: height)
            labels(nodes)
        }
    }
    func labels(_ nodes: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(nodes, id: \.self) { id in
                AppBadge(id: id, model: model).frame(height: 34)
            }
        }.frame(width: 155)
    }
}
