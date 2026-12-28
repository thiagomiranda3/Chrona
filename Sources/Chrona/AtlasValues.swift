import ChronaCore
import SwiftUI

extension AtlasData {
    // The chart and its text alternative share the exact same grouping.
    var riverDates: [Date: [Date]] {
        let cal = Calendar.current
        return Dictionary(grouping: daily.keys.sorted()) { day in
            month ? cal.dateInterval(of: .month, for: day)?.start ?? day : day
        }
    }
    func riverSeconds(_ key: String, days: [Date]) -> Double {
        days.reduce(0) { $0 + (daily[$1]?[key] ?? 0) }
    }
    func leadingCategory(_ day: Date) -> String {
        ranking(daily[day] ?? [:]).first?.key ?? ""
    }
}

struct AtlasComparison: Sendable {
    enum Group: String, Sendable { case apps, categories }
    enum Order: String, Sendable { case duration, increase, decrease }
    var group: Group = .apps
    var order: Order = .duration

    struct Change: Identifiable, Sendable {
        let id: String
        let selected: Double
        let baseline: Double
        // SQL totals are in milliseconds. Ignore smaller rounding differences from Date arithmetic.
        var delta: Double { ((selected - baseline) * 1000).rounded() / 1000 }
        var sign: String { delta > 0 ? "+" : (delta < 0 ? "−" : "") }
        var difference: String { sign + (abs(delta) < 1 && delta != 0 ? abs(delta).preciseElapsed : abs(delta).elapsed) }
        var precise: String { sign + abs(delta).preciseElapsed }
        var accessibleDescription: String {
            let first = l("Selected ", "Seleção ") + selected.preciseElapsed
            let other = l(", comparison ", ", comparação ") + baseline.preciseElapsed
            return first + other + l(", change ", ", variação ") + precise
        }
    }

    func rows(_ report: Report, _ reference: Report) -> [Change] {
        let current = group == .apps ? report.apps : report.categories
        let other = group == .apps ? reference.apps : reference.categories
        let keys = Set(current.keys).union(other.keys)
        var changes = [Change]()
        for key in keys {
            let row = Change(id: key, selected: current[key, default: 0], baseline: other[key, default: 0])
            if order == .increase && row.delta <= 0 { continue }
            if order == .decrease && row.delta >= 0 { continue }
            changes.append(row)
        }
        return changes.sorted { a, b in
            if order != .duration && a.delta != b.delta {
                return order == .increase ? a.delta > b.delta : a.delta < b.delta
            }
            if a.selected != b.selected { return a.selected > b.selected }
            if a.baseline != b.baseline { return a.baseline > b.baseline }
            return a.id < b.id
        }
    }
}

