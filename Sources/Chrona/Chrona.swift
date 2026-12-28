import CoreSpotlight
import AppKit
import Charts
import ChronaCore
import SwiftUI

struct DesktopLink {
    let page: Page
    let day: DateInterval?
    init?(_ url: URL, now: Date = .now, calendar: Calendar = .current) {
        guard url.scheme == "chrona", let host = url.host, url.user == nil, url.password == nil,
            url.port == nil, url.fragment == nil, url.query == nil, let target = Page(rawValue: host),
            [.overview, .applications, .timeline, .categories, .focus].contains(target) else { return nil }
        page = target
        switch url.path {
        case "", "/": day = nil
        case "/today", "/yesterday":
            guard target != .focus, let date = calendar.date(byAdding: .day, value: url.path == "/today" ? 0 : -1, to: now),
                  let interval = calendar.dateInterval(of: .day, for: date) else { return nil }
            day = interval
        default: return nil
        }
    }
}

final class LaunchDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let hub = ModeHub.shared
        #if DEBUG
            if hub.preview && CommandLine.arguments.contains("--check-modes") {
                do {
                    try hub.checkIsolation()
                    print("Mode isolation checks passed")
                    exit(0)
                } catch {
                    print(error)
                    exit(1)
                }
            }
        #endif
        if !hub.preview && UserDefaults.standard.string(forKey:"chronaSymbol") != nil { ChronaSymbols.apply() }
        if hub.choice == nil { hub.presentChoice() }
    }
    func application(
        _ application: NSApplication, continue activity: NSUserActivity,
        restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        let hub = ModeHub.shared
        if activity.activityType == CSSearchableItemActionType, !hub.preview,
            let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String {
            for model in hub.all {
                guard let (page, app) = model.searchRoute(id) else { continue }
                hub.select(model.mode)
                model.request(page, app: app)
                model.show()
                return true
            }
            return false
        }
        guard !hub.locked, !hub.preview, activity.activityType == TimerHandoff.activity,
            let incoming = TimerHandoff(payload: activity.userInfo),
            let mode = TrackingMode(rawValue: incoming.mode),
            let m = hub.monitors[mode], m.defaults.bool(forKey: "handoffClock"), m.canRegister, !m.clock.running
        else { return false }
        m.clock.start(m, seconds: incoming.until.timeIntervalSinceNow, rest: incoming.rest)
        hub.select(mode)
        hub.open(.focus)
        return true
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        let hub = ModeHub.shared
        guard !hub.locked, let url = urls.first, let link = DesktopLink(url) else { return }
        if let day = link.day, let model = hub.current {
            model.request(link.page, time: day)
            model.show()
        } else { hub.open(link.page) }
    }
}
@main
struct Chrona: App {
    @NSApplicationDelegateAdaptor(LaunchDelegate.self) var delegate
    @StateObject private var hub = ModeHub.shared
    @AppStorage("splitMenus") var splitMenus = false
    var mainMode: Monitor? { hub.dual && splitMenus ? hub.monitors[.personal] : hub.current }
    var body: some Scene {
        MenuBarExtra {
            if let model = mainMode {
                QuickView(model: model).defaultAppStorage(model.defaults).id(model.mode)
            } else {
                VStack(spacing: 12) {
                    Button(l("Choose a mode…", "Escolher modo…")) { hub.presentChoice() }
                    Button(l("Quit", "Sair")) { NSApp.terminate(nil) }
                }.padding()
            }
        } label: {
            if let model = mainMode {
                MenuStatus(model: model).defaultAppStorage(model.defaults).id(model.mode)
            } else {
                Image(systemName: "clock")
            }
        }.menuBarExtraStyle(.window)
        MenuBarExtra(
            isInserted: Binding(
                get: { hub.dual && splitMenus }, set: { if !$0 && hub.dual { splitMenus = false } })
        ) {
            if let model = hub.monitors[.professional] {
                QuickView(model: model).defaultAppStorage(model.defaults)
            }
        } label: {
            if let model = hub.monitors[.professional] {
                MenuStatus(model: model).defaultAppStorage(model.defaults)
            }
        }.menuBarExtraStyle(.window)
    }
}
struct MenuStatus: View {
    let model: Monitor
    @ObservedObject private var indicator: MenuIndicator
    @AppStorage("boardMenuSymbol") private var menuSymbol = ""
    @AppStorage("label") private var label = 0
    @AppStorage("protect") private var protect = false

