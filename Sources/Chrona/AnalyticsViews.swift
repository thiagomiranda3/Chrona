import Charts
import ChronaCore
import SwiftUI

func ranking(_ map: [String: Double]) -> [(key: String, value: Double)] {
    map.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
}

extension Dashboard {
    func bars(_ values: [String: Double], limit: Int = 12, selection: ((String) -> UsageFilter)? = UsageFilter.app)
        -> some View
    {
        let top = ranking(values)
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(top.prefix(limit)), id: \.key) { item in
                let value = selection?(item.key)
                Button {
                    if let value { filter = filter == value ? nil : value }
                } label: {
                    HStack {
                        if case .app = value {
                            AppBadge(id: item.key, model: model)
                        } else {
                            if case .tag = value {
                                Text(item.key).lineLimit(1)
                            } else {
                                Text(item.key.isEmpty ? "—" : categoryName(item.key)).lineLimit(1)
                            }
                        }
                        Spacer()
                        Track(
                            ratio: item.value / max(0.001, top.first?.value ?? 1),
                            color: shade(model.apps[item.key]?.category ?? item.key)
                        ).frame(maxWidth: 120)
                        Text(item.value.elapsed).monospacedDigit().frame(width: 85, alignment: .trailing)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
    var donut: some View {
        HStack(spacing: 32) {
            CategoryRing(report: data, filter: $filter).frame(maxWidth: 380)
            bars(data.categories, selection: UsageFilter.category)
        }
    }
    var matchingApps: [AppInfo] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.apps.values.filter { app in
            if !query.isEmpty {
                return [app.name, app.id, categoryName(app.category), app.tags].contains {
                    $0.localizedCaseInsensitiveContains(query)
                }
            }
            return showUnused || data.apps[app.id] != nil
        }.sorted {
            let a = data.apps[$0.id, default: 0]
            let b = data.apps[$1.id, default: 0]
            return a == b ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending : a > b
        }
    }
    var applications: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet)
                    TextField(l("Find an app, category or tag", "Buscar app, categoria ou tag"), text: $search)
                        .accessibilityLabel(l("Search apps, categories or tags", "Buscar apps, categorias ou etiquetas"))
                        .textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button {
                            search = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Color.faint)
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 12).frame(height: 34).background(
                    Color.page, in: RoundedRectangle(cornerRadius: 9))
                Button(l("New apps","Novos apps")) { showAppAudit = true }
                    .sheet(isPresented:$showAppAudit) { AppAudit(model:model) }
                Toggle(l("Include unused", "Incluir sem uso"), isOn: $showUnused).toggleStyle(.switch).controlSize(
                    .small)
            }
            let matches = matchingApps
            if !matches.isEmpty {
                let review = CategoryReview(mode: model.mode, apps: matches, seconds: data.apps)
                HStack {
                    Label(l("Categorized", "Com categoria") + " · " + review.summary(), systemImage: "tag")
                        .font(.callout).foregroundStyle(Color.quiet)
                    Spacer()
                    if !review.candidates.isEmpty {
                        Button(l("Review categories", "Revisar categorias")) { categoryReview = review }
                            .disabled(loading)
                    }
                }
                .sheet(item: $categoryReview) { CategoryReviewView(model: model, review: $0) }
            }
            HStack {
                Text(l("Application", "Aplicativo")).frame(maxWidth: .infinity, alignment: .leading)
                Text(l("Category", "Categoria")).frame(width: 142, alignment: .leading)
                Text(l("Usage share", "Participação")).frame(width: 118, alignment: .leading)
                Text(l("Time", "Tempo")).frame(width: 72, alignment: .trailing)
                Spacer().frame(width: 68)
            }.padding(.horizontal, 10).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.faint)
            if matches.isEmpty {
                ContentUnavailableView(
                    l("No matching apps", "Nenhum app encontrado"), systemImage: "magnifyingglass")
            }
            ForEach(matches) { app in
                appRow(app)
            }
        }.padding(18).surface()
    }
    func appRow(_ app: AppInfo) -> some View {
        let seconds = data.apps[app.id, default: 0]
        let hue = shade(app.category)
        return HStack {
            Button {
                profileID = app.id
            } label: {
                HStack(spacing: 9) {
                    AppGlyph(id: app.id, model: model, size: 31)
                    Text(app.name).fontWeight(.medium).lineLimit(1)
                    if app.ignored { Image(systemName: "eye.slash").foregroundStyle(Color.faint) }
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity).contentShape(Rectangle())
            }.buttonStyle(HoverButton()).help(l("Open app profile", "Abrir perfil do app"))
            HStack(spacing: 6) {
                Circle().fill(hue).frame(width: 7, height: 7)
                Text(categoryName(app.category)).lineLimit(1).font(.system(size: 12))
            }.frame(width: 142, alignment: .leading)
            Track(ratio: seconds / max(data.total, 0.001), color: hue).frame(width: 118)
            Text(seconds.elapsed).monospacedDigit().frame(width: 72, alignment: .trailing)
            HStack(spacing: 6) {
                Button {
                    filter = .app(app.id)
                    page = .overview
                } label: {
                    Image(systemName: "chart.bar").frame(width: 29, height: 29)
                }
                .accessibilityLabel(l("Explore usage", "Explorar uso") + " · " + app.name)
                .help(l("Explore usage", "Explorar uso"))
                Button {
                    editing = app
                } label: {
                    Image(systemName: "slider.horizontal.3").frame(width: 29, height: 29)
                }
                .accessibilityLabel(l("Edit rules", "Editar regras") + " · " + app.name)
                .help(l("Edit rules", "Editar regras"))
            }.frame(width: 68).buttonStyle(HoverButton()).foregroundStyle(Color.quiet)
        }.padding(.horizontal, 10).help(app.id)
    }
    var journey: some View {
        Group {
            Text(
                l(
                    "Return dates follow at least one whole day away from the app.",
                    "Um retorno indica pelo menos um dia inteiro sem usar o app.")
            ).foregroundStyle(Color.quiet)
            ForEach(ranking(data.apps), id: \.key) { item in
                if let j = data.journeys[item.key] {
                    VStack(alignment: .leading, spacing: 15) {
                        HStack {
                            AppGlyph(id: item.key, model: model, size: 30)
                            Text(model.apps[item.key]?.name ?? item.key).sectionTitle()
                            Text(j.seconds.elapsed).foregroundStyle(Color.quiet).monospacedDigit()
                            Spacer()
                            Button(l("Explore", "Explorar")) {
                                filter = .app(item.key)
                                page = .overview
                            }.buttonStyle(.plain).foregroundStyle(Color.sea)
                        }
                        HStack(spacing: 10) {
                            Text(displayDate(j.first))
                            Circle().fill(Color.sea).frame(width: 7, height: 7)
                            Rectangle().fill(Color.sea.opacity(0.38)).frame(height: 2)
                            Circle().fill(Color.sea).frame(width: 7, height: 7)
                            Text(displayDate(j.last))
                        }.font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
                        HStack {
                            fact(l("Active days", "Dias ativos"), String(j.days))
                            fact(l("Sessions", "Sessões"), String(j.visits))
                            fact(l("Returns", "Retornos"), String(j.gaps.count))
                            fact(l("Longest gap", "Maior pausa"), "\(j.longestAbsence)d")
                            fact(l("Days since use", "Dias sem uso"), String(j.daysSinceUse))
                        }
                        if !j.gaps.isEmpty {
                            DisclosureGroup(l("Return dates", "Datas de retorno")) {
                                ForEach(j.gaps, id: \.self) { Text($0.formatted()) }
                            }
                        }
                    }.padding(20).surface()
                }
            }
        }
    }
    func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).foregroundStyle(Color.faint).font(.system(size: 11))
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    func dayGroup(_ title: String, _ group: DayGroup) -> some View {
        let dayCount: String = String(group.days) + l(" days", " dias")
        let share: String = group.share.formatted(.percent.precision(.fractionLength(1)))
        let caption: String = [dayCount, group.seconds.elapsed, share].joined(separator: " · ")
        return panel(title) {
            Text(group.average.elapsed).font(.largeTitle).monospacedDigit()
            Text(l("per active day", "por dia ativo")).foregroundStyle(.secondary)
            Text(caption)
            Divider()
            bars(group.apps, limit: 10)
        }
    }
    var weekend: some View {
        Group {
            Picker(l("Weekend analysis", "Análise de folgas"), selection: $weekendDetail) {
                Text(l("Overview", "Visão geral")).tag(0)
                Text(l("By app", "Por app")).tag(1)
                Text(l("By category", "Por categoria")).tag(2)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 420)
            if weekendDetail != 0 {
                DayOffBreakdown(model: model, data: data, apps: weekendDetail == 1).id(weekendDetail)
            } else {
                Text(
                    l(
                        "Averages exclude days without recorded activity. Configure workdays in Settings.",
                        "As médias excluem dias sem atividade registrada. Configure os dias úteis em Ajustes.")
                ).foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 16) {
                    dayGroup(l("Workdays", "Dias úteis"), data.weekdays)
                    dayGroup(l("Days off", "Folgas"), data.weekends)
                }
                if data.weekdays.days > 0 && data.weekends.days > 0 {
                    let change = data.weekends.average / data.weekdays.average - 1
                    stat(
                        l("Days off vs workdays · daily average", "Folgas vs dias úteis · média diária"),
                        change.formatted(.percent.precision(.fractionLength(1))), "arrow.up.arrow.down")
                }
            }
            panel(l("Daily activity", "Atividade diária")) {
                DayTypeChart(daily: data.daily, interval: range, workdays: model.workdays) { span in
                    if span == Calendar.current.dateInterval(of: .day, for: span.start) {
                        anchor = span.start
                        period = .day
                        page = .timeline
                    } else {
                        first = span.start
                        last = span.displayEnd
                        period = .custom
                    }
                }.id(range)
            }
        }
    }
    var categories: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker(Page.categories.title, selection: $categoryDetail) {
                Text(l("Overview", "Visão geral")).tag(0)
                Text(l("Breakdown", "Detalhamento")).tag(1)
                Text(l("App families", "Famílias de apps")).tag(2)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 430)
            if categoryDetail == 0 {
                categoryOverview
            } else {
                CategoryDetails(
                    model: model, report: data, revision: loadedRevision, families: categoryDetail == 2
                ) { id in
                    profileID = id
                    page = .applications
                }
            }
        }.onAppear {
            #if DEBUG
                if model.preview, let raw = ProcessInfo.processInfo.environment["CHRONA_CATEGORY_DETAIL"] {
                    categoryDetail = Int(raw) ?? 0
                }
            #endif
        }
    }
    private var categoryOverview: some View {
        Group {
            panel(Page.categories.title) { donut }
            if !data.apps.isEmpty {
                panel(l("App share · top 20", "Participação · 20 principais")) {
                    Tiles(values: data.apps, model: model, selection: $filter)
                }
            }
            panel(l("Categories by hour · minutes", "Categorias por hora · minutos")) { CategoryHours(data: data) }
            if !data.tags.isEmpty { panel("Tags") { bars(data.tags, selection: UsageFilter.tag) } }
            panel(l("Productivity", "Produtividade")) { bars(data.ratings, selection: nil) }
            if !data.domains.isEmpty { panel(l("Domains", "Domínios")) { bars(data.domains, selection: nil) } }
        }
    }
    private func activitySummary(_ day: Date) -> String {
        let hours = data.heat[day] ?? [:]
        return hours.keys.sorted().compactMap { hour -> String? in
            guard let seconds = hours[hour], seconds > 0 else { return nil }
            return String(format: "%02d:00", hour) + " · " + seconds.preciseElapsed
        }.joined(separator: ", ")
    }
    var activity: some View {
        Group {
            panel(l("Activity calendar", "Calendário de atividade")) {
                HStack {
                    Text(String(Calendar.current.component(.year, from: anchor))).font(.title3.bold())
                    Text(l("Less", "Menos")).font(.caption).foregroundStyle(Color.quiet)
                    ForEach(1...5, id: \.self) { n in
                        RoundedRectangle(cornerRadius: 2).fill(Color.wave.opacity(Double(n) / 5)).frame(
                            width: 11, height: 11)
                    }
                    Text(l("More", "Mais")).font(.caption).foregroundStyle(Color.quiet)
                    Spacer()
                    if period != .year { Button(l("Show full year", "Mostrar ano inteiro")) { period = .year } }
                }
                YearGrid(daily: data.daily, year: anchor) { day in
                    anchor = day
                    period = .day
                    page = .timeline
                }
            }
            panel(l("Activity by hour", "Atividade por hora")) {
                HStack(spacing: 3) {
                    Color.clear.frame(width: 108, height: 1)
                    ForEach(0..<24, id: \.self) { hour in
                        Text(hour % 4 == 0 ? "\(hour)" : "").font(.caption.monospaced()).frame(maxWidth: .infinity)
                    }
                }
                let peak = data.heat.values.flatMap { $0.values }.max() ?? 1
                LazyVStack(spacing: 7) {
                    ForEach(data.daily.keys.sorted(by: >), id: \.self) { day in
                        HStack(spacing: 3) {
                            Text(day.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated).year()))
                                .font(.callout).lineLimit(1).minimumScaleFactor(0.8).frame(
                                    width: 108, alignment: .leading)
                            ForEach(0..<24, id: \.self) { hour in
                                let seconds = data.heat[day]?[hour] ?? 0
                                RoundedRectangle(cornerRadius: 3).fill(
                                    Color.wave.opacity(0.07 + 0.93 * seconds / peak)
                                )
                                .frame(height: 18)
                                .help("\(hour)h · " + seconds.elapsed)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(day.formatted(.dateTime.locale(uiLocale).day().month().year()))
                        .accessibilityValue(activitySummary(day))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction {
                            anchor = day
                            period = .day
                            page = .timeline
                        }
                        .contentShape(Rectangle()).onTapGesture {
                            anchor = day
                            period = .day
                            page = .timeline
                        }
                    }
                }
            }
        }
    }
    var focusView: some View {
        Group {
            FocusControls(model: model, clock: model.clock)
            HStack {
                stat(l("Focus blocks", "Blocos"), "\(data.focus.count)", "scope")
                stat(l("Context changes", "Mudanças de contexto"), "\(data.interruptions)", "arrow.triangle.swap")
                stat(l("App returns", "Retornos ao app"), "\(data.returns)", "arrow.uturn.backward")
            }
            panel(l("Uninterrupted blocks", "Blocos contínuos")) {
                Text(
                    l(
                        "Consecutive sessions in one app or focus group, at least ",
                        "Sessões consecutivas no mesmo app ou grupo, mínimo de ") + "\(model.focus) min"
                ).foregroundStyle(.secondary)
                if data.focus.isEmpty {
                    Text(l("No blocks yet in this period.", "Ainda não há blocos neste período.")).foregroundStyle(
                        Color.faint)
                }
                if data.focus.count > 30 {
                    Text(l("Showing the 30 most recent blocks", "Exibindo os 30 blocos mais recentes")).font(
                        .caption
                    ).foregroundStyle(Color.faint)
                }
                let longestFocus = max(1, data.focus.map(\.duration).max() ?? 0)
                ForEach(data.focus.suffix(30), id: \.start) { item in
                    HStack {
                        Text(displayDate(item.start))
                        Spacer()
                        Track(ratio: item.duration / longestFocus, color: .lilac).frame(maxWidth: 260)
                        Text(item.duration.elapsed).monospacedDigit().frame(width: 88, alignment: .trailing)
                    }
                }
            }
            if data.switches > 0 {
                panel(l("App transitions · top seven", "Transições · sete principais")) {
                    TransitionFlow(data: data, model: model)
                }
            }
            if !data.transitions.isEmpty {
                panel(l("Most frequent switches", "Trocas frequentes")) {
                    Chart(data.transitions.sorted { $0.value > $1.value }.prefix(8), id: \.key) { entry in
                        BarMark(x: .value("Count", entry.value), y: .value("Transition", entry.key))
                            .foregroundStyle(Color.wave.gradient)
                    }.frame(height: 160).accessibilityHidden(true)
                    ForEach(data.transitions.sorted { $0.value > $1.value }.prefix(15), id: \.key) { item in
                        HStack {
                            Text(categoryName(item.key))
                            Spacer()
                            Text("\(item.value)")
                        }.accessibilityElement(children: .combine)
                    }
                }
            }
            panel(l("Session lengths", "Duração das sessões")) {
                Chart(0..<5, id: \.self) { n in
                    BarMark(
                        x: .value("Range", ["<10s", "10–59s", "1–5m", "5–25m", "25m+"][n]),
                        y: .value("Count", data.histogram[n])
                    ).foregroundStyle(Color.wave)
                }.frame(height: 140)
                DisclosureGroup(l("Session counts", "Contagem de sessões")) {
                    ForEach(0..<5, id: \.self) { n in
                        let span = ["<10s", "10–59s", "1–5m", "5–25m", "25m+"][n]
                        LabeledContent(span, value: String(data.histogram[n]))
                    }
                }
            }
        }
    }
    func comparisonDate(_ interval: DateInterval) -> String {
        let end = interval.displayEnd
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted).locale(uiLocale)
        if Calendar.current.isDate(interval.start, inSameDayAs: end) {
            return interval.start.formatted(style)
        }
        return (interval.start..<end).formatted(.interval.year().month().day().locale(uiLocale))
    }

    private struct ComparisonRequest: Equatable {
        let interval: DateInterval
        let filter: UsageFilter?
        let revision: Int
    }
    private var previousRange: DateInterval? {
        guard model.unlocked, let current = range else { return nil }
        let cal = Calendar.current
        let baseline: DateInterval?
        if !customCompare && [.year, .month, .week].contains(period) {
            baseline = cal.dateInterval(of: period.unit, for: current.start.addingTimeInterval(-1))
        } else {
            let days = cal.dateComponents([.day], from: current.start, to: current.end).day ?? 1
            let start =
                customCompare
                ? cal.startOfDay(for: compareDate)
                : cal.date(byAdding: .day, value: -days, to: current.start)
            guard let start, let end = cal.date(byAdding: .day, value: days, to: start) else { return nil }
            baseline = DateInterval(start: start, end: end)
        }
        return baseline
    }

    private var elapsedBaseline: DateInterval? {
        guard !customCompare, let range, let previousRange else { return nil }
        return range.matchingElapsedTime(in: previousRange, asOf: reportDate)
    }
    private var comparisonRequest: ComparisonRequest? {
        guard let interval = (matchElapsed ? elapsedBaseline : nil) ?? previousRange else { return nil }
        return ComparisonRequest(interval: interval, filter: filter, revision: model.revision)
    }

    private func loadComparison() async {
        baselineRange = nil
        guard let request = comparisonRequest else { return }
        let db = model.store
        do {
            let task = Task.detached(priority: .utility) {
                try db.comparison(in: request.interval, filter: request.filter)
            }
            let result = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            guard !Task.isCancelled, request == comparisonRequest else { return }
            prior = result
            baselineRange = request.interval
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { model.errorMessage = error.localizedDescription }
        }
    }

    private func comparisonCard(_ interval: DateInterval, current: Bool, partial: Bool) -> some View {
        let total = current ? data.total : prior.total
        let date = comparisonDate(interval)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Circle().fill(current ? Color.sea : Color.quiet).frame(width: 8, height: 8)
                Text(date).lineLimit(1).minimumScaleFactor(0.78)
            }.foregroundStyle(Color.quiet)
            HStack(alignment: .lastTextBaseline) {
                Text(total.elapsed).font(.system(size: 23, weight: .semibold, design: .rounded)).monospacedDigit()
                if partial {
                    Spacer(minLength: 4)
                    Text(l("Until ", "Até ") + interval.end.formatted(.dateTime.locale(uiLocale).hour().minute()))
                        .font(.callout).foregroundStyle(Color.quiet)
                }
            }.lineLimit(1).minimumScaleFactor(0.78)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(current ? Color.sea.opacity(0.09) : Color.control, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .combine)
    }

    private func comparisonTime(_ duration: Double) -> String {
        guard compareApps, duration >= 3600 else { return duration.elapsed }
        let seconds = Int(duration)
        return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    private func comparisonRow(_ item: CategoryChange, scale: Double) -> some View {
        HStack(spacing: 12) {
            Group {
                if compareApps { AppBadge(id: item.id, model: model) } else { Text(categoryName(item.id)) }
            }.lineLimit(1).frame(width: 136, alignment: .leading)
            VStack(spacing: 4) {
                Track(ratio: item.baseline / scale, color: .quiet)
                Track(ratio: item.current / scale, color: .sea)
            }.accessibilityHidden(true)
            Text(comparisonTime(item.baseline)).foregroundStyle(Color.quiet).frame(width: 78, alignment: .trailing)
            Image(systemName: "arrow.right").font(.caption).foregroundStyle(Color.quiet)
            Text(comparisonTime(item.current)).fontWeight(.medium).frame(width: 78, alignment: .leading)
            Group {
                if prior.total == 0 || data.total == 0 {
                    Text("—")
                } else if compareApps {
                    let delta = item.displayedDelta
                    Text((delta == 0 ? "" : delta < 0 ? "−" : "+") + comparisonTime(abs(delta)))
                } else if let change = item.relativeChange {
                    Text(
                        change.formatted(
                            .percent.precision(.fractionLength(0...1)).sign(
                                strategy: .always(includingZero: false)
                            ).locale(uiLocale)))
                } else {
                    Text(l("New", "Nova"))
                }
            }.foregroundStyle(Color.sea).frame(width: 86, alignment: .trailing)
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            .accessibilityElement(children: .combine)
    }

    private var comparisonRows: some View {
        let changes = data.changes(since: prior, byApp: compareApps)
        let scale = max(1, changes.map(\.maximum).max() ?? 1)
        let limit = showAllChanges ? changes.count : 6
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(
                    compareApps
                        ? l("Largest time changes", "Maiores variações de tempo")
                        : l("Time by category", "Tempo por categoria")
                )
                .font(.headline)
                Spacer()
                Picker(l("Compare by", "Comparar por"), selection: $compareApps) {
                    Text(Page.categories.title).tag(false)
                    Text("Apps").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 198)
            }
            ForEach(changes.prefix(limit)) { item in
                comparisonRow(item, scale: scale)
            }
            if changes.count > 6 {
                Button(
                    showAllChanges
                        ? l("Show less", "Mostrar menos") : l("Show all", "Mostrar tudo") + " (\(changes.count))"
                ) {
                    showAllChanges.toggle()
                }.buttonStyle(.plain).foregroundStyle(Color.sea)
            }
        }.onChange(of: compareApps) { showAllChanges = false }
    }

    var comparison: some View {
        panel(l("Period comparison", "Comparar períodos")) {
            if let range {
                HStack {
                    Toggle(l("Custom start", "Início personalizado"), isOn: $customCompare)
                    if customCompare {
                        DatePicker(
                            l("Start", "Início"), selection: $compareDate, in: ...Date.now,
                            displayedComponents: .date
                        ).labelsHidden()
                    }
                    Spacer()
                    if elapsedBaseline != nil {
                        Toggle(l("Equal elapsed time", "Mesmo tempo decorrido"), isOn: $matchElapsed)
                    } else if range.end > reportDate && range.start <= reportDate {
                        Label(l("Period in progress", "Período em andamento"), systemImage: "clock")
                            .foregroundStyle(Color.quiet)
                    }
                }.toggleStyle(.switch).controlSize(.small)
                if let baselineRange, baselineRange == comparisonRequest?.interval, !loading {
                    let partial = range.start < reportDate && reportDate < range.end
                    let current = partial ? DateInterval(start: range.start, end: reportDate) : range
                    HStack(spacing: 14) {
                        comparisonCard(
                            baselineRange, current: false, partial: matchElapsed && elapsedBaseline != nil)
                        comparisonCard(current, current: true, partial: partial)
                    }
                    if prior.total == 0 || data.total == 0 {
                        Text(
                            l("No activity recorded for ", "Sem atividade registrada em ")
                                + comparisonDate(prior.total == 0 ? baselineRange : current)
                        ).foregroundStyle(Color.quiet)
                    }
                    if prior.total > 0 || data.total > 0 { comparisonRows }
                } else if comparisonRequest != nil && model.errorMessage.isEmpty {
                    ProgressView().controlSize(.small)
                }
            } else {
                Text(l("Choose a shorter range to compare.", "Escolha um intervalo para comparar."))
            }
        }.task(id: comparisonRequest) { await loadComparison() }
    }
    var insights: some View {
        Group {
            if !data.sessions.isEmpty {
                SwitchPatterns(report: data, model: model, showFocus: { page = .focus }) { id in
                    profileID = id
                    page = .applications
                }
            } else if !loading {
                ContentUnavailableView(
                    l("No activity in this period", "Sem atividade neste período"),
                    systemImage: "chart.bar.xaxis",
                    description: Text(
                        l(
                            "Select another period or clear the filter to see patterns.",
                            "Escolha outro período ou remova o filtro para ver tendências."))
                )
                .frame(minHeight: 160).surface()
            }
            if data.daily.count > 1 {
                let schedule = WorkSchedule(workdays: model.workdays, start: startHour, end: endHour)
                WeeklyPattern(rows: data.weekdayUsage(schedule: schedule), schedule: schedule)
            }
            comparison
            if let first = data.sessions.first, let last = data.sessions.last {
                panel(l("Activity summary", "Resumo de atividade")) {
                    HStack(spacing: 18) {
                        if let hour = data.peak {
                            let span = String(format: "%02d:00 – %02d:00", hour, hour + 1)
                            fact(l("Peak hour", "Horário de pico"), span)
                            fact(
                                l("Time in peak hour", "Tempo no horário de pico"),
                                data.hourly[hour, default: 0].elapsed)
                        }
                        fact(
                            l("Average per active day", "Média por dia ativo"),
                            (data.total / Double(max(1, data.daily.count))).elapsed)
                    }
                    Divider()
                    if let day = data.daily.max(by: {
                        $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value
                    }) {
                        let date = day.key.formatted(
                            Date.FormatStyle(date: .abbreviated, time: .omitted).locale(uiLocale))
                        HStack {
                            Text(l("Most active day", "Dia mais ativo")).foregroundStyle(Color.quiet)
                            Spacer()
                            Text(date + " · " + day.value.elapsed).fontWeight(.medium)
                        }
                    }
                    HStack {
                        Text(l("Between sessions", "Entre sessões")).foregroundStyle(Color.quiet)
                        Spacer()
                        Text((data.span - data.total).elapsed).fontWeight(.medium)
                    }
                    Text(displayDate(first.start) + " → " + displayDate(last.end)).font(.callout).foregroundStyle(
                        Color.quiet)
                }
            }
        }
    }

}

