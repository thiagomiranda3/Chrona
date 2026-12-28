import ChronaCore
import SwiftUI

struct DayMapView: View {
    @ObservedObject var model: Monitor
    let day: Date
    let revision: Int
    @State private var map: DayMap?
    @State private var hour: Int?
    @State private var peak: Date?
    @State private var failure = ""
    @State private var radar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let map, Calendar.current.isDate(map.day.start, inSameDayAs: day) {
                activity(map)
                interruptionMap(map)
                focusCalendar(map)
            } else if failure.isEmpty {
                ProgressView()
            }
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
        }
        .onAppear {
            #if DEBUG
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_RADAR"] == "1" { radar = true }
            #endif
        }
        .task(id: "\(day)-\(revision)") {
            let db = model.store
            let focus = model.focus
            let task = Task.detached(priority: .utility) { try DayMap(store: db, date: day, focus: focus) }
            do {
                let value = try await withTaskCancellationHandler {
                    try await task.value
                } onCancel: {
                    task.cancel()
                }
                guard !Task.isCancelled, model.unlocked else { return }
                if value.day != map?.day {
                    hour = nil
                    peak = nil
                }
                failure = ""
                map = value
            } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }

    private func time(_ date: Date) -> String {
        date.formatted(.dateTime.locale(uiLocale).hour(.twoDigits(amPM: .omitted)).minute())
    }
    private func hourLabel(_ row: DayMap.Hour, _ map: DayMap) -> String {
        let label = time(row.id) + " – " + time(row.end)
        if map.hours.count > 24 {
            return label + " " + row.id.formatted(.dateTime.timeZone(.specificName(.short)))
        }
        return label
    }

    private func activity(_ map: DayMap) -> some View {
        let row = hour.flatMap { map.hours.indices.contains($0) ? map.hours[$0] : nil }
        let totals = row?.categories ?? map.categories
        let sorted = totals.keys.sorted { totals[$0]! == totals[$1]! ? $0 < $1 : totals[$0]! > totals[$1]! }
        return panel(l("Day in detail", "Dia em detalhes")) {
            HStack {
                Picker(l("View", "Visualização"), selection: $radar) {
                    Text(l("Clock", "Relógio")).tag(false)
                    Text(l("Balance radar", "Radar de equilíbrio")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 260)
                Spacer()
                Picker(l("Time", "Horário"), selection: $hour) {
                    Text(l("All day", "Dia todo")).tag(nil as Int?)
                    ForEach(map.hours.indices, id: \.self) { i in
                        Text(hourLabel(map.hours[i], map)).tag(Optional(i))
                    }
                }.frame(maxWidth: 235)
            }
            HStack(spacing: 26) {
                ZStack {
                    if radar {
                        BalanceRadar(keys: Array(sorted.prefix(6)), totals: totals)
                    } else {
                        DayDial(map: map, hour: $hour)
                        VStack(spacing: 5) {
                            Text(totals.values.reduce(0, +).elapsed).font(.title2.bold()).monospacedDigit()
                            Text(row.map { hourLabel($0, map) } ?? l("Recorded", "Registrado")).foregroundStyle(
                                Color.quiet)
                        }.allowsHitTesting(false)
                    }
                }.frame(width: 260, height: 260).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 12) {
                    if sorted.isEmpty { hint(l("No recorded activity.", "Sem atividade registrada.")) }
                    ForEach(Array(sorted.prefix(6)), id: \.self) { key in
                        HStack {
                            Circle().fill(shade(key)).frame(width: 10, height: 10)
                            if radar { Text("\((sorted.firstIndex(of:key) ?? 0)+1)").foregroundStyle(Color.quiet) }
                            Text(categoryName(key)).lineLimit(2)
                            Spacer()
                            Text((totals[key] ?? 0).elapsed).monospacedDigit().bold()
                        }
                    }
                    if sorted.count > 6 {
                        let rest = sorted.dropFirst(6).reduce(0.0) { $0 + (totals[$1] ?? 0) }
                        studioValue(l("Other categories", "Outras categorias"), rest.elapsed, "ellipsis", .quiet)
                    }
                    if radar {
                        hint(
                            l(
                                "Top six categories clockwise from the top. Outer edge equals the largest total.",
                                "Seis maiores categorias em sentido horário, a partir do topo. A borda corresponde ao maior total."
                            ))
                    } else {
                        hint(
                            l(
                                "Select an hour on the ring. Gaps are unrecorded.",
                                "Selecione uma hora no anel. Lacunas são períodos sem registro."))
                    }
                }
            }
        }
    }

    private func interruptionMap(_ map: DayMap) -> some View {
        let maximum = max(1, map.hours.map(\.switches).max() ?? 0)
        let selected = hour.flatMap { map.hours.indices.contains($0) ? map.hours[$0] : nil }
        let routes = selected?.routes ?? map.routes
        let sorted = routes.keys.sorted {
            if routes[$0] != routes[$1] { return routes[$0]! > routes[$1]! }
            if $0.from != $1.from { return $0.from < $1.from }
            return $0.to < $1.to
        }
        return panel(l("Interruptions", "Interrupções")) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(map.hours.indices, id: \.self) { i in
                    let row = map.hours[i]
                    let label = hourLabel(row, map) + " · \(row.switches)"
                    Button {
                        hour = hour == i ? nil : i
                    } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(hour == i ? Color.sea : (row.switches == 0 ? Color.control : Color.sky))
                                .frame(height: 4 + 48 * CGFloat(row.switches) / CGFloat(maximum))
                            Text(
                                i % 3 == 0
                                    ? String(format: "%02d", Calendar.current.component(.hour, from: row.id)) : " "
                            )
                            .font(.caption.monospacedDigit()).foregroundStyle(Color.quiet)
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(label).accessibilityLabel(label)
                }
            }
            if sorted.isEmpty { hint(l("No direct switches.", "Nenhuma troca direta.")) }
            ForEach(Array(sorted.prefix(4)), id: \.self) { key in
                let from = model.apps[key.from]?.name ?? key.from
                let to = model.apps[key.to]?.name ?? key.to
                studioValue(from + " → " + to, "\(routes[key] ?? 0)×", "arrow.triangle.swap", .sky)
            }
            hint(
                l(
                    "Direct switches between different app groups. Select an hour to review its transitions.",
                    "Trocas diretas entre grupos de apps diferentes. Selecione uma hora para ver suas transições.")
            )
        }
    }

    private func focusCalendar(_ map: DayMap) -> some View {
        let best = map.peaks.max { ($0.block?.duration ?? 0) < ($1.block?.duration ?? 0) }
        let selected = map.peaks.first { $0.id == peak } ?? best
        let maximum = max(1, best?.block?.duration ?? 0)
        return panel(l("Longest focus per day", "Maior foco por dia")) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 6) {
                ForEach(map.peaks) { item in
                    let value = item.block?.duration.elapsed ?? "—"
                    Button {
                        peak = item.id
                    } label: {
                        VStack(spacing: 3) {
                            Text(item.id.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated))).font(
                                .caption)
                            Text(value).fontWeight(.medium)
                        }.frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(
                                Color.wave.opacity(0.32 * (item.block?.duration ?? 0) / maximum),
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7).stroke(
                                    selected?.id == item.id ? Color.sea : Color.rule))
                    }.buttonStyle(.plain)
                }
            }
            if let selected, let block = selected.block {
                studioValue(
                    studioDate(selected.id),
                    time(block.start) + " – " + time(block.end) + " · " + block.duration.elapsed, "scope")
            } else {
                hint(l("No qualifying focus session.", "Nenhuma sessão atingiu a duração de foco."))
            }
        }
    }
}

