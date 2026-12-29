import ChronaCore
import SwiftUI
import UserNotifications

extension Monitor {
    func saveSmartReminders(_ next: [SmartReminder]) throws {
        guard !professional, enabled, !changingHistory, !preview, !hub.locked, unlocked else {
            throw HistoryError.disabled
        }
        try store.saveReminders(next, replacing: smartReminders)
        let old = smartReminders.filter { !next.contains($0) }
        smartReminders = next
        lastSmartCheck = .distantPast
        if !old.isEmpty {
            let ids = old.map { "personal.smart." + $0.id.uuidString }
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    private func reminderContext() -> (AppInfo, Date)? {
        guard rulesAllowed, canNotify, !clock.running, !needsAuth || unlocked,
            let active, let app = apps[active.app], !app.ignored, app.id != Confidential.id,
            !privateAppIDs.contains(app.id)
        else { return nil }
        return (app, active.start)
    }

    func checkSmartReminders(at now: Date) {
        guard !professional, !sendingSmartReminder, let active,
            now < lastSmartCheck || now.timeIntervalSince(lastSmartCheck) >= 30 || smartApp != active.app,
            now < lastSmartAlert || now.timeIntervalSince(lastSmartAlert) >= 60
        else { return }
        smartApp = active.app
        lastSmartCheck = now
        guard smartReminders.contains(where: \.enabled), let (app, start) = reminderContext(),
            let rule = smartReminders.first(where: { windowsApps.resolved($0).due(at: now, app: app, since: start) })
        else { return }
        sendingSmartReminder = true
        Task {
            defer { sendingSmartReminder = false }
            let center = UNUserNotificationCenter.current()
            let permission = await center.notificationSettings().authorizationStatus
            guard permission == .authorized || permission == .provisional,
                let (front, since) = reminderContext(), smartReminders.contains(rule),
                windowsApps.resolved(rule).due(at: .now, app: front, since: since)
            else { return }
            let note = UNMutableNotificationContent()
            note.title = l("Personal reminder", "Lembrete pessoal")
            note.body =
                rule.reveal && !needsAuth
                ? rule.message : l("Review your reminders in Rules.", "Confira seus lembretes em Regras.")
            let name = "personal.smart." + rule.id.uuidString
            do {
                try await center.add(UNNotificationRequest(identifier: name, content: note, trigger: nil))
                lastSmartAlert = now
                guard canNotify, !needsAuth || unlocked, let index = smartReminders.firstIndex(of: rule)
                else {
                    center.removeDeliveredNotifications(withIdentifiers: [name])
                    return
                }
                var next = smartReminders
                next[index].handled = now
                next[index].snooze = nil
                try store.saveReminders(next, replacing: smartReminders)
                smartReminders = next
            } catch {
                if enabled && !hub.locked && !changingHistory {
                    ruleStatus = l(
                        "Check reminder delivery and storage.", "Confira as notificações e o armazenamento.")
                }
            }
        }
    }
}

struct SmartReminderView: View {
    @ObservedObject var model: Monitor
    @State private var editing: SmartReminder?
    @State private var message = ""
    private var visible: [AppInfo] {
        let excluded = model.inventoryExclusions
        return model.reportApps.filter { !excluded.contains($0.id) }.sorted { $0.name < $1.name }
    }

    var body: some View {
        panel(l("Smart reminders", "Lembretes inteligentes")) {
            hint(
                l(
                    "While active, once per day after the chosen time. Paused during focus and private activity. Settings → General controls notification delivery.",
                    "Uma vez por dia, durante o uso ativo após o horário escolhido. Pausa durante foco e atividade privada. Ative as notificações em Ajustes → Geral."
                ))
            ForEach(model.smartReminders) { rule in
                row(rule)
                Divider()
            }
            if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
            Button {
                editing = SmartReminder()
            } label: {
                Label(l("New reminder…", "Novo lembrete…"), systemImage: "plus")
            }.disabled(model.smartReminders.count >= 20)
        }
        .sheet(item: $editing) { draft in
            SmartReminderEditor(model: model, draft: model.windowsApps.resolved(draft), apps: visible)
        }
        #if DEBUG
            .onAppear {
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_SMART"] != nil {
                    var demo = SmartReminder(l("Stretch and rest my eyes", "Alongar e descansar os olhos"))
                    demo.sustained = 20
                    demo.target = .app
                    demo.match = visible.first?.id ?? ""
                    editing = demo
                }
            }
        #endif
    }

    private func row(_ rule: SmartReminder) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(
                rule.message,
                isOn: Binding(get: { rule.enabled }, set: { value in change(rule) { $0.enabled = value } }))
            HStack {
                Text(String(format: "%02d:%02d", rule.minute / 60, rule.minute % 60)).monospacedDigit()
                if rule.target == .app { Text(model.apps[rule.match]?.name ?? rule.match).lineLimit(1) }
                if rule.target == .category { Text(categoryName(rule.match)).lineLimit(1) }
                if let date = rule.handled, Calendar.current.isDateInToday(date) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.sea)
                        .accessibilityLabel(l("Handled today", "Concluído hoje"))
                }
                Spacer()
                Button(l("Edit", "Editar")) { editing = rule }
                Menu(l("Today", "Hoje")) {
                    Button(l("Snooze 1 h", "Adiar 1 h")) {
                        change(rule) {
                            $0.snooze = Date.now.addingTimeInterval(3600)
                            $0.handled = nil
                        }
                    }
                    Button(l("Skip today", "Pular hoje")) {
                        change(rule) {
                            $0.handled = .now
                            $0.snooze = nil
                        }
                    }
                }
                Button(l("Remove", "Remover"), role: .destructive) {
                    save(model.smartReminders.filter { $0.id != rule.id })
                }
            }
            if let date = rule.snooze, date > Date() {
                hint(
                    l("Snoozed until ", "Adiado até ")
                        + date.formatted(.dateTime.day().month().hour().minute().locale(uiLocale)))
            }
        }
    }

    private func change(_ rule: SmartReminder, _ update: (inout SmartReminder) -> Void) {
        var next = model.smartReminders
        guard let i = next.firstIndex(of: rule) else { return }
        update(&next[i])
        save(next)
    }
    private func save(_ rows: [SmartReminder]) {
        do {
            try model.saveSmartReminders(rows)
            message = ""
        } catch { message = error.localizedDescription }
    }
}

