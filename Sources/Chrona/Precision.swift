import ChronaCore
import CoreAudio
import GameController
import SwiftUI

// Read only the running flags of the foreground process. Never create a stream or tap.
enum ForegroundAudio {
    static func signal(_ process: pid_t) -> Presence? {
        guard #available(macOS 14.2, *) else { return nil }
        var pid = process
        var object = AudioObjectID(kAudioObjectUnknown)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout.size(ofValue: object))
        guard
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size,
                &object) == noErr, object != kAudioObjectUnknown
        else { return nil }
        func running(_ selector: AudioObjectPropertySelector) -> Bool {
            address.mSelector = selector
            var value: UInt32 = 0
            size = 4
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr && value == 1
        }
        return Presence.signal(
            input: running(kAudioProcessPropertyIsRunningInput),
            output: running(kAudioProcessPropertyIsRunningOutput))
    }
}

/// Only the Personal monitor can enable background controller events.
/// Poll timestamps at the existing idle cadence. No discovery or event handlers.
@MainActor
struct GamepadMonitor {
    private var activity = GamepadActivity()

    mutating func stop() {
        guard activity.foreground != nil else { return }
        GCController.shouldMonitorBackgroundEvents = false
        activity = GamepadActivity()
    }

    mutating func sample(_ game: String?, at now: Date, idle: Double) -> Double {
        guard let game else {
            stop()
            return idle
        }
        if activity.foreground == nil { GCController.shouldMonitorBackgroundEvents = true }
        return activity.sample(game, at: now, idle: idle, changeAge: Self.latestChange())
    }

    private static func latestChange() -> Double? {
        var age: Double?
        func check(_ input: any GCPressedStateInput) {
            guard input.lastPressedStateTimestamp > 0 else { return }
            let seconds = input.lastPressedStateLatency
            if seconds.isFinite, seconds >= 0 { age = min(seconds, age ?? .infinity) }
        }
        for controller in GCController.controllers() {
            for button in controller.input.buttons { check(button.pressedInput) }
            for pad in controller.input.dpads {
                check(pad.up)
                check(pad.down)
                check(pad.left)
                check(pad.right)
            }
        }
        return age
    }
}

struct PrecisionSettings: View {
    @ObservedObject var model: Monitor
    @AppStorage("detectMedia") private var media = false
    @AppStorage("gamepadActivity") private var gamepad = false
    @AppStorage("reading") private var reading = false
    var body: some View {
        Section(l("Passive activity", "Atividade passiva")) {
            Toggle(l("Recognize playback and calls", "Reconhecer reprodução e chamadas"), isOn: $media).onChange(
                of: media
            ) { model.sample() }
            Text(
                l(
                    "macOS 14.2+. Audio output suggests playback, simultaneous input suggests a call. Only the front process counts. Silent video and separate helper processes may be missed. No audio is recorded.",
                    "macOS 14.2+. Saída de áudio sugere reprodução e entrada simultânea indica possível chamada. Só vale o processo em foco. Vídeos mudos e processos auxiliares podem passar despercebidos. Nenhum áudio é gravado."
                )
            ).font(.caption)
            if !model.professional {
                Toggle(
                    l("Count controller activity in games", "Contar atividade do controle em jogos"),
                    isOn: $gamepad
                ).onChange(of: gamepad) { model.sample() }
                Text(
                    l(
                        "While an app in Games is in front, Chrona checks when a controller button or direction last changed. This resets the idle timer. No button values are saved. Requires a controller recognized by macOS.",
                        "Com um app de Jogos em primeiro plano, o Chrona verifica quando um botão ou direção do controle mudou pela última vez. Isso reinicia o tempo de inatividade. O Chrona não grava quais botões você apertou. Requer um controle reconhecido pelo macOS."
                    )
                ).font(.caption)
            }
            Toggle(l("Allow 12 minutes for reading", "Permitir 12 minutos para leitura"), isOn: $reading).onChange(
                of: reading
            ) { model.sample() }
            Text(
                l(
                    "Extends shorter timeouts in Books, Preview, Acrobat Reader and Skim. A longer absence still cuts back to the last input.",
                    "Amplia limites menores em Livros, Pré-Visualização, Acrobat Reader e Skim. Ausências mais longas ainda recuam até a última interação."
                )
            ).font(.caption)
        }
    }
}