/// Only computed when the reader opens. No stored history or additional database read.
struct AtlasSnapshot: Identifiable, Sendable {
    let id = UUID()
    let kind: AtlasMode
    let report: Report
    let chart: AtlasData
    let apps: [String: AppInfo]
    let frame: Int
    let center: String
    let reference: Report?
    var breakdown = AtlasComparison()
    struct Row: Identifiable, Sendable {
        let id: Int
        let title: String
        let detail: String
        let value: String
    }
    func rows() throws -> [Row] {
        var result = [Row]()
        func name(_ id: String) -> String { apps[id]?.name ?? id }
        func add(_ title: String, _ detail: String, _ value: String) {
            result.append(Row(id: result.count, title: title, detail: detail, value: value))
        }
        let locale = uiLocale
        let date = Date.FormatStyle().locale(locale).day().month(.wide).year()
        let clock = Date.FormatStyle().locale(locale).hour().minute().second().timeZone()
        switch kind {
        case .galaxy, .network:
            let target = chart.ids.contains(center) ? center : chart.ids.first ?? ""
            for id in chart.ids {
                let count = (report.edges[id]?[target] ?? 0) + (report.edges[target]?[id] ?? 0)
                let detail =
                    id == target
                    ? l("Center", "Centro") : "\(count) " + l("switches with ", "trocas com ") + name(target)
                add(name(id), detail, report.apps[id, default: 0].preciseElapsed)
            }
        case .sankey:
            for id in chart.ids {
                for target in chart.ids {
                    let count = report.edges[id]?[target] ?? 0
                    if count > 0 {
                        add(
                            l("From ", "De ") + name(id), l("To ", "Para ") + name(target),
                            "\(count) " + l("switches", "trocas"))
                    }
                }
            }
        case .calendar, .pixels:
            for day in chart.days {
                let key = chart.leadingCategory(day)
                let category = key.isEmpty ? l("No activity", "Sem atividade") : categoryName(key)
                add(day.formatted(date), category, report.daily[day, default: 0].preciseElapsed)
            }
        case .river:
            let groups = chart.riverDates
            let month = Date.FormatStyle().locale(locale).month(.wide).year()
            for day in groups.keys.sorted() {
                try Task.checkCancellation()
                let label = day.formatted(chart.month ? month : date)
                for key in chart.categories {
                    add(label, categoryName(key), chart.riverSeconds(key, days: groups[day] ?? []).preciseElapsed)
                }
            }
        case .race:
            guard chart.ticks.indices.contains(frame) else { return [] }
            let instant = chart.start.addingTimeInterval(chart.span * Double(frame) / 180)
            let label = instant.formatted(date.hour().minute().second())
            for row in ranking(chart.ticks[frame]) {
                add(name(row.key), label, row.value.preciseElapsed)
            }
        case .dial, .replay:
            for (index, row) in chart.hours.enumerated() {
                try Task.checkCancellation()
                let span = row.start.formatted(clock) + " – " + row.end.formatted(clock)
                let marker = kind == .replay && frame == index ? l("Current · ", "Atual · ") : ""
                add(name(row.app), marker + span, row.seconds.preciseElapsed)
            }
        case .compare:
            guard let reference else { return [] }
            func pair(_ title: String, _ row: AtlasComparison.Change) {
                let detail = l("Comparison · ", "Comparação · ") + row.baseline.preciseElapsed
                    + "   ·   Δ " + row.precise
                add(title, detail, row.selected.preciseElapsed)
            }
            pair(l("Total", "Total"), .init(id: "", selected: report.total, baseline: reference.total))
            for row in breakdown.rows(report, reference) {
                try Task.checkCancellation()
                pair(breakdown.group == .apps ? name(row.id) : categoryName(row.id), row)
            }
        }
        return result
    }
}

struct AtlasValues: View {
    let snapshot: AtlasSnapshot
    @Environment(\.dismiss) private var dismiss
    @State private var values: [AtlasSnapshot.Row]?
    @State private var selection: Int?
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(snapshot.kind.title, systemImage: snapshot.kind.icon)
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let values {
                let matches =
                    query.isEmpty
                    ? values
                    : values.filter {
                        $0.title.localizedStandardContains(query) || $0.detail.localizedStandardContains(query)
                            || $0.value.localizedStandardContains(query)
                    }
                HStack {
                    TextField(l("Search values", "Buscar valores"), text: $query)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(l("Search values", "Buscar valores"))
                        .onChange(of: query) { selection = nil }
                    Text("\(matches.count) / \(values.count)").monospacedDigit()
                        .accessibilityLabel("\(matches.count) " + l("of ", "de ") + "\(values.count)")
                }
                List(matches, selection: $selection) { row in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: row.title).fontWeight(.medium)
                            Text(verbatim: row.detail).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(verbatim: row.value).monospacedDigit().fixedSize()
                    }.padding(.vertical, 3).accessibilityElement(children: .combine)
                }.listStyle(.inset).accessibilityLabel(l("Chart values", "Valores do gráfico"))
                    .overlay {
                        if matches.isEmpty {
                            Text(
                                query.isEmpty
                                    ? l("No values for this view.", "Sem valores nesta visualização.")
                                    : l("No matches", "Nenhum resultado")
                            ).foregroundStyle(.secondary)
                        }
                    }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                if snapshot.kind == .sankey {
                    hint(l("Transitions between the ten most used apps.", "Trocas entre os dez apps mais usados."))
                } else {
                    hint(
                        l(
                            "Durations in hours, minutes and seconds or milliseconds.",
                            "Durações em horas, minutos e segundos ou milissegundos."))
                }
                Spacer()
                Button(l("Done", "Concluir")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20).frame(width: 560, height: 472).background(Color.surface)
        .task {
            let job = Task.detached(priority: .userInitiated) { [snapshot] in try snapshot.rows() }
            await withTaskCancellationHandler {
                if let result = try? await job.value, !Task.isCancelled { values = result }
            } onCancel: {
                job.cancel()
            }
        }
    }
}

