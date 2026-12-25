import Charts
import ChronaCore
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case overview, timeline, applications, journey, weekend, categories, calendar, focus, insights, projects,
        goals, reports, settings
    var id: Self { self }
    var title: String {
        switch self {
        case .overview: l("Overview", "Visão geral")
        case .timeline: l("Timeline", "Linha do tempo")
        case .applications: l("Applications", "Aplicativos")
        case .journey: l("Application Journey", "Jornada dos apps")
        case .weekend: l("Weekend Analysis", "Fim de semana")
        case .categories: l("Categories", "Categorias")
        case .calendar: l("Activity", "Atividade")
        case .focus: l("Focus", "Concentração")
        case .insights: l("Insights", "Tendências")
        case .projects: l("Projects", "Projetos")
        case .goals: l("Goals", "Metas")
        case .reports: l("Reports", "Relatórios")
        case .settings: l("Settings", "Ajustes")
        }
    }
    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .timeline: "timeline.selection"
        case .applications: "macwindow.on.rectangle"
        case .journey: "point.topleft.down.to.point.bottomright.curvepath"
        case .weekend: "sun.horizon"
        case .categories: "tag"
        case .calendar: "calendar"
        case .focus: "scope"
        case .insights: "chart.line.uptrend.xyaxis"
        case .projects: "folder"
        case .goals: "flag"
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
    @State var editing: AppInfo?
    @State var editingSession: Session?
    @State var filter = ""
    @State var loading = false
    @State var compareDate = Date()
    @State var customCompare = false
    @AppStorage("welcomed") var welcomed = false
    var range: DateInterval? { period.range(anchor, first, last) }
    var title: String {
        guard let r = range else { return Period.all.title }
        let start = r.start.formatted(date: .abbreviated, time: .omitted)
        return period == .day
            ? start : start + " – " + r.end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted)
    }
    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                Section("Chrona") {
                    ForEach(Page.allCases) { item in Label(item.title, systemImage: item.icon).tag(item) }
                }
            }.navigationSplitViewColumnWidth(min: 190, ideal: 205)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                if page != .settings {
                    header.padding(18)
                    Divider()
                }
                if !model.errorMessage.isEmpty {
                    HStack {
                        Text(model.errorMessage).foregroundStyle(.red)
                        Button("OK") { model.errorMessage = "" }
                    }.padding()
                }
                if page == .settings {
                    SettingsView(model: model)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 16) {
                            if !welcomed && !model.preview {
                                panel(l("Welcome to Chrona", "Boas-vindas ao Chrona")) {
                                    Text(
                                        l(
                                            "Only the frontmost app counts. History stays on this Mac. Pause from the menu bar or exclude apps in Applications.",
                                            "Só o app em foco conta. O histórico fica neste Mac. Pause pelo menu ou exclua apps em Aplicativos."
                                        ))
                                    Button(l("Got it", "Entendi")) { welcomed = true }
                                }
                            }
                            content
                        }.padding(22)
                    }.id(page)
                }
            }.background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 900, minHeight: 590)
        .navigationTitle((page ?? .overview).title)
        .sheet(item: $editing) { AppEditor(model: model, app: $0) }
        .sheet(item: $editingSession) { SessionEditor(model: model, session: $0) }
        .task(
            id:
                "\(model.revision)\(range.debugDescription)\(filter)\(customCompare)\(compareDate)\(model.unlocked)"
        ) { await load() }
        .onChange(of: model.revision, initial: true) {
            if let target = model.requestedPage {
                page = target
                model.requestedPage = nil
            }
        }
        .onChange(of: page) {
            if page == .journey {
                period = .all
                filter = ""
            }
            if page == .weekend || page == .calendar {
                period = .thirty
                anchor = Date()
            }
        }
    }
    @ViewBuilder var header: some View {
        HStack {
            if loading { ProgressView().controlSize(.small) }
            if period == .custom {
                DatePicker("", selection: $first, displayedComponents: .date).labelsHidden()
                DatePicker("", selection: $last, displayedComponents: .date).labelsHidden()
            } else if period != .all {
                Button {
                    shift(-1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                Button(title) { anchor = Date() }.buttonStyle(.plain)
                Button {
                    shift(1)
                } label: {
                    Image(systemName: "chevron.right")
                }.disabled((range?.end ?? Date()) > Date())
            }
            Spacer()
            if !filter.isEmpty { Button((model.apps[filter]?.name ?? filter) + " ×") { filter = "" } }
            Picker("", selection: $period) {
                ForEach(Period.allCases, id: \.self) { Text($0.title).tag($0) }
            }.labelsHidden().frame(width: 145)
            Button {
                model.revision += 1
            } label: {
                Image(systemName: "arrow.clockwise")
            }.keyboardShortcut("r")
        }
    }
    func shift(_ n: Int) { anchor = Calendar.current.date(byAdding: period.unit, value: n, to: anchor) ?? anchor }
    func load() async {
        guard model.unlocked else { return }
        loading = true
        let db = model.store
        let current = range
        let chosen = filter
        let days = model.workdays
        let minutes = model.focus
        var previous: DateInterval?
        if let current {
            let cal = Calendar.current
            let count = cal.dateComponents([.day], from: current.start, to: current.end).day ?? 1
            let start =
                customCompare
                ? cal.startOfDay(for: compareDate) : cal.date(byAdding: .day, value: -count, to: current.start)!
            previous = DateInterval(start: start, end: cal.date(byAdding: .day, value: count, to: start)!)
            if !customCompare && [.year, .month, .week].contains(period) {
                previous = cal.dateInterval(of: period.unit, for: current.start.addingTimeInterval(-1))
            }
        }
        let comparison = previous
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                func report(_ interval: DateInterval?) throws -> Report {
                    let archive = try db.history(interval)
                    let matching = archive.sessions.filter { s in
                        chosen.isEmpty || s.app == chosen
                            || archive.apps.contains {
                                $0.id == s.app
                                    && ($0.category == chosen
                                        || $0.tags.split(separator: ",").contains {
                                            $0.trimmingCharacters(in: .whitespaces) == chosen
                                        })
                            }
                    }
                    return Report(
                        Archive(apps: archive.apps, sessions: matching), in: interval, workdays: days,
                        focusMinutes: minutes)
                }
                return (try report(current), try comparison.map(report))
            }.value
            guard !Task.isCancelled else { return }
            data = result.0
            prior = result.1 ?? Report(Archive(apps: [], sessions: []))
        } catch { model.errorMessage = error.localizedDescription }
        loading = false
    }
    @ViewBuilder var content: some View {
        switch page ?? .overview {
        case .overview: overview
        case .applications: applications
        case .journey: journey
        case .weekend: weekend
        case .timeline:
            if period == .day { CalendarEvents(day: anchor).id(anchor) }
            Timeline(model: model, data: data, editing: $editingSession)
        case .categories: categories
        case .calendar: activity
        case .focus: focusView
        case .insights: insights
        case .projects: ProjectView(model: model, data: data)
        case .goals: GoalsView(model: model)
        case .reports: ReportsView(model: model, data: data, title: title)
        case .settings: EmptyView()
        }
    }
}