struct Tiles: View {
    let values: [String: Double]
    @ObservedObject var model: Monitor
    @Binding var selection: UsageFilter?
    struct Tile: Identifiable {
        let id: String
        let rect: CGRect
        let color: Color
    }
    func layout(_ size: CGSize) -> [Tile] {
        var result: [Tile] = []
        func split(_ rows: ArraySlice<(key: String, value: Double)>, _ rect: CGRect) {
            guard let first = rows.first else { return }
            if rows.count == 1 {
                let index = Int(model.apps[first.key]?.color ?? "")
                let hue =
                    index.map { palette[max(0, $0) % palette.count] }
                    ?? shade(model.apps[first.key]?.category ?? "")
                result.append(Tile(id: first.key, rect: rect, color: hue))
                return
            }
            let sum = rows.reduce(0) { $0 + $1.value }
            var part = 0.0
            var n = 0
            for item in rows.dropLast() {
                part += item.value
                n += 1
                if part >= sum / 2 { break }
            }
            let wide = rect.width >= rect.height
            let (a, b) = rect.divided(
                atDistance: (wide ? rect.width : rect.height) * part / sum, from: wide ? .minXEdge : .minYEdge)
            split(rows.prefix(n), a)
            split(rows.dropFirst(n), b)
        }
        split(ranking(values).prefix(20), CGRect(origin: .zero, size: size))
        return result
    }
    var body: some View {
        GeometryReader { proxy in
            ForEach(layout(proxy.size)) { tile in
                let name = model.apps[tile.id]?.name ?? tile.id
                let duration = values[tile.id, default: 0].elapsed
                Button {
                    selection = selection == .app(tile.id) ? nil : .app(tile.id)
                } label: {
                    RoundedRectangle(cornerRadius: 8).fill(tile.color.opacity(0.35))
                        .overlay {
                            if tile.rect.width > 65 && tile.rect.height > 42 {
                                VStack(spacing: 6) {
                                    if tile.rect.height > 95 { AppGlyph(id: tile.id, model: model, size: 32) }
                                    Text(name).bold().lineLimit(1)
                                    Text(duration).font(.caption)
                                }.padding(4)
                            }
                        }
                }.buttonStyle(.plain)
                    .frame(width: max(0, tile.rect.width - 3), height: max(0, tile.rect.height - 3))
                    .position(x: tile.rect.midX, y: tile.rect.midY)
                    .help(name + " · " + duration).accessibilityLabel(name + " " + duration)
            }
        }.frame(height: 230)
    }
}

