import ChronaCore
import SwiftUI

struct GoalHistoryView: View {
    @ObservedObject var model: Monitor
    let goal: Goal
    @Environment(\.dismiss) private var dismiss
    @State private var selection = 0
    @State private var history: GoalHistory?
    @State private var failed = false
    @State private var misses = false

    private var choices: [Int] {
        switch goal.period {
        case "week": [4, 12, 26]
        case "month": [3, 6, 12]
        default: [7, 30, 90]
        }
    }
    private var units: String {
        switch goal.period {
        case "week": l("weeks", "semanas")
        case "month": l("months", "meses")
        default: l("days", "dias")
        }
    }
    private var available: Bool {
        model.enabled && model.unlocked && !model.changingHistory && !model.hub.locked
            && model.goals.contains(goal)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(goal.displayName(model.apps)).font(.title2.bold()).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(l("Done", "Concluir")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack {
                Text(
                    goal.isLimit
                        ? l("Limit history", "Histórico do limite") : l("Goal history", "Histórico da meta")
                )
                .font(.headline)
                Spacer()
                Picker(l("Completed periods", "Períodos encerrados"), selection: $selection) {
                    ForEach(choices.indices, id: \.self) { i in
                        Text("\(choices[i]) " + units).tag(i)
                    }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 287)
                    .accessibilityLabel(l("Completed periods", "Períodos encerrados"))
            }
            if let history, available {
                results(history)
            } else if failed {
                ContentUnavailableView(l("History unavailable", "Histórico indisponível"), systemImage: "clock")
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(
                l(
                    "Uses current rules for completed periods, even before this rule was saved. Periods without activity and time off do not count.",
                    "Aplica a regra atual aos períodos encerrados, inclusive antes da criação da regra. Descansos e períodos sem registros ficam de fora."
                )
            ).font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }.padding(20).frame(width: 622, height: 488).background(Color.page)
            .task(id: [selection, model.revision]) { await load() }
            .onChange(of: available) { if !available { dismiss() } }
    }

    @ViewBuilder private func results(_ history: GoalHistory) -> some View {
        let included = history.recorded
        let met = history.successes
        let scale = history.entries.reduce(1.0) { max($0, $1.threshold, $1.seconds) }
        let rows = history.entries.filter { !misses || $0.success == false }
        HStack(spacing: 12) {
            if included == 0 {
                Text(l("No periods with activity", "Nenhum período com atividade"))
            } else {
                Text(
                    (Double(met) / Double(included)).formatted(
                        .percent.precision(.fractionLength(0)).locale(uiLocale))
                )
                .font(.title.bold()).foregroundStyle(Color.sea)
                VStack(alignment: .leading, spacing: 2) {
                    Text(goal.isLimit ? l("Below limit", "Abaixo do limite") : l("Goal met", "Meta cumprida"))
                        .bold()
                    Text(
                        "\(met)" + l(" of ", " de ") + "\(included) "
                            + (included == 1
                                ? (Period(rawValue: goal.period)?.title.lowercased() ?? units) : units)
                    )
                    .font(.callout).foregroundStyle(Color.quiet)
                }
            }
            Spacer()
            Toggle(
                goal.isLimit
                    ? l("Limit reached only", "Só limites atingidos") : l("Missed only", "Só metas não cumpridas"),
                isOn: $misses
            )
            .toggleStyle(.checkbox).disabled(met == included && !misses)
        }.padding(13).surface()
        if rows.isEmpty {
            ContentUnavailableView(
                l("No matching periods", "Nenhum período correspondente"), systemImage: "calendar")
        } else {
            List(rows) { entry in row(entry, scale: scale) }
                .listStyle(.plain).scrollContentBackground(.hidden).surface()
        }
    }

    private func date(_ range: DateInterval) -> String {
        switch goal.period {
        case "month": return range.start.formatted(.dateTime.locale(uiLocale).month(.wide).year())
        case "week":
            return range.start.formatted(.dateTime.locale(uiLocale).month(.twoDigits).day(.twoDigits))
                + " – "
                + range.end.addingTimeInterval(-1).formatted(
                    .dateTime.locale(uiLocale).month(.twoDigits).day(.twoDigits).year())
        default:
            return range.start.formatted(
                .dateTime.locale(uiLocale).weekday(.abbreviated).day().month(.abbreviated).year())
        }
    }
    private func row(_ entry: GoalHistory.Entry, scale: Double) -> some View {
        HStack(spacing: 10) {
            Text(date(entry.range)).frame(width: 174, alignment: .leading)
            if let success = entry.success {
                let color: Color = success ? .sea : .apricot
                Track(ratio: entry.seconds / scale, color: color)
                    .overlay {
                        GeometryReader { geometry in
                            Capsule().fill(Color.ink).frame(width: 2, height: 12)
                                .offset(x: max(0, (geometry.size.width - 2) * entry.threshold / scale), y: -3)
                        }
                    }.accessibilityHidden(true)
                Text(entry.seconds.elapsed + " / " + entry.threshold.elapsed).font(.callout)
                    .monospacedDigit().frame(width: 151, alignment: .trailing)
                HStack(spacing: 4) {
                    Image(systemName: success ? "checkmark.circle.fill" : "minus.circle").foregroundStyle(color)
                        .accessibilityHidden(true)
                    Text(status(success)).font(.callout)
                }.frame(width: 110, alignment: .leading)
            } else {
                Spacer()
                Text(entry.timeOff ? l("Time off", "Descanso") : l("No activity recorded", "Sem registros"))
                    .foregroundStyle(Color.quiet)
            }
        }.padding(.vertical, 4).accessibilityElement(children: .combine)
    }
    private func status(_ success: Bool) -> String {
        if goal.isLimit {
            return success ? l("Below limit", "Abaixo do limite") : l("Limit reached", "Limite atingido")
        }
        return success ? l("Met", "Cumprida") : l("Missed", "Não cumprida")
    }

    private func load() async {
        guard available else {
            dismiss()
            return
        }
        failed = false
        if history?.entries.count != choices[selection] {
            history = nil
            misses = false
        }
        let store = model.store
        let count = choices[selection]
        let workdays = model.workdays
        let focus = model.focus
        let mode = model.mode
        let goal = goal
        let job = Task.detached(priority: .userInitiated) {
            try store.goalHistory(for: goal, count: count, workdays: workdays, focusMinutes: focus, mode: mode)
        }
        do {
            let value = try await withTaskCancellationHandler {
                try await job.value
            } onCancel: {
                job.cancel()
            }
            guard !Task.isCancelled, available else { return }
            history = value
        } catch {
            guard !Task.isCancelled else { return }
            history = nil
            failed = true
        }
    }
}
