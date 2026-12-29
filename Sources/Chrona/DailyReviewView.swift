import ChronaCore
import SwiftUI

struct DailyReviewView: View {
    @ObservedObject var model: Monitor
    let report: Report
    let day: Date
    let revision: Int
    let showApp: (String) -> Void
    let showTimeline: () -> Void
    @Binding var reflectionPeriod: Int
    let reviewDay: (Date) -> Void
    @AppStorage("bedtime") private var bedtime = -1
    @State private var section = 0
    private var mapVisible: Bool { section == 1 }
    @State private var review: DailyReview?
    @State private var editing: ReviewItem?
    @State private var showCompleted = false
    @State private var limit = 8
    @State private var failure = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !model.professional {
                Picker(l("View", "Seção"), selection: $section) {
                    Text(l("Review", "Revisão")).tag(0)
                    Text(l("Day map", "Mapa do dia")).tag(1)
                    Text(l("Coach", "Orientação")).tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 330)
            }
            if mapVisible && !model.professional {
                DayMapView(model: model, day: day, revision: revision)
            } else if section == 2 && !model.professional {
                if let review, let plan = review.plan,
                    Calendar.current.isDate(review.reviewedDay, inSameDayAs: day)
                {
                    CoachingView(model: model, day: day, plan: plan, report: report, review: review).id(
                        review.reviewedDay)
                } else if !failure.isEmpty {
                    Text(failure)
                } else {
                    ProgressView()
                }
            } else {
                summary
            }
        }
        .onAppear {
            #if DEBUG
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_ROUTINE"] == "4" {
                    section = 1
                }
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_COACH"] == "1" { section = 2 }
            #endif
        }
        .task(id: "\(day)-\(revision)-\(bedtime)-\(mapVisible)") {
            if !mapVisible { await load() }
        }
        .sheet(item: $editing) { item in
            SessionEditor(model: model, session: item.session, reviewReason: item.reason)
        }
    }

    @ViewBuilder private var summary: some View {
        if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
        if let review, Calendar.current.isDate(review.reviewedDay, inSameDayAs: day) {
            HStack {
                stat(l("Recorded", "Registrado"), report.total.elapsed, "clock")
                stat(l("Focus blocks", "Blocos de foco"), report.focusSeconds.elapsed, "scope")
                stat(l("Quick returns", "Voltas rápidas"), String(report.quickReturns), "arrow.uturn.backward")
            }
            if let plan = review.plan {
                ReflectionPanel(model: model, day: day, plan: plan, period: $reflectionPeriod, reviewDay: reviewDay)
                    .id(review.reviewedDay)
                observations(review)
            }
            if report.total > 0 {
                insights(review)
                goals
            } else {
                ContentUnavailableView(
                    l("No activity recorded", "Sem atividade registrada"), systemImage: "calendar")
            }
            checks(review)
        } else if failure.isEmpty {
            ProgressView()
        }
    }

    @ViewBuilder private func observations(_ review: DailyReview) -> some View {
        if let window = review.evening {
            panel(l("Before bed", "Antes de dormir")) {
                let times =
                    window.start.formatted(.dateTime.locale(uiLocale).hour().minute()) + " – "
                    + window.end.formatted(.dateTime.locale(uiLocale).hour().minute())
                studioValue(times, review.eveningSeconds?.elapsed ?? l("Upcoming", "Em breve"), "moon.stars")
                hint(
                    l(
                        "Recorded activity only. Bedtimes before 6 am belong to the previous evening.",
                        "Apenas uso registrado. Horários antes das 6h contam para a noite anterior."))
            }
        }
        if !review.peaks.isEmpty {
            panel(l("Repeated visits", "Visitas repetidas")) {
                ForEach(review.peaks.prefix(5)) { peak in
                    Button {
                        showApp(peak.id)
                    } label: {
                        HStack {
                            AppBadge(id: peak.id, model: model)
                            Spacer()
                            Text(
                                peak.start.formatted(date: .omitted, time: .shortened) + " – "
                                    + peak.end.formatted(date: .omitted, time: .shortened)
                            ).foregroundStyle(Color.quiet)
                            Text("\(peak.count)×").monospacedDigit().bold()
                        }.contentShape(Rectangle())
                    }.buttonStyle(HoverButton())
                }
                hint(
                    l(
                        "Most visits of up to a minute within ten minutes. At least three visits are required.",
                        "Maior número de visitas de até um minuto em dez minutos. São necessárias três visitas."))
            }
        }
    }

    private func delta(_ seconds: Double) -> String {
        (seconds < 0 ? "−" : seconds > 0 ? "+" : "") + abs(seconds).elapsed
    }

    private func insights(_ value: DailyReview) -> some View {
        panel(l("Compared with your routine", "Em relação à sua rotina")) {
            if let average = value.average {
                studioValue(
                    l("Change from average", "Variação sobre a média") + " · " + average.elapsed,
                    delta(report.total - average), "calendar.badge.clock")
                let dates = value.dates.map { $0.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated)) }
                let until =
                    value.cutoff.map {
                        l(" through ", " até ") + $0.formatted(.dateTime.locale(uiLocale).hour().minute())
                    } ?? ""
                hint(
                    l("Same weekday", "Mesmo dia da semana") + until + " · \(dates.count) "
                        + l("active days", "dias ativos") + " · " + dates.joined(separator: ", "))
                ForEach(value.changes) { change in
                    Button {
                        showApp(change.id)
                    } label: {
                        HStack {
                            AppBadge(id: change.id, model: model)
                            Spacer()
                            Text(change.seconds.elapsed + l(" vs ", " ante ") + change.usual.elapsed)
                                .foregroundStyle(Color.quiet)
                            Text(delta(change.difference)).monospacedDigit().fontWeight(.medium).frame(
                                minWidth: 88, alignment: .trailing)
                            Image(systemName: "chevron.right").foregroundStyle(Color.quiet)
                        }.padding(.vertical, 3).contentShape(Rectangle())
                    }.buttonStyle(HoverButton()).accessibilityHint(l("Open app profile", "Abrir perfil do app"))
                }
            } else {
                hint(
                    l(
                        "Comparisons need two active days on this weekday in the previous four weeks. Missing days are skipped.",
                        "A comparação exige dois dias ativos neste dia da semana nas quatro semanas anteriores. Dias sem registros ficam de fora."
                    ))
            }
            if let top = ranking(report.quickReturnsByApp.mapValues(Double.init)).first, top.value >= 2 {
                let name = model.apps[top.key]?.name ?? top.key
                hint(
                    l(
                        "You returned to the previous app within 10 seconds after visiting \(name) \(Int(top.value)) times. Check those switches in the timeline.",
                        "Em \(Int(top.value)) visitas a \(name), você voltou ao app anterior em menos de 10 segundos. Confira as trocas na linha do tempo."
                    ))
            } else if let peak = report.peak {
                hint(
                    l("Your busiest hour started at \(peak):00.", "A hora com mais atividade começou às \(peak)h.")
                        + " · " + report.hourly[peak, default: 0].elapsed)
            }
            Button(l("View timeline", "Ver linha do tempo"), action: showTimeline)
        }
    }

    @ViewBuilder private var goals: some View {
        let daily = model.goals.filter { $0.period == "day" }
        if !daily.isEmpty {
            panel(l("Daily goals and limits", "Metas e limites do dia")) {
                ForEach(daily) { goal in
                    let time = model.windowsApps.resolved(goal).seconds(in: report, apps: model.apps)
                    let label = goal.displayName(model.apps)
                    let target = Double(goal.targetMinutes(on: day, workdays: model.workdays)) * 60
                    let status =
                        goal.isLimit
                        ? (time >= target ? l("Limit reached", "Limite atingido") : l("Limit", "Limite"))
                        : (time >= target ? l("Goal met", "Meta atingida") : l("Goal", "Meta"))
                    studioValue(
                        label + " · " + status, time.elapsed + " / " + target.elapsed,
                        goal.isLimit ? "hourglass" : "target")
                }
            }
        }
    }

    private func checks(_ review: DailyReview) -> some View {
        let list = ReviewList(review.checks, reviewed: showCompleted, reason: nil, app: nil, longestFirst: true)
        return panel(l("Check intervals", "Conferir intervalos") + " · \(list.completed)/\(list.total)") {
            if list.total == 0 {
                hint(l("No flagged intervals on this day.", "Nenhum intervalo sinalizado neste dia."))
            } else {
                Picker(l("Review status", "Estado da revisão"), selection: $showCompleted) {
                    Text(l("Pending", "Pendentes")).tag(false)
                    Text(l("Reviewed", "Revisados")).tag(true)
                }.pickerStyle(.segmented).frame(maxWidth: 390)
                if list.visible.isEmpty {
                    hint(l("No intervals in this group.", "Não há intervalos neste grupo."))
                }
                ForEach(list.visible.prefix(limit)) { item in
                    HStack {
                        Button {
                            editing = item
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(model.apps[item.session.app]?.name ?? item.session.app).lineLimit(1)
                                Text(displayDate(item.session.start) + " · " + item.reason.label).font(.callout)
                                    .foregroundStyle(Color.quiet)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(HoverButton()).accessibilityHint(l("Inspect interval", "Examinar intervalo"))
                        Text(item.session.seconds.elapsed).monospacedDigit()
                        Button(item.reviewed ? l("Reopen", "Reabrir") : l("Confirm", "Confirmar")) {
                            model.attempt {
                                try model.store.setReviewed(!item.reviewed, for: item)
                                model.revision += 1
                            }
                        }
                    }
                }
                if list.visible.count > limit { Button(l("Show more", "Mostrar mais")) { limit += 20 } }
            }
        }
    }

    private func load() async {
        failure = ""
        let db = model.store
        let active = model.active?.id
        let target = bedtime
        let work = Task.detached(priority: .userInitiated) {
            try DailyReview(store: db, day: day, report: report, active: active, bedtime: target)
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            if !Task.isCancelled { review = result }
        } catch is CancellationError { return } catch { failure = error.localizedDescription }
    }
}

