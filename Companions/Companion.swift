import SwiftUI
import UniformTypeIdentifiers
@preconcurrency import WatchConnectivity

func label(_ en: String, _ pt: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("pt") == true ? pt : en
}
func duration(_ n: Int) -> String { "\(n/3600)h \(n/60%60)m" }

@MainActor final class Pair: NSObject, ObservableObject, WCSessionDelegate {
    @Published var selected = "personal"
    @Published var snapshots = [String: Portable]()
    @Published var end: Date?
    @Published var resting = false
    @Published var feedback = ""
    fileprivate var updated = Date.distantPast
    private var watchEnabled: Bool { UserDefaults.standard.bool(forKey: "share") }
    override init() {
        super.init()
        let prefs = UserDefaults.standard
        for key in ["personal", "professional"] {
            if let data = prefs.data(forKey: key) { snapshots[key] = try? Portable.read(data) }
        }
        selected = prefs.string(forKey: "selected") ?? "personal"
        updated = prefs.object(forKey: "updated") as? Date ?? .distantPast
        end = prefs.object(forKey: "end") as? Date
        resting = prefs.bool(forKey: "rest")
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }
    func ingest(_ data: Data) throws {
        let report = try Portable.read(data)
        snapshots[report.mode] = report
        selected = report.mode
        UserDefaults.standard.set(data, forKey: report.mode)
        UserDefaults.standard.set(report.mode, forKey: "selected")
    }
    func clear(_ key: String) {
        snapshots[key] = nil
        UserDefaults.standard.removeObject(forKey: key)
    }
    func run(_ minutes: Int) {
        end = minutes == 0 ? nil : Date().addingTimeInterval(Double(minutes) * 60)
        resting = minutes == 5
        updated = Date()
        persist()
        send()
    }
    func persist() {
        let prefs = UserDefaults.standard
        prefs.set(updated, forKey: "updated")
        prefs.set(end, forKey: "end")
        prefs.set(resting, forKey: "rest")
    }
    func send() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        var fields: [String: Any] = ["updated": updated, "end": end ?? Date.distantPast, "rest": resting]
        #if os(iOS)
            guard WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
            if watchEnabled, let report = snapshots[selected] {
                fields["report"] = try? JSONEncoder().encode(report)
            }
            fields["clear"] = true
        #endif
        do { try WCSession.default.updateApplicationContext(fields) } catch {
            feedback = error.localizedDescription
        }
    }
    nonisolated func session(
        _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?
    ) {
        if state == .activated {
            self.session(session, didReceiveApplicationContext: session.receivedApplicationContext)
        }
    }
    #if os(iOS)
        nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
        nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let report = context["report"] as? Data
        let clearFirst = context["clear"] as? Bool
        let edit = context["updated"] as? Date
        let finish = context["end"] as? Date
        let rest = context["rest"] as? Bool
        Task { @MainActor in
            #if os(watchOS)
                if clearFirst == true {
                    self.clear("personal")
                    self.clear("professional")
                    if let report { try? self.ingest(report) }
                }
            #endif
            if let edit, edit > self.updated, let finish, let rest {
                self.end = finish > Date() ? finish : nil
                self.updated = edit
                self.resting = rest
                self.persist()
            }
            #if os(iOS)
                self.send()
            #endif
        }
    }
}

@main struct Companion: App {
    @StateObject var pair = Pair()
    @AppStorage("handoff") var handoff = false
    @AppStorage("share") var share = false
    @State var importing = false
    @State var expanded = false
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                List {
                    #if os(iOS)
                        Section {
                            Picker(label("History", "Histórico"), selection: $pair.selected) {
                                Text("Personal").tag("personal")
                                Text("Professional").tag("professional")
                            }.pickerStyle(.segmented).onChange(of: pair.selected) {
                                UserDefaults.standard.set(pair.selected, forKey: "selected")
                                pair.send()
                            }
                            Button(
                                label("Import Mac summary", "Importar resumo do Mac"),
                                systemImage: "square.and.arrow.down"
                            ) { importing = true }
                            Toggle(
                                label("Offer timer via Handoff", "Oferecer temporizador via Handoff"),
                                isOn: $handoff)
                            Toggle(
                                label(
                                    "Share selected summary with Watch",
                                    "Compartilhar resumo selecionado com Watch"), isOn: $share
                            ).onChange(of: share) { pair.send() }
                        } footer: {
                            Text(
                                label(
                                    "Use Reports on your Mac to save a summary. A new import replaces the snapshot in that mode.",
                                    "Salve um resumo em Relatórios no Mac. Uma importação substitui o resumo do mesmo modo."
                                ))
                        }
                    #endif
                    if let snapshot = pair.snapshots[pair.selected] {
                        Section(pair.selected.capitalized) {
                            Text(duration(snapshot.total)).font(.title.bold()).foregroundStyle(.teal)
                            LabeledContent(label("Focus", "Foco"), value: duration(snapshot.focus))
                            LabeledContent(label("Switches", "Trocas"), value: String(snapshot.switches))
                            Text(snapshot.generated.formatted()).font(.caption)
                            Button(label("Days", "Dias")) { expanded.toggle() }
                            if expanded {
                                ForEach(snapshot.days.reversed()) { day in
                                    LabeledContent(day.id, value: duration(day.seconds)).font(.caption)
                                }
                            }
                            Button(label("Remove summary", "Apagar resumo"), role: .destructive) {
                                pair.clear(pair.selected)
                                pair.send()
                            }
                        }
                    }
                    Section(label("Phone & Watch timer", "Temporizador do iPhone e Watch")) {
                        TimelineView(.periodic(from: Date(), by: 1)) { tick in
                            if let end = pair.end, end > tick.date {
                                Text(pair.resting ? label("Break", "Pausa") : label("Focus", "Foco"))
                                Text(end, style: .timer).font(.title.bold()).monospacedDigit()
                            }
                        }
                        Button(label("Focus · 25 min", "Foco · 25 min")) { pair.run(25) }
                        Button(label("Break · 5 min", "Pausa · 5 min")) { pair.run(5) }
                        Button(label("Stop", "Parar")) { pair.run(0) }
                    }
                    if !pair.feedback.isEmpty { Text(pair.feedback) }
                }.navigationTitle("Chrona")
                    #if os(iOS)
                        .userActivity(
                            TimerHandoff.activity, isActive: handoff && (pair.end ?? .distantPast) > Date()
                        ) { activity in
                            if let end = pair.end {
                                activity.title = "Chrona"
                                activity.userInfo = ["mode": pair.selected, "end": end, "rest": pair.resting]
                                activity.isEligibleForHandoff = true
                                activity.isEligibleForSearch = false
                            }
                        }
                        .onContinueUserActivity(TimerHandoff.activity) { activity in
                            guard handoff, let incoming = TimerHandoff(payload: activity.userInfo),
                                incoming.mode == pair.selected, (pair.end ?? .distantPast) <= Date()
                            else { return }
                            pair.updated = Date()
                            pair.end = incoming.until
                            pair.resting = incoming.rest
                            pair.persist()
                            pair.send()
                        }
                        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                            do {
                                let url = try result.get()
                                let scoped = url.startAccessingSecurityScopedResource()
                                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                                guard let length = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                                    length <= 2_000_000
                                else { throw CocoaError(.fileReadTooLarge) }
                                try pair.ingest(Data(contentsOf: url))
                                pair.feedback = ""
                                pair.send()
                            } catch { pair.feedback = error.localizedDescription }
                        }
                    #endif
            }
        }
    }
}
