import AppIntents
import ChronaCore
import LocalAuthentication
import SwiftUI
import UserNotifications

@MainActor final class FocusClock: ObservableObject {
    @Published var until: Date?
    @Published var resting = false
    @Published var completed = 0
    @Published var held: Double?
    @Published private(set) var project = ""
    var activeProject: String? {
        guard until != nil, !resting, !project.isEmpty, let monitor, monitor.professional,
            monitor.projects.contains(where: { $0.id == project })
        else { return nil }
        return project
    }
    func link(_ value: String, in monitor: Monitor) {
        guard monitor.professional && !monitor.hub.locked,
            value.isEmpty || monitor.projects.contains(where: { $0.id == value })
        else { return }
        project = value
        if until != nil && !resting { monitor.sample() }
    }
    private var transfer: NSUserActivity?
    func stopSharing() {
        transfer?.invalidate()
        transfer = nil
    }
    private var alarm: Task<Void, Never>?
    weak var monitor: Monitor?
    var running: Bool { until != nil || held != nil }
    func stop(resample: Bool = true) {
        let linked = activeProject != nil
        transfer?.invalidate()
        transfer = nil
        alarm?.cancel()
        alarm = nil
        until = nil
        held = nil
        resting = false
        project = ""
        if resample && linked { monitor?.sample() }
    }
    func start(_ monitor: Monitor, seconds: Double, rest: Bool = false, project chosen: String = "") {
        let previouslyLinked = activeProject != nil
        stop(resample: false)
        defer { if previouslyLinked || activeProject != nil { monitor.sample() } }
        guard monitor.enabled, !monitor.hub.locked, monitor.pausedUntil == nil, !monitor.outsideSchedule,
            seconds > 0, seconds <= 14400
        else { return }
        self.monitor = monitor
        if !rest && monitor.professional && monitor.projects.contains(where: { $0.id == chosen }) {
            project = chosen
        }
        resting = rest
        until = Date().addingTimeInterval(seconds)
        if !monitor.preview, monitor.defaults.bool(forKey: "handoffClock"), let until {
            let activity = NSUserActivity(activityType: TimerHandoff.activity)
            activity.title = "Chrona"
            activity.userInfo = ["mode": monitor.mode.rawValue, "end": until, "rest": rest]
            activity.isEligibleForHandoff = true
            activity.isEligibleForSearch = false
            transfer = activity
            activity.becomeCurrent()
        }
        alarm = Task { [weak self, weak monitor] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, let monitor, monitor.enabled, !Task.isCancelled else { return }
            let wasRest = resting
            if !wasRest { completed += 1 }
            stop()
            if !wasRest && monitor.defaults.bool(forKey: "autoBreak") {
                start(
                    monitor,
                    seconds: Double(max(1, monitor.defaults.object(forKey: "restLength") as? Int ?? 5)) * 60,
                    rest: true)
            }
            if monitor.canNotify, !monitor.preview {
                let note = UNMutableNotificationContent()
                note.title = "Chrona · " + monitor.mode.title
                note.body =
                    wasRest
                    ? l("Break complete", "Pausa concluída")
                    : l("Focus complete. Take a break.", "Foco concluído. Faça uma pausa.")
                try? await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(
                        identifier: "timer" + monitor.mode.namespace, content: note, trigger: nil))
            }
        }
    }
    func toggle(resample: Bool = true) {
        if let until {
            let linked = activeProject != nil
            transfer?.invalidate()
            transfer = nil
            held = max(1, until.timeIntervalSinceNow)
            alarm?.cancel()
            alarm = nil
            self.until = nil
            if resample && linked { monitor?.sample() }
        } else if let held, let monitor {
            start(monitor, seconds: held, rest: resting, project: project)
        }
    }
}

struct ActiveProjectPicker: View {
    @ObservedObject var model: Monitor
    @ObservedObject var clock: FocusClock
    var body: some View {
        if let project = clock.activeProject {
            Label(l("Focus", "Foco") + " · " + project, systemImage: "scope").lineLimit(1)
                .foregroundStyle(Color.lilac)
                .help(l("Change this project in the focus timer.", "Altere o projeto no temporizador de foco."))
        } else {
            Picker(l("Project", "Projeto"), selection: $model.selectedProject) {
                Text(l("Automatic", "Automático")).tag("")
                ForEach(model.projects) { Text($0.id).tag($0.id) }
            }.onChange(of: model.selectedProject) { model.sample() }
        }
    }
}