private struct DayDial: View {
    let map: DayMap
    @Binding var hour: Int?

    var body: some View {
        PlotCanvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = size.width / 2 - 36
            func draw(_ start: Double, _ end: Double, _ color: Color, _ width: CGFloat, _ offset: CGFloat = 0) {
                var path = Path()
                path.addArc(
                    center: center, radius: radius + offset, startAngle: .degrees(start * 360 - 90),
                    endAngle: .degrees(end * 360 - 90), clockwise: false)
                context.stroke(path, with: .color(color), lineWidth: width)
            }
            draw(0, 1, .control, 24)
            for arc in map.arcs { draw(arc.start, arc.end, shade(arc.category), 24) }
            for (index, slot) in map.hours.enumerated() {
                let start = slot.id.timeIntervalSince(map.day.start) / map.day.duration
                let end = slot.end.timeIntervalSince(map.day.start) / map.day.duration
                if hour == index { draw(start, end, .sea, 4, 16) }
                draw(start, start + 0.001, .surface, 26)
                let h = Calendar.current.component(.hour, from: slot.id)
                guard h % 3 == 0 else { continue }
                let angle = 2 * Double.pi * start - Double.pi / 2
                let point = CGPoint(
                    x: center.x + (radius + 27) * cos(angle), y: center.y + (radius + 27) * sin(angle))
                context.draw(
                    Text(String(format: "%02d", h)).font(.caption.bold()).foregroundColor(.quiet), at: point)
            }
        }
        .contentShape(Circle())
        .onTapGesture { point in
            let x = point.x - 130
            let y = point.y - 130
            guard hypot(x, y) >= 66 else {
                hour = nil
                return
            }
            let fraction = (atan2(x, -y) / (2 * Double.pi) + 1).truncatingRemainder(dividingBy: 1)
            let date = map.day.start.addingTimeInterval(fraction * map.day.duration)
            let slot = map.hours.firstIndex { $0.id <= date && $0.end > date }
            hour = hour == slot ? nil : slot
        }
    }
}

private struct BalanceRadar: View {
    let keys: [String]
    let totals: [String: Double]
    var body: some View {
        PlotCanvas { context, size in
            let radius = size.width / 2 - 31
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let maximum = max(1, totals.values.max() ?? 0)
            let axes = max(3, keys.count)
            func point(_ i: Int, _ weight: Double) -> CGPoint {
                let angle = 2 * Double.pi * Double(i) / Double(axes) - Double.pi / 2
                return CGPoint(
                    x: center.x + cos(angle) * radius * weight, y: center.y + sin(angle) * radius * weight)
            }
            for step in 1...4 {
                var path = Path()
                for i in 0..<axes {
                    let vertex = point(i, Double(step) / 4)
                    if i == 0 { path.move(to: vertex) } else { path.addLine(to: vertex) }
                }
                path.closeSubpath()
                context.stroke(path, with: .color(.rule), lineWidth: 1)
            }
            var shape = Path()
            for i in 0..<axes {
                var line = Path()
                line.move(to: center)
                line.addLine(to: point(i, 1))
                context.stroke(line, with: .color(.rule), lineWidth: 1)
                let value = i < keys.count ? (totals[keys[i]] ?? 0) / maximum : 0
                if i == 0 { shape.move(to: point(i, value)) } else { shape.addLine(to: point(i, value)) }
            }
            shape.closeSubpath()
            context.fill(shape, with: .color(.sea.opacity(0.14)))
            context.stroke(shape, with: .color(.sea), lineWidth: 2)
            for (i, key) in keys.enumerated() {
                let p = point(i, (totals[key] ?? 0) / maximum)
                context.fill(
                    Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)),
                    with: .color(shade(key)))
                context.draw(Text("\(i+1)").font(.headline).foregroundColor(.ink), at: point(i, 1.16))
            }
        }
    }
}