struct YearGrid: View {
    let daily: [Date: Double]
    let year: Date
    let choose: (Date) -> Void
    let categories: [Date: String]?
    let colorByCategory: Bool
    private var jumpsToTimeline: Bool { categories == nil }
    private var instructions: String {
        jumpsToTimeline
            ? l(
                "Up and down change days. Left and right change weeks. Return opens the timeline.",
                "Acima e abaixo mudam o dia. Esquerda e direita mudam a semana. Return abre a linha do tempo.")
            : l(
                "Up and down change days. Left and right change weeks. Return selects a day.",
                "Acima e abaixo mudam o dia. Esquerda e direita mudam a semana. Return seleciona um dia.")
    }
    private let layout: ActivityYear
    @State private var cursor: Int?
    @State private var hover: Int?
    @FocusState private var focused: Bool

    init(
        daily: [Date: Double], year: Date, categories: [Date: String]? = nil, colorByCategory: Bool = false,
        choose: @escaping (Date) -> Void
    ) {
        self.daily = daily
        self.year = year
        self.categories = categories
        self.colorByCategory = colorByCategory
        self.choose = choose
        layout = ActivityYear(anchor: year)
    }

    private var current: Int { layout.move(cursor ?? layout.initial, days: 0) }
    private var visible: Int { layout.move(hover ?? current, days: 0) }
    private func summary(_ index: Int) -> String {
        let date = layout.dates[index]
        let total = daily[date]?.elapsed ?? l("No activity recorded", "Sem atividade registrada")
        let day = date.formatted(.dateTime.locale(uiLocale).weekday().day().month().year())
        let category = categories?[date].map { " · " + categoryName($0) } ?? ""
        return day + " · " + total + category
    }
    private func move(_ days: Int) -> KeyPress.Result {
        hover = nil
        let next = layout.move(current, days: days)
        #if DEBUG
            if Self.testing { print("year move", next - current) }
        #endif
        cursor = next
        return .handled
    }

