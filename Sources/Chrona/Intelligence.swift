import AppKit
import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

func studioDate(_ date: Date) -> String {
    date.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated).year())
}
func studioValue(_ text: String, _ value: String, _ icon: String = "circle.fill", _ hue: Color = .sea) -> some View
{
    HStack(spacing: 10) {
        Image(systemName: icon).font(.system(size: 12)).foregroundStyle(hue).frame(width: 20)
        Text(text).lineLimit(2)
        Spacer()
        Text(value).monospacedDigit().fontWeight(.medium).multilineTextAlignment(.trailing).textSelection(.enabled)
    }
}
func hint(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
}
@MainActor func saveCard<V: View>(_ card: V, _ name: String) throws {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.png]
    panel.nameFieldStringValue = "Chrona-\(name).png"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    try cardData(card).write(to: url, options: .atomic)
}
@MainActor func cardData<V: View>(_ card: V) throws -> Data {
    let render = ImageRenderer(
        content: card.foregroundStyle(Color.ink).padding(32).frame(width: 960).background(Color.page).environment(
            \.locale, uiLocale))
    render.scale = 3
    guard let cg = render.cgImage,
        let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    else { throw CocoaError(.fileWriteUnknown) }
    return png
}

struct IntelligenceView: View {
    @ObservedObject var model: Monitor
    let data: Report
    let revision: Int
    @State var profile: Behavior?
    @State var forecasting = false
    var body: some View {
        Picker(l("Analysis", "Análise"), selection: $forecasting) {
            Text(l("Attention", "Atenção")).tag(false)
            Text(l("Simulations", "Simulações")).tag(true)
        }.pickerStyle(.segmented).labelsHidden().frame(width: 310)
        if data.sessions.isEmpty {
            hint(l("Choose a period with activity.", "Escolha um período com atividade."))
        } else if forecasting {
            ForecastView(model: model, data: data).id(revision)
        } else {
            Group { if let profile { content(profile) } else { ProgressView() } }
                .task(id: revision) {
                    profile = nil
                    let apps = model.apps
                    let result = await Task.detached { Behavior(data, apps: apps) }.value
                    if !Task.isCancelled { profile = result }
                }
        }
    }
    @ViewBuilder func content(_ p: Behavior) -> some View {
        HStack {
            stat(l("Sustained focus", "Foco contínuo"), p.flow.elapsed, "scope")
            stat(
                l("Changes per hour", "Trocas por hora"),
                p.fragmented?.formatted(.number.precision(.fractionLength(1))) ?? "—", "arrow.triangle.swap")
            stat(l("Focus peak", "Pico de foco"), p.peak.map { "\($0)h" } ?? "—", "sun.max")
        }
        panel(l("Your attention profile", "Seu perfil de atenção")) {
            let ratio = Double(p.shortVisits) / Double(max(1, p.visits))
            studioValue(
                l("Visits under a minute", "Visitas de menos de um minuto"),
                ratio.formatted(.percent.precision(.fractionLength(1))), "bolt", .apricot)
            Track(ratio: ratio, color: .apricot)
            studioValue(
                l("Time in sustained blocks", "Tempo em blocos de foco"),
                (p.flow / max(data.total, 0.001)).formatted(.percent.precision(.fractionLength(1))), "scope")
            Track(ratio: p.flow / max(data.total, 0.001))
            hint(
                l(
                    "Flow is estimated from uninterrupted app or focus group blocks of at least \(model.focus) minutes. Switch rate uses at least ten recorded minutes.",
                    "O foco é estimado por blocos de pelo menos \(model.focus) min no mesmo app ou grupo. A taxa de trocas exige dez minutos de uso."
                ))
        }
        panel(l("How long until you return?", "Quanto tempo até você voltar?")) {
            hint(
                l(
                    "Average time away by the first app opened after leaving. Gaps end the sequence. Switching apps can be part of the same task.",
                    "Tempo médio até voltar, por primeiro app aberto após sair. Lacunas encerram a sequência. As trocas podem fazer parte da mesma tarefa."
                ))
            ForEach(p.returns.prefix(10)) { route in
                HStack {
                    AppBadge(id: route.id, model: model)
                    Spacer()
                    Text(
                        "\(route.count) " + (route.count == 1 ? l("return", "retorno") : l("returns", "retornos"))
                    ).foregroundStyle(Color.quiet)
                    Text(route.mean.elapsed).monospacedDigit().frame(width: 100, alignment: .trailing)
                }
            }
            if p.returns.isEmpty { hint(l("No completed returns.", "Nenhum retorno registrado.")) }
        }
        panel(l("Before a distraction", "Antes da distração")) {
            hint(
                l(
                    "Apps immediately before a switch to one you rated distracting. This describes a sequence, not a cause.",
                    "Apps que antecederam uma troca para algo marcado como distração. A sequência não indica causa."
                ))
            ForEach(p.preceding.keys.sorted { p.preceding[$0]! > p.preceding[$1]! }.prefix(10), id: \.self) {
                key in
                studioValue(model.apps[key]?.name ?? key, "\(p.preceding[key]!)×", "arrow.turn.down.right", .lilac)
            }
            if p.preceding.isEmpty {
                hint(
                    l(
                        "Rate apps in Applications to identify these transitions.",
                        "Classifique as distrações em Aplicativos para identificar essas trocas."))
            }
            studioValue(
                l("Continuous distractions ≥ 10 min", "Distrações contínuas ≥ 10 min"),
                "\(p.detours) · " + p.detourSeconds.elapsed, "hourglass", .apricot)
        }
        panel(l("Rhythm and breaks", "Ritmo e pausas")) {
            studioValue(l("Midnight to 6 am", "Da meia-noite às 6h"), p.night.elapsed, "moon.stars", .lilac)
            studioValue(l("Longest continuous run", "Maior período sem pausa"), p.continuous.elapsed, "timer")
            studioValue(
                l("Runs of 90 min or more", "Períodos de 90 min ou mais"), String(p.longRuns), "cup.and.saucer",
                .apricot)
            hint(
                l(
                    "Consider a break after long runs. These signals cannot establish fatigue. Unusual days differ by more than 30 minutes and two standard deviations across at least seven active days.",
                    "Considere uma pausa após longos períodos. Esses sinais não diagnosticam fadiga. Dias atípicos diferem da média por mais de 30 min e dois desvios padrão em pelo menos sete dias ativos."
                ))
            ForEach(p.atypicalDays.prefix(20), id: \.self) { date in
                studioValue(
                    studioDate(date), data.daily[date, default: 0].elapsed, "chart.line.uptrend.xyaxis", .sky)
            }
        }
    }
}

