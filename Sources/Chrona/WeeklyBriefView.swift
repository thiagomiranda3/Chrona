import ChronaCore
import SwiftUI

struct AskStudio: View {
    @ObservedObject var model: Monitor
    @State private var section = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !model.professional {
                Picker(l("Explore", "Explorar"), selection: $section) {
                    Text(l("Questions", "Perguntas")).tag(0)
                    Text(l("Weekly brief", "Resumo semanal")).tag(1)
                    Text(l("Sequences", "Sequências")).tag(2)
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 560)
            }
            if section == 0 || model.professional {
                AskView(model: model)
            } else {
                WeeklyBriefView(model: model, patterns: section == 2)
            }
        }
        .onAppear {
            #if DEBUG
                if model.preview, let raw = ProcessInfo.processInfo.environment["CHRONA_BRIEF"] {
                    section = Int(raw) ?? 0
                }
            #endif
        }
    }
}

private struct WeeklyBriefView: View {
    @ObservedObject var model: Monitor
    let patterns: Bool
    @State private var brief: WeeklyBrief?
    @State private var error = ""
    @State private var target = "Total"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let brief, model.unlocked {
                if patterns { sequences(brief) } else { summary(brief) }
            } else if !error.isEmpty {
                hint(error)
            } else {
                ProgressView()
            }
        }
        .task(id: model.revision) {
            guard !model.professional, model.unlocked else { return }
            let db = model.store
            let focus = model.focus
            let work = Task.detached(priority: .userInitiated) { try WeeklyBrief(store: db, focus: focus) }
            do {
                let next = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled, model.unlocked else { return }
                brief = next
                if !targets(next).contains(target) { target = "Total" }
                error = ""
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    brief = nil
                }
            }
        }
    }
    private func name(_ key: String) -> String {
        if key == "Focus" { return Page.focus.title }
        if key == "Total" { return l("All activity", "Toda a atividade") }
        return brief?.apps[key]?.name ?? categoryName(key)
    }
    private func targets(_ data: WeeklyBrief) -> [String] {
        let keys = Set(data.apps.keys).union(data.apps.values.map(\.category)).subtracting(["Total", "Focus"])
        return ["Total", "Focus"]
            + keys.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
    }

    @ViewBuilder private func summary(_ data: WeeklyBrief) -> some View {
        let change = data.change(target)
        let goals = model.goals.filter { $0.target == target }
        let filter: UsageFilter? =
            target == "Total" || target == "Focus"
            ? nil : data.apps[target] != nil ? .app(target) : .category(target)
        panel(l("Your last complete week", "Sua última semana completa")) {
            HStack {
                Text(studioDate(data.current.start) + " – " + studioDate(data.current.end.addingTimeInterval(-1)))
                    .foregroundStyle(Color.quiet)
                Spacer()
                Picker(l("Interest or goal", "Interesse ou meta"), selection: $target) {
                    ForEach(targets(data), id: \.self) { key in
                        Text(name(key) + (model.goals.contains { $0.target == key } ? "  ◉" : "")).tag(key)
                    }
                }.labelsHidden().frame(maxWidth: 245)
            }
            Text(narrative(change)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            let high = max(1, max(change.current, change.prior))
            measure(l("Last week", "Semana passada"), change.current, high, .sea)
            measure(l("Week before", "Semana anterior"), change.prior, high, .wave)
            hint(l("Recorded days", "Dias registrados") + " · \(change.currentDays)/7  ×  \(change.priorDays)/7")
            ForEach(goals) { goal in
                let title = goal.isLimit ? l("Limit", "Limite") : l("Goal", "Meta")
                let duration = (Double(goal.minutes) * 60).elapsed
                let period = Period(rawValue: goal.period)?.title ?? ""
                studioValue(title + " · " + period, duration, "target")
                if goal.period == "week", change.currentDays > 0 {
                    let delta = change.current - Double(goal.minutes) * 60
                    let note =
                        delta == 0
                        ? l("At target", "No valor definido")
                        : abs(delta).elapsed + (delta > 0 ? l(" above", " acima") : l(" below", " abaixo"))
                    hint(
                        note
                            + l(
                                " in recorded activity, including days off.",
                                " em atividade registrada, incluindo folgas."))
                }
            }
            HistorySources(store: model.store, range: data.current, filter: filter)
            HistorySources(store: model.store, range: data.prior, filter: filter)
            hint(
                l(
                    "Visible records only. Time off is included. Missing days and changes in tracking can affect the comparison. The difference does not establish a cause.",
                    "Só registros visíveis, inclusive nas folgas. Dias sem dados ou mudanças na coleta podem afetar a comparação. A diferença não explica a causa."
                ))
        }.id(target)
        if goals.isEmpty, let minutes = change.proposedMinutes {
            GoalProposal(model: model, target: target, title: name(target), suggested: minutes).id(target)
        }
    }
    private func measure(_ title: String, _ seconds: Double, _ high: Double, _ color: Color) -> some View {
        HStack {
            Text(title).frame(width: 128, alignment: .leading)
            Track(ratio: seconds / high, color: color)
            Text(seconds.elapsed).monospacedDigit().frame(minWidth: 74, alignment: .trailing)
        }.accessibilityElement(children: .combine)
    }
    private func narrative(_ change: WeeklyBrief.Change) -> String {
        let title = name(target)
        guard change.currentDays > 0 else {
            return l("There was no visible activity last week.", "Não houve atividade visível na semana passada.")
        }
        var text = l(
            "\(title) accounted for \(change.current.elapsed) last week.",
            "\(title) somou \(change.current.elapsed) na semana passada.")
        guard let delta = change.meanDifference else {
            return text
                + l(
                    " Fewer than four weekdays have data in both weeks. A daily trend is uncertain.",
                    " Menos de quatro dias têm dados nas duas semanas. Ainda não dá para estimar uma tendência diária."
                )
        }
        if abs(delta) < 60 {
            text += l(
                " Average use varied by less than a minute on the \(change.paired) matched days.",
                " A média variou menos de um minuto nos \(change.paired) dias comparáveis.")
        } else {
            let direction = delta > 0 ? l("more", "a mais") : l("less", "a menos")
            text += l(
                " Across \(change.paired) matched days, you averaged \(abs(delta).elapsed) \(direction) per day.",
                " Nos \(change.paired) dias comparáveis, a média foi de \(abs(delta).elapsed) \(direction) por dia."
            )
        }
        if let date = change.strongestDay, abs(change.strongestDifference) >= 60 {
            let sign = change.strongestDifference > 0 ? "+" : "−"
            let value = sign + abs(change.strongestDifference).elapsed
            text += l(
                " The largest shift was on \(studioDate(date)) (\(value) vs the same weekday).",
                " A maior mudança foi em \(studioDate(date)) (\(value) em relação ao mesmo dia da semana anterior)."
            )
        }
        return text
    }
    @ViewBuilder private func sequences(_ data: WeeklyBrief) -> some View {
        panel(l("Repeated sequences", "Sequências recorrentes")) {
            hint(studioDate(data.prior.start) + " – " + studioDate(data.current.end.addingTimeInterval(-1)))
            hint(
                l(
                    "Three distinct apps with up to five minutes between visits, counted once a day. Daily pairs show a change of leading app on consecutive days, with at least ten minutes each.",
                    "Três apps diferentes com até cinco minutos de intervalo, uma vez por dia. Os pares indicam troca do app mais usado em dias seguidos, com pelo menos dez minutos em cada dia."
                ))
            if data.sequences.isEmpty {
                hint(
                    l(
                        "No sequence appeared on two different dates.",
                        "Nenhuma sequência se repetiu em duas datas."))
            }
            ForEach(data.sequences) { pattern in
                Divider()
                let title = pattern.apps.map { name($0) }.joined(separator: " → ")
                let count = String(pattern.examples.count)
                studioValue(
                    title, count + (pattern.consecutiveDays ? l(" pairs", " pares") : l(" days", " dias")),
                    pattern.consecutiveDays ? "calendar" : "arrow.triangle.branch")
                DisclosureGroup(l("Occurrences", "Ocorrências")) {
                    ForEach(pattern.examples, id: \.start) { span in
                        HistorySources(store: model.store, range: span, filter: nil)
                    }
                }
            }
        }
    }
}