struct Workspaces: View {
    @ObservedObject var model: Monitor
    @State private var folders: [String: String]
    init(model: Monitor) {
        self.model = model
        _folders = State(
            initialValue: model.defaults.dictionary(forKey: "workspaceFolders") as? [String: String] ?? [:])
    }
    func set(_ key: String, _ path: String?) {
        folders[key] = path
        if !model.preview { model.defaults.set(folders, forKey: "workspaceFolders") }
        model.invalidateContext()
        model.sample()
    }
    var body: some View {
        Section(l("Workspace folders", "Pastas de trabalho")) {
            Text(
                l(
                    "Create projects first. The closest enclosing folder of the IDE document takes priority over the title. Folder rules stay on this Mac.",
                    "Crie projetos primeiro. A pasta mais específica do documento da IDE tem prioridade sobre o título. As regras ficam neste Mac."
                )
            ).font(.caption)
            ForEach(model.projects) { project in
                HStack {
                    Text(project.id)
                    Spacer()
                    Button(
                        folders[project.id].map { URL(fileURLWithPath: $0).lastPathComponent }
                            ?? l("Choose…", "Escolher…")
                    ) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let url = panel.url {
                            set(project.id, url.standardizedFileURL.path)
                        }
                    }
                    if folders[project.id] != nil { Button(l("Remove", "Remover")) { set(project.id, nil) } }
                }
            }
        }
    }
}
extension ReviewReason {
    var label: String {
        switch self {
        case .clock: l("Clock changed", "Relógio alterado")
        case .interrupted: l("Interrupted", "Interrompida")
        case .longSession: l("2 hours or more", "2 horas ou mais")
        case .veryShort: l("Under 2 seconds", "Menos de 2 segundos")
        case .meeting: l("Possible call", "Possível chamada")
        case .playback: l("Audio playback", "Reprodução de áudio")
        }
    }
}

extension ReviewReason {
    var symbol: String {
        switch self {
        case .clock: "clock.arrow.circlepath"
        case .interrupted: "pause.circle"
        case .longSession: "hourglass"
        case .veryShort: "bolt"
        case .meeting: "phone"
        case .playback: "speaker.wave.2"
        }
    }
    var tint: Color {
        switch self {
        case .clock, .interrupted: .apricot
        case .longSession, .veryShort: .lilac
        case .meeting, .playback: .sky
        }
    }
    var explanation: String {
        switch self {
        case .clock:
            l(
                "The system clock moved backwards. Check both timestamps.",
                "O relógio do Mac recuou. Confira os horários de início e fim.")
        case .interrupted:
            l(
                "Tracking ended at the last saved checkpoint. The last moments may be missing.",
                "O registro terminou no último salvamento. Os instantes finais podem estar ausentes.")
        case .longSession:
            l(
                "The app stayed in front for two hours or more. Check for an unrecorded break.",
                "O app ficou em foco por duas horas ou mais. Veja se houve uma pausa sem registro.")
        case .veryShort:
            l("This may have been a brief switch between apps.", "Pode ter sido uma troca rápida de aplicativo.")
        case .meeting:
            l(
                "The foreground app used audio input and output together. This may have been a call.",
                "O app em foco usou entrada e saída de áudio ao mesmo tempo. Pode ter sido uma chamada.")
        case .playback:
            l(
                "Audio output kept tracking active. Check whether you were still watching or listening.",
                "A saída de áudio manteve o registro ativo. Confira se você ainda estava assistindo ou ouvindo.")
        }
    }
}