    #if DEBUG
        private static var testing: Bool {
            ProcessInfo.processInfo.arguments.contains("--preview")
                && ProcessInfo.processInfo.environment["CHRONA_YEAR_KEYS"] == "1"
        }
    #endif

    private func graph(_ size: CGSize) -> some View {
        let peak = max(1, daily.values.max() ?? 0)
        let width = size.width / CGFloat(layout.columns)
        let height = size.height / 7
        let highlight = visible
        let active = focused || hover != nil
        return PlotCanvas { context, _ in
            for (index, day) in layout.dates.enumerated() {
                let cell = index + layout.leading
                let rect = CGRect(
                    x: CGFloat(cell / 7) * width, y: CGFloat(cell % 7) * height,
                    width: width, height: height
                ).insetBy(dx: 1, dy: 1)
                let shape = Path(roundedRect: rect, cornerRadius: 2)
                let seconds = daily[day, default: 0]
                let opacity = seconds > 0 ? 0.2 + 0.8 * seconds / peak : 0.075
                let color: Color
                if colorByCategory, let id = categories?[day] {
                    color = shade(id)
                } else {
                    color = (jumpsToTimeline ? Color.wave : Color.sea).opacity(opacity)
                }
                context.fill(shape, with: .color(color))
                if index == highlight {
                    context.stroke(shape, with: .color(active ? .ink : .quiet), lineWidth: active ? 2 : 1)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { point in
            if let i = layout.hit(x: point.x, y: point.y, width: size.width, height: size.height) {
                cursor = i
                choose(layout.dates[i])
            }
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                hover = layout.hit(x: point.x, y: point.y, width: size.width, height: size.height)
            case .ended: hover = nil
            }
        }
    }

    static func months(from first: Date, year: Date) -> some View {
        HStack(spacing: 0) {
            let months = Calendar.current.range(of: .month, in: .year, for: year)?.count ?? 12
            ForEach(0..<months, id: \.self) { offset in
                if let month = Calendar.current.date(byAdding: .month, value: offset, to: first) {
                    Text(month.formatted(.dateTime.locale(uiLocale).month(.abbreviated))).font(.caption)
                        .foregroundStyle(Color.quiet).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.accessibilityHidden(true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Self.months(from: layout.dates[0], year: year)
            GeometryReader { proxy in graph(proxy.size) }
                .aspectRatio(CGFloat(layout.columns) / 7, contentMode: .fit)
                .focusable()
                .focused($focused)
                #if DEBUG
                    .onAppear {
                        if Self.testing {
                            cursor = 30
                            focused = true
                        }
                    }
                #endif
                .onKeyPress(.leftArrow) { move(-7) }
                .onKeyPress(.rightArrow) { move(7) }
                .onKeyPress(.upArrow) { move(-1) }
                .onKeyPress(.downArrow) { move(1) }
                .onKeyPress(.return) {
                    #if DEBUG
                        if Self.testing { print("year select", current) }
                    #endif
                    choose(layout.dates[current])
                    return .handled
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(l("Daily activity", "Atividade diária"))
                .accessibilityValue(summary(current))
                .accessibilityHint(instructions)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: _ = move(1)
                    case .decrement: _ = move(-1)
                    @unknown default: break
                    }
                }
                .accessibilityAction { choose(layout.dates[current]) }
            HStack {
                Text(summary(visible)).monospacedDigit().font(.callout).foregroundStyle(Color.ink)
                Spacer()
                Text(
                    jumpsToTimeline
                        ? l("↑↓ Day   ←→ Week   ↩ Open", "↑↓ Dia   ←→ Semana   ↩ Abrir")
                        : l("↑↓ Day   ←→ Week   ↩ Select", "↑↓ Dia   ←→ Semana   ↩ Selecionar")
                )
                .font(.caption).fixedSize()
                .foregroundStyle(Color.quiet)
            }.accessibilityHidden(true)
        }.onChange(of: year) {
            cursor = nil
            hover = nil
        }
    }
}

struct CategoryHours: View {
    let data: Report
    struct Point: Identifiable {
        let hour: Int
        let category: String
        let minutes: Double
        var id: String { String(hour) + category }
    }
    var points: [Point] {
        var result = [Point]()
        for hour in 0..<24 {
            for pair in ranking(data.categoryHours[hour] ?? [:]) {
                result.append(Point(hour: hour, category: pair.key, minutes: pair.value / 60))
            }
        }
        return result
    }
    var body: some View {
        Chart(points) { p in
            BarMark(x: .value("Hour", p.hour), y: .value("Minutes", p.minutes))
                .foregroundStyle(shade(p.category))
        }.chartXScale(domain: 0...23).frame(height: 225)
        DisclosureGroup(l("Hourly values", "Valores por hora")) {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(points) { point in
                    let time = String(format: "%02d:00", point.hour)
                    let duration = (point.minutes * 60).preciseElapsed
                    Text(time + " · " + categoryName(point.category) + " · " + duration).monospacedDigit()
                }
            }
        }
    }
}

struct TransitionFlow: View {
    let data: Report
    @ObservedObject var model: Monitor
    var body: some View {
        let nodes = ranking(data.apps).prefix(7).map(\.key)
        let height = CGFloat(nodes.count) * 34
        HStack {
            labels(nodes)
            PlotCanvas { context, size in
                let peak = Double(data.transitions.values.max() ?? 1)
                for (i, from) in nodes.enumerated() {
                    for (j, to) in nodes.enumerated() where from != to {
                        guard let count = data.edges[from]?[to] else { continue }
                        let y1 = (CGFloat(i) + 0.5) * 34
                        let y2 = (CGFloat(j) + 0.5) * 34
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: y1))
                        path.addCurve(
                            to: CGPoint(x: size.width, y: y2), control1: CGPoint(x: size.width * 0.5, y: y1),
                            control2: CGPoint(x: size.width * 0.5, y: y2))
                        context.stroke(
                            path, with: .color(palette[i].opacity(0.65)), lineWidth: 1 + 12 * Double(count) / peak)
                    }
                }
            }.frame(height: height)
            labels(nodes)
        }.accessibilityRepresentation {
            VStack {
                ForEach(nodes, id: \.self) { source in
                    if let text = routes(from: source, within: nodes) { Text(text) }
                }
            }
        }
    }
    private func routes(from source: String, within nodes: [String]) -> String? {
        let targets: [String] = nodes.compactMap { destination in
            guard source != destination, let count = data.edges[source]?[destination] else { return nil }
            return (model.apps[destination]?.name ?? destination) + " (\(count))"
        }
        guard !targets.isEmpty else { return nil }
        return (model.apps[source]?.name ?? source) + " → " + targets.joined(separator: ", ")
    }
    func labels(_ nodes: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(nodes, id: \.self) { id in
                AppBadge(id: id, model: model).frame(height: 34)
            }
        }.frame(width: 155)
    }
}