    init(model: Monitor) {
        self.model = model
        _indicator = ObservedObject(wrappedValue: model.indicator)
    }
    private var symbol: String {
        switch indicator.state {
        case .paused: return "pause.circle"
        case .outside: return "clock.badge"
        case .active:
            if !menuSymbol.isEmpty && ChronaSymbols.choices.contains(menuSymbol) { return menuSymbol }
            return model.professional ? "briefcase" : "clock.badge.checkmark"
        }
    }
    var body: some View {
        Image(systemName: symbol)
        if !protect && label != 0 {
            MenuReadout(model: model, label: label)
        }
    }
}

private struct MenuReadout: View {
    @ObservedObject var model: Monitor
    let label: Int
    var body: some View {
        if label == 4 {
            let peak = model.today.hourly.values.max() ?? 0
            let hour = Calendar.current.component(.hour, from: Date())
            Text(
                (max(0, hour - 5)...hour).map { n in
                    let i = Int(model.today.hourly[n, default: 0] * 7 / max(1, peak))
                    return ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"][min(7, max(0, i))]
                }.joined())
        }
        if label == 1 { Text(model.today.total.elapsed) }
        if label == 2, let active = model.active { Text(model.status + " · " + active.seconds.elapsed) }
        if label == 3 { Text("\(Int(100 * model.today.focusSeconds / max(1,model.today.total)))%") }
    }
}

struct AppBadge: View {
    let id: String
    @ObservedObject var model: Monitor
    var body: some View {
        HStack(spacing: 8) {
            AppGlyph(id: id, model: model, size: 23)
            Text(model.apps[id]?.name ?? id).lineLimit(1)
        }
    }
}