private struct GoalProposal: View {
    @ObservedObject var model: Monitor
    let target, title: String
    let suggested: Int
    @State private var input = ""
    private var minutes: Int { Int(input) ?? 0 }
    @State private var isLimit = false
    var body: some View {
        panel(l("Review a weekly goal", "Revise uma meta semanal")) {
            hint(
                l(
                    "The two-week average for \(title) is about \(suggested) min. Adjust the amount and choose a goal or a limit.",
                    "A média de duas semanas para \(title) foi de aproximadamente \(suggested) min. Ajuste o valor e escolha uma meta ou um limite."
                ))
            HStack {
                Picker(l("Type", "Tipo"), selection: $isLimit) {
                    Text(l("Goal", "Meta")).tag(false)
                    Text(l("Limit", "Limite")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 158)
                TextField(l("Minutes", "Minutos"), text: $input).frame(
                    width: 70)
                Text("min")
                Spacer()
                Button(l("Add", "Adicionar")) {
                    guard !model.professional, model.unlocked, model.enabled, !model.changingHistory,
                        !model.goals.contains(where: { $0.target == target }),
                        (1...10080).contains(minutes)
                    else { return }
                    model.attempt {
                        let next = model.goals + [Goal(target, minutes: minutes, period: "week", isLimit: isLimit)]
                        try model.store.set("goals", next)
                        model.goals = next
                        model.revision += 1
                    }
                }.disabled(!(1...10080).contains(minutes))
            }
        }.onAppear { input = String(suggested) }
    }
}