private struct WeeklyPattern: View {
    let rows: [WeekdayUsage]
    let schedule: WorkSchedule
    private var peak: Double { max(0.001, rows.compactMap(\.average).max() ?? 0) }
    private var inside: Double { rows.reduce(0) { $0 + $1.scheduled } }
    private var outside: Double { rows.reduce(0) { $0 + $1.outside } }
    private var hasHours: Bool { !schedule.workdays.isEmpty && schedule.start != schedule.end }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(l("Average by weekday", "Média por dia da semana")).sectionTitle()
                Spacer()
                if hasHours {
                    Label(String(format: "%02d:00 – %02d:00", schedule.start, schedule.end), systemImage: "clock")
                        .font(.callout).foregroundStyle(Color.quiet)
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(rows) { row in
                    day(row)
                }
            }
            Divider()
            if hasHours {
                HStack(spacing: 24) {
                    legend(l("During work hours", "No expediente"), value: inside, color: .wave)
                    legend(l("Outside work hours", "Fora do expediente"), value: outside, color: .lilac)
                }
            }
            Text(
                l(
                    "Only recorded days count toward each average. The numbers in parentheses show the day counts.",
                    "A média considera apenas dias com registro. Entre parênteses aparece a quantidade de dias.")
            )
            .font(.callout).foregroundStyle(Color.quiet)
        }.padding(20).surface()
    }
    private func legend(_ label: String, value: Double, color: Color) -> some View {
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).foregroundStyle(Color.quiet)
            Text(value.elapsed).fontWeight(.medium)
        }.accessibilityElement(children: .combine)
    }
    private func day(_ row: WeekdayUsage) -> some View {
        let short = uiLocale.calendar.shortWeekdaySymbols[row.id - 1].capitalized(with: uiLocale)
        let name = uiLocale.calendar.weekdaySymbols[row.id - 1]
        let height = row.average.map { max(4, $0 / peak * 96) } ?? 2
        let average = row.average?.elapsed ?? "—"
        let sample = row.days == 1 ? l("1 day", "1 dia") : String(row.days) + l(" days", " dias")
        let detail = name + " · " + average + " · " + sample
        return VStack(spacing: 9) {
            Text(average).font(.system(size: 12, weight: .medium)).monospacedDigit().lineLimit(1)
                .minimumScaleFactor(0.72)
            ZStack(alignment: .bottom) {
                Rectangle().fill(row.days > 0 ? (hasHours ? Color.lilac : Color.wave) : Color.control)
                if hasHours && row.total > 0 {
                    Rectangle().fill(Color.wave).frame(height: height * row.scheduled / row.total)
                }
            }.frame(maxWidth: 52).frame(height: height).clipShape(RoundedRectangle(cornerRadius: 5))
            Text(short + " (\(row.days))").font(.system(size: 12)).foregroundStyle(Color.quiet)
        }.frame(maxWidth: .infinity)
            .accessibilityRepresentation { Text(detail) }.help(detail)
    }
}