struct ForecastView: View {
    @ObservedObject var model: Monitor
    let data: Report
    @State var app = ""
    @State var target = 1000
    @State var reduction = 20.0
    @State var days = 30
    @State var prediction: Projection?
    @State var accumulated = 0.0
    @State var past = 0.0
    @State var year = 0.0
    var body: some View {
        panel(l("What if…", "E se…")) {
            Picker(Page.applications.title, selection: $app) {
                Text(l("All apps", "Todos os apps")).tag("")
                ForEach(ranking(data.apps), id: \.key) { it in Text(model.apps[it.key]?.name ?? it.key).tag(it.key)
                }
            }
            Stepper(l("Future active days", "Dias ativos futuros") + " · \(days)", value: $days, in: 1...3650)
            HStack {
                Text(l("Reduce usage", "Reduzir uso"))
                Slider(value: $reduction, in: 0...100, step: 5)
                Text("\(Int(reduction))%")
            }
            Stepper(
                l("Lifetime goal", "Meta histórica") + " · \(target) h", value: $target, in: 10...100000, step: 10)
        }.task(id: app) {
            prediction = nil
            let id = app
            let db = model.store
            let now = Date()
            do {
                let values = try await Task.detached {
                    let cal = Calendar.current
                    let daily =
                        id.isEmpty
                        ? data.daily
                        : Report(Archive(apps: [AppInfo(id, id)], sessions: data.sessions.filter { $0.app == id }))
                            .daily
                    let all = try db.history()
                    let cutoff = cal.date(byAdding: .month, value: -6, to: now)!
                    let window = DateInterval(
                        start: cal.date(byAdding: .day, value: -max(1, data.daily.count), to: cutoff)!, end: cutoff
                    )
                    let current = cal.dateInterval(of: .year, for: now)!
                    var total = 0.0
                    var earlier = 0.0
                    var ytd = 0.0
                    for s in all.sessions where id.isEmpty || s.app == id {
                        total += s.seconds
                        earlier += s.clipped(to: window)?.seconds ?? 0
                        ytd += s.clipped(to: current)?.seconds ?? 0
                    }
                    return (Projection(daily, observed: data.daily), total, earlier, ytd)
                }.value
                guard !Task.isCancelled else { return }
                (prediction, accumulated, past, year) = values
            } catch { model.errorMessage = error.localizedDescription }
        }
        if let p = prediction {
            let estimate = p.expected(days: days)
            let band = p.band(days: days)
            HStack {
                stat(l("Projected", "Projeção"), estimate.elapsed, "chart.line.uptrend.xyaxis")
                stat(l("Time saved", "Tempo recuperado"), (estimate * reduction / 100).elapsed, "hourglass")
                stat(l("Daily average", "Média diária"), p.mean.elapsed, "calendar")
            }
            panel(l("At this pace", "Neste ritmo")) {
                let remaining = max(0, Double(target) * 3600 - accumulated)
                let cal = Calendar.current
                let end = cal.dateInterval(of: .year, for: .now)!.end
                let daysLeft = cal.dateComponents([.day], from: Date(), to: end).day ?? 0
                studioValue(
                    l("Lifetime in 24h days", "Histórico em dias de 24h"),
                    (accumulated / 86400).formatted(.number.precision(.fractionLength(2))), "clock")
                studioValue(
                    l("Active days to goal", "Dias ativos até a meta"),
                    p.daysUntil(seconds: remaining).map { String($0) } ?? "—", "flag")
                studioValue(
                    l("Year total if active every remaining day", "Ano se houver uso em todos os dias restantes"),
                    (year + p.expected(days: daysLeft)).elapsed, "calendar")
                studioValue(
                    l("Six months ago", "Há seis meses") + " · \(p.samples) "
                        + l("calendar days", "dias corridos"), past.elapsed, "clock.arrow.circlepath")
                studioValue(
                    l("Scenario range", "Faixa de variação"),
                    band.lowerBound.elapsed + " – " + band.upperBound.elapsed, "waveform.path")
                hint(
                    l(
                        "Based on \(p.samples) active days in your selection. The range assumes independent days and one standard deviation. Partial days can skew estimates.",
                        "Base de \(p.samples) dias ativos na seleção. A faixa usa um desvio padrão e supõe dias independentes. Dias parciais podem alterar as estimativas."
                    ))
            }
        }
    }
}

