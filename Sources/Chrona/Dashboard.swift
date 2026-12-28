import Charts
import ChronaCore
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case daily, tasks, timesheet, planning, ask
    case intelligence
    case memories
    case atlas
    case lab, routine, journal, inventory, rules
    case context
    case records
    case overview, timeline, applications, journey, weekend, categories, calendar, focus, insights, projects,
        goals, reports, settings, discover
    var id: Self { self }
    var title: String {
        switch self {
        case .daily: l("Daily review", "Revisão diária")
        case .planning: l("Planner", "Planejamento")
        case .timesheet: l("Timesheet", "Folha de horas")
        case .ask: l("Ask Chrona", "Pergunte ao Chrona")
        case .tasks: l("Tasks", "Tarefas")
        case .intelligence: l("Intelligence", "Inteligência")
        case .memories: l("Memories", "Memórias")
        case .atlas: l("Atlas", "Atlas")
        case .journal: l("Journal", "Diário")
        case .routine: l("My routine", "Minha rotina")
        case .rules: l("Rules","Regras")
        case .inventory: l("App inventory","Inventário")
        case .lab: l("Personal lab", "Laboratório")
        case .context: l("Mac & code", "Mac e código")
        case .records: l("Records", "Registros")
        case .overview: l("Overview", "Visão geral")
        case .timeline: l("Timeline", "Linha do tempo")
        case .applications: l("Applications", "Aplicativos")
        case .journey: l("App journey", "Jornada dos apps")
        case .weekend: l("Weekends", "Fim de semana")
        case .categories: l("Categories", "Categorias")
        case .calendar: l("Activity", "Atividade")
        case .focus: l("Focus", "Concentração")
        case .insights: l("Insights", "Tendências")
        case .projects: l("Projects", "Projetos")
        case .goals: l("Goals", "Metas")
        case .discover: l("Explore", "Explorar")
        case .reports: l("Reports", "Relatórios")
        case .settings: l("Settings", "Ajustes")
        }
    }
    var icon: String {
        switch self {
        case .daily: "calendar.badge.checkmark"
        case .planning: "list.bullet.clipboard"
        case .timesheet: "tablecells"
        case .ask: "text.bubble"
        case .tasks: "checklist"
        case .intelligence: "brain"
        case .memories: "clock.arrow.circlepath"
        case .atlas: "globe.americas"
        case .journal: "book.closed"
        case .routine: "calendar.day.timeline.left"
        case .rules: "bolt.horizontal.circle"
        case .inventory: "shippingbox"
        case .lab: "flask"
        case .context: "macbook"
        case .records: "list.bullet.rectangle"
        case .overview: "square.grid.2x2"
        case .timeline: "list.bullet.below.rectangle"
        case .applications: "square.grid.3x3"
        case .journey: "point.3.connected.trianglepath.dotted"
        case .weekend: "sun.horizon"
        case .categories: "tag"
        case .calendar: "calendar"
        case .focus: "scope"
        case .insights: "chart.line.uptrend.xyaxis"
        case .projects: "folder"
        case .goals: "flag"
        case .discover: "sparkles"
        case .reports: "doc.text"
        case .settings: "gearshape"
        }
    }
}

enum Period: String, CaseIterable {
    case day, week, month, year, seven, thirty, all, custom
    var title: String {
        switch self {
        case .day: l("Day", "Dia")
        case .week: l("Week", "Semana")
        case .month: l("Month", "Mês")
        case .year: l("Year", "Ano")
        case .seven: l("Last 7 days", "Últimos 7 dias")
        case .thirty: l("Last 30 days", "Últimos 30 dias")
        case .all: l("All time", "Tudo")
        case .custom: l("Custom", "Personalizado")
        }
    }
    var unit: Calendar.Component {
        switch self {
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        default: .day
        }
    }
    func range(_ date: Date, _ first: Date, _ last: Date) -> DateInterval? {
        let cal = Calendar.current
        switch self {
        case .all: return nil
        case .custom:
            return DateInterval(
                start: cal.startOfDay(for: min(first, last)),
                end: cal.dateInterval(of: .day, for: max(first, last))!.end)
        case .seven, .thirty:
            return DateInterval(
                start: cal.date(byAdding: .day, value: self == .seven ? -6 : -29, to: cal.startOfDay(for: date))!,
                end: cal.dateInterval(of: .day, for: date)!.end)
        default: return cal.dateInterval(of: unit, for: date)
        }
    }
}