private struct SwitchPatterns: View {
    let report: Report
    @ObservedObject var model: Monitor
    let showFocus: () -> Void
    let open: (String) -> Void

    private var shortShare: String {
        let share = Double(report.histogram[0]) / Double(max(report.sessions.count, 1))
        return share.formatted(.percent.precision(.fractionLength(0...1)).locale(uiLocale))
    }
    private var caption: String {
        if report.switches == 0 {
            return l("No direct app switches in this selection.", "Nenhuma troca direta de app nesta seleção.")
        }
        return l(
            "A quick return means switching to another app and back in under 10 seconds.",
            "Um retorno rápido acontece quando você troca de app e volta ao anterior em menos de 10 segundos.")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Heading(
                title: l("App switching", "Trocas de aplicativo"),
                action: l("Explore focus", "Ver concentração"), open: showFocus)
            HStack(spacing: 14) {
                Metric(
                    title: l("Context changes", "Mudanças de contexto"), value: String(report.interruptions),
                    detail: report.switches == 1
                        ? l("1 app switch", "1 troca de app")
                        : String(report.switches) + l(" app switches", " trocas de app"),
                    icon: "arrow.triangle.swap", hue: .sky)
                Color.rule.frame(width: 1, height: 46)
                Metric(
                    title: l("Quick returns", "Retornos rápidos"), value: String(report.quickReturns),
                    detail: report.quickReturnSeconds.elapsed + l(" away", " fora do app"),
                    icon: "arrow.uturn.backward", hue: .lilac)
                Color.rule.frame(width: 1, height: 46)
                Metric(
                    title: l("Sessions under 10s", "Sessões abaixo de 10s"), value: shortShare,
                    detail: "\(report.histogram[0])" + l(" of ", " de ") + String(report.sessions.count)
                        + (report.sessions.count == 1 ? l(" session", " sessão") : l(" sessions", " sessões")),
                    icon: "timer", hue: .sea)
            }
            Divider()
            if report.quickReturns > 0 {
                Text(l("Apps visited before returning", "Apps visitados antes de voltar")).fontWeight(.medium)
                let visits = report.quickReturnApps
                ForEach(visits.prefix(3)) { entry in
                    Button {
                        open(entry.id)
                    } label: {
                        HStack(spacing: 10) {
                            AppGlyph(id: entry.id, model: model, size: 24)
                            Text(model.apps[entry.id]?.name ?? entry.id).lineLimit(1)
                                .frame(width: 150, alignment: .leading)
                            Track(ratio: Double(entry.count) / Double(report.quickReturns), color: .lilac)
                            Text("\(entry.count)×").monospacedDigit().frame(width: 64, alignment: .trailing)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.faint)
                        }.padding(.horizontal, 5).frame(height: 30)
                    }.buttonStyle(HoverButton()).help(l("Open app profile", "Abrir perfil do app"))
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(caption)
                Text(
                    l(
                        "Switches within a focus group keep the same context.",
                        "Trocas entre apps do mesmo grupo de foco mantêm o contexto."))
            }.font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }.padding(20).surface()
    }
}