struct QuickView: View {
    @ObservedObject var model: Monitor
    @Environment(\.dismiss) var dismiss
    @AppStorage("protect") var protect = false
    @ObservedObject private var updates = UpdateService.shared
    @AppStorage("appearance", store: .standard) var appearance = "auto"
    @AppStorage("language", store: .standard) var language = "auto"
    @State private var precisePause = false
    @State private var resumeAt = Date.now.addingTimeInterval(1200)
    @AppStorage("quickTotal") private var showTotal = true
    @AppStorage("quickFocus") private var showFocus = true
    @AppStorage("quickChart") private var showChart = true
    @AppStorage("quickActive") private var showActive = true
    @AppStorage("quickClock") private var showClock = true
    @AppStorage("quickWork") private var showWork = true
    @AppStorage("quickProjects") private var showProjects = true
    @AppStorage("quickRows") private var rows = 5
    @AppStorage("quickPins") private var pinned = ""
    var bins: [TimeBin] { model.today.bins }
    private var pins: [Page] {
        let allowed = Page.pins(work: model.professional)
        return pinned.split(separator: ",").compactMap { Page(rawValue: String($0)) }.filter {
            allowed.contains($0)
        }.prefix(3).map { $0 }
    }
    private var shortcuts: some View {
        HStack(spacing: 7) {
            ForEach(pins) { page in
                Button {
                    open(page)
                } label: {
                    Label(page.title, systemImage: page.icon).font(.caption.bold()).lineLimit(1)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(Color.control, in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(HoverButton()).help(page.title)
            }
        }
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func open(_ page: Page, app: String? = nil, time: DateInterval? = nil) {
        model.request(page, app: app, time: time)
        dismiss()
        model.show()
    }
    var statusBar: some View {
        HStack(spacing: 9) {
            Brand(size: 21)
            Text("Chrona").font(.system(size: 17, weight: .bold, design: .rounded))
            Spacer()
            let paused = model.pausedUntil != nil || model.outsideSchedule
            Circle().fill(paused ? Color.apricot : Color.wave).frame(width: 7, height: 7)
            Text(
                model.preview
                    ? l("Preview", "Prévia")
                    : model.pausedUntil != nil
                        ? l("Paused", "Pausado")
                        : model.outsideSchedule
                            ? l("Off hours", "Fora do horário") : l("Tracking on", "Monitorando")
            )
            .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.quiet)
            Button {
                dismiss()
                model.float()
            } label: {
                Image(systemName: "pip").frame(width: 24, height: 24)
            }.buttonStyle(HoverButton()).help(l("Floating timer", "Painel flutuante"))
            Button {
                open(.settings)
            } label: {
                Image(systemName: "gearshape").frame(width: 24, height: 24).foregroundStyle(Color.quiet)
            }.buttonStyle(HoverButton()).help(Page.settings.title).accessibilityLabel(Page.settings.title)
                .keyboardShortcut(",")
        }
    }
    private var liveSession: some View {
        Group {
            if let session = model.active {
                Button {
                    open(.applications, app: session.app)
                } label: {
                    HStack(spacing: 10) {
                        AppGlyph(id: session.app, model: model, size: 31)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(l("In front", "Em primeiro plano")).font(.caption).foregroundStyle(Color.quiet)
                            Text(model.apps[session.app]?.name ?? session.app).fontWeight(.semibold).lineLimit(1)
                        }
                        Spacer()
                        Text(session.start, style: .timer).font(
                            .system(size: 17, weight: .semibold, design: .rounded)
                        ).monospacedDigit().fixedSize().foregroundStyle(Color.sea)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.quiet)
                    }.padding(11).background(Color.sea.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(HoverButton()).help(l("Open app profile", "Abrir perfil do app"))
                    .contextMenu {
                        Button(l("Show session in Timeline", "Ver sessão na linha do tempo")) {
                            let now = Date()
                            let start = max(session.start, Calendar.current.startOfDay(for: now))
                            if now > start { open(.timeline, time: DateInterval(start: start, end: now)) }
                        }
                    }
            } else {
                HStack {
                    Image(systemName: model.pausedUntil == nil ? "clock" : "pause.fill")
                    if let until = model.pausedUntil, until != .distantFuture {
                        Text(
                            l("Resumes ", "Retoma ")
                                + (Calendar.current.isDateInToday(until)
                                    ? until.formatted(.dateTime.locale(uiLocale).hour().minute())
                                    : displayDate(until)))
                    } else {
                        Text(model.preview ? l("Sample history", "Histórico de exemplo") : model.status)
                    }
                    Spacer()
                    Button(l("Timeline", "Linha do tempo")) { open(.timeline) }.buttonStyle(.plain)
                        .foregroundStyle(Color.sea)
                }.font(.callout).foregroundStyle(Color.quiet)
            }
        }.animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: model.active?.id)
    }

    var summary: some View {
        VStack(alignment: .leading, spacing: 13) {
            if showTotal || showFocus {
                HStack {
                    if showTotal { todayTotal }
                    Spacer()
                    if showFocus { todayFocus }
                }
            }
            if showChart && !bins.isEmpty {
                UsagePlot(bins: bins, stacked: true, compact: true) { span in open(.timeline, time: span) }.frame(
                    height: 80)
            }
            if showActive { liveSession }
        }.padding(15).surface()
    }
    private var todayTotal: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(l("Active today", "Tempo ativo hoje")).font(.callout).foregroundStyle(Color.quiet)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let total = model.today.liveTotal(at: context.date, active: model.active)
                let seconds = Int(total)
                Text(String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)).font(
                    .system(size: 29, weight: .bold, design: .rounded)
                ).monospacedDigit()
                    .accessibilityLabel(total.elapsed)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: total))
            }
        }
    }
    private var todayFocus: some View {
        Button {
            open(.focus)
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    Circle().stroke(Color.lilac.opacity(0.15), lineWidth: 4)
                    Circle().trim(
                        from: 0, to: min(1, model.today.focusSeconds / max(1, model.today.total))
                    ).stroke(Color.lilac, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "scope").foregroundStyle(Color.lilac)
                }.frame(width: 33, height: 33)
                VStack(alignment: .leading, spacing: 4) {
                    Text(l("Focus", "Foco")).font(.caption).foregroundStyle(Color.quiet)
                    Text(model.today.focusSeconds.elapsed).font(
                        .system(size: 15, weight: .semibold, design: .rounded)
                    ).monospacedDigit()
                }
            }.padding(5)
        }.buttonStyle(HoverButton())
    }
    var appList: some View {
        VStack(alignment: .leading, spacing: 9) {
            Heading(title: l("Top apps", "Apps mais usados"), action: l("All apps", "Ver todos")) {
                open(.applications)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let top = ranking(model.today.liveApps(at: context.date, active: model.active))
                ForEach(Array(top.prefix(max(0, min(5, rows)))), id: \.key) { row in
                    Button {
                        open(.applications, app: row.key)
                    } label: {
                        HStack {
                            AppBadge(id: row.key, model: model).frame(maxWidth: .infinity, alignment: .leading)
                            Track(
                                ratio: row.value / max(top.first?.value ?? 1, 0.001),
                                color: shade(model.apps[row.key]?.category ?? "")
                            ).frame(width: 86)
                            Text(row.value.elapsed).font(.system(size: 12, weight: .medium)).monospacedDigit()
                                .frame(
                                    width: 64, alignment: .trailing)
                        }.padding(.horizontal, 3).frame(height: 26)
                    }.buttonStyle(HoverButton())
                }
            }
        }
    }
    private var customPause: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(l("Pause until", "Pausar até") + " · " + model.mode.title, systemImage: "pause.circle")
                .font(.headline)
            DatePicker(l("Resume", "Retomar"), selection: $resumeAt, in: Date.now...).labelsHidden()
            if model.workTimer != nil {
                hint(
                    l("The running task will stop and be saved.", "A tarefa em andamento será encerrada e salva."))
            }
            hint(
                l(
                    "Only this mode pauses. Private hours and tracking schedules still apply.",
                    "A pausa vale só para este modo. Horários privados e de registro continuam valendo."))
            HStack {
                Button(l("Cancel", "Cancelar")) { precisePause = false }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Pause", "Pausar")) {
                    guard resumeAt > Date(), model.enabled else { return }
                    model.pause(resumeAt)
                    precisePause = false
                }.keyboardShortcut(.defaultAction).disabled(resumeAt <= Date.now)
            }
        }
    }

    var actions: some View {
        HStack(spacing: 10) {
            Button {
                open(.overview)
            } label: {
                Label(l("Dashboard", "Painel"), systemImage: "square.grid.2x2.fill")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.adaptive(0xffffff, 0x0b2822))
                    .frame(maxWidth: .infinity).frame(height: 34)
                    .background(Color.sea, in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain).keyboardShortcut("d")
            Button {
                model.hub.lockDashboards()
                dismiss()
            } label: {
                Image(systemName: "lock").frame(width: 24, height: 30)
            }
            .buttonStyle(HoverButton()).keyboardShortcut("l", modifiers: [.command, .shift]).help(
                l("Lock dashboards", "Bloquear painéis"))
            if model.pausedUntil != nil {
                Button(l("Resume", "Retomar"), systemImage: "play.fill") { model.pause(nil) }
                    .buttonStyle(.plain).padding(.horizontal, 8).frame(height: 34).background(
                        Color.control, in: RoundedRectangle(cornerRadius: 9))
            } else {
                Menu {
                    Button(l("Incognito until resumed", "Incógnito até retomar")) { model.pause(.distantFuture) }
                    ForEach([5, 15, 30, 60], id: \.self) { n in
                        Button("\(n) min") { model.pause(Date().addingTimeInterval(Double(n) * 60)) }
                    }
                    Button(l("Until date and time…", "Até data e hora…")) {
                        resumeAt =
                            Calendar.current.dateInterval(of: .minute, for: Date.now.addingTimeInterval(1200))?
                            .start ?? Date.now.addingTimeInterval(1200)
                        precisePause = true
                    }
                    Button(l("Until tomorrow", "Até amanhã")) {
                        model.pause(Calendar.current.dateInterval(of: .day, for: Date())?.end)
                    }
                    Button(l("Indefinitely", "Indefinidamente")) { model.pause(.distantFuture) }
                } label: {
                    Label(l("Pause", "Pausar"), systemImage: "pause.fill").frame(height: 34).padding(
                        .horizontal, 11
                    )
                    .background(Color.control, in: RoundedRectangle(cornerRadius: 9))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power").frame(width: 27, height: 32).foregroundStyle(Color.quiet)
            }.buttonStyle(HoverButton()).keyboardShortcut("q").help(l("Quit Chrona", "Sair do Chrona"))
                .accessibilityLabel(l("Quit Chrona", "Sair do Chrona"))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            statusBar
            if precisePause {
                customPause
            } else {
                MenuModes(hub: model.hub, model: model)
                if !protect {
                    if showTotal || showFocus || showActive || (showChart && !bins.isEmpty) { summary }
                    if showClock { FocusControls(model: model, clock: model.clock, compact: true) }
                    if rows > 0 && !model.today.apps.isEmpty { appList }
                    if model.professional && (showWork || model.workTimer != nil) {
                        HStack {
                            Button {
                                open(.tasks)
                            } label: {
                                HStack {
                                    Label(model.workTimer?.title ?? Page.tasks.title, systemImage: "timer")
                                        .lineLimit(
                                            1)
                                    Spacer()
                                    if let entry = model.workTimer {
                                        Text(entry.start, style: .timer).monospacedDigit()
                                    }
                                    Image(systemName: "chevron.right")
                                }.contentShape(Rectangle())
                            }.buttonStyle(HoverButton()).accessibilityHint(l("Open tasks", "Abrir tarefas"))
                            Button {
                                if model.workTimer == nil {
                                    model.beginWork("", project: model.selectedProject, manual: true)
                                } else {
                                    model.saveTimer(manual: true)
                                }
                            } label: {
                                Image(systemName: model.workTimer == nil ? "play.circle.fill" : "stop.circle.fill")
                                    .font(.title2).foregroundStyle(model.workTimer == nil ? Color.sea : Color.rose)
                            }.buttonStyle(.plain).disabled(model.workTimer == nil && !model.canRegister)
                                .accessibilityLabel(
                                    model.workTimer == nil
                                        ? l("Start task timer", "Iniciar cronômetro da tarefa")
                                        : l("Stop task timer", "Parar cronômetro da tarefa"))
                        }
                    }
                    if showProjects && model.professional && !model.projects.isEmpty {
                        ActiveProjectPicker(model: model, clock: model.clock)
                    }
                    if !pins.isEmpty { shortcuts }
                }
                if !updates.availableVersion.isEmpty {
                    Link(
                        l("Download ", "Baixar ") + updates.availableVersion,
                        destination: URL(string: "https://github.com/thiagomiranda3/Chrona/releases/latest")!)
                }
                if !model.needsAuth && !model.errorMessage.isEmpty {
                    Text(model.errorMessage).foregroundStyle(.red).font(.caption)
                }
                Divider()
                actions
            }
        }.padding(16).frame(width: 366).foregroundStyle(Color.ink)
            .background(Color.page.ignoresSafeArea())
            .preferredColorScheme(appearance == "auto" ? nil : appearance == "dark" ? .dark : .light)
            .environment(\.locale, language == "auto" ? Locale.current : Locale(identifier: language))
            .onAppear {
                model.menuOpen = true
                model.sample()
                model.refreshToday()
            }
            .onDisappear {
                model.menuOpen = false
                precisePause = false
            }
            #if DEBUG
                .onAppear {
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_PAUSE"] == "1" {
                        precisePause = true
                    }
                }
            #endif

    }
}