struct FocusControls: View {
    @ObservedObject var model: Monitor
    @ObservedObject var clock: FocusClock
    @AppStorage("roundLength") var minutes = 25
    @AppStorage("restLength") var rest = 5
    @AppStorage("handoffClock") var handoff = false
    @AppStorage("autoBreak") var autoBreak = false
    var compact = false
    @ViewBuilder var controls: some View {
        HStack(spacing: 12) {
            if clock.running {
                Label(
                    clock.resting ? l("Break", "Pausa") : l("Focus", "Foco"),
                    systemImage: clock.resting ? "cup.and.saucer" : "scope")
                if let end = clock.until {
                    Text(end, style: .timer).monospacedDigit().frame(width: 75)
                } else {
                    Text((clock.held ?? 0).elapsed).monospacedDigit()
                }
                Spacer()
                Button {
                    clock.toggle()
                } label: {
                    Image(systemName: clock.held == nil ? "pause.fill" : "play.fill")
                }.accessibilityLabel(l("Pause or resume timer", "Pausar ou retomar cronômetro"))
                Button {
                    clock.stop()
                } label: {
                    Image(systemName: "stop.fill")
                }.accessibilityLabel(l("Stop timer", "Parar cronômetro"))
            } else {
                Button {
                    clock.start(model, seconds: Double(minutes) * 60, project: clock.project)
                } label: {
                    Label(l("Focus", "Foco") + " · \(minutes) min", systemImage: "play.fill")
                }
                Button {
                    clock.start(model, seconds: Double(rest) * 60, rest: true)
                } label: {
                    Label(l("Break", "Pausa") + " · \(rest) min", systemImage: "cup.and.saucer")
                }
            }
            if !compact {
                Spacer()
                Text("\(clock.completed) " + l("completed since launch", "concluídos nesta execução"))
                    .foregroundStyle(Color.quiet)
            }
        }
    }
    @ViewBuilder private var projectPicker: some View {
        if model.professional && !model.projects.isEmpty && !clock.resting {
            Picker(
                l("Focus project", "Projeto do foco"),
                selection: Binding(get: { clock.project }, set: { clock.link($0, in: model) })
            ) {
                Text(l("Keep current rules", "Manter regras atuais")).tag("")
                ForEach(model.projects) { Text($0.id).tag($0.id) }
            }.frame(maxWidth: compact ? .infinity : 390)
            if !compact {
                hint(
                    l(
                        "Only foreground activity during the focus round receives this project. Task timers stay independent.",
                        "Só a atividade em primeiro plano durante o foco recebe o projeto. Cronômetros de tarefas continuam independentes."
                    ))
            }
        }
    }
    var body: some View {
        if compact {
            projectPicker
            controls.disabled(model.pausedUntil != nil || model.outsideSchedule)
        } else {
            panel(l("Focus timer", "Temporizador de foco")) {
                controls.disabled(model.pausedUntil != nil || model.outsideSchedule)
                projectPicker
                HStack {
                    Stepper(l("Focus", "Foco") + " · \(minutes) min", value: $minutes, in: 1...180)
                    Spacer()
                    Stepper(l("Break", "Pausa") + " · \(rest) min", value: $rest, in: 1...60)
                    Spacer()
                    Toggle(l("Auto break", "Pausa automática"), isOn: $autoBreak)
                }
                Toggle(
                    l("Offer the timer via Apple Handoff", "Oferecer temporizador via Apple Handoff"),
                    isOn: $handoff
                )
                .disabled(clock.running || model.preview)
                hint(
                    l(
                        "Requires matching signed apps. Shares mode, phase and end time only. Stop the original timer after continuing on another device.",
                        "Exige apps com assinatura compatível. Compartilha só modo, fase e término. Pare o temporizador original depois de continuar em outro aparelho."
                    ))
                hint(
                    l(
                        "This timer never adds time to your app history. It pauses when tracking stops.",
                        "O temporizador não soma tempo ao histórico. Ele pausa quando a coleta é interrompida."))
            }
        }
    }
}

struct FloatingSession: View {
    @ObservedObject var model: Monitor
    @AppStorage("floatStyle") private var style = 0
    @AppStorage("floatMetric") private var metric = 0
    @AppStorage("floatLabel") private var label = true
    @AppStorage("protect") private var protect = false