struct Memories: View {
    @ObservedObject var model: Monitor
    let revision: Int
    @State var book: MemoryBook?
    @State private var milestones = [JournalEntry]()
    @State private var journalEdit: JournalEdit?
    private func correct(_ event: MemoryBook.ReturningInterest?) {
        model.attempt {
            let plan = try model.store.routine()
            var changed = plan
            if let event { changed.dismissReturn(event) } else { changed.resetReturns() }
            try model.store.saveRoutine(changed, replacing: plan)
            model.revision &+= 1
        }
    }
    @ViewBuilder private func returning(_ book: MemoryBook) -> some View {
        if !book.interests.isEmpty || book.hasDismissals {
            panel(l("Interests revisited", "Possíveis interesses retomados")) {
                hint(
                    l(
                        "At least 15 minutes on two earlier days, then another 15-minute day after 30 or more days below that mark. Gaps in tracking may affect this suggestion.",
                        "Pelo menos 15 minutos em dois dias anteriores e outro dia com 15 minutos após 30 ou mais dias abaixo desse tempo. Lacunas no registro podem influenciar a sugestão."
                    ))
                ForEach(book.interests) { event in
                    HStack {
                        studioValue(
                            categoryName(event.category),
                            studioDate(event.date) + " · " + String(event.gap) + l(" days", " dias"),
                            "arrow.uturn.backward")
                        Button(l("Not an interest", "Não é um interesse")) { correct(event) }
                    }
                }
                if book.hasDismissals {
                    Button(l("Restore dismissed suggestions", "Restaurar sugestões descartadas")) { correct(nil) }
                }
            }
        }
    }
    private var personalMilestones: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(milestones) { entry in
                Button {
                    journalEdit = JournalEdit(entry, existing: true)
                } label: {
                    studioValue(entry.text, studioDate(entry.start), "flag.fill", .sea)
                }.buttonStyle(HoverButton())
            }
            Button {
                let date = Date()
                journalEdit = JournalEdit(.init(.milestone, start: date, end: date.addingTimeInterval(1)))
            } label: {
                Label(l("Add milestone", "Adicionar marco"), systemImage: "plus")
            }
        }.sheet(item: $journalEdit) { JournalEditor(model: model, edit: $0) }
    }
    @State var report: Report?
    @AppStorage("challengeDays") var challengeDays = 7
    @AppStorage("badges") var badges = false
    @AppStorage("restGoal") var restGoal = 8
    @AppStorage("distractionGoal") var distractionGoal = 30
    @State private var challengeResult = (0, 0)
    var body: some View {
        Group {
            if let book, let report {
                HStack {
                    stat(l("Active days", "Dias ativos"), String(report.daily.count), "calendar")
                    stat(
                        l("First recorded day", "Primeiro registro"),
                        report.daily.keys.min().map(studioDate) ?? "—", "clock.arrow.circlepath")
                    stat(l("Apps rediscovered", "Apps redescobertos"), String(book.rediscovered.count), "sparkles")
                }
                panel(l("On this day", "Neste dia")) {
                    if book.anniversaries.isEmpty {
                        hint(
                            l(
                                "No activity on this date in previous years.",
                                "Não há registros nesta data nos anos anteriores."))
                    }
                    ForEach(book.anniversaries.keys.sorted(by: >), id: \.self) { day in
                        Text(studioDate(day)).bold()
                        ForEach(ranking(book.anniversaries[day]!), id: \.key) { item in
                            studioValue(model.apps[item.key]?.name ?? item.key, item.value.elapsed)
                        }
                    }
                }
                if !book.years.isEmpty { yearTimeline(book.years) }
                panel(l("Digital eras", "Fases digitais")) {
                    hint(
                        l(
                            "Consecutive months led by the same category. Figures show time in that category.",
                            "Meses seguidos com a mesma categoria na liderança e o tempo dedicado a ela."))
                    ForEach(book.eras.reversed()) { era in
                        HStack {
                            Circle().fill(shade(era.category)).frame(width: 10, height: 10)
                            Text(categoryName(era.category)).fontWeight(.medium)
                            Spacer()
                            Text(
                                era.id.formatted(.dateTime.locale(uiLocale).month().year()) + " – "
                                    + era.end.addingTimeInterval(-1).formatted(
                                        .dateTime.locale(uiLocale).month().year())
                            ).foregroundStyle(Color.quiet)
                            Text(era.seconds.elapsed)
                        }
                    }
                }
                panel(l("Milestones", "Marcos pessoais")) {
                    if !model.professional { personalMilestones }
                    if let day = book.topDay {
                        studioValue(
                            l("Most recorded time", "Maior tempo registrado"),
                            studioDate(day) + " · " + report.daily[day, default: 0].elapsed, "calendar")
                    }
                    if let block = book.longestFocus {
                        studioValue(
                            l("Longest focus", "Maior foco"),
                            studioDate(block.start) + " · " + block.duration.elapsed, "scope")
                    }
                    if let top = book.variety.max(by: { $0.value < $1.value }) {
                        studioValue(
                            l("Most different apps", "Maior variedade de apps"),
                            studioDate(top.key) + " · \(top.value) apps", "square.grid.2x2")
                    }
                    ForEach(book.milestones.keys.sorted(), id: \.self) { key in
                        studioValue(key, studioDate(book.milestones[key]!), "flag", .apricot)
                    }
                    ForEach(book.records.keys.sorted(), id: \.self) { key in
                        studioValue(
                            model.apps[key]?.name ?? key,
                            l("Day 100", "Dia 100") + " · " + studioDate(book.records[key]!), "medal", .apricot)
                    }
                    DisclosureGroup(l("First uses", "Primeiros usos")) {
                        ForEach(book.first.keys.sorted { book.first[$0]! > book.first[$1]! }, id: \.self) { key in
                            studioValue(model.apps[key]?.name ?? key, studioDate(book.first[key]!))
                        }
                    }
                }
                if !model.professional { returning(book) }
                panel(l("Back after 30 days", "Retornos após 30 dias")) {
                    ForEach(book.rediscovered.keys.sorted(), id: \.self) { key in
                        studioValue(
                            model.apps[key]?.name ?? key, studioDate(book.rediscovered[key]!),
                            "arrow.uturn.backward")
                    }
                    if book.rediscovered.isEmpty {
                        hint(l("No long absences yet.", "Nenhum retorno após ausência longa."))
                    }
                }
                panel(l("Dormant for 30+ days", "Sem uso há 30 dias ou mais")) {
                    ForEach(book.dormant, id: \.self) { key in
                        studioValue(
                            model.apps[key]?.name ?? key,
                            report.apps[key, default: 0].elapsed + " · " + studioDate(report.journeys[key]!.last),
                            "moon", .lilac)
                    }
                    if book.dormant.isEmpty {
                        hint(
                            l(
                                "All recorded apps were used recently.",
                                "Todos os apps registrados tiveram uso recente."))
                    }
                }
                panel(l("Balance challenge", "Desafio de equilíbrio")) {
                    Toggle(
                        l("Show personal medals and streaks", "Mostrar medalhas e sequências pessoais"),
                        isOn: $badges)
                    if badges {
                        Picker(l("Challenge length", "Duração do desafio"), selection: $challengeDays) {
                            ForEach([7, 14, 30, 90], id: \.self) { n in Text("\(n) " + l("days", "dias")).tag(n) }
                        }.pickerStyle(.segmented)
                        Stepper(
                            l("Daily screen limit", "Limite diário de uso") + " · \(restGoal)h", value: $restGoal,
                            in: 1...23)
                        Stepper(
                            l("Distraction limit", "Limite de distrações") + " · \(distractionGoal) min",
                            value: $distractionGoal, in: 0...720, step: 5)
                        award
                        Button(l("Save share card", "Salvar cartão para compartilhar")) {
                            model.attempt { try saveCard(award, "Balance") }
                        }
                    }
                }.task(id: "\(restGoal)-\(distractionGoal)-\(badges)-\(challengeDays)-\(revision)") {
                    guard badges else { return }
                    let apps = model.apps
                    let hours = restGoal
                    let minutes = distractionGoal
                    let length = challengeDays
                    let result = await Task.detached {
                        let cal = Calendar.current
                        let today = cal.startOfDay(for: Date())
                        let distracted = Report(
                            Archive(
                                apps: Array(apps.values),
                                sessions: report.sessions.filter { apps[$0.app]?.rating == "Distracting" })
                        ).daily
                        var streak = 0
                        var wins = 0
                        for n in 1...max(length, report.daily.count + 1) {
                            let day = cal.date(byAdding: .day, value: -n, to: today)!
                            if let time = report.daily[day], time <= Double(hours) * 3600,
                                distracted[day, default: 0] <= Double(minutes) * 60
                            {
                                if n <= length { wins += 1 }
                                if streak == n - 1 { streak += 1 }
                            } else if n > length {
                                break
                            }
                        }
                        return (wins, streak)
                    }.value
                    if !Task.isCancelled { challengeResult = result }
                }
            } else {
                ProgressView()
            }
        }.task(id: revision) {
            let db = model.store
            let focus = model.focus
            do {
                let result = try await Task.detached {
                    let raw = try db.dashboard(nil)
                    let apps = raw.apps.filter { !$0.ignored && $0.id != Confidential.id }
                    let r = Report(Archive(apps: apps, sessions: raw.sessions), focusMinutes: focus)
                    let plan = db.mode == .personal ? try db.routine() : nil
                    let markers = db.mode == .personal ? try db.journal(.milestone) : []
                    return (r, MemoryBook(r, plan: plan), markers)
                }.value
                guard !Task.isCancelled else { return }
                (report, book, milestones) = result
            } catch { model.errorMessage = error.localizedDescription }
        }
    }
    private func yearTimeline(_ years: [MemoryBook.Year]) -> some View {
        panel(l("Through the years", "Ao longo dos anos")) {
            ForEach(years) { year in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(String(year.id)).font(.title2.bold())
                        Spacer()
                        Text("\(year.days) " + l("active days", "dias ativos") + " · " + year.seconds.elapsed)
                            .foregroundStyle(Color.quiet)
                    }
                    ForEach(Array(ranking(year.categories).prefix(3)), id: \.key) { row in
                        HStack {
                            Text(categoryName(row.key)).frame(width: 148, alignment: .leading)
                            Track(ratio: row.value / max(year.seconds, 1), color: shade(row.key))
                            Text(row.value.elapsed).monospacedDigit().frame(width: 90, alignment: .trailing)
                        }
                    }
                    ForEach(year.habits.keys.sorted(), id: \.self) { name in
                        studioValue(name, Double((year.habits[name] ?? 0) * 60).elapsed, "leaf", .sea)
                    }
                }
                if year.id != years.last?.id { Divider() }
            }
            hint(
                l(
                    "Top categories by recorded Mac time. Habit minutes are separate.",
                    "Principais categorias por uso do Mac. Minutos dos hábitos são contabilizados à parte."))
        }
    }
    var award: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Chrona · " + l("Balance", "Equilíbrio"), systemImage: "leaf.fill").foregroundStyle(Color.sea)
                .font(.headline)
            Text("\(challengeResult.0) / \(challengeDays) " + l("days within limits", "dias dentro dos limites"))
                .font(
                    .title.bold())
            Text(l("Consecutive days", "Dias seguidos") + " · \(challengeResult.1)")
            HStack {
                ForEach([1, challengeDays / 2, challengeDays * 3 / 4, challengeDays], id: \.self) { n in
                    Label("\(n)", systemImage: "medal.fill").foregroundStyle(
                        n <= challengeResult.0 ? Color.apricot : Color.quiet)
                }
            }
            hint(
                l(
                    "Only completed days with recorded activity earn credit.",
                    "Só contam dias completos com atividade registrada."))
        }.padding(20).surface()
    }
}