#if DEBUG
    extension AtlasSnapshot {
        static func checkValues() throws {
            let a = AppInfo("test.a", "Alpha", category: "Development")
            let b = AppInfo("test.b", "Bravo", category: "Music")
            let start = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
                .addingTimeInterval(3600)
            func row(_ app: AppInfo, _ offset: Double) -> Session {
                Session(app.id, start.addingTimeInterval(offset), start.addingTimeInterval(offset + 60))
            }
            let report = Report(Archive(apps: [a, b], sessions: [row(a, 0), row(b, 60), row(a, 120)]))
            let midnight = Calendar.current.startOfDay(for: start)
            let yesterday = Calendar.current.startOfDay(for: midnight.addingTimeInterval(-60))
            let split = Report(Archive(apps: [a, b], sessions: [
                Session(a.id, midnight.addingTimeInterval(-60), midnight.addingTimeInterval(30)),
                Session(b.id, midnight.addingTimeInterval(30), midnight.addingTimeInterval(60))
            ]))
            let river = try AtlasData(split, anchor: start, mode: .river)
            let replay = try AtlasData(split, anchor: start, mode: .replay)
            guard river.daily[yesterday] == [a.category: 60], river.daily[midnight] == [a.category: 30, b.category: 30],
                replay.hours.map(\.seconds) == [30, 30] else { throw HistoryError.invalid }
            let before = Report(Archive(apps: [a, b], sessions: [row(b, 0), row(b, 60)]))
            let up = AtlasComparison(order: .increase).rows(report, before)
            let down = AtlasComparison(group: .categories, order: .decrease).rows(report, before)
            let empty = Report(Archive(apps: [], sessions: []))
            guard up.map(\.id) == [a.id], up.first?.delta == 120, down.map(\.id) == [b.category],
                down.first?.delta == -60, AtlasComparison(order: .increase).rows(report, report).isEmpty,
                AtlasComparison(order: .decrease).rows(empty, before).first?.delta == -120,
                AtlasComparison.Change(id: "", selected: 0.001, baseline: 0).difference == "+1 ms"
            else { throw HistoryError.invalid }
            for mode in [AtlasMode.race, .river, .dial, .replay, .calendar, .pixels] {
                var checks = 0
                do {
                    _ = try AtlasData(report, anchor: start, mode: mode) {
                        checks += 1
                        if checks == 2 { throw CancellationError() }
                    }
                    throw HistoryError.invalid
                } catch is CancellationError {}
            }
            for kind in AtlasMode.allCases {
                let chart = try AtlasData(report, anchor: start, mode: kind)
                guard chart.ticks.count == (kind == .race ? 181 : 0),
                    chart.hours.count == (kind == .replay || kind == .dial ? 3 : 0),
                    chart.daily.isEmpty == ![AtlasMode.calendar, .pixels, .river].contains(kind),
                    chart.days.isEmpty == ![AtlasMode.calendar, .pixels].contains(kind)
                else { throw HistoryError.invalid }
                let request = AtlasSnapshot(
                    kind: kind, report: report, chart: chart, apps: [a.id: a, b.id: b],
                    frame: kind == .race ? 180 : 1, center: a.id, reference: report)
                let rows = try request.rows()
                let expected: Int
                switch kind {
                case .calendar, .pixels:
                    expected = chart.days.count
                    guard rows.filter({ $0.value == "00:03:00" }).count == 1 else { throw HistoryError.invalid }
                case .dial, .replay:
                    expected = 3
                    guard rows.map(\.title) == ["Alpha", "Bravo", "Alpha"] else { throw HistoryError.invalid }
                case .sankey:
                    expected = 2
                    guard rows.allSatisfy({ $0.value.hasPrefix("1 ") }) else { throw HistoryError.invalid }
                case .compare:
                    expected = 3
                    guard rows.first?.value == "00:03:00" else { throw HistoryError.invalid }
                default:
                    expected = 2
                    guard rows.map(\.value) == ["00:02:00", "00:01:00"] else { throw HistoryError.invalid }
                }
                guard rows.count == expected else { throw HistoryError.invalid }
            }
        }
    }
#endif