    static func size(_ style: Int) -> CGSize {
        switch style {
        case 1: CGSize(width: 375, height: 50)
        case 2: CGSize(width: 240, height: 78)
        default: CGSize(width: 285, height: 50)
        }
    }
    private var caption: String {
        if protect { return model.mode.title }
        if label { return model.status }
        switch metric {
        case 1: return l("Today", "Hoje")
        case 2: return l("Focus", "Foco")
        case 3: return l("Task", "Tarefa")
        default: return l("Session", "Sessão")
        }
    }
    private var indicator: some View {
        HStack {
            Image(systemName: model.mode.symbol).foregroundStyle(model.mode.color)
            Text(caption).lineLimit(1).truncationMode(.middle)
        }
    }
    private var close: some View {
        Button {
            model.floating?.close()
            model.floating = nil
        } label: {
            Image(systemName: "xmark.circle.fill")
        }
        .buttonStyle(.plain).accessibilityLabel(l("Close", "Fechar"))
    }

    @ViewBuilder private var time: some View {
        if !protect {
            switch metric {
            case 1:
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    Text(model.today.liveTotal(at: tick.date, active: model.active).elapsed)
                }
            case 2:
                Text(model.today.focusSeconds.elapsed)
            case 3:
                if model.professional, let task = model.workTimer {
                    Text(task.start, style: .timer)
                } else {
                    Text("—")
                }
            default:
                if let active = model.active { Text(active.start, style: .timer) } else { Text("—") }
            }
        }
    }
    var body: some View {
        let size = Self.size(style)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                indicator
                Spacer()
                if style != 2 { time.monospacedDigit().fixedSize() }
                close
            }
            if style == 2 {
                time.font(.title2.bold()).monospacedDigit().foregroundStyle(model.mode.color)
            }
        }.padding(.horizontal, 14).frame(width: size.width, height: size.height).background(.regularMaterial)
    }
}
extension Monitor {
    func resizeFloating(_ style: Int) {
        guard let window = floating else { return }
        let size = FloatingSession.size(style)
        let old = window.frame
        let target = NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height)
        let frame = window.constrainFrameRect(target, to: window.screen)
        window.setFrame(frame, display: true)
    }
    func float() {
        guard enabled, !hub.locked else { return }
        if floating == nil {
            let size = FloatingSession.size(defaults.integer(forKey: "floatStyle"))
            let window = NSPanel(
                contentRect: NSRect(origin: .zero, size: size), styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered, defer: false)
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = false
            window.contentView = NSHostingView(rootView: FloatingSession(model: self).defaultAppStorage(defaults))
            window.center()
            floating = window
        }
        refreshToday()
        floating?.orderFrontRegardless()
    }
}

struct FocusLabelIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Chrona Focus label"
    @Parameter(title: "Focus label (leave empty to clear)") var label: String?
    @Parameter(title: "Professional", default: false) var work: Bool
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        guard let m = ModeHub.shared.monitors[work ? .professional : .personal],
            m.defaults.bool(forKey: "focusLabels"), !m.preview, !m.hub.locked
        else { return .result(value: false) }
        m.defaults.set(String((label ?? "").prefix(60)), forKey: "focusLabel")
        m.sample()
        return .result(value: true)
    }
}
struct UsageIntent: AppIntent {
    static let title: LocalizedStringResource = "Today's time in Chrona"
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let hub = ModeHub.shared
        guard let m = hub.current, !m.preview, !hub.locked, m.defaults.bool(forKey: "shortcutTotals") else {
            return .result(
                value: l("Enable shortcut totals in Chrona Privacy.", "Ative totais nos Atalhos em Privacidade."))
        }
        let generation = hub.generation
        if m.needsAuth {
            guard
                try await LAContext().evaluatePolicy(
                    .deviceOwnerAuthentication, localizedReason: l("Read today’s total", "Ler o total de hoje"))
            else { throw HistoryError.disabled }
        }
        let db = m.store
        let now = Date()
        let interval = DateInterval(start: Calendar.current.startOfDay(for: now), end: now)
        let total = try await Task.detached { try db.comparison(in: interval).total }.value
        guard m.enabled, hub.generation == generation, !hub.locked, m.defaults.bool(forKey: "shortcutTotals")
        else { throw HistoryError.disabled }
        m.logUse(.shortcuts)
        return .result(value: m.mode.title + " · " + total.elapsed)
    }
}
