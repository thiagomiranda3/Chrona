import ChronaCore
import SwiftUI

private struct BlockDraft: Identifiable {
    let id = UUID()
    let plan: WorkPlan
    let existing: PlannedBlock?
    let start: Date
    init(plan: WorkPlan, day: Date, existing: PlannedBlock? = nil) {
        self.plan = plan
        self.existing = existing
        let calendar = Calendar.current
        let hour = existing.map { calendar.component(.hour, from: $0.start) } ?? 9
        let minute = existing.map { calendar.component(.minute, from: $0.start) } ?? 0
        start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }
}

private struct BlockEditor: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    let draft: BlockDraft
    @State private var start: Date
    @State private var minutes: Int
    @State private var rule = WorkPlan.Repeat.never
    @State private var times = 4
    @State private var error = ""
    @State private var deleting = false
    @Environment(\.dismiss) private var dismiss

    init(model: Monitor, book: BusinessBook, draft: BlockDraft) {
        self.model = model
        self.book = book
        self.draft = draft
        _start = State(initialValue: draft.start)
        _minutes = State(initialValue: draft.existing?.minutes ?? min(480, draft.plan.minutes))
    }
    private func save(remove: Bool = false, following: Bool = false) {
        do {
            try model.updateBusiness(book) { next in
                guard next.plans.contains(draft.plan) else { throw WorkError.stale }
                if remove, let item = draft.existing {
                    try next.unschedule(draft.plan.id, block: item.id, following: following)
                } else {
                    try next.schedule(
                        draft.plan.id, at: start, minutes: minutes, replacing: draft.existing?.id,
                        repeatEvery: rule, times: rule == .never ? 1 : times)
                }
            }
            dismiss()
        } catch { self.error = workMessage(error) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(draft.plan.title, systemImage: "calendar.badge.clock").sectionTitle()
            Form {
                DatePicker(l("Start", "Início"), selection: $start)
                TextField(l("Minutes", "Minutos"), value: $minutes, format: .number.grouping(.never))
                if draft.existing == nil {
                    Picker(l("Repeat block", "Repetir bloco"), selection: $rule) {
                        ForEach(WorkPlan.Repeat.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    if rule != .never {
                        Stepper("\(times) " + l("occurrences", "ocorrências"), value: $times, in: 2...52)
                    }
                }
            }
            hint(
                l(
                    "Scheduled time is separate from logged work. Each block must fit an available slot. Editing moves only this occurrence.",
                    "O tempo previsto fica separado do trabalho registrado. Cada bloco precisa de um horário livre. A edição move apenas esta ocorrência."
                ))
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            HStack {
                if draft.existing != nil {
                    Button(l("Remove…", "Remover…"), role: .destructive) { deleting = true }
                        .confirmationDialog(
                            l("Remove scheduled time?", "Remover tempo planejado?"), isPresented: $deleting
                        ) {
                            Button(l("This block", "Este bloco"), role: .destructive) { save(remove: true) }
                            Button(
                                l("This and later blocks in the series", "Este e os próximos da série"),
                                role: .destructive
                            ) { save(remove: true, following: true) }
                        }
                }
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Schedule", "Agendar")) { save() }.keyboardShortcut(.defaultAction)
                    .disabled(draft.plan.done || !(1...1440).contains(minutes))
            }
        }.padding(22).frame(width: 440).background(Color.page)
    }
}

private struct ScheduleCell: View {
    let day: WorkCalendar.Day
    let selected: Bool
    let scale: Double
    let choose: () -> Void
    let drop: (String) -> Bool
    @State private var targeted = false
    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(String(Calendar.current.component(.day, from: day.id))).fontWeight(.semibold)
                    Spacer()
                    if Calendar.current.isDateInToday(day.id) {
                        Circle().fill(Color.wave).frame(width: 6, height: 6)
                    }
                }
                Track(ratio: day.planned / scale, color: .lilac).frame(height: 4)
                Track(ratio: day.logged / scale, color: .wave).frame(height: 4)
            }.padding(8).background(
                selected || targeted ? Color.sea.opacity(0.13) : Color.control.opacity(0.55),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8).stroke(selected || targeted ? Color.sea : .clear, lineWidth: 1.5)
            )
        }.buttonStyle(.plain)
            .accessibilityLabel(studioDate(day.id))
            .accessibilityValue(
                l("Scheduled ", "Agendado ") + day.planned.elapsed + l(", logged ", ", registrado ")
                    + day.logged.elapsed
            )
            .accessibilityAddTraits(selected ? .isSelected : [])
            .dropDestination(for: String.self) { strings, _ in
                guard strings.count == 1, let token = strings.first else { return false }
                return drop(token)
            } isTargeted: {
                targeted = $0
            }
    }
}

