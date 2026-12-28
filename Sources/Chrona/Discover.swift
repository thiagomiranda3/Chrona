import ChronaCore
import SwiftUI

struct Discover: View {
    @ObservedObject var model: Monitor
    let openInterval: (DateInterval, String?) -> Void
    @State private var showingValues = false
    @State private var comparing = false
    @State private var tab = 0
    @State private var anchor = Date.now
    @State private var from = Calendar.current.date(byAdding: .day, value: -14, to: Date())!
    @State private var to = Calendar.current.date(byAdding: .day, value: -7, to: Date())!
    @State private var length = 7
    @State private var result: Snapshot?
    @State private var failure = ""
    @State private var hovered: Int?
    @State private var story = 0
    @State private var period: RecapPeriod = .year
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var cal: Calendar { .current }
    private struct Request: Equatable, Sendable {
        var tab: Int
        var range: DateInterval
        var previous: DateInterval?
        var revision: Int
        var focus: Int
        var period: RecapPeriod
    }
    private struct Snapshot: Sendable {
        let request: Request
        let current: Report
        let previous: Report
        let recap: Recap
        let patterns: Patterns?
        let routine: RoutineBaseline?
        let bars: [TimeBin]
        let previousBars: [TimeBin]
        let summary: Retrospective?
        let comparison: DateInterval?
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
            range = period.window(containing: anchor)
            previous = nil
        default:
            let end = cal.startOfDay(for: anchor)
            range = days(cal.date(byAdding: .day, value: -28, to: end)!, 28)
            previous = days(cal.date(byAdding: .day, value: -28, to: range.start)!, 28)
        }
        return Request(
            tab: tab, range: range, previous: previous, revision: model.revision, focus: model.focus,
            period: period)
    }
    private func load(_ key: Request) async {
        let db = model.store
        failure = ""
        result = nil
        hovered = nil
        story = 0
        let work = Task.detached(priority: .userInitiated) {
            let now = Date()
            func report(_ range: DateInterval) throws -> Report {
                let raw = try db.dashboard(range)
                let input: Archive
                if key.tab == 3 {
                    let allowed = raw.apps.filter { !$0.ignored && $0.id != Confidential.id }
                    input = Archive(apps: allowed, sessions: raw.sessions)
                } else {
                    input = raw
                }
                return try Report(input, in: range, focusMinutes: key.focus, checking: Task.checkCancellation)
            }
            var data = try report(key.range)
            let bars = key.tab == 1 || key.tab == 3
                ? try Recap.activity(data, in: key.range, now: now, checking: Task.checkCancellation) : []
            // The remaining views need aggregates. Release rows before reading the preceding period.
            data.sessions = []
            try Task.checkCancellation()
            var previous = Report(Archive(apps: [], sessions: []))
            var previousBars = [TimeBin]()
            var routine: RoutineBaseline?
            var comparison: DateInterval?
            var summary: Retrospective?
            if key.tab == 3 {
                comparison = key.period.priorYear(key.range, now: now)
                if let prior = comparison {
                    previous = try report(prior)
                    previous.sessions = []
                }
                let plan = db.mode == .personal ? try db.routine() : nil
                summary = Retrospective(
                    current: data, prior: previous, range: key.range, comparison: comparison, plan: plan, now: now)
            } else if let prior = key.previous {
                previous = try report(prior)
                if key.tab == 1 {
                    previousBars = try Recap.activity(previous, in: prior, now: now, checking: Task.checkCancellation)
                }
                previous.sessions = []
                if key.tab == 0 { routine = RoutineBaseline(current: data, history: previous, dates: prior) }
            }
            try Task.checkCancellation()
            return Snapshot(
                request: key, current: data, previous: previous, recap: Recap(data),
                patterns: key.tab == 0 ? try Patterns(data, check: Task.checkCancellation) : nil,
                routine: routine, bars: bars, previousBars: previousBars, summary: summary,
                comparison: comparison)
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
        (range.start..<range.displayEnd).formatted(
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
            if tab == 3 {
                Picker(l("Period", "Período"), selection: $period) {
                    Text(Period.week.title).tag(RecapPeriod.week)
                    Text(Period.month.title).tag(RecapPeriod.month)
                    Text(l("Quarter", "Trimestre")).tag(RecapPeriod.quarter)
                    Text(Period.year.title).tag(RecapPeriod.year)
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 420)
            }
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
                    let component: Calendar.Component = .day
                    let amount = tab == 1 ? 7 : tab == 3 ? 1 : 28
                    Button {
                        anchor =
                            tab == 3
                            ? range.start.addingTimeInterval(-1)
                            : cal.date(
                                byAdding: component, value: -amount, to: tab == 1 ? range.start : anchor)!
                    } label: {
                        Image(systemName: "chevron.left")
                    }.accessibilityLabel(l("Earlier", "Anterior"))
                    Text(label(range)).font(.headline)
                    Button {
                        anchor =
                            tab == 3
                            ? range.end
                            : min(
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
                } else if let pattern = s.patterns {
                    patterns(s, pattern)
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

    @ViewBuilder private func patterns(_ s: Snapshot, _ p: Patterns) -> some View {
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
            returnNotes(s, p)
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
    @ViewBuilder private func returnNotes(_ s: Snapshot, _ p: Patterns) -> some View {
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
    @ViewBuilder private func activity(_ s: Snapshot, title: String, height: CGFloat) -> some View {
        let unit: Calendar.Component = s.bars.contains { $0.end.timeIntervalSince($0.start) > 25 * 3600 }
            ? .month : .day
        UsagePlot(bins: s.bars, stacked: true, aggregation: unit) { span in openInterval(span, nil) }
            .frame(height: height).accessibilityLabel(title)
        HStack {
            hint(l("Select a bar or drag a range for Timeline.", "Selecione uma barra ou arraste um intervalo para a linha do tempo."))
            Spacer()
            Button(l("Values", "Valores")) { showingValues = true }.accessibilityHint(title)
        }
        .sheet(isPresented: $showingValues) {
            IntervalValues(title: title, bins: s.bars, categories: true, choose: openInterval)
        }
        #if DEBUG
        .onAppear {
            if model.preview && ProcessInfo.processInfo.environment["CHRONA_DISCOVER_VALUES"] == "1" {
                showingValues = true
            }
        }
        #endif
    }

    @ViewBuilder private func weekly(_ s: Snapshot) -> some View {
        HStack {
            stat(l("Active", "Ativo"), s.current.total.elapsed, "clock")
            stat(Page.focus.title, s.current.focusSeconds.elapsed, "scope")
            stat(l("Active days", "Dias ativos"), String(s.recap.activeDays), "calendar")
        }
        panel(l("Your week", "Sua semana")) {
            activity(s, title: l("Your week", "Sua semana"), height: 172)
            if s.previous.total > 0 {
                let diff = s.current.total - s.previous.total
                HStack {
                    Text(
                        (diff < 0 ? "−" : "+") + abs(diff).elapsed
                            + l(" vs. previous week", " em relação à semana anterior")
                    ).fontWeight(.semibold)
                    Spacer()
                    Button(l("Compare weeks", "Comparar semanas")) { comparing = true }
                }
                .sheet(isPresented: $comparing) {
                    WeekComparisonView(current: s.bars, previous: s.previousBars, choose: openInterval)
                }
                #if DEBUG
                .onAppear {
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_WEEK_PAIRS"] == "1" {
                        comparing = true
                    }
                }
                #endif
            }
            if let day = s.recap.busiest {
                Button {
                    if let span = cal.dateInterval(of: .day, for: day) { openInterval(span, nil) }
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
                    Button(l("Hourly details", "Detalhes por hora")) { showingValues = true }
                        .sheet(isPresented: $showingValues) {
                            HourComparisonView(
                                model: model, before: s.previous, after: s.current,
                                first: label(before), second: label(s.request.range))
                        }
                        #if DEBUG
                        .onAppear {
                            if model.preview && ProcessInfo.processInfo.environment["CHRONA_HOUR_VALUES"] != nil {
                                showingValues = true
                            }
                        }
                        #endif
                }
                let pairs = HourComparison.hours(before: s.previous, after: s.current)
                let maxValue = max(1, pairs.map(\.maximum).max() ?? 0)
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(pairs) { row in
                        let hour = row.id
                        let a = row.baseline ?? 0
                        let b = row.current ?? 0
                        let summary = clock(hour) + " · A " + comparisonTime(row.baseline)
                            + " · B " + comparisonTime(row.current)
                        VStack {
                            HStack(alignment: .bottom, spacing: 1) {
                                RoundedRectangle(cornerRadius: 2).fill(Color.lilac).frame(
                                    height: 120 * a / maxValue)
                                RoundedRectangle(cornerRadius: 2).fill(Color.wave).frame(
                                    height: 120 * b / maxValue)
                            }.frame(maxWidth: .infinity, minHeight: 120, alignment: .bottom)
                            Text(hour % 3 == 0 ? String(hour) : "").font(.caption).foregroundStyle(Color.quiet)
                        }.contentShape(Rectangle()).help(summary)
                            .accessibilityRepresentation { Text(summary) }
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
            s.recap.focus.elapsed + l(" in focus blocks", " em blocos de foco"),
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
                Text("Chrona Wrapped  ·  " + label(s.request.range)).font(.headline)
                Spacer()
                if s.request.range.end > .now {
                    Text(l("In progress", "Em andamento")).foregroundStyle(Color.quiet)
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
        panel(l("Recorded activity", "Atividade registrada")) {
            activity(s, title: l("Recorded activity", "Atividade registrada"), height: 145)
        }
        if let summary = s.summary {
            RecapDetail(
                model: model, summary: summary, current: s.current, previous: s.previous,
                range: label(DateInterval(start: s.request.range.start, end: min(Date(), s.request.range.end))),
                earlier: s.comparison.map(label)
            ).id(s.request.range.start)
        }
        leaders(s)
    }
}

private struct RecapDetail: View {
    @ObservedObject var model: Monitor
    let summary: Retrospective
    let current: Report
    let previous: Report
    let range: String
    let earlier: String?
    @State private var work = ""
    @State private var leisure = ""
    @State private var showingCard = false
    @State private var failure = ""

    private var categories: [String] {
        Set(current.categories.keys).union(previous.categories.keys).sorted {
            categoryName($0).localizedStandardCompare(categoryName($1)) == .orderedAscending
        }
    }
    private func percent(_ score: Int?) -> String { score.map { "\($0)%" } ?? "—" }
    private var periodChanges: some View {
        panel(l("Compared with last year", "Em relação ao ano anterior")) {
            studioValue(
                range, "\(current.daily.count)/\(summary.currentDays) " + l("active days", "dias ativos"),
                "calendar")
            if let earlier, previous.total > 0 {
                studioValue(
                    earlier, "\(previous.daily.count)/\(summary.priorDays) " + l("active days", "dias ativos"),
                    "calendar", .sky)
                studioValue(
                    l("Recorded time", "Tempo registrado"), previous.total.elapsed + " → " + current.total.elapsed,
                    "clock")
                studioValue(
                    l("Focus", "Foco"), previous.focusSeconds.elapsed + " → " + current.focusSeconds.elapsed,
                    "scope")
                hint(
                    l(
                        "Gaps can change the comparison. Only dates with records count as active.",
                        "Lacunas podem afetar a comparação. Somente datas com registros contam como ativas."))
            } else {
                hint(l("No records in the earlier period.", "Sem registros no período anterior."))
            }
            if let block = summary.longest {
                studioValue(
                    l("Longest focus", "Maior foco") + " · " + studioDate(block.start), block.duration.elapsed,
                    "timer", .lilac)
            }
            if let day = current.daily.keys.sorted().max(by: {
                current.daily[$0, default: 0] < current.daily[$1, default: 0]
            }) {
                studioValue(
                    l("Busiest day", "Dia mais ativo") + " · " + studioDate(day),
                    current.daily[day, default: 0].elapsed, "sun.max", .apricot)
            }
        }
    }
    private func list(_ ids: [String], _ title: String, _ data: Report, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            if ids.isEmpty { hint(l("No differences", "Sem diferenças")) }
            ForEach(Array(ids.prefix(5)), id: \.self) { id in
                studioValue(model.apps[id]?.name ?? id, data.apps[id, default: 0].elapsed, icon)
            }
        }
    }
    private var interests: some View {
        let keys = summary.shifts.keys.sorted {
            let a = abs(summary.shifts[$0] ?? 0)
            let b = abs(summary.shifts[$1] ?? 0)
            return a == b ? $0 < $1 : a > b
        }
        return panel(l("Changes in your routine", "Mudanças na sua rotina")) {
            list(summary.entered, l("Only this period", "Só neste período"), current, "plus.circle")
            list(summary.left, l("Only last year", "Só no ano anterior"), previous, "minus.circle")
            Divider()
            Text(l("Share of recorded time", "Parcela do tempo registrado")).font(.headline)
            ForEach(Array(keys.prefix(5)), id: \.self) { key in
                let delta = (summary.shifts[key] ?? 0) * 100
                let amount = delta.formatted(.number.precision(.fractionLength(1)).locale(uiLocale))
                studioValue(
                    categoryName(key), (delta > 0 ? "+" : "") + amount + " p.p.", "circle.fill", shade(key))
            }
            hint(
                l(
                    "The two app lists show up to five by usage. They do not establish install or removal dates.",
                    "As listas mostram até cinco apps por tempo de uso. Não indicam instalação ou remoção."))
        }
    }
    private func compareCategory(_ name: String) -> some View {
        let a = previous.categories[name, default: 0].elapsed
        let b = current.categories[name, default: 0].elapsed
        return studioValue(categoryName(name), a + " → " + b, "circle.fill", shade(name))
    }
    private var balance: some View {
        panel(l("Work and leisure", "Trabalho e lazer")) {
            hint(
                l(
                    "Select one category for each side to compare last year with this period.",
                    "Escolha uma categoria de cada lado para comparar o ano anterior com este período."))
            HStack {
                Picker(l("Work", "Trabalho"), selection: $work) {
                    Text("—").tag("")
                    ForEach(categories.filter { $0 != leisure }, id: \.self) { name in
                        Text(categoryName(name)).tag(name)
                    }
                }
                Picker(l("Leisure", "Lazer"), selection: $leisure) {
                    Text("—").tag("")
                    ForEach(categories.filter { $0 != work }, id: \.self) { name in
                        Text(categoryName(name)).tag(name)
                    }
                }
            }
            if !work.isEmpty { compareCategory(work) }
            if !leisure.isEmpty { compareCategory(leisure) }
        }
    }
    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Brand(size: 28)
                Text("Chrona Wrapped").font(.title2.bold())
                Spacer()
                Text(range).font(.headline)
            }
            Text(current.total.elapsed).font(.system(size: 44, weight: .bold, design: .rounded)).foregroundStyle(
                Color.sea)
            Text(l("Recorded on", "Registrado em") + " \(current.daily.count) " + l("active days", "dias ativos"))
            Text(l("Sustained focus", "Foco contínuo") + " · " + current.focusSeconds.elapsed).font(.title3.bold())
        }.padding(24).surface()
    }
    var body: some View {
        periodChanges
        if previous.total > 0 {
            interests
            if categories.count >= 2 { balance }
        }
        if !summary.habits.isEmpty {
            panel(l("Habit goals", "Metas de hábitos")) {
                ForEach(summary.habits) { item in
                    studioValue(item.name, percent(item.previous) + " → " + percent(item.current), "leaf")
                }
                hint(
                    l(
                        "Last year → current. Share of completed days meeting the goal, excluding planned rest. A dash means no eligible days.",
                        "Ano anterior → atual. Percentual de dias encerrados com meta cumprida, sem as folgas. O traço indica ausência de dias elegíveis."
                    ))
            }
        }
        Button(l("Preview summary card", "Prévia do cartão de resumo")) { showingCard = true }
            #if DEBUG
                .task {
                    if model.preview, let path = ProcessInfo.processInfo.environment["CHRONA_WRAPPED_CARD"] {
                        model.attempt {
                            try cardData(card).write(to: URL(fileURLWithPath: path), options: .atomic)
                        }
                    }
                }
            #endif
            .sheet(isPresented: $showingCard) {
                VStack(alignment: .leading, spacing: 18) {
                    card
                    hint(
                        l(
                            "Only the dates and aggregate times above are exported. No app, client or habit names.",
                            "A imagem inclui as datas e os totais acima. Nomes de apps, clientes e hábitos ficam ocultos."
                        ))
                    if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
                    HStack {
                        Button(l("Close", "Fechar")) { showingCard = false }.keyboardShortcut(.cancelAction)
                        Spacer()
                        Button(l("Save PNG", "Salvar PNG")) {
                            do { try saveCard(card, "Wrapped") } catch { failure = error.localizedDescription }
                        }.buttonStyle(.borderedProminent)
                    }
                }.padding(24).frame(width: 650)
            }
    }
}

private struct WeekComparisonView: View {
    let current: [TimeBin]
    let previous: [TimeBin]
    let choose: (DateInterval, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var category: String?

    private func signed(_ amount: Double) -> String {
        guard abs(amount) >= 0.0005 else { return "0s" }
        return (amount < 0 ? "−" : "+") + abs(amount).preciseElapsed
    }

    private func range(_ first: DateInterval, _ last: DateInterval) -> String {
        (first.start..<last.displayEnd).formatted(.interval.year().month(.abbreviated).day().locale(uiLocale))
    }

    @ViewBuilder private func cell(_ interval: DateInterval, value: Double?, peak: Double, color: Color) -> some View {
        let date = studioDate(interval.start)
        let none = l("No record", "Sem registro")
        if let value {
            let title = value > 0 ? value.preciseElapsed : "0s"
            Button {
                dismiss()
                choose(interval, category)
            } label: {
                VStack(alignment: .trailing, spacing: 5) {
                    Text(title).monospacedDigit().fontWeight(.medium)
                    Track(ratio: value / max(0.001, peak), color: color).frame(height: 6)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(value == 0)
                .accessibilityLabel(date).accessibilityValue(title).help(date + " · " + title)
                .accessibilityHint(value == 0 ? "" : l("Open in Timeline", "Abrir na linha do tempo"))
        } else {
            Text(none).font(.callout).foregroundStyle(Color.quiet).frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel(date + ", " + none)
        }
    }

    private func line(_ row: WeekdayPairs.Row, peak: Double) -> some View {
        let weekday = row.day.start.formatted(.dateTime.locale(uiLocale).weekday(.abbreviated))
        let diff = row.difference.map(signed) ?? "—"
        return HStack(spacing: 16) {
            Text(weekday).frame(width: 42, alignment: .leading).fontWeight(.semibold)
            cell(row.previous, value: row.previousValue, peak: peak, color: .lilac)
            cell(row.day, value: row.currentValue, peak: peak, color: .sea)
            Text(diff).monospacedDigit().foregroundStyle(row.difference == nil ? Color.quiet : Color.ink)
                .frame(width: 109, alignment: .trailing)
                .accessibilityLabel(l("Difference", "Diferença") + " · " + weekday)
                .accessibilityValue(row.difference.map(signed) ?? l("No comparison", "Sem comparação"))
        }.lineLimit(1).minimumScaleFactor(0.78).frame(height: 36)
    }

    var body: some View {
        let pairs = WeekdayPairs(current: current, prior: previous, category: category)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(l("Compare weeks", "Comparar semanas"), systemImage: "calendar")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                IntervalCategoryMenu(bins: current + previous, category: $category)
            }
            if let first = pairs.rows.first, let last = pairs.rows.last {
                HStack(spacing: 16) {
                    Color.clear.frame(width: 42, height: 1)
                    Text(range(first.previous, last.previous)).foregroundStyle(Color.lilac)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text(range(first.day, last.day)).foregroundStyle(Color.sea)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text(l("Change", "Variação")).frame(width: 109, alignment: .trailing)
                }.font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                ForEach(pairs.rows) { row in line(row, peak: pairs.maximum) }
            }
            Divider()
            HStack {
                Text(l("Matched days", "Dias comparáveis") + " · " + String(pairs.matched))
                Spacer()
                if let diff = pairs.meanDifference {
                    Text(l("Daily average change", "Variação média diária") + " · " + signed(diff))
                        .monospacedDigit().fontWeight(.semibold)
                }
            }
            hint(l("Choose a duration to open Timeline. The average needs at least four matching days with records in both weeks. Zero means other categories were used.",
                "Escolha uma duração para abrir a linha do tempo. A média exige ao menos quatro dias com dados nas duas semanas. Zero indica uso de outras categorias."))
            HStack {
                Spacer()
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width: 610).fixedSize(horizontal: false, vertical: true).background(Color.surface)
            #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("--preview"),
                    let value = ProcessInfo.processInfo.environment["CHRONA_VALUE_CATEGORY"],
                    (current + previous).contains(where: { $0.values[value] != nil }) {
                    category = value
                }
            }
            #endif
    }
}

private func comparisonTime(_ value: Double?) -> String {
    guard let value else { return l("No record", "Sem registro") }
    return value == 0 ? "0s" : value.preciseElapsed
}

private struct HourComparisonView: View {
    @ObservedObject var model: Monitor
    let before: Report
    let after: Report
    let first: String
    let second: String
    @Environment(\.dismiss) private var dismiss
    @State private var category: String?
    @State private var selection: Int?
    @State private var showingApps = false

    private var hours: [HourComparison] {
        HourComparison.hours(before: before, after: after, category: category)
    }
    private var categories: Set<String> { Set(before.categories.keys).union(after.categories.keys) }
    private func clock(_ hour: Int) -> String { String(format: "%02d:00", hour) }
    private func bestHour() -> Int? {
        hours.filter { $0.maximum > 0 }.max { left, right in
            let a = abs(left.difference ?? 0)
            let b = abs(right.difference ?? 0)
            return a == b ? left.maximum < right.maximum : a < b
        }?.id
    }

    private func column(_ value: String) -> some View {
        Text(value).lineLimit(1).minimumScaleFactor(0.8).monospacedDigit()
            .frame(width: 116, alignment: .trailing)
    }

    private func valueColumn(_ value: String, seconds: Double?, maximum: Double?, color: Color) -> some View {
        VStack(alignment: .trailing, spacing: 5) {
            column(value)
            if let maximum, let seconds {
                Track(ratio: seconds / max(maximum, 0.001), color: color).frame(width: 100)
            }
        }
    }

    private func record(
        _ title: String, app: String? = nil, a: Double?, b: Double?, maximum: Double? = nil
    ) -> some View {
        let firstTime = comparisonTime(a)
        let secondTime = comparisonTime(b)
        let delta: String
        if let a, let b {
            let change = b - a
            delta = abs(change) < 0.0005 ? "0s" : (change < 0 ? "−" : "+") + abs(change).preciseElapsed
        } else {
            delta = "—"
        }
        let change = delta == "—" ? l("No comparison", "Sem comparação") : delta
        let spoken = [title, "A " + firstTime, "B " + secondTime, l("Change ", "Variação ") + change]
        return HStack(spacing: 8) {
            if let app { AppGlyph(id: app, model: model, size: 20) }
            Text(title).fontWeight(.medium).lineLimit(1).help(title)
            Spacer(minLength: 0)
            valueColumn(firstTime, seconds: a, maximum: maximum, color: .lilac)
            valueColumn(secondTime, seconds: b, maximum: maximum, color: .sea)
            column(delta).fontWeight(.semibold)
        }.padding(.vertical, 4).contentShape(Rectangle())
            .accessibilityRepresentation { Text(spoken.joined(separator: ", ")) }
    }

    private var hourly: some View {
        ScrollViewReader { proxy in
            List(hours, selection: $selection) { row in
                record(clock(row.id), a: row.baseline, b: row.current).tag(row.id)
            }.listStyle(.inset).accessibilityLabel(l("Hourly totals", "Totais por hora"))
                .onAppear { if let selection { proxy.scrollTo(selection, anchor: .center) } }
                .onChange(of: category) {
                    selection = bestHour()
                    if let selection { proxy.scrollTo(selection, anchor: .center) }
                }
        }
    }

    @ViewBuilder private func apps(_ hour: Int) -> some View {
        let rows = after.changes(since: before, hour: hour, category: category)
        if rows.isEmpty {
            ContentUnavailableView(l("No activity in this hour", "Sem atividade nesta hora"), systemImage: "clock")
        } else {
            let peak = rows.map(\.maximum).max()
            List(rows) { row in
                record(
                    model.apps[row.id]?.name ?? row.id, app: row.id,
                    a: before.total > 0 ? row.baseline : nil, b: after.total > 0 ? row.current : nil,
                    maximum: peak)
            }.listStyle(.inset).accessibilityLabel(l("Apps by change", "Apps por variação"))
        }
    }

    var body: some View {
        let selected = hours.first { $0.id == selection }
        let title = showingApps ? "Apps · " + clock(selection ?? 0) : l("Hourly details", "Detalhes por hora")
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(title, systemImage: "clock").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                IntervalCategoryMenu(categories: categories, category: $category)
            }
            HStack(spacing: 26) {
                Text("A · " + first).foregroundStyle(Color.lilac)
                Text("B · " + second).foregroundStyle(Color.sea)
            }.font(.callout.weight(.semibold))
            HStack(spacing: 8) {
                Text(showingApps ? "App" : l("Hour", "Hora"))
                Spacer()
                column("A")
                column("B")
                column("B − A")
            }.font(.headline).padding(.horizontal, 15)
                .padding(.trailing, !showingApps && NSScroller.preferredScrollerStyle == .legacy
                    ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0)
            if showingApps, let selected {
                record(l("Hour total", "Total da hora"), a: selected.baseline, b: selected.current)
                    .fontWeight(.semibold).padding(.horizontal, 15).padding(.vertical, 6)
                    .background(Color.control, in: RoundedRectangle(cornerRadius: 9))
                apps(selected.id)
            } else {
                hourly
            }
            hint(showingApps
                ? l("Apps are ordered by the largest absolute change.", "Apps em ordem de maior variação absoluta.")
                : l("Totals across all days in each period. Select an hour to compare apps.",
                    "Totais de todos os dias de cada período. Selecione uma hora para comparar os apps."))
            HStack {
                if showingApps {
                    Button(l("All hours", "Todas as horas")) { showingApps = false }.keyboardShortcut(.cancelAction)
                }
                Spacer()
                if showingApps {
                    Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.defaultAction)
                } else {
                    Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(l("Compare apps", "Comparar apps")) { showingApps = true }
                        .disabled((selected?.maximum ?? 0) <= 0).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(20).frame(width: 634, height: 514).background(Color.surface)
            .onAppear {
                #if DEBUG
                if model.preview, let name = ProcessInfo.processInfo.environment["CHRONA_VALUE_CATEGORY"],
                    categories.contains(name) { category = name }
                #endif
                selection = bestHour()
                #if DEBUG
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_HOUR_VALUES"] == "apps" {
                    showingApps = selection != nil
                }
                #endif
            }
    }
}
