import ChronaCore
import EventKit
import SwiftUI

/// No EventKit instance is created until the user requests list access.
struct ReminderAgenda: View {
    @ObservedObject var model: Monitor
    let day: Date
    let propose: (IdealBlock) -> Void
    private struct ListName: Identifiable {
        let id, title: String
    }
    private struct Item: Identifiable, Sendable {
        let id: String
        let title: String
        let due: Date?
        let timed: Bool
    }
    @State private var expanded = false
    @State private var busy = false
    @State private var store: EKEventStore?
    @State private var lists = [ListName]()
    @State private var selected = Set<String>()
    @State private var reminders = [Item]()
    @State private var message = ""
    @State private var generation = UUID()
    @State private var token: Any?
    private var canRead: Bool {
        expanded && !model.preview && !model.professional && model.unlocked && model.enabled
            && !model.changingHistory
    }

    private func cancel() {
        if let token { store?.cancelFetchRequest(token) }
        token = nil
        generation = UUID()
        busy = false
        reminders = []
        message = ""
    }
    private func disconnect() {
        cancel()
        store = nil
        selected = []
        lists = []
    }
    private func choose() async {
        guard canRead else { return }
        cancel()
        busy = true
        let key = generation
        let source = EKEventStore()
        defer { if generation == key { busy = false } }
        do {
            let granted = try await source.requestFullAccessToReminders()
            guard canRead, generation == key else { return }
            guard granted else {
                message = l(
                    "Reminders access denied. Review Privacy & Security in System Settings.",
                    "Acesso negado. Revise Privacidade e Segurança nos Ajustes do Sistema.")
                return
            }
            model.logUse(.reminderLists)
            lists = source.calendars(for: .reminder).map { ListName(id: $0.calendarIdentifier, title: $0.title) }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            store = source
            if lists.isEmpty { message = l("No lists found.", "Nenhuma lista encontrada.") }
        } catch { if generation == key { message = error.localizedDescription } }
    }

    private func fetch() {
        guard canRead, let store, !selected.isEmpty else { return }
        cancel()
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
            disconnect()
            return
        }
        let targets = store.calendars(for: .reminder).filter { selected.contains($0.calendarIdentifier) }
        guard targets.count == selected.count else {
            disconnect()
            message = l("Choose your lists again.", "Escolha suas listas novamente.")
            return
        }
        let key = generation
        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: nil, calendars: targets)
        busy = true
        token = store.fetchReminders(matching: predicate) { result in
            let items = result?.map { row in
                Item(
                    id: row.calendarItemIdentifier, title: String((row.title ?? "").prefix(120)),
                    due: row.dueDateComponents?.date, timed: row.dueDateComponents?.hour != nil)
            }.sorted { a, b in (a.due ?? .distantFuture) < (b.due ?? .distantFuture) }
            Task { @MainActor in
                guard generation == key else { return }
                guard canRead, EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
                    disconnect()
                    return
                }
                busy = false
                token = nil
                if items != nil { model.logUse(.reminders) }
                reminders = items ?? []
                if items == nil {
                    message = l("Unable to load reminders.", "Falha ao ler os lembretes.")
                } else if reminders.isEmpty {
                    message = l("No open reminders.", "Nenhum lembrete pendente.")
                }
            }
        }
    }

    private func suggest(_ item: Item) {
        let date = item.due ?? day
        let cal = Calendar.current
        let minute = cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
        let start = item.timed ? min(1410, minute) : 540
        propose(
            IdealBlock(item.title, start: start, end: start + 30, weekdays: [cal.component(.weekday, from: date)]))
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(lists) { list in
                Toggle(
                    list.title,
                    isOn: Binding(
                        get: { selected.contains(list.id) },
                        set: { value in
                            cancel()
                            if value { selected.insert(list.id) } else { selected.remove(list.id) }
                        })
                ).lineLimit(1)
            }
            HStack {
                Button(l("Read selected lists", "Ler listas selecionadas")) { fetch() }
                    .disabled(busy || selected.isEmpty || model.preview)
                Button(l("Disconnect", "Desconectar")) { disconnect() }
            }
            if !reminders.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(reminders) { row in
                            HStack {
                                Text(row.title).lineLimit(1)
                                Spacer()
                                if let due = row.due {
                                    Text(row.timed ? displayDate(due) : studioDate(due)).foregroundStyle(
                                        Color.quiet)
                                }
                                Button(l("Plan weekly…", "Planejar semanalmente…")) { suggest(row) }
                            }
                        }
                    }
                }.frame(maxHeight: 188)
            }
        }
    }

    var body: some View {
        DisclosureGroup(l("Apple Reminders", "Lembretes da Apple"), isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
                hint(
                    l(
                        "Choose lists, then read pending items once. Review weekly blocks before saving. Closing this section clears the list. Chrona never changes Reminders.",
                        "Escolha as listas e leia as pendências uma vez. Revise os blocos semanais antes de salvar. Fechar esta seção limpa a lista. O Chrona não altera os Lembretes."
                    ))
                if !lists.isEmpty || store != nil {
                    choices
                } else {
                    Button(l("Choose lists…", "Escolher listas…")) { Task { await choose() } }
                        .disabled(busy || model.preview)
                }
                if busy { ProgressView().controlSize(.small) }
                if !message.isEmpty { Text(message).foregroundStyle(Color.quiet) }
            }.padding(.top, 10)
        }.padding(14).surface()
            .onChange(of: expanded) { if !expanded { disconnect() } }
            .onChange(of: model.unlocked) { if !model.unlocked { disconnect() } }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                if store != nil && EKEventStore.authorizationStatus(for: .reminder) != .fullAccess { disconnect() }
            }
            .onDisappear { disconnect() }
            #if DEBUG
                .onAppear {
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_REMINDERS"] == "1" {
                        expanded = true
                        lists = [
                            .init(id: "one", title: l("Personal", "Pessoal")),
                            .init(id: "two", title: l("Books", "Livros")),
                        ]
                        selected = ["two"]
                        reminders = [
                            .init(id: "1", title: l("Read a chapter", "Ler um capítulo"), due: day, timed: false)
                        ]
                    }
                }
            #endif
    }
}
