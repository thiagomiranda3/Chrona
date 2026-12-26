import ChronaCore
import CoreAudio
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

struct PrecisionSettings: View {
    @ObservedObject var model: Monitor
    @AppStorage("detectMedia") private var media = false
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
    @State private var folders =
        UserDefaults.standard.dictionary(forKey: "workspaceFolders") as? [String: String] ?? [:]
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
        case .longSession: l("Over 2 hours", "2 horas ou mais")
        case .veryShort: l("Under 2 seconds", "Menos de 2 segundos")
        case .meeting: l("Possible call", "Possível chamada")
        case .playback: l("Audio playback", "Reprodução de áudio")
        }
    }
}
struct Review: View {
    @ObservedObject var model: Monitor
    @State private var rows: [Session] = []
    @State private var selected: Session?
    @State private var filter: ReviewReason?
    @State private var limit = 30
    var body: some View {
        Section(l("Review the last 30 days", "Revisar os últimos 30 dias")) {
            Text(
                l(
                    "These intervals may be correct. Select one to inspect it. No automatic corrections.",
                    "Os intervalos podem estar corretos. Selecione um para inspecionar. Nenhuma correção é automática."
                )
            ).font(.caption)
            Picker(l("Reason", "Motivo"), selection: $filter) {
                Text(l("All", "Todos")).tag(nil as ReviewReason?)
                ForEach(ReviewReason.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
            }
            let matching = rows.filter { filter == nil || ReviewReason.flag($0, active: nil) == filter }
            if matching.isEmpty { Text(l("Nothing to review", "Nada a revisar")).foregroundStyle(Color.quiet) }
            ForEach(matching.prefix(limit)) { s in
                Button {
                    selected = s
                } label: {
                    HStack {
                        AppBadge(id: s.app, model: model)
                        Spacer()
                        Text(ReviewReason.flag(s, active: nil)?.label ?? "")
                        Text(s.start.formatted(date: .abbreviated, time: .shortened))
                        Text(s.seconds.elapsed).monospacedDigit()
                        Image(systemName: "chevron.right")
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if matching.count > limit { Button(l("More", "Mais")) { limit += 30 } }
        }.task(id: model.revision) {
            let db = model.store
            let active = model.active?.id
            let range = DateInterval(
                start: Calendar.current.date(byAdding: .day, value: -30, to: Date())!, end: Date())
            do {
                let result = try await Task.detached(priority: .utility) {
                    try db.history(range).sessions.reversed().filter {
                        ReviewReason.flag($0, active: active) != nil
                    }
                }.value
                if !Task.isCancelled { rows = result }
            } catch { model.errorMessage = error.localizedDescription }
        }.sheet(item: $selected) { SessionEditor(model: model, session: $0) }
    }
}
