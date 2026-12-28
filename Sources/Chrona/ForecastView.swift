import ChronaCore
import SwiftUI

struct ForecastView: View {
    @ObservedObject var model: Monitor
    let data: Report
    let scope: UsageFilter?
    @State private var target: UsageFilter?
    @State private var goal = 1000
    @State private var reduction = 20.0
    @State private var minutes = 30
    @State private var days = 30
    @State private var study: UsageStudy?
    @State private var result: UsageScenario?
    @State private var failed = false
    @State private var reviewingDays = false
    @State private var reviewingLimit = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if failed {
                hint(
                    l(
                        "Could not load this simulation. Reopen Simulations to retry.",
                        "Não foi possível carregar a simulação. Reabra Simulações para tentar novamente."))
            } else if let study {
                if study.choices.isEmpty {
                    hint(
                        l(
                            "No eligible activity. Ignored and private apps are excluded.",
                            "Sem atividade elegível. Apps ignorados e privados ficam de fora."))
                } else {
                    controls(study)
                        .task(id: target) { [target] in
                            do {
                                let value = try await study.scenario(target: target)
                                guard !Task.isCancelled else { return }
                                result = value
                                #if DEBUG
                                    if model.preview,
                                        ProcessInfo.processInfo.environment["CHRONA_DAY_REVIEW"] != nil
                                    {
                                        reviewingDays = true
                                    } else if model.preview,
                                        ProcessInfo.processInfo.environment["CHRONA_LIMIT"] != nil
                                    {
                                        reviewingLimit = true
                                    }
                                #endif
                            } catch { if !Task.isCancelled { failed = true } }
                        }
                    if let result {
                        VStack(alignment: .leading, spacing: 16) { comparison(result) }
                            .sheet(isPresented: $reviewingLimit) {
                                ScenarioLimitView(
                                    model: model, selection: GoalSelection(scope: scope, subject: target),
                                    result: result, minutes: minutes)
                            }
                            .sheet(isPresented: $reviewingDays) {
                                ScenarioDays(
                                    model: model, study: study, result: result, target: target,
                                    title: title, minutes: minutes, reduction: reduction / 100)
                            }
                    }
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }.task {
            do {
                let value = try await model.store.usageStudy(report: data, scope: scope)
                guard !Task.isCancelled else { return }
                #if DEBUG
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_SCENARIO"] == "tag" {
                        target = .tag("Studio")
                    }
                #endif
                study = value
            } catch { if !Task.isCancelled { failed = true } }
        }
    }

    private var title: String {
        switch target {
        case .app(let id): model.apps[id]?.name ?? id
        case .category(let id): categoryName(id)
        case .tag(let tag): "#" + tag
        case nil: l("Entire selection", "Toda a seleção")
        }
    }

    private func choose(_ value: UsageFilter?) {
        guard value != target else { return }
        result = nil
        target = value
    }

    private func controls(_ study: UsageStudy) -> some View {
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(l("What if…", "E se…")).sectionTitle()
                Menu {
                    Button(l("Entire selection", "Toda a seleção")) { choose(nil) }
                    Menu(Page.applications.title) {
                        ForEach(study.choices) { app in Button(app.name) { choose(.app(app.id)) } }
                    }
                    Menu(l("Category", "Categoria")) {
                        ForEach(study.categories, id: \.self) { key in
                            Button(categoryName(key)) { choose(.category(key)) }
                        }
                    }
                    if !study.tags.isEmpty {
                        Menu(l("Tag", "Etiqueta")) {
                            ForEach(study.tags, id: \.self) { tag in Button("#" + tag) { choose(.tag(tag)) } }
                        }
                    }
                } label: {
                    Text(verbatim: title).lineLimit(1)
                }
                .accessibilityLabel(l("Simulate usage", "Simular uso")).accessibilityValue(title)
                Spacer()
                Stepper(l("Future active days", "Dias ativos futuros") + " · \(days)", value: $days, in: 1...3650)
                    .fixedSize()
            }
            HStack(spacing: 12) {
                Text(l("Reduce usage", "Reduzir uso"))
                Slider(value: $reduction, in: 0...100, step: 5)
                    .accessibilityLabel(l("Reduce usage", "Reduzir uso")).accessibilityValue("\(Int(reduction))%")
                Text("\(Int(reduction))%").monospacedDigit().frame(width: 42)
                Divider().frame(height: 18)
                Stepper(
                    l("Daily limit", "Limite diário") + " · \(minutes) min", value: $minutes, in: 0...1440, step: 5
                )
                .fixedSize()
            }
        }.padding(18).surface()
    }

    @ViewBuilder private func comparison(_ result: UsageScenario) -> some View {
        let p = result.baseline
        let estimate = p.expected(days: days)
        let saving = result.savings(days: days, reduction: reduction / 100, minutes: minutes)
        HStack {
            stat(l("Projected", "Projeção"), estimate.elapsed, "chart.line.uptrend.xyaxis")
            stat(l("Daily average", "Média diária"), p.mean.elapsed, "calendar")
            stat(l("Days above limit", "Dias acima do limite"), "\(saving.daysAbove) / \(p.samples)", "hourglass")
        }
        panel(l("Time you could save", "Tempo que você pode recuperar")) {
            strategy(l("Reduce by ", "Reduzir em ") + "\(Int(reduction))%", saving.reduced, estimate, .lilac)
            strategy(
                l("Limit to ", "Limitar a ") + "\(minutes) min" + l(" per day", " por dia"), saving.capped,
                estimate, .sea)
            hint(
                l(
                    "Separate scenarios based on \(p.samples) active days. The limit only removes time above the cap each day. No settings change.",
                    "Cenários independentes com base em \(p.samples) dias ativos. O limite desconta apenas o excedente de cada dia. Nenhum ajuste é alterado."
                ))
            HStack {
                Button(l("Review days and apps…", "Ver dias e apps…")) { reviewingDays = true }
                Spacer()
                Button(l("Set a daily limit…", "Definir limite diário…")) { reviewingLimit = true }
            }
        }
        history(result)
    }

    private func strategy(_ label: String, _ amount: Double, _ total: Double, _ color: Color) -> some View {
        VStack(spacing: 7) {
            HStack {
                Text(label)
                Spacer()
                Text(amount.elapsed).font(.headline).monospacedDigit()
            }
            Track(ratio: amount / max(0.001, total), color: color).accessibilityHidden(true)
        }.accessibilityElement(children: .combine)
    }

    private func history(_ result: UsageScenario) -> some View {
        let p = result.baseline
        let band = p.band(days: days)
        let remaining = max(0, Double(goal) * 3600 - result.lifetime)
        let cal = Calendar.current
        let end = cal.dateInterval(of: .year, for: .now)!.end
        let daysLeft = cal.dateComponents([.day], from: Date(), to: end).day ?? 0
        return panel(l("At this pace", "Neste ritmo")) {
            Stepper(l("Lifetime goal", "Meta histórica") + " · \(goal) h", value: $goal, in: 10...100000, step: 10)
            studioValue(
                l("Lifetime in 24h days", "Histórico em dias de 24h"),
                (result.lifetime / 86400).formatted(.number.precision(.fractionLength(2)).locale(uiLocale)),
                "clock")
            studioValue(
                l("Active days to goal", "Dias ativos até a meta"),
                p.daysUntil(seconds: remaining).map { String($0) } ?? "—", "flag")
            studioValue(
                l("Year total if active every remaining day", "Ano se houver uso em todos os dias restantes"),
                (result.year + p.expected(days: daysLeft)).elapsed, "calendar")
            let dates =
                studioDate(result.comparison.start) + " – "
                + studioDate(result.comparison.end.addingTimeInterval(-1))
            studioValue(
                l("Six months ago", "Há seis meses") + " · " + dates, result.past.elapsed, "clock.arrow.circlepath"
            )
            studioValue(
                l("Scenario range", "Faixa de variação"),
                band.lowerBound.elapsed + " – " + band.upperBound.elapsed, "waveform.path")
            hint(
                l(
                    "The range assumes independent days and one standard deviation. Partial days can skew estimates. Ignored and private apps are excluded.",
                    "A faixa usa um desvio padrão e supõe dias independentes. Dias parciais podem alterar as estimativas. Apps ignorados e privados ficam de fora."
                ))
        }
    }
}