private struct DayOffBreakdown: View {
    @ObservedObject var model: Monitor
    let data: Report
    let apps: Bool

    @State private var search = ""
    @State private var direction = 0
    @State private var limit = 12

    private func label(_ row: CategoryChange) -> String {
        apps ? (model.apps[row.id]?.name ?? row.id) : categoryName(row.id)
    }

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = data.dayOffChanges(byApp: apps).filter { row in
            if direction == 1 && row.displayedDelta <= 0 { return false }
            if direction == 2 && row.displayedDelta >= 0 { return false }
            return query.isEmpty || label(row).localizedStandardContains(query) || row.id.localizedStandardContains(query)
        }
        let scale = max(1, rows.map(\.maximum).max() ?? 0)
        panel(l("Daily averages", "Médias diárias")) {
            if data.weekdays.days == 0 || data.weekends.days == 0 {
                hint(l("Choose a period with activity on a workday and a day off.",
                    "Escolha um período com atividade em um dia útil e em uma folga."))
            } else {
                controls
                Text(l("Averages use all active days in each group, including days with zero use of an app.",
                    "A média considera todos os dias ativos de cada grupo, inclusive aqueles sem uso de um app."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if rows.isEmpty {
                    hint(l("No changes match these filters.", "Nenhuma mudança com esses filtros."))
                } else {
                    header
                    LazyVStack(spacing: 12) {
                        ForEach(rows.prefix(limit)) { row in
                            detail(row, scale: scale)
                        }
                    }
                    if rows.count > limit {
                        Button(l("Show more", "Mostrar mais") + " · \(limit)/\(rows.count)") { limit += 12 }
                    }
                }
            }
        }
        .onChange(of: search) { limit = 12 }
        .onChange(of: direction) { limit = 12 }
    }

    private var controls: some View {
        HStack {
            let prompt = apps ? l("Search apps", "Buscar apps") : l("Search categories", "Buscar categorias")
            TextField(prompt, text: $search).textFieldStyle(.roundedBorder).accessibilityLabel(prompt)
            Picker(l("Usage on days off", "Uso nas folgas"), selection: $direction) {
                Text(l("All", "Todos")).tag(0)
                Text(l("More", "Mais")).tag(1)
                Text(l("Less", "Menos")).tag(2)
            }.pickerStyle(.segmented).frame(maxWidth: 350)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(l("Per active day", "Por dia ativo"))
            Spacer()
            Text(l("Workdays", "Dias úteis") + " (\(data.weekdays.days))")
                .frame(width: 112, alignment: .trailing)
            Text(l("Days off", "Folgas") + " (\(data.weekends.days))")
                .foregroundStyle(Color.sea).frame(width: 96, alignment: .trailing)
            Text(l("Difference", "Diferença")).frame(width: 102, alignment: .trailing)
        }.font(.callout.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
    }

    private func clock(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
    }

    private func detail(_ row: CategoryChange, scale: Double) -> some View {
        let delta = row.displayedDelta
        let change = (delta == 0 ? "" : delta > 0 ? "+" : "−") + clock(abs(delta))
        let detail = [
            l("Workdays", "Dias úteis") + " " + clock(row.baseline),
            l("Days off", "Folgas") + " " + clock(row.current),
            l("Difference", "Diferença") + " " + change,
        ].joined(separator: ", ")
        return HStack(spacing: 12) {
            Group {
                if apps {
                    AppBadge(id: row.id, model: model)
                } else {
                    Text(label(row))
                }
            }.lineLimit(1).frame(width: 142, alignment: .leading)
            VStack(spacing: 4) {
                Track(ratio: row.baseline / scale, color: .quiet)
                Track(ratio: row.current / scale, color: .sea)
            }.frame(maxWidth: .infinity)
            Text(clock(row.baseline)).foregroundStyle(.secondary).frame(width: 112, alignment: .trailing)
            Text(clock(row.current)).frame(width: 96, alignment: .trailing)
            Text(change).fontWeight(.medium).frame(width: 102, alignment: .trailing)
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityRepresentation { Text(verbatim: label(row) + ", " + detail) }
            .help(label(row) + " · " + detail)
    }
}

private struct DayTypeChart: View {
    let daily: [Date: Double]
    let interval: DateInterval?
    let workdays: Set<Int>
    let choose: (DateInterval) -> Void
    @State private var page = 0

    private func date(_ value: Date) -> String {
        value.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated).year())
    }

    private var elapsedInterval: DateInterval? {
        guard let interval, let today = Calendar.current.dateInterval(of: .day, for: .now),
            interval.start < today.end else { return interval }
        return DateInterval(start: interval.start, end: min(interval.end, today.end))
    }

    private func controls(_ window: DayWindow) -> some View {
        HStack(spacing: 8) {
            Circle().fill(Color.sky).frame(width: 8, height: 8)
            Text(l("Workdays", "Dias úteis"))
            Circle().fill(Color.sea).frame(width: 8, height: 8)
            Text(l("Days off", "Folgas"))
            Spacer()
            if window.pages > 1 {
                Button { page = window.page + 1 } label: { Image(systemName: "chevron.left") }
                    .disabled(window.page + 1 == window.pages)
                    .accessibilityLabel(l("Earlier days", "Dias anteriores"))
                if let first = window.bins.first, let last = window.bins.last {
                    Text(date(first.start) + " – " + date(last.start)).monospacedDigit().lineLimit(1)
                }
                Button { page = window.page - 1 } label: { Image(systemName: "chevron.right") }
                    .disabled(window.page == 0)
                    .accessibilityLabel(l("Later days", "Dias seguintes"))
            }
        }.font(.callout)
    }

    var body: some View {
        if let window = DayWindow(daily: daily, interval: elapsedInterval, page: page) {
            controls(window)
            UsagePlot(bins: window.bins, stacked: false, aggregation: .day, workdays: workdays, choose: choose)
                .frame(height: 190)
                .help(l("Open a day in Timeline or drag to compare a shorter period.",
                    "Abra um dia na linha do tempo ou arraste para comparar um período menor."))
            DisclosureGroup(l("Daily values", "Valores diários")) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(window.bins) { bin in
                        let working = workdays.contains(Calendar.current.component(.weekday, from: bin.start))
                        let kind = working ? l("Workday", "Dia útil") : l("Day off", "Folga")
                        let time = bin.values.isEmpty ? l("No record", "Sem registro") : bin.total.preciseElapsed
                        Button([date(bin.start), kind, time].joined(separator: " · ")) {
                            choose(DateInterval(start: bin.start, end: bin.end))
                        }.buttonStyle(.link).monospacedDigit()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            hint(l("No activity in this period.", "Sem atividade neste período."))
        }
    }
}
