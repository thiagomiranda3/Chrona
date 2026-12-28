import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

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
    let focused: Bool
    let scale: Double
    let choose: () -> Void
    let drop: (String) -> Bool
    @State private var targeted = false
    private var outline: Color {
        if focused && selected { return .accentColor }
        return selected || targeted ? .sea : .clear
    }
    private var cell: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 2) {
                Text(String(Calendar.current.component(.day, from: day.id))).fontWeight(.semibold)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if Calendar.current.isDateInToday(day.id) {
                    Circle().fill(Color.sea).frame(width: 5, height: 5)
                }
            }
            Track(ratio: day.planned / scale, color: .lilac).frame(height: 4)
            Track(ratio: day.logged / scale, color: .wave).frame(height: 4)
        }.padding(.vertical, 8).padding(.horizontal, 6).background(
            selected || targeted ? Color.sea.opacity(0.13) : Color.control.opacity(0.55),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8).stroke(
                outline,
                lineWidth: selected && focused ? 3 : 1.5)
        )
        .contentShape(Rectangle())
        .onTapGesture { choose() }
    }
    var body: some View {
        cell.accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { choose() }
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
    @State private var layout = 0
    @State private var draft: BlockDraft?
    @State private var review: BlockSelection?
    @State private var savedEntry: WorkEntry?
    @State private var nonce = UUID().uuidString
    @State private var query = ""
    @State private var loading = false
    @FocusState private var gridFocused: Bool
    #if DEBUG
        static var previewGridReady = false
        @State private var testedInitialFocus = false
    #endif

    private struct Request: Equatable {
        let span: DateInterval
        let weekly: Bool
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
            span: calendar.dateInterval(of: layout == 0 ? .month : .weekOfYear, for: date)!, weekly: layout != 0,
            workspace: workspace,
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
            let result = try await db.workCalendar(
                containing: key.span.start, weekly: key.weekly, plans: key.plans,
                projects: projects, workspace: key.workspace, running: key.running, calendar: cal)
            guard !Task.isCancelled else { return }
            month = result
            #if DEBUG
                if model.preview, review == nil, ProcessInfo.processInfo.environment["CHRONA_AGENDA_GAPS"] != nil,
                    let prior = cal.date(byAdding: .day, value: -7, to: Date()),
                    let day = result.days.first(where: { cal.isDate($0.id, inSameDayAs: prior) }),
                    day.blocks.contains(where: { $0.plan.member == nil })
                {
                    review = BlockSelection(day: day.id, blocks: day.blocks)
                }
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_AGENDA_EDIT"] == "1",
                    let day = result.days.first(where: { cal.isDate($0.id, inSameDayAs: date) }),
                    let row = day.entries.first
                {
                    savedEntry = day.original(row)
                }
            #endif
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
        date = calendar.date(byAdding: layout == 0 ? .month : .weekOfYear, value: offset, to: date) ?? date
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
            TextField(l("Find a task", "Buscar tarefa"), text: $query).accessibilityLabel(
                l("Find a task", "Buscar tarefa")
            ).textFieldStyle(.roundedBorder).frame(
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
                    day: day, selected: calendar.isDate(day.id, inSameDayAs: date), focused: gridFocused,
                    scale: scale,
                    choose: {
                        date = day.id
                        gridFocused = true
                    }, drop: { drop($0, day: day.id) })
            }
        }
    }
    private func clock(_ time: Date, in span: DateInterval) -> String {
        var format = Date.FormatStyle.dateTime.locale(uiLocale).hour().minute()
        if span.duration < 60 { format = format.second() }
        if calendar.timeZone.secondsFromGMT(for: span.start) != calendar.timeZone.secondsFromGMT(for: span.end) {
            format = format.timeZone(.specificName(.short))
        }
        let nextDay = !calendar.isDate(time, inSameDayAs: span.start)
        return time.formatted(format) + (nextDay ? " +1" : "")
    }

    private func dayButton(_ offset: Int) -> some View {
        let title = offset < 0 ? l("Previous day", "Dia anterior") : l("Next day", "Próximo dia")
        return Button {
            date = calendar.date(byAdding: .day, value: offset, to: date) ?? date
        } label: {
            Image(systemName: offset < 0 ? "chevron.left" : "chevron.right")
        }.controlSize(.small).accessibilityLabel(title).help(title)
    }

    private func agendaLabel(_ item: WorkCalendar.AgendaItem) -> some View {
        let kind: String
        let icon: String
        let title: String
        let inset: CGFloat
        switch item {
        case .scheduled(let block):
            inset = 24
            kind = l("Scheduled", "Agendado")
            icon = "calendar"
            title = blockTitle(block.plan)
        case .logged(let logged):
            inset = 0
            kind = l("Logged", "Registrado")
            icon = "checkmark.circle.fill"
            title = logged.title
        }
        let project = item.project.isEmpty ? l("No project", "Sem projeto") : item.project
        let span = item.interval
        let time = clock(span.start, in: span) + " – " + clock(span.end, in: span)
        let tint = item.project.isEmpty ? Color.quiet : shade(item.project)
        let summary = [kind, title, project, time, span.duration.preciseElapsed].joined(separator: ", ")
        return HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label(kind, systemImage: icon).font(.caption.weight(.semibold))
                    Spacer(minLength: 3)
                    Text(span.duration.elapsed).monospacedDigit().font(.caption.weight(.medium))
                }.foregroundStyle(Color.quiet)
                Text(title).fontWeight(.semibold).lineLimit(1)
                HStack(spacing: 6) {
                    Text(time).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
                    Text("·").foregroundStyle(Color.quiet)
                    Text(project).lineLimit(1).foregroundStyle(Color.quiet)
                }.font(.caption)
            }
        }.fixedSize(horizontal: false, vertical: true).padding(.trailing, inset).padding(9)
            .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle()).accessibilityElement(children: .ignore)
            .accessibilityLabel(summary).help(summary)
    }

    @ViewBuilder private func agendaRow(_ item: WorkCalendar.AgendaItem, day: WorkCalendar.Day) -> some View {
        switch item {
        case .scheduled(let block):
            ZStack(alignment: .trailing) {
                Button {
                    editing = block.plan
                } label: {
                    agendaLabel(item)
                }
                .buttonStyle(.plain).accessibilityHint(l("Open task", "Abrir tarefa"))
                Menu {
                    Button(l("Log time", "Registrar tempo")) {
                        review = BlockSelection(day: day.id, blocks: [block])
                    }
                        .disabled(block.plan.member != nil || block.interval.start >= Date.now)
                    Button(l("Edit block", "Editar bloco")) {
                        draft = BlockDraft(plan: block.plan, day: block.block.start, existing: block.block)
                    }
                    Button(l("Open task", "Abrir tarefa")) { editing = block.plan }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().padding(.trailing, 9)
                    .accessibilityLabel(l("Block actions", "Ações do bloco") + " · " + block.plan.title)
                    .help(l("Log time or edit the block", "Registrar tempo ou editar o bloco"))
            }.draggable(nonce + "/" + block.plan.id + "/" + block.block.id.uuidString)
        case .logged(let piece):
            Button {
                savedEntry = day.original(piece)
            } label: {
                agendaLabel(item)
            }
            .buttonStyle(.plain).accessibilityHint(l("Edit full time entry", "Editar lançamento completo"))
        }
    }

    private func agenda(_ day: WorkCalendar.Day) -> some View {
        let items = day.agenda
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(day.id.formatted(.dateTime.locale(uiLocale).weekday(.abbreviated).day().month(.abbreviated)))
                    .font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 3)
                dayButton(-1)
                dayButton(1)
            }
            totals(day.planned, day.logged).lineLimit(1).minimumScaleFactor(0.72)
            if day.blocks.contains(where: { $0.plan.member == nil && $0.interval.start < .now }) {
                Button(l("Review unlogged time…", "Revisar tempo não registrado…")) {
                    review = BlockSelection(day: day.id, blocks: day.blocks)
                }.controlSize(.small)
            }
            if items.isEmpty {
                hint(
                    l(
                        "No scheduled or logged work for this day.",
                        "Nenhum trabalho previsto ou registrado neste dia."))
            }
            LazyVStack(spacing: 7) {
                ForEach(items) { item in agendaRow(item, day: day) }
            }
        }
    }

    private func selectDay(_ offset: Int) -> KeyPress.Result {
        guard let next = calendar.date(byAdding: .day, value: offset, to: date) else { return .ignored }
        date = next
        #if DEBUG
            if model.preview, ProcessInfo.processInfo.environment["CHRONA_AGENDA_KEYS"] == "1" {
                print(
                    "agenda move", offset, calendar.component(.month, from: next),
                    calendar.component(.day, from: next))
            }
        #endif
        return .handled
    }

    private var dayGrid: some View {
        let title = l("Calendar days", "Dias do calendário")
        let help = l(
            "Left and right move one day. Up and down move one week.",
            "Esquerda e direita mudam o dia. Acima e abaixo mudam a semana.")
        return VStack {
            if let month { grid(month) } else if loading { ProgressView().controlSize(.small) }
        }
        .focusable()
        .focused($gridFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { key in
            guard key.modifiers.intersection([.command, .control, .option, .shift]).isEmpty else { return .ignored }
            switch key.key {
            case .leftArrow: return selectDay(-1)
            case .rightArrow: return selectDay(1)
            case .upArrow: return selectDay(-7)
            case .downArrow: return selectDay(7)
            default: return .ignored
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityValue(studioDate(date))
        .accessibilityHint(help)
        .help(help)
        #if DEBUG
            .task(id: month?.range) {
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_AGENDA_KEYS"] == "1",
                    month != nil, !testedInitialFocus {
                    try? await Task.sleep(for: .milliseconds(80))
                    guard !Task.isCancelled else { return }
                    testedInitialFocus = true
                    gridFocused = true
                }
            }
            .onChange(of: gridFocused) {
                if model.preview { Self.previewGridReady = gridFocused }
            }
        #endif
    }

    @ViewBuilder private var schedule: some View {
        if layout == 0 {
            HStack(alignment: .top, spacing: 14) {
                dayGrid.frame(minWidth: 310, maxWidth: .infinity)
                if let day = month?.days.first(where: { calendar.isDate($0.id, inSameDayAs: date) }) {
                    Divider()
                    agenda(day).frame(minWidth: 264, maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            dayGrid
            if let month {
                WeeklySchedule(
                    week: month, view: layout, roster: book.roster, calendar: calendar, selection: $date)
            }
        }
    }
    private var heading: String {
        guard layout != 0 else { return date.formatted(.dateTime.locale(uiLocale).month(.wide).year()) }
        let span = request.span
        let format = Date.FormatStyle().locale(uiLocale).day().month(.abbreviated)
        if !calendar.isDate(span.start, equalTo: span.displayEnd, toGranularity: .year) {
            let full = Date.FormatStyle().locale(uiLocale).day().month(.twoDigits).year()
            return span.start.formatted(full) + " – " + span.displayEnd.formatted(full)
        }
        return span.start.formatted(format) + " – " + span.displayEnd.formatted(format) + " · "
            + String(calendar.component(.year, from: span.displayEnd))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button {
                        move(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }.accessibilityLabel(
                        layout == 0 ? l("Previous month", "Mês anterior") : l("Previous week", "Semana anterior"))
                    Text(heading).lineLimit(1).minimumScaleFactor(0.8).font(
                        .title3.weight(.semibold))
                    Button {
                        move(1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }.accessibilityLabel(
                        layout == 0 ? l("Next month", "Próximo mês") : l("Next week", "Próxima semana"))
                    Button(l("Today", "Hoje")) { date = .now }
                    Spacer()
                    Picker(l("View", "Visualização"), selection: $layout) {
                        Text(l("Month", "Mês")).tag(0)
                        Text(l("Week", "Semana")).tag(1)
                        Text(l("Team", "Equipe")).tag(2)
                        Text(l("Stacked", "Empilhado")).tag(3)
                    }.labelsHidden().pickerStyle(.segmented).fixedSize()
                }
                if let month { totals(month.planned, month.logged) }
                drawer
                hint(
                    l(
                        "Drag a task to a day or select a date and click a task. Running timers appear after stopping.",
                        "Arraste a tarefa para um dia ou selecione uma data e clique na tarefa. Cronômetros aparecem ao encerrar."
                    ))
                schedule
            }.padding(16).surface()
            if layout != 0, let day = month?.days.first(where: { calendar.isDate($0.id, inSameDayAs: date) }) {
                agenda(day).padding(16).surface()
            }
        }.task(id: request) { await load(request) }
            .onAppear {
                #if DEBUG
                    if model.preview, let raw = ProcessInfo.processInfo.environment["CHRONA_WEEK"],
                        let view = Int(raw)
                    {
                        layout = view
                        if ProcessInfo.processInfo.environment["CHRONA_AGENDA_GAPS"] != nil {
                            date = calendar.date(byAdding: .day, value: -7, to: .now) ?? .now
                        }
                        if ProcessInfo.processInfo.environment["CHRONA_AGENDA_KEYS"] == "1",
                            let start = calendar.date(
                                from: DateComponents(year: 2024, month: 1, day: 31, hour: 12))
                        {
                            date = start
                        }
                    }
                #endif
            }
            .sheet(item: $review) { item in
                WorkBlockReviewView(model: model, selection: item, plans: book.plans)
            }
            .sheet(item: $savedEntry) { row in
                WorkForm(model: model, original: row, plans: book.plans, row: row)
            }
            .sheet(item: $draft) { item in BlockEditor(model: model, book: book, draft: item) }
    }
}

private struct WeeklySchedule: View {
    let week: WorkCalendar
    let view: Int
    let roster: [StaffMember]
    let calendar: Calendar
    @Binding var selection: Date
    private var peak: Double { max(1, week.days.map { max($0.planned, $0.logged) }.max() ?? 0) }
    private var projects: [String] {
        var totals = [String: Double]()
        for day in week.days {
            for (name, value) in day.scheduledProjects { totals[name, default: 0] += value }
            for (name, value) in day.loggedProjects { totals[name, default: 0] += value }
        }
        return totals.keys.sorted {
            totals[$0] == totals[$1] ? $0 < $1 : totals[$0]! > totals[$1]!
        }
    }

    private func project(_ name: String) -> String {
        name.isEmpty ? l("No project", "Sem projeto") : name
    }
    private func stacked(_ values: [String: Double], top: [String], scale: Double) -> some View {
        let portions = top.map { values[$0] ?? 0 } + [values.filter { !top.contains($0.key) }.values.reduce(0, +)]
        return GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(portions.indices, id: \.self) { i in
                    (i == top.count ? Color.quiet : palette[i])
                        .frame(width: proxy.size.width * portions[i] / scale)
                }
                Spacer(minLength: 0)
            }.background(Color.control).clipShape(Capsule())
        }.frame(height: 9).accessibilityHidden(true)
    }

    private func description(_ day: WorkCalendar.Day) -> String {
        func breakdown(_ values: [String: Double]) -> String {
            guard view == 3 else { return "" }
            return values.keys.sorted().map { project($0) + " " + (values[$0] ?? 0).elapsed }
                .joined(separator: ", ")
        }
        return [
            l("Scheduled ", "Agendado ") + day.planned.elapsed, breakdown(day.scheduledProjects),
            l("Logged ", "Registrado ") + day.logged.elapsed, breakdown(day.loggedProjects),
        ]
        .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func bars(_ day: WorkCalendar.Day, top: [String], scale: Double) -> some View {
        let selected = calendar.isDate(day.id, inSameDayAs: selection)
        return Button {
            selection = day.id
        } label: {
            HStack(spacing: 12) {
                Text(day.id.formatted(.dateTime.locale(uiLocale).weekday(.abbreviated).day()))
                    .frame(width: 72, alignment: .leading)
                VStack(spacing: 6) {
                    if view == 3 {
                        stacked(day.scheduledProjects, top: top, scale: scale)
                        stacked(day.loggedProjects, top: top, scale: scale)
                    } else {
                        Track(ratio: day.planned / scale, color: .lilac)
                        Track(ratio: day.logged / scale, color: .sea)
                    }
                }
                VStack(alignment: .trailing, spacing: 2) {
                    Text(day.planned.elapsed)
                    Text(day.logged.elapsed)
                }.font(.caption).monospacedDigit().frame(width: 100, alignment: .trailing)
            }.padding(.horizontal, 10).padding(.vertical, 4)
                .background(
                    selected ? Color.sea.opacity(0.11) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(HoverButton()).accessibilityLabel(studioDate(day.id))
            .accessibilityValue(description(day)).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func assignment(_ day: WorkCalendar.Day, member: StaffMember) -> some View {
        let amount = day.assigned[member.id] ?? 0
        let capacity = member.capacity(on: day.id, calendar: calendar)
        let over = amount > capacity
        let selected = calendar.isDate(day.id, inSameDayAs: selection)
        let details = member.displayName + " · " + studioDate(day.id)
        let value =
            l("Scheduled ", "Agendado ") + amount.elapsed + l(", available ", ", disponível ") + capacity.elapsed
        return Button {
            selection = day.id
        } label: {
            VStack(spacing: 5) {
                Text(amount == 0 ? (capacity == 0 ? "—" : "0") : amount.elapsed)
                    .font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Track(ratio: amount / max(1, capacity), color: over ? .rose : .sea)
            }.frame(maxWidth: .infinity).padding(6)
                .background(
                    over ? Color.rose.opacity(0.12) : selected ? Color.sea.opacity(0.11) : .clear,
                    in: RoundedRectangle(cornerRadius: 7)
                )
                .overlay(alignment: .topTrailing) {
                    if over {
                        Image(systemName: "exclamationmark").font(.caption2.bold()).foregroundStyle(Color.rose)
                    }
                }
        }.buttonStyle(HoverButton()).help(details + " · " + value)
            .accessibilityLabel(details).accessibilityValue(
                value + (over ? l(", over capacity", ", acima da capacidade") : "")
            )
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var team: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(l("Scheduled by person", "Agendamento por pessoa")).sectionTitle()
            hint(
                l(
                    "Bars show daily capacity used. An exclamation mark flags overload. A dash means a day off. Logged time is local.",
                    "Barras mostram a capacidade diária usada. A exclamação indica sobrecarga e o traço indica folga. Os registros são deste Mac."
                ))
            HStack(spacing: 4) {
                Color.clear.frame(width: 112, height: 1)
                ForEach(week.days) { day in
                    Text(day.id.formatted(.dateTime.locale(uiLocale).weekday(.abbreviated).day()))
                        .font(.caption).frame(maxWidth: .infinity)
                }
            }
            ForEach(roster) { member in
                HStack(spacing: 4) {
                    Text(member.displayName).lineLimit(1).frame(width: 112, alignment: .leading).help(
                        member.displayName)
                    ForEach(week.days) { day in assignment(day, member: member) }
                }
            }
        }
    }

    var body: some View {
        if view == 2 {
            team
        } else {
            let sorted = view == 3 ? projects : []
            let top = Array(sorted.prefix(5))
            let scale = peak
            VStack(alignment: .leading, spacing: 6) {
                hint(
                    l(
                        "Scheduled above, logged below. Choose a day for details.",
                        "Agendado acima, registrado abaixo. Selecione um dia para ver os detalhes."))
                if view == 3 {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading
                    ) {
                        ForEach(top.indices, id: \.self) { index in
                            Label {
                                Text(verbatim: project(top[index])).foregroundStyle(Color.ink)
                            } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(palette[index])
                            }.font(.caption).lineLimit(1).help(project(top[index]))
                        }
                        if sorted.count > top.count {
                            Label(l("Other", "Outros"), systemImage: "circle.fill").font(.caption).foregroundStyle(
                                Color.quiet)
                        }
                    }
                }
                ForEach(week.days) { day in bars(day, top: top, scale: scale) }
            }
        }
    }
}

struct PlanCalendarExport: View {
    @ObservedObject var model: Monitor
    let plan: WorkPlan
    @Environment(\.dismiss) private var dismiss
    @State private var deadline = true
    @State private var includeTitle = false
    @State private var selected = Set<UUID>()
    @State private var error = ""

    private var label: String { includeTitle ? plan.title : l("Task", "Tarefa") }
    private var count: Int { selected.count + (deadline ? 1 : 0) }
    private var allowed: Bool {
        model.enabled && model.professional && !model.preview && !model.hub.locked && model.unlocked
            && !model.changingHistory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(l("Export to Calendar", "Exportar para o Calendário"), systemImage: "calendar.badge.plus")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(verbatim: plan.title).font(.headline).lineLimit(2).help(plan.title)
            Toggle(l("Use task title", "Usar título da tarefa"), isOn: $includeTitle)
            LabeledContent(l("Event name", "Nome do evento")) {
                Text(verbatim: label).lineLimit(2).help(label)
            }
            Divider()
            Toggle(isOn: $deadline) {
                Text(l("All-day deadline", "Prazo de dia inteiro") + " · "
                    + plan.due.formatted(.dateTime.locale(uiLocale).day().month().year()))
            }
            if let blocks = plan.blocks, !blocks.isEmpty {
                blockPicker(blocks.sorted { $0.start < $1.start })
            }
            hint(l(
                "Deadlines leave your calendar free. Work blocks mark time as busy. Import the file once to avoid duplicates. Notes and projects stay private.",
                "O prazo deixa sua agenda livre. Os blocos marcam o horário como ocupado. Importe o arquivo uma vez para evitar duplicatas. Notas e projetos ficam de fora."
            ))
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            Divider()
            HStack {
                Text(l("Events", "Eventos") + " · \(count)").monospacedDigit()
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Save .ics…", "Salvar .ics…")) { save() }
                    .keyboardShortcut(.defaultAction).disabled(!allowed || count == 0)
            }
        }.padding(20).frame(width: 560).fixedSize(horizontal: false, vertical: true)
            .background(Color.surface)
            .onChange(of: allowed) { if !allowed { dismiss() } }
    }

    private func blockPicker(_ blocks: [PlannedBlock]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(l("Scheduled blocks", "Blocos planejados")).font(.headline)
                Spacer()
                if blocks.count <= 100 {
                    Button(l("Select all", "Selecionar todos")) { selected = Set(blocks.map(\.id)) }
                } else {
                    Text("\(selected.count)/100").monospacedDigit()
                }
                Button(l("Clear", "Limpar")) { selected.removeAll() }.disabled(selected.isEmpty)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(blocks) { block in
                        let time = displayDate(block.start) + " · \(block.minutes) min"
                        Toggle(time, isOn: Binding(
                            get: { selected.contains(block.id) },
                            set: { include in
                                if !include { selected.remove(block.id) }
                                else if selected.count < 100 { selected.insert(block.id) }
                            }
                        )).disabled(selected.count == 100 && !selected.contains(block.id))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: min(116, CGFloat(blocks.count) * 28)).padding(10).surface()
        }
    }

    private func save() {
        guard allowed, count > 0, let type = UTType(filenameExtension: "ics") else { return }
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [type]
        dialog.nameFieldStringValue = "Chrona.ics"
        guard dialog.runModal() == .OK, let url = dialog.url, allowed else { return }
        do {
            guard try model.store.business().plans.contains(plan) else { throw WorkError.stale }
            let data = try PlanCalendarFile.make(plan, deadline: deadline, blocks: selected, summary: label)
            try data.write(to: url, options: .atomic)
            dismiss()
        } catch {
            self.error = workMessage(error)
        }
    }
}