struct Dashboard: View {
    @ObservedObject var model: Monitor
    @State var page: Page? = .overview
    @State var period = Period.day
    @State var anchor = Date()
    @State var first = Date()
    @State var last = Date()
    @State var data = Report(Archive(apps: [], sessions: []))
    @State var prior = Report(Archive(apps: [], sessions: []))
    @State var baselineRange: DateInterval?
    @State var editing: AppInfo?
    @State var editingSession: Session?
    @State var filter: UsageFilter?
    @State var profileID: String?
    @State private var reflectionPeriod = 0
    var filterLabel: String {
        switch filter {
        case .app(let id): model.apps[id]?.name ?? id
        case .category(let name): categoryName(name)
        case .tag(let name): "#" + name
        case nil: ""
        }
    }
    @State var loading = false
    @State var compareDate = Date()
    @State var customCompare = false
    @State var matchElapsed = true
    @State var compareApps = false
    @State var showAllChanges = false
    @State var reportDate = Date()
    @State var compact = false
    @State var wide = false
    @State private var narrow = false
    @AppStorage("sidebarIcons") private var sidebarIcons = false
    @State private var showLabels = false
    private var rail: Bool { narrow || sidebarIcons }
    private struct WindowSize: Equatable {
        var compact, narrow, wide: Bool
    }
    @ViewBuilder private var navigation: some View {
        if rail {
            NavigationRail(model: model, page: $page, jump: $jump) {
                if narrow { showLabels.toggle() } else { sidebarIcons = false }
            }.popover(isPresented: $showLabels, arrowEdge: .trailing) {
                Sidebar(model: model, page: $page, jump: $jump) { showLabels = false }
                    .frame(height: 565)
            }
            .onChange(of: page) { showLabels = false }
            .onChange(of: jump) { showLabels = false }
        } else {
            Sidebar(model: model, page: $page, jump: $jump) { sidebarIcons = true }
        }
    }
    var range: DateInterval? { period.range(anchor, first, last) }
    var title: String {
        guard let r = range else { return Period.all.title }
        let style = Date.FormatStyle().locale(uiLocale).day().month(.abbreviated).year()
        let start = r.start.formatted(style)
        return period == .day
            ? start : start + " – " + r.displayEnd.formatted(style)
    }
    @State var search = ""
    @State var timelineTarget: DateInterval?
    @State var loadedRevision = 0
    @State var categoryDetail = 0
    @State var weekendDetail = 0
    @State var showAppAudit = false
    @State private var loadedRange: DateInterval?
    @State var showUnused = false
    @State var categoryReview: CategoryReview?
    @State private var jump = false
    @State private var guide = false
    @State var dateOpen = false
    @State var bins: [TimeBin] = []
    @State private var journeyBins: [TimeBin] = []
    @AppStorage("appearance", store: .standard) private var appearance = "auto"
    @AppStorage("language", store: .standard) private var language = "auto"
    @AppStorage("startHour") var startHour = 9
    @AppStorage("endHour") var endHour = 18
    @AppStorage("overviewSections") var overviewSections = OverviewSection.defaults
    @AppStorage("boardStyle") var styleData = Data()
    @State private var localHour = Calendar.current.component(.hour,from:.now)
    var boardStyle:BoardStyle { .read(styleData) }
    private var chosenTheme:BoardStyle.Theme { boardStyle.active(hour:localHour) }
    var chosenTint:Int { chosenTheme.accent ?? accent }
    private var boardScheme: ColorScheme? {
        if let dark = chosenTheme.dark { return dark ? .dark : .light }
        return appearance == "auto" ? nil : appearance == "dark" ? .dark : .light
    }
    @AppStorage("boardCanvas") var canvasBytes = Data()
    @AppStorage("boardCompact") var dense = false
    @AppStorage("boardTint") var accent = -1
    @State var presenting = false
    @State private var layoutOpen = false
    @AppStorage("stack") var stack = true
    @AppStorage("chartExtraHeight") var chartExtraHeight = 0.0
    @AppStorage("breakdownExtraRows") var breakdownExtraRows = 0
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    private var workspace: some View {
        HStack(spacing: 0) {
            if !presenting { navigation }
            VStack(alignment: .leading, spacing: 0) {
                header
                if !model.errorMessage.isEmpty {
                    HStack {
                        Text(model.errorMessage).foregroundStyle(.red)
                        Button("OK") { model.errorMessage = "" }
                    }.padding()
                }
                if page == .settings {
                    SettingsView(model: model).scrollContentBackground(.hidden)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: dense ? 8 : 16) {
                            if filter != nil && isDated {
                                Button {
                                    filter = nil
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "line.3.horizontal.decrease")
                                        Text(filterLabel)
                                        Image(systemName: "xmark.circle.fill")
                                    }.font(.system(size: 12, weight: .medium)).foregroundStyle(Color.sea)
                                        .padding(.horizontal, 12).padding(.vertical, 7).background(
                                            Color.sea.opacity(0.1), in: Capsule())
                                }.buttonStyle(.plain)
                            }
                            content
                        }.padding(.horizontal, dense || narrow ? 14 : 26).padding(.bottom, 26)
                    }.id(page).scrollIndicators(.automatic)
                        .transition(.opacity)
                        .animation(reducedMotion ? nil : .easeInOut(duration: 0.18), value: overviewSections)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(
                boardColor(chosenTint, .clear).opacity(0.065)
            ).background(Color.page)
        }.frame(minWidth: 848, minHeight: 650).ignoresSafeArea()
            .disabled(model.changingHistory)
            .overlay {
                if model.changingHistory {
                    ProgressView(l("Updating history…", "Atualizando histórico…")).padding(24).background(
                        .regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .onGeometryChange(for: WindowSize.self) {
                WindowSize(compact: $0.size.height < 750, narrow: $0.size.width < 960, wide: $0.size.width >= 1390)
            } action: {
                compact = $0.compact
                wide = $0.wide
                narrow = $0.narrow
                if !narrow { showLabels = false }
            }
            .foregroundStyle(Color.ink).tint(boardColor(chosenTint, model.mode.color))
            .environment(\.locale, language == "auto" ? Locale.current : Locale(identifier: language))
            .preferredColorScheme(boardScheme)
            .task(id:styleData) {
                while !Task.isCancelled {
                    let now = Date()
                    localHour = Calendar.current.component(.hour,from:now)
                    guard boardStyle.scheduled,let end = Calendar.current.dateInterval(of:.hour,for:now)?.end else { break }
                    do { try await Task.sleep(for:.seconds(max(1,end.timeIntervalSince(now)))) } catch { break }
                }
            }
            .onAppear {
                #if DEBUG
                if model.preview,let raw = ProcessInfo.processInfo.environment["CHRONA_CANVAS"] {
                    if raw == "line" {
                        var appearance = BoardStyle()
                        appearance.plot = .line
                        appearance.theme = .orchid
                        appearance.measure = .focus
                        styleData = appearance.encoded()
                    } else if raw == "live" {
                        var board = DashboardCanvas()
                        board.enabled = true
                        canvasBytes = board.encoded()
                    } else { layoutOpen = true }
                }
                #endif
            }
    }
    var body: some View {
        workspace
            .sheet(isPresented: $jump, onDismiss: { guide = false }) {
                PageSearch(professional: model.professional, guide: guide) { target in
                    profileID = nil
                    page = target
                }
            }
            .sheet(item: $model.projectDraft) { draft in
                ProjectForm(model: model, original: Project("", client: "", rate: 0), draft: draft)
            }
            .sheet(item: $editing) { AppEditor(model: model, app: $0) }
            .sheet(item: $editingSession) { SessionEditor(model: model, session: $0) }
            .task(id: reportRequest) {
                await load(reportRequest)
            }
            .onChange(of: model.revision, initial: true) {
                if let target = model.requestedPage {
                    if model.requestedProfile != nil || model.requestedTime != nil {
                        filter = nil
                        period = .day
                        anchor = model.requestedTime?.start ?? Date()
                        profileID = model.requestedProfile
                        timelineTarget = model.requestedTime
                    }
                    model.requestedProfile = nil
                    model.requestedTime = nil
                    page = target
                    #if DEBUG
                        if model.preview, let raw = ProcessInfo.processInfo.environment["CHRONA_PERIOD"],
                            let choice = Period(rawValue: raw)
                        {
                            period = choice
                        }
                        if model.preview && target == .daily
                            && ProcessInfo.processInfo.environment["CHRONA_ROUTINE"] == "4"
                        {
                            anchor = Calendar.current.date(byAdding: .day, value: -1, to: .now)!
                            period = .day
                        }
                        if model.preview && target == .applications && profileID == nil {
                            profileID = ProcessInfo.processInfo.environment["CHRONA_PROFILE"]
                        }
                    #endif
                    model.requestedPage = nil
                }
            }
            .onChange(of: range) {
                if let target = timelineTarget, let range, period == .day, target.start >= range.start,
                    target.end <= range.end
                {
                    return
                }
                timelineTarget = nil
            }
            .background { keyboardActions }
            #if DEBUG
            .onChange(of: anchor) {
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_KEYS"] != nil {
                    print("today", Calendar.current.isDateInToday(anchor))
                }
            }
            .onChange(of: period) {
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_KEYS"] != nil {
                    print("period", period.rawValue)
                }
            }
            #endif
            .onChange(of: page) { pageChanged() }
    }
    private func openHistory(_ span: DateInterval, matching selection: UsageFilter?) {
        filter = selection
        if span == Calendar.current.dateInterval(of: .day, for: span.start) {
            anchor = span.start
            period = .day
        } else {
            first = span.start
            last = span.displayEnd
            period = .custom
        }
        page = .timeline
    }

    private func pageChanged() {
        if page != .timeline { timelineTarget = nil }
        if page != .applications { profileID = nil }
        if page != .daily { reflectionPeriod = 0 }
        if page == .daily {
            if period != .day { anchor = .now }
            period = .day
            filter = nil
        }
        if page == .tasks || page == .timesheet { filter = nil }
        if page == .timesheet && period != .month { period = .week }
        #if DEBUG
            if model.preview, page == .timesheet, ProcessInfo.processInfo.environment["CHRONA_AUTOMATE"] != nil {
                period = .seven
            }
        #endif
        if page == .journey {
            period = .all
            filter = nil
        }
        if page == .weekend {
            #if DEBUG
                if model.preview, let option = ProcessInfo.processInfo.environment["CHRONA_WEEKEND"] {
                    weekendDetail = Int(option) ?? 0
                }
            #endif
            period = .thirty
            anchor = Date()
        }
        if page == .calendar {
            period = .year
            anchor = Date()
        }
        if page == .timeline && period == .all {
            period = .day
            anchor = Date()
        }
    }
    private var keyboardActions: some View {
        Group {
            Button("") { model.hub.lockDashboards() }.keyboardShortcut("l", modifiers: [.command, .shift])
            Button("") {
                guide = true
                jump = true
            }.keyboardShortcut("/")
            if presenting {
                Button("") { jump = true }.keyboardShortcut("k")
            }
            if isDated {
                Button("") { today() }.keyboardShortcut("0")
            }
        }.hidden().disabled(model.changingHistory || !model.unlocked)
    }
    private func today() {
        let now = Date()
        anchor = now
        first = now
        last = now
        period = .day
        dateOpen = false
    }
    var isDated: Bool {
        page != .journal && page != .routine && page != .planning && page != .ask && page != .lab
            && page != .memories && page != .inventory && page != .rules
            && page != .settings
            && page != .goals && page != .discover
    }
    var dateTitle: String {
        let cal = Calendar.current
        let date = anchor.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated))
        switch period {
        case .day:
            if cal.isDateInToday(anchor) { return l("Today", "Hoje") + ", " + date }
            if cal.isDateInYesterday(anchor) { return l("Yesterday", "Ontem") + ", " + date }
            return anchor.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated).year())
        case .year: return String(cal.component(.year, from: anchor))
        case .month: return anchor.formatted(.dateTime.locale(uiLocale).month(.wide).year())
        case .all: return period.title
        default:
            guard let r = range else { return title }
            let fmt = Date.FormatStyle().locale(uiLocale).day().month(.abbreviated)
            return r.start.formatted(fmt) + " – " + r.displayEnd.formatted(fmt)
        }
    }
    func arrow(_ n: Int) -> some View {
        Button {
            shift(n)
        } label: {
            Image(systemName: n == 1 ? "chevron.right" : "chevron.left").font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 26)
        }.buttonStyle(HoverButton(radius: 6))
            .keyboardShortcut(n == 1 ? .rightArrow : .leftArrow, modifiers: [.option, .command])
            .disabled(n == 1 && (range?.end ?? Date()) > Date())
            .accessibilityLabel(
                n == 1 ? l("Next period", "Próximo período") : l("Previous period", "Período anterior")
            )
            .help(n == 1 ? l("Next", "Próximo") : l("Previous", "Anterior"))
    }
    var dateControl: some View {
        HStack(spacing: 1) {
            if period != .custom { arrow(-1) }
            Button {
                dateOpen = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "calendar").foregroundStyle(Color.quiet)
                    Text(dateTitle).lineLimit(1).minimumScaleFactor(0.85).font(.system(size: 12, weight: .medium))
                }.padding(.horizontal, 7).frame(height: 27)
            }.buttonStyle(HoverButton(radius: 6))
                .keyboardShortcut("d", modifiers: [.command, .shift]).popover(isPresented: $dateOpen) {
                VStack(spacing: 13) {
                    if period == .custom {
                        DatePicker(l("From", "De"), selection: $first, in: ...Date(), displayedComponents: .date)
                        DatePicker(l("To", "Até"), selection: $last, in: ...Date(), displayedComponents: .date)
                    } else {
                        DatePicker(
                            l("Choose date", "Escolher data"), selection: $anchor, in: ...Date(),
                            displayedComponents: .date
                        )
                        .labelsHidden().datePickerStyle(.graphical)
                    }
                    HStack {
                        Button(l("Today", "Hoje")) {
                            today()
                        }
                        Spacer()
                        Button("OK") { dateOpen = false }.keyboardShortcut(.defaultAction)
                    }
                }.padding().frame(width: 294)
            }
            if period != .custom { arrow(1) }
        }.padding(3).background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.rule))
    }
    private func periodKey(_ choice: Period) -> KeyEquivalent {
        switch choice {
        case .day: "1"
        case .week: "2"
        case .month: "3"
        default: "4"
        }
    }
    var periodPicker: some View {
        HStack(spacing: 2) {
            ForEach([Period.day, .week, .month, .year], id: \.self) { choice in
                Button {
                    period = choice
                } label: {
                    Text(choice.title).font(.system(size: 12, weight: .medium)).fixedSize().padding(
                        .horizontal, 10
                    ).frame(height: 27)
                        .foregroundStyle(choice == period ? Color.ink : Color.quiet)
                        .background(
                            choice == period ? Color.control : .clear, in: RoundedRectangle(cornerRadius: 7))
                }.buttonStyle(HoverButton(radius: 7))
                    .keyboardShortcut(periodKey(choice))
                    .accessibilityAddTraits(choice == period ? .isSelected : [])
            }
            Menu {
                ForEach([Period.seven, .thirty, .all, .custom], id: \.self) { choice in
                    Button(choice.title) {
                        period = choice
                        if choice == .custom { dateOpen = true }
                    }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .bold)).frame(width: 27, height: 27)
                    .foregroundStyle(
                        [Period.day, .week, .month, .year].contains(period) ? Color.quiet : Color.sea)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(
                l("More periods", "Mais períodos")
            ).accessibilityLabel(l("More periods", "Mais períodos"))
        }.padding(3).background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.rule))
    }
    var header: some View {
        HStack(spacing: 10) {
            Text((page ?? .overview).title).font(.system(size: 24, weight: .bold)).tracking(-0.7)
                .lineLimit(1).minimumScaleFactor(0.70).accessibilityAddTraits(.isHeader)
            if page == .overview {
                Button {
                    layoutOpen.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3").foregroundStyle(Color.quiet)
                        .frame(width: 27, height: 27)
                }.buttonStyle(HoverButton())
                    .help(l("Customize overview", "Personalizar visão geral"))
                    .accessibilityLabel(l("Customize overview", "Personalizar visão geral"))
                    .sheet(isPresented: $layoutOpen) {
                        OverviewEditor(professional:model.professional,saved: $overviewSections)
                    }
            }
            Button {
                presenting.toggle()
                model.window?.toggleFullScreen(nil)
            } label: {
                Image(
                    systemName: presenting
                        ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                ).frame(width: 24, height: 24).foregroundStyle(Color.quiet)
            }.buttonStyle(HoverButton()).help(l("Presentation", "Apresentação")).accessibilityLabel(
                l("Presentation", "Apresentação")
            )
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
                if note.object as? NSWindow === model.window { presenting = false }
            }
            Spacer(minLength: 0)
            if isDated {
                if period != .all { dateControl.layoutPriority(1) }
                if page != .daily { periodPicker.fixedSize() }
                Button {
                    model.revision += 1
                } label: {
                    if loading {
                        ProgressView().controlSize(.small).frame(width: 28, height: 31)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Color.quiet).frame(width: 28, height: 31)
                    }
                }.keyboardShortcut("r").buttonStyle(HoverButton()).help(l("Refresh", "Atualizar"))
                    .accessibilityLabel(l("Refresh", "Atualizar"))
            }
        }.frame(height: 37).padding(.horizontal, narrow ? 14 : 26).padding(.top, compact ? 24 : 36).padding(
            .bottom, compact ? 13 : 20)
    }
    func shift(_ n: Int) {
        let multiplier = period == .seven ? 7 : period == .thirty ? 30 : 1
        let cal = Calendar.current
        let base = period == .seven || period == .thirty ? anchor : (range?.start ?? anchor)
        anchor = min(Date(), cal.date(byAdding: period.unit, value: n * multiplier, to: base) ?? anchor)
    }
    private struct ReportRequest: Equatable {
        let enabled: Bool
        let mode: TrackingMode
        let revision: Int
        let range: DateInterval?
        let filter: UsageFilter?
        let period: Period
        let language: String
        let chart: Bool
        let journey: Bool
        let measure:BoardStyle.Measure
        let workdays: Set<Int>
        let focus: Int
    }
    private var reportRequest: ReportRequest {
        ReportRequest(
            enabled: model.unlocked && isDated && page != .timesheet, mode: model.mode,
            revision: model.revision, range: range, filter: filter, period: period, language: language,
            chart: (page ?? .overview) == .overview, journey: page == .journey, measure: boardStyle.measure,
            workdays: model.workdays, focus: model.focus)
    }
    private func load(_ key: ReportRequest) async {
        guard key.enabled else {
            loading = false
            loadedRange = nil
            data = Report(Archive(apps: [], sessions: []))
            prior = Report(Archive(apps: [], sessions: []))
            baselineRange = nil
            bins = []
            journeyBins = []
            if model.preview && model.unlocked { model.signalPreview("dashboard") }
            return
        }
        loading = true
        let db = model.store
        let current = key.range
        let chosen = key.filter
        let days = key.workdays
        let minutes = key.focus
        let singleDay = key.period == .day
        let snapshot = Date()
        do {
            let work = Task.detached(priority: .userInitiated) {
                let input = try db.dashboard(current, filter: chosen)
                try Task.checkCancellation()
                let report = try Report(
                    input, in: current, workdays: days, focusMinutes: minutes, checking: Task.checkCancellation)
                if key.journey {
                    return (report, try TimeBin.journey(report, interval: current, checking: Task.checkCancellation))
                }
                let values = key.chart
                    ? try TimeBin.measured(
                        report, interval: current, isDay: singleDay, measure: key.measure,
                        checking: Task.checkCancellation) : []
                return (report, values)
            }
            let result = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, key == reportRequest else { return }
            bins = key.chart ? result.1 : []
            journeyBins = key.journey ? result.1 : []
            data = result.0
            reportDate = snapshot
            loadedRange = current
            loadedRevision &+= 1
            #if DEBUG
                if model.preview, page == .applications, loadedRevision == 1,
                    ProcessInfo.processInfo.environment["CHRONA_CATEGORIES"] == "review"
                {
                    categoryReview = CategoryReview(mode: model.mode, apps: matchingApps, seconds: data.apps)
                }
            #endif
            if model.preview { model.signalPreview("dashboard") }
        } catch is CancellationError { return } catch {
            guard !Task.isCancelled, key == reportRequest else { return }
            model.errorMessage = error.localizedDescription
        }
        loading = false
    }
    @ViewBuilder var content: some View {
        switch page ?? .overview {
        case .daily:
            if loadedRange == range && period == .day && filter == nil {
                DailyReviewView(
                    model: model, report: data, day: anchor, revision: loadedRevision,
                    showApp: { id in
                        profileID = id
                        page = .applications
                    },
                    showTimeline: { page = .timeline }, reflectionPeriod: $reflectionPeriod,
                    reviewDay: { anchor = $0 })
            }
        case .planning:
            if model.professional { PlanningView(model: model) { page = .tasks } }
        case .timesheet:
            if model.professional { TimesheetView(model: model, range: range, dateTitle: dateTitle) }
        case .ask: AskStudio(model: model)
        case .tasks:
            if model.professional {
                TasksView(
                    model: model, report: data, range: range,
                    revision: loadedRange == range && loadedRevision != 0 ? loadedRevision : nil)
            }
        case .intelligence: IntelligenceView(model: model, data: data, revision: loadedRevision, scope: filter)
        case .journal:
            if !model.professional {
                JournalView(model: model) { span in
                    anchor = span.start
                    period = .day
                    filter = nil
                    timelineTarget = span
                    page = .timeline
                }
            }
        case .memories: Memories(model: model, revision: model.revision)
        case .atlas:
            AtlasView(
                model: model, data: data, revision: loadedRevision, anchor: anchor, range: range, filter: filter,
                period: $period)
        case .routine:
            if !model.professional { RoutineView(model: model) }
        case .rules:
            if !model.professional { RulesView(model: model) }
        case .inventory:
            if !model.professional { InventoryView(model: model) }
        case .lab: LabView(model: model)
        case .context: ContextView(model: model, data: data, revision: loadedRevision)
        case .records: DataExplorer(model: model, data: data, editing: $editingSession, revision: loadedRevision)
        case .discover:
            Discover(model: model) { span, category in
                openHistory(span, matching: category.map(UsageFilter.category))
            }
        case .overview: overview
        case .applications:
            if let id = profileID, let app = model.apps[id] {
                ApplicationProfileView(
                    model: model, app: app, profile: data.profile(for: id), report: data, revision: loadedRevision,
                    inspect: { span in
                        filter = .app(id)
                        anchor = span.start
                        period = .day
                        timelineTarget = span
                        page = .timeline
                    }, back: { profileID = nil },
                    edit: { editing = app },
                    timeline: {
                        filter = .app(id)
                        if period == .all, let last = data.journeys[id]?.last {
                            anchor = last.addingTimeInterval(-0.0001)
                            period = .day
                        }
                        page = .timeline
                    }, select: { profileID = $0 }
                ).id(id)
            } else {
                applications
            }
        case .journey:
            JourneyView(
                model: model, report: data, series: journeyBins,
                profile: { id in
                    profileID = id
                    page = .applications
                },
                explore: { id in
                    filter = .app(id)
                    page = .overview
                },
                select: { id, span in openHistory(span, matching: .app(id)) })

        case .weekend: weekend
        case .timeline:
            if period == .day { CalendarEvents(model: model, day: anchor).id(anchor) }
            Timeline(
                model: model, data: data, revision: loadedRevision, range: range, editing: $editingSession,
                selection: $timelineTarget)
        case .categories: categories
        case .calendar: activity
        case .focus: focusView
        case .insights: insights
        case .projects: ProjectView(model: model, data: data)
        case .goals: GoalsView(model: model)
        case .reports:
            ReportsView(model: model, data: data, title: title + (filter == nil ? "" : " · " + filterLabel))
                .disabled(loading)
        case .settings: EmptyView()
        }
    }
}