private struct SmartReminderEditor: View {
    @ObservedObject var model: Monitor
    @State var draft: SmartReminder
    let apps: [AppInfo]
    @Environment(\.dismiss) private var dismiss
    @State private var problem = ""
    @State private var simulated = false
    private var categories: [String] {
        Set(apps.map(\.category)).sorted { categoryName($0) < categoryName($1) }
    }
    private var valid: Bool {
        draft.valid && (draft.target != .app || apps.contains { $0.id == draft.match })
            && (draft.target != .category || categories.contains(draft.match))
    }
    private var time: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(
                    from: DateComponents(
                        year: 2001, month: 1, day: 15,
                        hour: draft.minute / 60, minute: draft.minute % 60)) ?? .now
            },
            set: {
                let calendar = Calendar.current
                draft.minute = calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0)
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(l("Smart reminder", "Lembrete inteligente"), systemImage: "bell.badge")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            TextField(l("Reminder text", "Texto do lembrete"), text: $draft.message)
                .textFieldStyle(.roundedBorder).accessibilityLabel(l("Reminder text", "Texto do lembrete"))
            HStack {
                DatePicker(l("After", "A partir de"), selection: time, displayedComponents: .hourAndMinute)
                    .environment(\.locale, uiLocale).fixedSize()
                Spacer()
                Stepper(
                    l("In this session", "Nesta sessão") + " · \(draft.sustained) min",
                    value: $draft.sustained, in: 0...120, step: 5
                ).fixedSize()
            }
            weekdays
            context
            Toggle(l("Show text in notifications", "Mostrar texto nas notificações"), isOn: $draft.reveal)
                .disabled(model.needsAuth)
            hint(
                l(
                    "Session time resets when a new activity interval starts. Protected history always hides reminder text.",
                    "O tempo de sessão reinicia a cada novo intervalo de atividade. O histórico protegido sempre oculta o texto nas notificações."
                ))
            if draft.message.count > 140 { hint(l("Limit 140 characters.", "Limite de 140 caracteres.")) }
            if simulated {
                VStack(alignment: .leading) {
                    Text(l("Personal reminder", "Lembrete pessoal")).bold()
                    Text(
                        draft.reveal && !model.needsAuth
                            ? draft.message
                            : l("Review your reminders in Rules.", "Confira seus lembretes em Regras."))
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
            if !problem.isEmpty { Text(problem).foregroundStyle(Color.rose) }
            HStack {
                Button(l("Preview", "Prévia")) { simulated.toggle() }.disabled(!valid)
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Save reminder", "Salvar lembrete")) { save() }
                    .keyboardShortcut(.defaultAction).disabled(!valid || model.preview)
            }
        }.padding(22).frame(width: 506).fixedSize(horizontal: false, vertical: true).background(Color.page)
    }

    private var weekdays: some View {
        HStack {
            ForEach(1...7, id: \.self) { day in
                Toggle(
                    uiLocale.calendar.shortWeekdaySymbols[day - 1],
                    isOn: Binding(
                        get: { draft.weekdays.contains(day) },
                        set: {
                            if $0 { draft.weekdays.insert(day) } else { draft.weekdays.remove(day) }
                        })
                ).toggleStyle(.button).accessibilityLabel(uiLocale.calendar.weekdaySymbols[day - 1])
                if day < 7 { Spacer() }
            }
        }
    }

    @ViewBuilder private var context: some View {
        Picker(l("While using", "Durante o uso de"), selection: $draft.target) {
            Text(l("Any app", "Qualquer app")).tag(SmartReminder.Target.any)
            Text(l("App", "App")).tag(SmartReminder.Target.app)
            Text(l("Category", "Categoria")).tag(SmartReminder.Target.category)
        }.pickerStyle(.segmented).onChange(of: draft.target) { draft.match = "" }
        if draft.target == .app {
            Picker(l("App", "App"), selection: $draft.match) {
                Text(l("Choose…", "Selecionar…")).tag("")
                ForEach(apps) { Text($0.name).tag($0.id) }
            }
        }
        if draft.target == .category {
            Picker(l("Category", "Categoria"), selection: $draft.match) {
                Text(l("Choose…", "Selecionar…")).tag("")
                ForEach(categories, id: \.self) { Text(categoryName($0)).tag($0) }
            }
        }
    }

    private func save() {
        guard valid else { return }
        var next = model.smartReminders
        if let i = next.firstIndex(where: { $0.id == draft.id }) {
            draft.handled = next[i].handled
            draft.snooze = next[i].snooze
            next[i] = draft
        } else {
            next.append(draft)
        }
        do {
            try model.saveSmartReminders(next)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