struct WorkCalendarView: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    let workspace: String?
    @Binding var editing: WorkPlan?
    @State private var date = Date.now
    @State private var month: WorkCalendar?
    @State private var draft: BlockDraft?
    @State private var entry: WorkEntry?
    @State private var nonce = UUID().uuidString
    @State private var query = ""
    @State private var loading = false

    private struct Request: Equatable {
        let month: Date
        let workspace: String?
        let revision: Int
        let plans: [WorkPlan]
        let running: String?
    }
    private var calendar: Calendar {
        var cal = Calendar.current
        cal.locale = uiLocale
        return cal
    }
    private var request: Request {
        Request(
            month: calendar.dateInterval(of: .month, for: date)!.start, workspace: workspace,
            revision: model.revision,
            plans: book.plans, running: model.workTimer?.id)
    }
    private var plans: [WorkPlan] {
        book.plans.filter { plan in
            !plan.done
                && (workspace == nil
                    || workspace == (model.projects.first(where: { $0.id == plan.project })?.workspace ?? ""))
                && (query.isEmpty || (plan.title + " " + plan.project).localizedCaseInsensitiveContains(query))
        }.sorted { $0.due < $1.due }
    }
    private func load(_ key: Request) async {
        let db = model.store
        let cal = calendar
        let projects = model.projects
        loading = true
        month = nil
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                let interval = cal.dateInterval(of: .month, for: key.month)!
                func allowed(_ project: String) -> Bool {
                    key.workspace == nil
                        || key.workspace == (projects.first(where: { $0.id == project })?.workspace ?? "")
                }
                let entries = try db.workEntries(in: interval).filter {
                    $0.id != key.running && allowed($0.project)
                }
                return WorkCalendar(
                    month: key.month, plans: key.plans.filter { allowed($0.project) }, entries: entries,
                    calendar: cal)
            }.value
            guard !Task.isCancelled else { return }
            month = result
        } catch { if !Task.isCancelled { model.errorMessage = workMessage(error) } }
        if !Task.isCancelled { loading = false }
    }
    private func drop(_ token: String, day: Date) -> Bool {
        let fields = token.split(separator: "/").map(String.init)
        guard (2...3).contains(fields.count), fields[0] == nonce,
            let plan = book.plans.first(where: { $0.id == fields[1] && !$0.done })
        else { return false }
        var block: PlannedBlock?
        if fields.count == 3 {
            block = plan.blocks?.first { $0.id.uuidString == fields[2] }
            guard block != nil else { return false }
        }
        date = day
        draft = BlockDraft(plan: plan, day: day, existing: block)
        return true
    }
    private func move(_ offset: Int) {
        date = calendar.date(byAdding: .month, value: offset, to: date) ?? date
    }
    private func totals(_ planned: Double, _ logged: Double) -> some View {
        HStack(spacing: 16) {
            Label(l("Scheduled ", "Agendado ") + planned.elapsed, systemImage: "calendar").foregroundStyle(
                Color.lilac)
            Label(l("Logged ", "Registrado ") + logged.elapsed, systemImage: "checkmark.circle").foregroundStyle(
                Color.sea)
        }.font(.callout.weight(.medium)).monospacedDigit()
    }
    private func blockTitle(_ plan: WorkPlan) -> String {
        if let owner = book.roster.first(where: { $0.id == plan.member }) {
            return plan.title + " · " + owner.displayName
        }
        return plan.title
    }
    private var drawer: some View {
        HStack(spacing: 12) {
            TextField(l("Find a task", "Buscar tarefa"), text: $query).textFieldStyle(.roundedBorder).frame(
                width: 138)
            if plans.isEmpty {
                hint(l("Create an open task to schedule.", "Crie uma tarefa para agendar."))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(plans) { plan in
                            Button {
                                draft = BlockDraft(plan: plan, day: date)
                            } label: {
                                Label(blockTitle(plan), systemImage: "plus.circle").lineLimit(1).padding(
                                    .vertical, 6
                                )
                                .padding(.horizontal, 9)
                                .background(Color.control, in: Capsule())
                            }.buttonStyle(.plain).draggable(nonce + "/" + plan.id)
                                .help(l("Schedule on selected day", "Agendar no dia selecionado"))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func grid(_ month: WorkCalendar) -> some View {
        let first = calendar.component(.weekday, from: month.range.start)
        let gap = (first - calendar.firstWeekday + 7) % 7
        let scale = max(1, month.days.map { max($0.planned, $0.logged) }.max() ?? 0)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let index = (calendar.firstWeekday - 1 + i) % 7
                Text(calendar.shortStandaloneWeekdaySymbols[index]).font(.caption).foregroundStyle(Color.quiet)
            }
            ForEach(0..<gap, id: \.self) { _ in Color.clear.frame(height: 1) }
            ForEach(month.days) { day in
                ScheduleCell(
                    day: day, selected: calendar.isDate(day.id, inSameDayAs: date), scale: scale,
                    choose: { date = day.id }, drop: { drop($0, day: day.id) })
            }
        }
    }
    private func clock(_ time: Date) -> String {
        time.formatted(.dateTime.locale(uiLocale).hour().minute())
    }
    @ViewBuilder private func dayDetails(_ day: WorkCalendar.Day) -> some View {
        HStack {
            Text(studioDate(day.id)).font(.headline)
            Spacer()
            totals(day.planned, day.logged)
        }
        if day.blocks.isEmpty && day.entries.isEmpty {
            hint(
                l("No scheduled or logged work for this day.", "Nenhum trabalho previsto ou registrado neste dia.")
            )
        }
        ForEach(day.blocks.sorted { $0.block.start < $1.block.start }) { item in
            HStack {
                Image(systemName: "calendar").foregroundStyle(Color.lilac)
                Button(blockTitle(item.plan)) { editing = item.plan }.buttonStyle(.plain).lineLimit(1)
                Spacer()
                Text(clock(item.interval.start)).font(.caption)
                Text(item.interval.duration.elapsed).monospacedDigit()
                Button(l("Log time", "Registrar")) { entry = item.draft() }
                    .disabled(item.plan.member != nil || item.interval.start >= Date.now)
                    .help(l("Review this day's hours before saving", "Revise o trecho deste dia antes de salvar"))
                Button(l("Edit", "Editar")) {
                    draft = BlockDraft(plan: item.plan, day: item.block.start, existing: item.block)
                }
            }.draggable(nonce + "/" + item.plan.id + "/" + item.block.id.uuidString)
        }
        ForEach(day.entries) { item in
            HStack {
                Image(systemName: "checkmark.circle").foregroundStyle(Color.sea)
                Text(item.title).lineLimit(1)
                Spacer()
                Text(clock(item.start)).font(.caption)
                Text(item.seconds.elapsed).monospacedDigit()
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button {
                        move(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }.accessibilityLabel(l("Previous month", "Mês anterior"))
                    Text(date.formatted(.dateTime.locale(uiLocale).month(.wide).year())).font(
                        .title3.weight(.semibold))
                    Button {
                        move(1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }.accessibilityLabel(l("Next month", "Próximo mês"))
                    Button(l("Today", "Hoje")) { date = .now }
                    Spacer()
                    if let month { totals(month.planned, month.logged) }
                }
                drawer
                hint(
                    l(
                        "Drag a task to a day or select a date and click a task. Running timers appear after stopping.",
                        "Arraste a tarefa para um dia ou selecione uma data e clique na tarefa. Cronômetros aparecem ao encerrar."
                    ))
                if let month { grid(month) } else if loading { ProgressView().controlSize(.small) }
            }.padding(16).surface()
            if let day = month?.days.first(where: { calendar.isDate($0.id, inSameDayAs: date) }) {
                VStack(alignment: .leading, spacing: 12) { dayDetails(day) }.padding(16).surface()
            }
        }.task(id: request) { await load(request) }
            .sheet(item: $entry) { row in
                WorkForm(model: model, original: nil, plans: book.plans, row: row)
            }
            .sheet(item: $draft) { item in BlockEditor(model: model, book: book, draft: item) }
    }
}