struct Review: View {
    @ObservedObject var model: Monitor
    @State private var rows: [ReviewItem] = []
    @State private var appIDs: [String] = []
    @State private var selected: ReviewItem?
    @State private var filters = Filters()
    @State private var limit = 30
    @State private var loaded = false
    @State private var refresh = 0
    @State private var saving = false
    @State private var failure = ""
    @State private var list = ReviewList([], reviewed: false, reason: nil, app: nil, longestFirst: false)
    private struct Filters: Equatable {
        var reviewed = false
        var reason: ReviewReason?
        var app: String?
        var longest = false
    }
    private struct Request: Equatable {
        let revision: Int
        let refresh: Int
        let active: String?
    }
    private var request: Request { Request(revision: model.revision, refresh: refresh, active: model.active?.id) }
    private func applyFilters() {
        list = ReviewList(
            rows, reviewed: filters.reviewed, reason: filters.reason, app: filters.app,
            longestFirst: filters.longest)
    }
    private func load(_ key: Request) async {
        let db = model.store
        let now = Date()
        let range = DateInterval(start: Calendar.current.date(byAdding: .day, value: -30, to: now)!, end: now)
        let work = Task.detached(priority: .utility) { try db.review(in: range, excluding: key.active) }
        do {
            let items = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, request == key else { return }
            rows = items
            appIDs = Set(rows.map { $0.session.app }).sorted {
                (model.apps[$0]?.name ?? $0).localizedStandardCompare(model.apps[$1]?.name ?? $1)
                    == .orderedAscending
            }
            if let app = filters.app, !appIDs.contains(app) { filters.app = nil }
            applyFilters()
            loaded = true
            failure = ""
        } catch is CancellationError {} catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }
    private func mark(_ item: ReviewItem) {
        guard !saving else { return }
        saving = true
        let db = model.store
        Task {
            defer { saving = false }
            do {
                try await Task.detached(priority: .userInitiated) { try db.setReviewed(!item.reviewed, for: item) }
                    .value
                if let index = rows.firstIndex(where: { $0.id == item.id && $0.session == item.session }) {
                    rows[index] = item.toggled()
                    applyFilters()
                }
            } catch {
                model.errorMessage = error.localizedDescription
                refresh += 1
            }
        }
    }
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(l("Last 30 days", "Últimos 30 dias")).font(.headline)
                Spacer()
                Text(
                    String(list.completed) + l(" of ", " de ") + String(list.total) + l(" reviewed", " revisadas")
                ).foregroundStyle(Color.sea).monospacedDigit()
            }
            if list.total > 0 {
                ProgressView(value: Double(list.completed), total: Double(list.total)).tint(Color.sea)
                    .accessibilityLabel(l("Reviewed", "Revisadas"))
            }
            Text(
                l(
                    "Open a session to inspect or edit it. Marking it reviewed keeps every second in your reports.",
                    "Abra uma sessão para conferir ou editar. Marcar como revisada preserva todo o tempo nos relatórios."
                )
            ).font(.callout).foregroundStyle(Color.quiet)
        }.padding(.vertical, 5)
    }
    private var controls: some View {
        VStack(spacing: 12) {
            Picker(l("Status", "Estado"), selection: $filters.reviewed) {
                Text(l("Pending", "Pendentes") + " (\(list.total-list.completed))").tag(false)
                Text(l("Reviewed", "Revisadas") + " (\(list.completed))").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            HStack(spacing: 12) {
                Picker(l("App", "App"), selection: $filters.app) {
                    Text(l("All apps", "Todos os apps")).tag(nil as String?)
                    ForEach(appIDs, id: \.self) { id in Text(model.apps[id]?.name ?? id).tag(Optional(id)) }
                }
                Picker(l("Reason", "Motivo"), selection: $filters.reason) {
                    Text(l("All reasons", "Todos os motivos")).tag(nil as ReviewReason?)
                    ForEach(ReviewReason.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                }
                Picker(l("Order", "Ordem"), selection: $filters.longest) {
                    Text(l("Most recent", "Mais recentes")).tag(false)
                    Text(l("Longest first", "Mais longas")).tag(true)
                }
            }.pickerStyle(.menu).labelsHidden().lineLimit(1)
        }.padding(.vertical, 4)
    }
    private func row(_ item: ReviewItem) -> some View {
        let s = item.session
        let action = item.reviewed ? l("Reopen", "Reabrir") : l("Mark reviewed", "Marcar como revisada")
        let title = model.apps[s.app]?.name ?? s.app
        let date = s.start.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated).hour().minute().second())
        return HStack(spacing: 14) {
            Button {
                selected = item
            } label: {
                HStack(spacing: 10) {
                    AppGlyph(id: s.app, model: model, size: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).fontWeight(.medium).lineLimit(1)
                        Text(date).font(.caption).foregroundStyle(Color.quiet).monospacedDigit()
                    }
                    Spacer()
                    Label(item.reason.label, systemImage: item.reason.symbol)
                        .font(.callout).lineLimit(1).foregroundStyle(item.reason.tint)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(item.reason.tint.opacity(0.10), in: Capsule())
                    Text(s.seconds < 1 ? s.seconds.preciseElapsed : s.seconds.elapsed)
                        .monospacedDigit().frame(width: 80, alignment: .trailing)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.faint)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.reason.explanation)
            Button {
                mark(item)
            } label: {
                Image(systemName: item.reviewed ? "arrow.uturn.backward.circle" : "checkmark.circle").font(.title3)
                    .foregroundStyle(Color.sea).frame(width: 30, height: 30).contentShape(Rectangle())
            }.buttonStyle(HoverButton()).disabled(saving).help(action).accessibilityLabel(
                action + " · " + title + " · " + date)
        }.padding(.vertical, 3)
    }
    private var empty: some View {
        VStack(spacing: 8) {
            if filters.app != nil || filters.reason != nil {
                Text(l("No sessions match these filters", "Nenhuma sessão corresponde aos filtros"))
                Button(l("Clear filters", "Limpar filtros")) {
                    filters.app = nil
                    filters.reason = nil
                }
            } else {
                Image(systemName: filters.reviewed ? "tray" : "checkmark.circle").font(.title2).foregroundStyle(
                    Color.sea)
                Text(
                    filters.reviewed
                        ? l("No sessions reviewed yet", "Nenhuma sessão revisada ainda")
                        : l("No pending sessions", "Nenhuma sessão pendente")
                ).font(.headline)
            }
        }.frame(maxWidth: .infinity).padding(.vertical, 18)
    }
    var body: some View {
        Section {
            if !failure.isEmpty {
                Text(failure)
                Button(l("Try again", "Tentar novamente")) { refresh += 1 }
            } else if !loaded {
                ProgressView().controlSize(.small)
            } else {
                header
                if list.total > 0 { controls }
                if list.visible.isEmpty { empty }
                ForEach(list.visible.prefix(limit)) { row($0) }
                if list.visible.count > limit { Button(l("Show more", "Ver mais")) { limit += 30 } }
            }
        }
        .task(id: request) { await load(request) }
        .onChange(of: filters) {
            limit = 30
            applyFilters()
        }
        .sheet(item: $selected) { item in
            SessionEditor(model: model, session: item.session, reviewReason: item.reason)
        }
    }
}