private struct ScenarioDays: View {
    @ObservedObject var model: Monitor
    let study: UsageStudy
    let result: UsageScenario
    let target: UsageFilter?
    let title: String
    let minutes: Int
    let reduction: Double
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Date?
    @State private var above = false

    var body: some View {
        let rows = above ? result.days.filter { $0.excess(minutes: minutes) > 0 } : result.days
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(l("Observed days", "Dias observados"), systemImage: "calendar")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Toggle(l("Above limit only", "Só acima do limite"), isOn: $above)
                    .toggleStyle(.checkbox)
            }
            Text(verbatim: title + " · \(minutes) min " + l("per day", "por dia"))
                .font(.headline).lineLimit(1).help(title)
            if rows.isEmpty {
                ContentUnavailableView(
                    l("No days above the limit", "Nenhum dia acima do limite"), systemImage: "checkmark.circle")
            } else {
                HStack(alignment: .top, spacing: 16) {
                    List(rows, selection: $selected) { day in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(studioDate(day.id)).font(.headline)
                            HStack {
                                Text(day.seconds.elapsed)
                                Spacer()
                                let excess = day.excess(minutes: minutes)
                                if excess > 0 { Text("+" + excess.elapsed).bold() }
                            }.monospacedDigit().font(.callout)
                        }.padding(.vertical, 4)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(
                                studioDate(day.id) + " · " + day.seconds.elapsed
                                    + l(" · Above limit ", " · Acima do limite ")
                                    + day.excess(minutes: minutes).elapsed
                            )
                            .tag(day.id)
                    }.listStyle(.inset).frame(width: 201)
                    if let day = rows.first(where: { $0.id == selected }) ?? rows.first {
                        detail(day).id(day.id)
                    }
                }
            }
            Divider()
            HStack {
                hint(l("Each saving is calculated separately.", "Cada economia é calculada separadamente."))
                Spacer()
                Button(l("Done", "Concluir")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width: 610, height: 462).background(Color.page)
            .onAppear {
                selected = rows.first?.id
                #if DEBUG
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_DAY_REVIEW"] == "above" {
                        above = true
                    }
                #endif
            }
            .onChange(of: above) {
                if !rows.contains(where: { $0.id == selected }) { selected = rows.first?.id }
            }
    }

    private func detail(_ day: UsageScenario.Day) -> some View {
        let date = day.id.formatted(.dateTime.weekday(.wide).day().month().locale(uiLocale))
        return VStack(alignment: .leading, spacing: 12) {
            Text(date).font(.headline)
            studioValue(l("Actual usage", "Uso real"), day.seconds.elapsed, "clock")
            studioValue(
                l("Above limit", "Acima do limite"), day.excess(minutes: minutes).elapsed, "hourglass", .apricot)
            studioValue(
                l("Saving at ", "Economia com ") + "\(Int((reduction * 100).rounded()))%",
                day.saving(reduction: reduction).elapsed, "arrow.down.right", .lilac)
            Divider()
            Text(Page.applications.title).font(.headline).accessibilityAddTraits(.isHeader)
            ScenarioApps(model: model, study: study, target: target, day: day)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ScenarioApps: View {
    @ObservedObject var model: Monitor
    let study: UsageStudy
    let target: UsageFilter?
    let day: UsageScenario.Day
    @State private var rows: [(key: String, value: Double)]?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if let rows {
                    if rows.isEmpty { hint(l("No use on this day.", "Sem uso neste dia.")) }
                    ForEach(rows, id: \.key) { pair in
                        HStack {
                            AppBadge(id: pair.key, model: model)
                            Spacer()
                            Track(ratio: pair.value / max(0.001, day.seconds), color: .sea)
                                .frame(width: 70).accessibilityHidden(true)
                            Text(pair.value.elapsed).monospacedDigit().frame(width: 72, alignment: .trailing)
                        }.accessibilityElement(children: .combine)
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }.padding(.trailing, 8)
        }.task {
            do {
                let amounts = try await study.breakdown(on: day.id, target: target)
                guard !Task.isCancelled else { return }
                rows = ranking(amounts)
            } catch { if !Task.isCancelled { rows = [] } }
        }
    }
}
