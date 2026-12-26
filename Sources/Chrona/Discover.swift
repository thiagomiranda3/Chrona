import ChronaCore
import SwiftUI

struct Discover: View {
    @ObservedObject var model: Monitor
    let openDay: (Date) -> Void
    @State private var tab = 0
    @State private var anchor = Date.now
    @State private var from = Calendar.current.date(byAdding: .day, value: -14, to: Date())!
    @State private var to = Calendar.current.date(byAdding: .day, value: -7, to: Date())!
    @State private var length = 7
    @State private var result: Snapshot?
    @State private var failure = ""
    @State private var hovered: Int?
    @State private var story = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var cal: Calendar { .current }
    private struct Request: Equatable, Sendable {
        var tab: Int
        var range: DateInterval
        var previous: DateInterval?
        var revision: Int
        var focus: Int
    }
    private struct Snapshot: Sendable {
        let request: Request
        let current: Report
        let previous: Report
        let recap: Recap
        let patterns: Patterns
        let routine: RoutineBaseline?
        let bars: [TimeBin]
    }
    private func days(_ start: Date, _ count: Int) -> DateInterval {
        let day = cal.startOfDay(for: start)
        return DateInterval(start: day, end: cal.date(byAdding: .day, value: count, to: day)!)
    }
    private var request: Request {
        let range: DateInterval
        let previous: DateInterval?
        switch tab {
        case 1:
            let week = cal.dateInterval(of: .weekOfYear, for: anchor)!
            range =
                week.end > Date.now
                ? cal.dateInterval(of: .weekOfYear, for: week.start.addingTimeInterval(-1))! : week
            previous = cal.dateInterval(of: .weekOfYear, for: range.start.addingTimeInterval(-1))
        case 2:
            range = days(to, length)
            previous = days(from, length)
        case 3:
            range = cal.dateInterval(of: .year, for: anchor)!
            previous = nil
        default:
            let end = cal.startOfDay(for: anchor)
            range = days(cal.date(byAdding: .day, value: -28, to: end)!, 28)
            previous = days(cal.date(byAdding: .day, value: -28, to: range.start)!, 28)
        }
        return Request(tab: tab, range: range, previous: previous, revision: model.revision, focus: model.focus)
    }
    private func load(_ key: Request) async {
        let db = model.store
        failure = ""
        result = nil
        hovered = nil
        story = 0
        let work = Task.detached(priority: .userInitiated) {
            let data = Report(try db.history(key.range), in: key.range, focusMinutes: key.focus)
            try Task.checkCancellation()
            var previous = Report(Archive(apps: [], sessions: []))
            var routine: RoutineBaseline?
            if let prior = key.previous {
                previous = Report(try db.history(prior), in: prior, focusMinutes: key.focus)
                routine = RoutineBaseline(current: data, history: previous, dates: prior)
            }
            try Task.checkCancellation()
            return Snapshot(
                request: key, current: data, previous: previous, recap: Recap(data), patterns: Patterns(data),
                routine: routine, bars: TimeBin.series(data, interval: key.range, isDay: false))
        }
        do {
            let snapshot = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, key == request else { return }
            result = snapshot
        } catch is CancellationError {} catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }
    private func label(_ range: DateInterval) -> String {
        (range.start..<range.end.addingTimeInterval(-1)).formatted(
            .interval.year().month(.abbreviated).day().locale(uiLocale))
    }
    private func clock(_ hour: Int) -> String { String(format: "%02d:00", hour) }
    private var controls: some View {
        VStack(spacing: 14) {
            Picker(l("Explore", "Explorar"), selection: $tab) {
                Text(l("Work patterns", "Padrões de uso")).tag(0)
                Text(l("Weekly review", "Resumo semanal")).tag(1)
                Text("Time Machine").tag(2)
                Text("Chrona Wrapped").tag(3)
            }.labelsHidden().pickerStyle(.segmented)
            if tab == 2 {
                HStack {
                    DatePicker("A", selection: $from, in: ...Date.now, displayedComponents: .date)
                    Button {
                        let a = from
                        from = to
                        to = a
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                    }.accessibilityLabel(l("Swap dates", "Inverter datas"))
                    DatePicker("B", selection: $to, in: ...Date.now, displayedComponents: .date)
                    Picker(l("Days", "Dias"), selection: $length) {
                        ForEach([1, 7, 14, 30], id: \.self) { n in Text(String(n)).tag(n) }
                    }.frame(width: 110)
                }
            } else {
                HStack {
                    let range = request.range
                    let component: Calendar.Component = tab == 3 ? .year : .day
                    let amount = tab == 1 ? 7 : tab == 3 ? 1 : 28
                    Button {
                        anchor = cal.date(
                            byAdding: component, value: -amount, to: tab == 1 ? range.start : anchor)!
                    } label: {
                        Image(systemName: "chevron.left")
                    }.accessibilityLabel(l("Earlier", "Anterior"))
                    Text(tab == 3 ? String(cal.component(.year, from: anchor)) : label(range)).font(.headline)
                    Button {
                        anchor = min(
                            .now,
                            cal.date(byAdding: component, value: amount, to: tab == 1 ? range.start : anchor)!)
                    } label: {
                        Image(systemName: "chevron.right")
                    }.disabled(
                        tab == 1
                            ? range.end >= cal.dateInterval(of: .weekOfYear, for: .now)!.start
                            : tab == 3 ? range.end > .now : cal.isDateInToday(anchor)
                    ).accessibilityLabel(l("Later", "Próximo"))
                    Spacer()
                    Button(l("Latest", "Mais recente")) { anchor = .now }.buttonStyle(.plain).foregroundStyle(
                        Color.sea)
                }
            }
        }.padding(15).surface()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            controls
            if let s = result, s.request == request {
                if tab == 2 {
                    machine(s)
                } else if s.current.total == 0 {
                    ContentUnavailableView(
                        l("No recorded days", "Sem dias registrados"), systemImage: "calendar",
                        description: Text(l("Try another period.", "Experimente outro período."))
                    ).frame(minHeight: 220)
                } else if tab == 3 {
                    wrapped(s)
                } else if tab == 1 {
                    weekly(s)
                } else {
                    patterns(s)
                }
            } else if failure.isEmpty {
                ProgressView().frame(maxWidth: .infinity, minHeight: 180)
            } else {
                Text(failure).foregroundStyle(Color.rose)
            }
        }.task(id: request) { await load(request) }
            .onChange(of: tab) {
                anchor = .now
                story = 0
            }
            #if DEBUG
                .onAppear {
                    if model.preview, let value = ProcessInfo.processInfo.environment["CHRONA_DISCOVER"],
                        let page = Int(value)
                    {
                        tab = page
                    }
                }
            #endif
    }

    private func detail(_ cell: Patterns.Cell) -> String {
        let day = uiLocale.calendar.weekdaySymbols[cell.weekday - 1]
        guard cell.samples > 0 else { return day + l(" · No data", " · Sem dados") }
        return day + " · " + clock(cell.hour) + " · " + cell.mean.elapsed + l(" average across ", " em média em ")
            + String(cell.samples) + l(" active days", " dias ativos")
    }
    private func matrix(_ p: Patterns) -> some View {
        panel(l("Average activity by hour", "Atividade média por hora")) {
            let maxValue = max(1, p.peak?.mean ?? 1)
            VStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { row in
                    HStack(spacing: 3) {
                        Text(uiLocale.calendar.shortWeekdaySymbols[p.cells[row * 24].weekday - 1]).font(.caption)
                            .frame(width: 38, alignment: .leading)
                        ForEach(0..<24, id: \.self) { hour in
                            let cell = p.cells[row * 24 + hour]
                            RoundedRectangle(cornerRadius: 3).fill(
                                cell.mean > 0
                                    ? Color.wave.opacity(0.18 + 0.82 * cell.mean / maxValue)
                                    : Color.control.opacity(cell.samples == 0 ? 0.28 : 0.82)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 3).strokeBorder(
                                    hovered == cell.id ? Color.ink : Color.clear)
                            )
                            .frame(height: 17)
                            .onHover { active in
                                if active { hovered = cell.id } else if hovered == cell.id { hovered = nil }
                            }
                            .accessibilityLabel(detail(cell))
                        }
                    }
                }
                HStack(spacing: 3) {
                    Color.clear.frame(width: 38, height: 10)
                    ForEach(0..<24, id: \.self) { h in
                        Text(h % 3 == 0 ? String(h) : "").font(.caption2).foregroundStyle(Color.quiet).frame(
                            maxWidth: .infinity)
                    }
                }
            }
            if let cell = p.cells.first(where: { $0.id == hovered }) ?? p.peak {
                Label(detail(cell), systemImage: "clock").foregroundStyle(Color.sea).font(.callout)
            }
        }
    }

    @ViewBuilder private func patterns(_ s: Snapshot) -> some View {
        let p = s.patterns
        HStack {
            stat(l("Active days", "Dias ativos"), String(p.activeDays), "calendar")
            stat(l("Daily average", "Média diária"), p.dailyMean.elapsed, "clock")
            stat(l("Peak focus", "Pico de foco"), p.focusPeak.map { self.clock($0) } ?? "—", "scope")
        }
        matrix(p)
        panel(l("Your routine", "Sua rotina")) {
            routineComparison(s.routine)
            Divider()
            focusNotes(p)
            returnNotes(s)
        }
    }
    @ViewBuilder private func routineComparison(_ routine: RoutineBaseline?) -> some View {
        if let baseline = routine, let mean = baseline.mean, let current = baseline.comparableMean {
            let diff = current - mean
            let sign = diff < 0 ? "−" : "+"
            let amounts = [mean.elapsed, " → ", current.elapsed, "  (", sign, abs(diff).elapsed, ")"].joined()
            let caption = [
                label(baseline.dates), " · ", String(baseline.samples),
                l(" historical days · ", " dias anteriores · "), String(baseline.matchedDays),
                l(" matched days", " dias comparáveis"),
            ].joined()
            Text(l("Daily usage on matching weekdays", "Uso diário nos mesmos dias da semana")).font(.headline)
            Text(amounts).font(.title2.monospacedDigit())
            Text(caption).font(.callout).foregroundStyle(Color.quiet)
        } else {
            Text(
                l(
                    "More history is needed to compare the same weekdays.",
                    "É preciso mais histórico para comparar os mesmos dias da semana.")
            ).foregroundStyle(Color.quiet)
        }
    }
    @ViewBuilder private func focusNotes(_ p: Patterns) -> some View {
        if let h = p.focusPeak {
            Label(
                clock(h) + " · " + p.focused[h, default: 0].elapsed
                    + l(" inside sustained blocks", " em blocos contínuos"), systemImage: "scope")
        }
        if let rate = p.returnsPerHour {
            Label(
                rate.formatted(.number.precision(.fractionLength(1)).locale(uiLocale))
                    + l(" quick returns per active hour", " retornos rápidos por hora ativa"),
                systemImage: "arrow.uturn.backward")
        }
    }
    @ViewBuilder private func returnNotes(_ s: Snapshot) -> some View {
        let p = s.patterns
        if let app = s.current.quickReturnApps.first {
            HStack {
                AppBadge(id: app.id, model: model)
                Text("· " + String(app.count) + l(" returns under 10s", " retornos abaixo de 10s"))
            }
        }
        if p.distracting > 0 {
            Text(
                p.distracting.elapsed
                    + l(" in apps you marked as distracting", " em apps que você marcou como distração"))
        }
        Text(
            l(
                "Based on foreground activity over 28 completed days. Focus is inferred from continuous use, not measured attention.",
                "Com base no app em primeiro plano em 28 dias completos. Foco é uma estimativa de uso contínuo."
            )
        ).font(.caption).foregroundStyle(Color.quiet)
    }
    @ViewBuilder private func weekly(_ s: Snapshot) -> some View {
        HStack {
            stat(l("Active", "Ativo"), s.current.total.elapsed, "clock")
            stat(Page.focus.title, s.current.focusSeconds.elapsed, "scope")
            stat(l("Active days", "Dias ativos"), String(s.recap.activeDays), "calendar")
        }
        panel(l("Your week", "Sua semana")) {
            UsagePlot(bins: s.bars, stacked: true) { span in openDay(span.start) }.frame(height: 172)
            if s.previous.total > 0 {
                let diff = s.current.total - s.previous.total
                Text(
                    (diff < 0 ? "−" : "+") + abs(diff).elapsed
                        + l(" vs. previous week", " em relação à semana anterior")
                ).fontWeight(.semibold)
            }
            if let day = s.recap.busiest {
                Button {
                    openDay(day)
                } label: {
                    Label(
                        day.formatted(.dateTime.locale(uiLocale).weekday(.wide).day().month()) + " · "
                            + s.current.daily[day, default: 0].elapsed, systemImage: "chart.bar.fill")
                }.buttonStyle(.plain).foregroundStyle(Color.sea)
            }
        }
        leaders(s)
    }
    private func leaders(_ s: Snapshot) -> some View {
        panel(l("Most used", "Mais usados")) {
            ForEach(Array(ranking(s.current.apps).prefix(5)), id: \.key) { item in
                HStack {
                    AppBadge(id: item.key, model: model).frame(width: 166, alignment: .leading)
                    Track(
                        ratio: item.value / max(1, s.current.total),
                        color: shade(s.current.appCategories[item.key] ?? ""))
                    Text(item.value.elapsed).monospacedDigit().frame(width: 84, alignment: .trailing)
                }.accessibilityElement(children: .combine)
            }
        }
    }
    @ViewBuilder private func machine(_ s: Snapshot) -> some View {
        if let before = s.request.previous {
            HStack {
                stat("A · " + label(before), s.previous.total.elapsed, "clock.arrow.circlepath")
                stat("B · " + label(s.request.range), s.current.total.elapsed, "clock")
            }
            if max(before.end, s.request.range.end) > .now {
                Text(l("Includes unfinished days.", "Inclui dias ainda em andamento.")).foregroundStyle(
                    Color.quiet)
            }
            panel(l("Activity by hour", "Atividade por hora")) {
                HStack {
                    Label("A", systemImage: "circle.fill").foregroundStyle(Color.lilac)
                    Label("B", systemImage: "circle.fill").foregroundStyle(Color.sea)
                    Spacer()
                    Text(l("Total for each hour", "Total em cada hora")).font(.caption).foregroundStyle(
                        Color.quiet)
                }
                let maxValue = max(1, max(s.current.hourly.values.max() ?? 0, s.previous.hourly.values.max() ?? 0))
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(0..<24, id: \.self) { hour in
                        let a = s.previous.hourly[hour, default: 0]
                        let b = s.current.hourly[hour, default: 0]
                        let summary = clock(hour) + " · A " + a.elapsed + " · B " + b.elapsed
                        VStack {
                            HStack(alignment: .bottom, spacing: 1) {
                                RoundedRectangle(cornerRadius: 2).fill(Color.lilac).frame(
                                    height: 120 * a / maxValue)
                                RoundedRectangle(cornerRadius: 2).fill(Color.wave).frame(
                                    height: 120 * b / maxValue)
                            }.frame(maxWidth: .infinity, minHeight: 120, alignment: .bottom)
                            Text(hour % 3 == 0 ? String(hour) : "").font(.caption).foregroundStyle(Color.quiet)
                        }.contentShape(Rectangle()).help(summary).accessibilityElement(children: .ignore)
                            .accessibilityLabel(summary)
                    }
                }
            }
            panel(l("What changed", "O que mudou")) {
                if s.current.total == 0 || s.previous.total == 0 {
                    Text(
                        l(
                            "Pick two periods with activity to see changes.",
                            "Escolha dois períodos com atividade para ver as mudanças."))
                } else {
                    ForEach(Array(s.current.changes(since: s.previous, byApp: true).prefix(8))) { item in
                        HStack {
                            AppBadge(id: item.id, model: model)
                            Spacer()
                            Text(item.baseline.elapsed + " → " + item.current.elapsed).foregroundStyle(Color.quiet)
                            Text((item.displayedDelta < 0 ? "−" : "+") + abs(item.displayedDelta).elapsed).frame(
                                width: 82, alignment: .trailing)
                        }.monospacedDigit()
                    }
                }
            }
        }
    }
    @ViewBuilder private func wrapped(_ s: Snapshot) -> some View {
        let app = story == 1 ? s.recap.leadingApp : s.recap.mostFrequent
        let title = [
            l("Time in the foreground", "Tempo em primeiro plano"), l("Your most used app", "Seu app mais usado"),
            l("Longest active streak", "Maior sequência de uso"), l("Your regular", "Presença constante"),
        ][story]
        let value = [
            s.recap.seconds.elapsed, s.recap.leadingApp.flatMap { model.apps[$0]?.name } ?? "—",
            String(s.recap.longestStreak) + l(" days", " dias"),
            s.recap.mostFrequent.flatMap { model.apps[$0]?.name } ?? "—",
        ][story]
        let detail = [
            String(s.recap.activeDays) + l(" active days · ", " dias ativos · ") + String(s.recap.distinctApps)
                + " apps", s.current.apps[app ?? "", default: 0].elapsed,
            s.recap.focus.elapsed + l(" in focus blocks this year", " em blocos de foco no ano"),
            String(s.current.journeys[app ?? ""]?.days ?? 0) + l(" active days", " dias ativos"),
        ][story]
        let hue = palette[story]
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 5) {
                ForEach(0..<4, id: \.self) { index in
                    Button {
                        story = index
                    } label: {
                        Capsule().fill(index <= story ? hue : Color.control).frame(height: 5).padding(.vertical, 6)
                    }.buttonStyle(.plain).accessibilityLabel(l("Card ", "Cartão ") + String(index + 1))
                }
            }
            HStack {
                Brand(size: 26)
                Text("Chrona Wrapped  ·  " + String(cal.component(.year, from: anchor))).font(.headline)
                Spacer()
                if s.request.range.end > .now {
                    Text(l("Year to date", "Ano até agora")).foregroundStyle(Color.quiet)
                }
            }
            Text(title).font(.title3).padding(.top, 12)
            HStack {
                if story == 1 || story == 3, let app { AppGlyph(id: app, model: model, size: 55) }
                Text(value).font(.system(size: 52, weight: .bold, design: .rounded)).lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            Text(detail).font(.headline).foregroundStyle(Color.quiet)
            HStack {
                Button(l("Back", "Voltar")) { story -= 1 }.disabled(story == 0)
                Spacer()
                Button(story == 3 ? l("Replay", "Rever") : l("Next", "Próximo")) { story = (story + 1) % 4 }
                    .buttonStyle(.borderedProminent)
            }
        }.padding(26).background(
            LinearGradient(
                colors: [hue.opacity(0.18), Color.surface], startPoint: .topTrailing, endPoint: .bottomLeading),
            in: RoundedRectangle(cornerRadius: 18)
        )
        .animation(reduced ? nil : .easeInOut(duration: 0.25), value: story)
        panel(l("Months of activity", "Meses de atividade")) {
            UsagePlot(bins: s.bars, stacked: true).frame(height: 145)
        }
        leaders(s)
    }
}
