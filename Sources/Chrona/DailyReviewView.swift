import ChronaCore
import SwiftUI

struct DailyReviewView: View {
    @ObservedObject var model: Monitor
    let report: Report
    let day: Date
    let revision: Int
    let showApp: (String) -> Void
    let showTimeline: () -> Void
    @State private var review: DailyReview?
    @State private var editing: ReviewItem?
    @State private var showCompleted = false
    @State private var limit = 8
    @State private var failure = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
            if let review {
                HStack {
                    stat(l("Recorded", "Registrado"), report.total.elapsed, "clock")
                    stat(l("Focus blocks", "Blocos de foco"), report.focusSeconds.elapsed, "scope")
                    stat(l("Quick returns", "Voltas rápidas"), String(report.quickReturns), "arrow.uturn.backward")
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
        .task(id: revision) { await load() }
        .sheet(item: $editing) { item in
            SessionEditor(model: model, session: item.session, reviewReason: item.reason)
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
                    let time =
                        goal.target == "Focus"
                        ? report.focusSeconds
                        : goal.target == "Total"
                            ? report.total : report.apps[goal.target] ?? report.categories[goal.target] ?? 0
                    let label =
                        model.apps[goal.target]?.name
                        ?? (goal.target == "Focus" ? Page.focus.title : categoryName(goal.target))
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
        let work = Task.detached(priority: .userInitiated) {
            try DailyReview(store: db, day: day, report: report, active: active)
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