private struct ReflectionPanel: View {
    @ObservedObject var model: Monitor
    let day: Date
    let plan: Routine
    @Binding var period: Int
    let reviewDay: (Date) -> Void
    @State private var showRatings = false
    @State private var failure = ""
    private var current: Reflection { plan.reflection(on: day, period: period) }

    var body: some View {
        panel(l("How did it feel?", "Como foi?")) {
            HStack {
                RatingPeriod(period: $period).frame(maxWidth: 400)
                Spacer()
                Button {
                    showRatings = true
                } label: {
                    Label(l("Rating history", "Histórico de avaliações"), systemImage: "chart.bar")
                }
            }
            HStack(spacing: 15) {
                rating(l("Time well spent", "Tempo bem gasto"), \.quality)
                rating(l("Mood", "Humor"), \.mood)
                rating(l("Energy", "Energia"), \.energy)
            }
            HStack {
                hint(
                    l(
                        "Optional · 1 low to 5 high · Saved locally",
                        "Opcional · 1 baixo a 5 alto · Salvo neste Mac"))
                Spacer()
                if current.rated {
                    Button(l("Clear period", "Limpar período")) {
                        save {
                            $0.quality = 0
                            $0.mood = 0
                            $0.energy = 0
                        }
                    }.buttonStyle(.link)
                }
            }
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
        }
        .sheet(isPresented: $showRatings) {
            RatingHistoryView(model: model, plan: plan, day: day, period: period) { date, part in
                guard model.unlocked, !model.professional, !model.changingHistory else { return }
                period = part
                reviewDay(date)
            }
        }
        #if DEBUG
        .onAppear {
            if model.preview, ProcessInfo.processInfo.environment["CHRONA_RATINGS"] != nil { showRatings = true }
        }
        #endif
    }

    private func rating(_ title: String, _ path: WritableKeyPath<Reflection, Int>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).fontWeight(.medium)
            Picker(
                title,
                selection: Binding(
                    get: { current[keyPath: path] },
                    set: { score in
                        save { $0[keyPath: path] = score }
                    })
            ) {
                Text("–").tag(0)
                ForEach(1...5, id: \.self) { score in Text("\(score)").tag(score) }
            }.labelsHidden().pickerStyle(.segmented)
        }
    }

    private func save(_ edit: (inout Reflection) -> Void) {
        guard model.enabled, model.unlocked, !model.professional, !model.changingHistory else { return }
        do {
            let original = try model.store.routine()
            var next = original
            var value = original.reflection(on: day, period: period)
            edit(&value)
            next.reflect(value, on: day, period: period)
            try model.store.saveRoutine(next, replacing: original)
            model.revision += 1
            failure = ""
        } catch { failure = error.localizedDescription }
    }
}
