import ChronaCore
import SwiftUI

private func clockLabel(_ minute: Int) -> String {
    String(format: "%02d:%02d", minute / 60, minute % 60)
}
private func spanLabel(_ minutes: Int) -> String {
    let hours = minutes / 60
    let rest = minutes % 60
    return hours == 0 ? "\(rest) min" : "\(hours)h" + (rest > 0 ? " \(rest) min" : "")
}
private struct RoutineEdit: Identifiable {
    let id = UUID()
    var block: IdealBlock?
    var habit: Habit?
    var budget: String?
    var log = false
}

struct RoutineView: View {
    @ObservedObject var model: Monitor
    @State private var plan = Routine()
    @State private var report: Report?
    @State private var day = Date()
    @State private var section = 0
    @State private var editor: RoutineEdit?
    @State private var deletion: Habit?
    @State private var error = ""
    private let cal = Calendar.current
    private var span: DateInterval { cal.dateInterval(of: .day, for: day)! }
    @State private var timeline: RoutineTimeline?
    @State private var comparisonOpen = false
    private var categories: [String] {
        Set(model.apps.values.filter { $0.id != Confidential.id && !$0.ignored }.map(\.category))
            .union(CategorySuggestion.standardCategories).union(plan.budgets.keys).union(
                plan.blocks.compactMap(\.category)
            )
            .sorted { categoryName($0).localizedStandardCompare(categoryName($1)) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Picker(l("View", "Seção"), selection: $section) {
                    Text(l("Ideal day", "Dia ideal")).tag(0)
                    Text(l("Week", "Semana")).tag(4)
                    Text(l("Habits", "Hábitos")).tag(1)
                    Text(l("Practice", "Prática")).tag(5)
                    Text(l("Budgets", "Orçamentos")).tag(2)
                    Text(l("Patterns", "Padrões")).tag(3)
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 505)
                Spacer()
                if section != 3 {
                    DatePicker(l("Day", "Dia"), selection: $day, displayedComponents: .date).labelsHidden()
                    Button(l("Today", "Hoje")) { day = .now }.disabled(cal.isDateInToday(day))
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            if let report {
                switch section {
                case 1: habits
                case 2: budgets(report)
                case 5:
                    PracticeView(
                        model: model, plan: plan, day: day,
                        log: { editor = RoutineEdit(habit: $0, log: true) },
                        schedule: schedulePractice, save: persist)
                case 4:
                    WeekDraft(model: model, day: day, options: categories, plan: plan, save: persist)
                    ReminderAgenda(model: model, day: day) { editor = RoutineEdit(block: $0) }
                    WeekView(
                        model: model, day: $day, plan: plan,
                        add: { date in
                            let weekday = cal.component(.weekday, from: date)
                            let block = IdealBlock("", start: 540, end: 600, weekdays: [weekday])
                            editor = RoutineEdit(block: block)
                        }, edit: { editor = RoutineEdit(block: $0) }, update: persist)
                case 3: RoutinePatterns(model: model, plan: plan, change: change)
                default:
                    if let timeline, timeline.day == span { schedule(report, timeline) }
                    else { ProgressView() }
                }
            } else if error.isEmpty {
                ProgressView()
            }
        }
        .task(id: "\(span.start)-\(model.revision)") { await load() }
        .sheet(isPresented: $comparisonOpen) {
            if let timeline { RoutineTimelineView(timeline: timeline) }
        }
        .sheet(item: $editor) { item in
            RoutineEditor(edit: item, original: plan, options: categories, day: day) { next in
                try persist(next)
            }
        }
        .alert(
            l("Delete habit and check-ins?", "Apagar hábito e registros?"),
            isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
            presenting: deletion
        ) { habit in
            Button(l("Delete", "Apagar"), role: .destructive) {
                change { $0.habits.removeAll { $0.id == habit.id } }
            }
            Button(l("Cancel", "Cancelar"), role: .cancel) {}
        } message: { habit in
            Text(habit.name)
        }
        .onAppear {
            #if DEBUG
                if model.preview {
                    day = cal.date(byAdding: .day, value: -1, to: .now)!
                    section = Int(ProcessInfo.processInfo.environment["CHRONA_ROUTINE"] ?? "0") ?? 0
                }
            #endif
        }
    }

    private func schedulePractice(_ habit: Habit) {
        let ids = habit.practice?.apps ?? []
        let names = Set(ids.compactMap { model.apps[$0]?.category })
        let length = min(900, habit.targetMinutes)
        let value = IdealBlock(
            habit.name, category: names.count == 1 ? names.first : nil, start: 540, end: 540 + length,
            weekdays: [cal.component(.weekday, from: day)])
        editor = RoutineEdit(block: value)
    }

    private func load() async {
        guard !model.professional, model.unlocked else { return }
        let store = model.store
        let range = span
        let key = model.revision
        let work = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let plan = try store.routine()
            let archive = try store.dashboard(range)
            let apps = archive.apps.filter { !$0.ignored && $0.id != Confidential.id }
            let report = Report(Archive(apps: apps, sessions: archive.sessions), in: range)
            let timeline = try RoutineTimeline(plan: plan, report: report, day: range.start)
            return (plan, report, timeline)
        }
        do {
            let data = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, model.unlocked, key == model.revision, range == span else { return }
            (plan, report, timeline) = data
            error = ""
            #if DEBUG
                if model.preview, ProcessInfo.processInfo.environment["CHRONA_PLAN_VALUES"] == "1" {
                    comparisonOpen = true
                }
            #endif
        } catch {
            if !Task.isCancelled, range == span, key == model.revision {
                self.error = error.localizedDescription
            }
        }
    }
    private func persist(_ next: Routine) throws {
        guard model.unlocked, model.enabled, !model.changingHistory else { throw HistoryError.disabled }
        try model.store.saveRoutine(next, replacing: plan)
        plan = next
        model.revision += 1
        error = ""
    }
    private func change(_ edit: (inout Routine) -> Void) {
        var copy = plan
        edit(&copy)
        do { try persist(copy) } catch { self.error = error.localizedDescription }
    }

    @ViewBuilder private func schedule(_ report: Report, _ timeline: RoutineTimeline) -> some View {
        HStack {
            stat(l("Planned", "Planejado"), timeline.planned.elapsed, "calendar")
            stat(l("Within plan", "Dentro do plano"), timeline.matched.elapsed, "checkmark.circle")
            stat(l("Recorded", "Registrado"), report.total.elapsed, "desktopcomputer")
        }
        if plan.isResting(on: day) {
            hint(l("Rest day. Manage time off under Week.", "Dia de descanso. Gerencie os períodos em Semana."))
        }
        activityPanel(report, timeline)
        ForEach(timeline.blocks) { block in
            planRow(block, timeline.byBlock[block.id])
        }
    }

    private func activityPanel(_ report: Report, _ timeline: RoutineTimeline) -> some View {
        panel(l("Plan and activity", "Plano e atividade")) {
            DayTracks(day: span, blocks: timeline.blocks, report: report)
            HStack {
                Text(
                    l(
                        "Empty space means no record. Blocks repeat on selected weekdays.",
                        "Espaços vazios indicam falta de registro. Os blocos se repetem nos dias escolhidos.")
                )
                .font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(l("By time", "Por horário")) { comparisonOpen = true }
                    .accessibilityLabel(l("Compare plan and activity by time", "Comparar plano e atividade por horário"))
                Button(l("Add block", "Adicionar bloco")) {
                    editor = RoutineEdit(
                        block: IdealBlock("", start: 540, end: 600, weekdays: [cal.component(.weekday, from: day)])
                    )
                }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func planRow(_ block: IdealBlock, _ usage: RoutineTimeline.Interval?) -> some View {
        let category: String = block.category.map { categoryName($0) } ?? l("Any app", "Qualquer app")
        let times = clockLabel(block.start) + " – " + clockLabel(block.end)
        return HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 3).fill(shade(block.category ?? "Development")).frame(width: 5)
            VStack(alignment: .leading, spacing: 6) {
                Text(block.title).font(.headline)
                Text(times + " · " + category).font(.callout).foregroundStyle(Color.quiet)
            }
            Spacer()
            if let usage {
                VStack(alignment: .trailing, spacing: 6) {
                    Text(usage.matched.elapsed + " · " + l("on plan", "no plano")).fontWeight(.semibold)
                        .foregroundStyle(Color.sea)
                    if usage.gap > 0 || usage.other > 0 {
                        Text(usage.other.elapsed + l(" other · ", " outros · ") + usage.gap.elapsed
                             + l(" unrecorded", " sem registro"))
                            .font(.caption).foregroundStyle(Color.quiet)
                    }
                    if usage.remaining > 0 {
                        Text(usage.remaining.elapsed + l(" ahead", " por vir")).font(.caption).foregroundStyle(Color.quiet)
                    }
                }
            } else {
                Text(l("Clock change", "Mudança de horário"))
            }
            Button(l("Edit", "Editar")) { editor = RoutineEdit(block: block) }
                .accessibilityLabel(l("Edit ", "Editar ") + block.title)
        }.padding(15).surface()
    }

    @ViewBuilder private var habits: some View {
        HStack {
            Text(
                l(
                    "Manual check-ins stay separate from Mac time.",
                    "Registros manuais ficam separados do tempo no Mac.")
            ).foregroundStyle(Color.quiet)
            Spacer()
            Button(l("New habit", "Novo hábito")) { editor = RoutineEdit(habit: Habit("", start: day)) }
                .buttonStyle(.borderedProminent)
        }
        if plan.habits.isEmpty {
            ContentUnavailableView(
                l("What would you like to practice?", "O que você gostaria de praticar?"), systemImage: "leaf")
        }
        ForEach(plan.habits) { habit in
            let progress = habit.progress(through: day)
            let key = Habit.key(day)
            let mark = habit.mark(on: day)
            panel(habit.name) {
                HStack {
                    Label("\(progress.streak) " + l("in a row", "em sequência"), systemImage: "flame")
                        .foregroundStyle(Color.apricot)
                    Text("·")
                    Text(
                        l("Last 7 days", "Últimos 7 dias") + " · "
                            + (progress.due == 0
                                ? "—"
                                : "\(progress.wins)/\(progress.due) (\(progress.wins * 100 / max(1, progress.due))%)")
                    )
                    Spacer()
                    Button(l("Edit", "Editar")) { editor = RoutineEdit(habit: habit) }
                    Button(role: .destructive) {
                        deletion = habit
                    } label: {
                        Image(systemName: "trash")
                    }.help(l("Delete habit", "Apagar hábito"))
                }
                HabitCalendar(habit: habit, day: $day)
                HStack {
                    Text(
                        mark == .rest
                            ? l("Planned rest", "Descanso planejado")
                            : "\(habit.minutes[key,default:0]) / \(habit.targetMinutes) min"
                    )
                    .font(.headline)
                    Spacer()
                    Button(mark == .rest ? l("Undo rest", "Desfazer descanso") : l("Rest day", "Dia de descanso"))
                    {
                        var copy = habit
                        if copy.rest.contains(key) { copy.rest.remove(key) } else { copy.rest.insert(key) }
                        replace(copy)
                    }.disabled(mark == .inactive || habit.minutes[key] != nil)
                    Button(l("Check in", "Registrar")) { editor = RoutineEdit(habit: habit, log: true) }
                        .disabled(mark == .inactive || key > Habit.key(.now)).buttonStyle(.borderedProminent)
                }
                if habit.lifetimeHours > 0 {
                    let goal = habit.lifetimeHours * 60
                    ProgressView(value: min(1, Double(progress.total) / Double(goal))) {
                        Text(
                            spanLabel(progress.total) + " / \(habit.lifetimeHours)h · "
                                + spanLabel(max(0, goal - progress.total)) + l(" left", " restantes"))
                    }.tint(Color.sea)
                }
            }
        }
    }
    private func replace(_ habit: Habit) {
        change { if let i = $0.habits.firstIndex(where: { $0.id == habit.id }) { $0.habits[i] = habit } }
    }

    @ViewBuilder private func budgets(_ report: Report) -> some View {
        let allocated = plan.budgets.values.reduce(0, +)
        let used = plan.budgets.keys.reduce(0.0) { $0 + report.categories[$1, default: 0] }
        HStack {
            stat(l("Daily budget", "Orçamento diário"), spanLabel(allocated), "clock")
            stat(l("Used", "Usado"), used.elapsed, "chart.bar")
            stat(l("Outside budget", "Fora do orçamento"), max(0, report.total - used).elapsed, "square.dashed")
        }
        panel(l("Time by category", "Tempo por categoria")) {
            ForEach(plan.budgets.keys.sorted(), id: \.self) { key in
                let total = Double(plan.budgets[key, default: 0]) * 60
                let elapsed = report.categories[key, default: 0]
                let excess = elapsed > total
                HStack {
                    Circle().fill(shade(key)).frame(width: 10, height: 10)
                    Text(categoryName(key)).font(.headline)
                    Spacer()
                    Text(elapsed.elapsed + " / " + total.elapsed)
                    Text(abs(total - elapsed).elapsed + (excess ? l(" over", " acima") : l(" left", " restantes")))
                        .foregroundStyle(excess ? Color.rose : Color.sea)
                    Button(l("Edit", "Editar")) { editor = RoutineEdit(budget: key) }
                }
                ProgressView(value: min(1, elapsed / max(total, 1))).tint(excess ? Color.rose : shade(key))
            }
            HStack {
                Text(
                    l(
                        "Each category uses its own daily allowance.",
                        "Cada categoria tem seu próprio limite diário.")
                ).foregroundStyle(Color.quiet)
                Spacer()
                Button(l("Add budget", "Adicionar orçamento")) { editor = RoutineEdit(budget: "") }
                    .disabled(categories.allSatisfy { plan.budgets[$0] != nil } || allocated >= 1440).buttonStyle(
                        .borderedProminent)
            }
        }
    }
}

private struct RoutineTimelineView: View {
    let timeline: RoutineTimeline
    @Environment(\.dismiss) private var dismiss
    @State private var filter = 0
    @State private var selected: Date?
    private var periods: [RoutineTimeline.Interval] {
        switch filter {
        case 1: timeline.periods.filter { $0.block != nil }
        case 2: timeline.periods.filter { $0.block == nil && $0.recorded > 0 }
        case 3: timeline.periods.filter { $0.block != nil && $0.other > 0 }
        default: timeline.periods
        }
    }
    private var emptyMessage: String {
        switch filter {
        case 1: l("No blocks planned.", "Nenhum bloco planejado.")
        case 2: l("No recorded activity between blocks.", "Nenhum registro fora dos blocos.")
        default: l("No other categories within planned blocks.", "Nenhuma outra categoria nos blocos planejados.")
        }
    }
    private func time(_ date: Date) -> String {
        if date == timeline.day.end { return "24:00" }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return clockLabel((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    }
    private func details(_ item: RoutineTimeline.Interval) -> String {
        var parts = [String]()
        if item.block != nil {
            parts.append(item.matched.elapsed + l(" on plan", " no plano"))
            if item.other > 0 { parts.append(item.other.elapsed + l(" other", " em outras categorias")) }
        }
        if item.gap > 0 { parts.append(item.gap.elapsed + l(" unrecorded", " sem registro")) }
        if item.remaining > 0 { parts.append(item.remaining.elapsed + l(" ahead", " por vir")) }
        return parts.joined(separator: "  ·  ")
    }
    private func row(_ item: RoutineTimeline.Interval) -> some View {
        let keys = item.categories.keys.sorted {
            let left = item.categories[$0, default: 0], right = item.categories[$1, default: 0]
            return left == right ? $0 < $1 : left > right
        }
        let detail = details(item)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(time(item.span.start) + " – " + time(item.span.end)).font(.callout.monospacedDigit())
                    .foregroundStyle(Color.quiet).fixedSize()
                Text(item.block?.title ?? l("No planned block", "Sem bloco planejado"))
                    .font(.headline).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(item.recorded.elapsed).font(.headline.monospacedDigit()).fixedSize()
                    .accessibilityLabel(l("Recorded", "Registrado") + " " + item.recorded.elapsed)
            }
            if let block = item.block {
                Text(l("Plan", "Plano") + " · " + (block.category.map(categoryName) ?? l("Any app", "Qualquer app")))
                    .font(.callout).foregroundStyle(Color.lilac)
            }
            ForEach(keys, id: \.self) { key in
                HStack(spacing: 8) {
                    Circle().fill(shade(key)).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(categoryName(key))
                    Spacer()
                    Text(item.categories[key, default: 0].elapsed).monospacedDigit()
                }
            }
            if !detail.isEmpty {
                Text(detail).font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(14).surface().accessibilityElement(children: .combine)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(l("Plan by time", "Plano por horário")).sectionTitle()
                Spacer()
                Text(timeline.day.start.formatted(.dateTime.locale(uiLocale).weekday().day().month().year()))
                    .foregroundStyle(Color.quiet)
            }
            Picker(l("Show intervals", "Mostrar intervalos"), selection: $filter) {
                Text(l("Full day", "Dia completo")).tag(0)
                Text(l("Planned", "Planejado")).tag(1)
                Text(l("Unplanned", "Sem bloco")).tag(2)
                Text(l("Other categories", "Outras categorias")).tag(3)
            }.labelsHidden().pickerStyle(.segmented).onChange(of: filter) { selected = nil }
            if periods.isEmpty {
                Text(emptyMessage).foregroundStyle(Color.quiet)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(periods, selection: $selected) { item in
                    row(item).tag(item.id)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4))
                }
                .accessibilityLabel(l("Activity by interval", "Atividade por intervalo"))
                .listStyle(.plain).scrollContentBackground(.hidden)
                .id(filter)
            }
            Divider()
            HStack {
                Text(l("Recorded outside planned blocks", "Registro fora dos blocos") + " · " + timeline.outside.elapsed)
                    .font(.callout).foregroundStyle(Color.quiet)
                Spacer()
                Button(l("Done", "Concluir")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 564, height: 512).background(Color.page)
    }
}

private struct DayTracks: View {
    let day: DateInterval
    let blocks: [IdealBlock]
    let report: Report

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                ForEach(0..<5, id: \.self) { n in
                    if n != 0 { Spacer() }
                    let instant = day.start.addingTimeInterval(day.duration * Double(n) / 4)
                    let label = clockLabel(
                        Calendar.current.component(.hour, from: instant) * 60
                            + Calendar.current.component(.minute, from: instant))
                    Text(n == 4 ? "24:00" : label)
                }
            }.font(.caption.monospacedDigit()).foregroundStyle(Color.quiet).padding(.leading, 62)
            HStack(spacing: 10) {
                Text("Ideal").frame(width: 52, alignment: .leading)
                track(true)
            }
            HStack(spacing: 10) {
                Text(l("Actual", "Real")).frame(width: 52, alignment: .leading)
                track(false)
            }
        }
    }
    func track(_ ideal: Bool) -> some View {
        PlotCanvas { context, size in
            func draw(_ start: Date, _ end: Date, _ name: String) {
                let x = start.timeIntervalSince(day.start) / day.duration * size.width
                let w = end.timeIntervalSince(start) / day.duration * size.width
                let rect = CGRect(x: x, y: 0, width: w, height: size.height)
                context.fill(Path(rect), with: .color(shade(name)))
            }
            if ideal {
                for block in blocks {
                    if let range = block.window(on: day.start) {
                        draw(range.start, range.end, block.category ?? "Development")
                    }
                }
            } else {
                for row in report.sessions {
                    draw(row.start, row.end, report.appCategories[row.app] ?? AppInfo.otherApps)
                }
            }
        }.frame(maxWidth: .infinity).frame(height: 25).background(Color.rule.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel(
                ideal ? l("Planned blocks", "Blocos planejados") : l("Recorded time", "Tempo registrado")
            )
            .accessibilityValue(ideal ? "\(blocks.count)" : report.total.elapsed)
            .accessibilityHint(l("Choose By time to read the intervals.", "Use Por horário para ler os intervalos."))
    }
}

private struct HabitCalendar: View {
    let habit: Habit
    @Binding var day: Date
    private var cal: Calendar { .current }
    private func symbol(_ mark: Habit.Mark) -> (String, Color, String) {
        switch mark {
        case .inactive: ("minus", .faint, l("Before start", "Antes do início"))
        case .pending: ("circle", .quiet, l("Pending", "Pendente"))
        case .rest: ("moon.fill", .sky, l("Rest", "Descanso"))
        case .partial: ("circle.lefthalf.filled", .apricot, l("Partial", "Parcial"))
        case .done: ("checkmark", .sea, l("Completed", "Concluído"))
        case .missed: ("xmark", .rose, l("Missed", "Sem conclusão"))
        }
    }
    var body: some View {
        let start = cal.dateInterval(of: .weekOfYear, for: day)!.start
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 14), spacing: 5) {
            ForEach(-21..<7, id: \.self) { index in
                let date = cal.date(byAdding: .day, value: index, to: start)!
                let mark = symbol(habit.mark(on: date))
                let label = date.formatted(.dateTime.locale(uiLocale).weekday().day().month()) + " · " + mark.2
                Button {
                    day = date
                } label: {
                    VStack(spacing: 3) {
                        Text("\(cal.component(.day,from:date))").font(.caption)
                        Image(systemName: mark.0).font(.caption2)
                    }.foregroundStyle(mark.1).frame(maxWidth: .infinity).padding(.vertical, 5)
                        .background(mark.1.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5).stroke(
                                cal.isDate(day, inSameDayAs: date) ? Color.sea : .clear, lineWidth: 1.5))
                }.buttonStyle(.plain).help(label).accessibilityLabel(label)
            }
        }
    }
}

private struct RoutineEditor: View {
    let edit: RoutineEdit
    let original: Routine
    let options: [String]
    let day: Date
    let save: (Routine) throws -> Void
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var category = ""
    @State private var start = 540
    @State private var end = 600
    @State private var weekdays = Set<Int>()
    @State private var minutes = 60
    @State private var hours = 0
    @State private var failure = ""
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var key: Int { Habit.key(day) }

    private var draft: Routine {
        var next = original
        if var block = edit.block {
            block.title = clean
            block.start = start
            block.end = end
            block.weekdays = weekdays
            block.category = category.isEmpty ? nil : category
            next.blocks.removeAll { $0.id == block.id }
            next.blocks.append(block)
        } else if var habit = edit.habit {
            if edit.log {
                habit.rest.remove(key)
                habit.minutes[key] = minutes
            } else {
                habit.name = clean
                habit.targetMinutes = minutes
                habit.lifetimeHours = hours
            }
            if let i = next.habits.firstIndex(where: { $0.id == habit.id }) {
                next.habits[i] = habit
            } else {
                next.habits.append(habit)
            }
        } else {
            next.budgets[category] = minutes
        }
        return next
    }
    private var removed: Routine? {
        var next = original
        if let item = edit.block, original.blocks.contains(item) {
            next.blocks.removeAll { $0.id == item.id }
        } else if let item = edit.habit, edit.log, item.minutes[key] != nil,
            let i = next.habits.firstIndex(of: item)
        {
            next.habits[i].minutes[key] = nil
        } else if let old = edit.budget, !old.isEmpty {
            next.budgets[old] = nil
        } else {
            return nil
        }
        return next
    }
    private func commit(_ next: Routine) {
        do {
            try save(next)
            dismiss()
        } catch {
            failure = l(
                "Could not save. Reopen this editor to refresh.",
                "Não foi possível salvar. Reabra o editor para atualizar.")
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(
                edit.log
                    ? edit.habit?.name ?? ""
                    : edit.block != nil
                        ? l("Time block", "Bloco de tempo")
                        : edit.budget != nil ? l("Daily budget", "Orçamento diário") : l("Habit", "Hábito")
            ).font(.title2.bold())
            if edit.budget == nil && !edit.log {
                TextField(l("Name", "Nome"), text: $name).textFieldStyle(.roundedBorder)
            }
            if edit.block != nil || edit.budget != nil {
                Picker(l("Category", "Categoria"), selection: $category) {
                    if edit.block != nil { Text(l("Any app", "Qualquer app")).tag("") }
                    ForEach(
                        options.filter { edit.block != nil || $0 == edit.budget || original.budgets[$0] == nil },
                        id: \.self
                    ) { option in
                        Text(categoryName(option)).tag(option)
                    }
                }.disabled(edit.budget?.isEmpty == false)
            }
            if edit.block != nil {
                blockFields
            } else {
                HStack {
                    Text(
                        edit.log
                            ? l("Minutes completed", "Minutos realizados")
                            : l("Minutes per day", "Minutos por dia"))
                    Spacer()
                    TextField("min", value: $minutes, format: .number).frame(width: 90)
                    Stepper("min", value: $minutes, in: 1...1440, step: 5).labelsHidden()
                }
                if edit.habit != nil && !edit.log {
                    HStack {
                        Text(
                            l(
                                "Long-term goal in hours (0 turns it off)",
                                "Meta de longo prazo em horas (0 desativa)"))
                        Spacer()
                        TextField("h", value: $hours, format: .number).frame(width: 80)
                    }
                    Text(
                        l(
                            "Changing the daily target recalculates the streak.",
                            "Mudar a meta diária recalcula a sequência.")
                    ).font(.caption)
                }
                if edit.log { Text(day.formatted(.dateTime.locale(uiLocale).weekday().day().month().year())) }
                if edit.budget != nil {
                    Text(
                        l("Total allocated", "Total distribuído") + " · "
                            + spanLabel(draft.budgets.values.filter { (1...1440).contains($0) }.reduce(0, +))
                            + " / 24h")
                }
            }
            if !failure.isEmpty {
                Text(failure).foregroundStyle(Color.rose)
            } else if !draft.valid && (!clean.isEmpty || edit.budget != nil) {
                Text(
                    edit.block != nil
                        ? l(
                            "Check the days and times. Blocks cannot overlap.",
                            "Confira dias e horários. Os blocos não podem se sobrepor.")
                        : l("Check the target and daily total.", "Confira a meta e o total diário.")
                ).foregroundStyle(Color.rose)
            }
            HStack {
                if let next = removed {
                    Button(l("Remove", "Remover"), role: .destructive) { commit(next) }
                }
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Save", "Salvar")) { commit(draft) }.keyboardShortcut(.defaultAction).disabled(
                    !draft.valid)
            }
        }.padding(22).frame(width: 466).onAppear {
            if let b = edit.block {
                name = b.title
                category = b.category ?? ""
                start = b.start
                end = b.end
                weekdays = b.weekdays
            } else if let h = edit.habit {
                name = h.name
                hours = h.lifetimeHours
                minutes = edit.log ? h.minutes[key, default: h.targetMinutes] : h.targetMinutes
            } else if let old = edit.budget {
                category = old.isEmpty ? options.first { original.budgets[$0] == nil } ?? "" : old
                minutes = original.budgets[category] ?? 60
            }
        }
    }
    private var blockFields: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Stepper(l("From ", "De ") + clockLabel(start), value: $start, in: 0...1435, step: 5)
                Spacer()
                Stepper(l("To ", "Até ") + clockLabel(end), value: $end, in: 5...1440, step: 5)
            }
            HStack {
                ForEach(1...7, id: \.self) { n in
                    let title = uiLocale.calendar.shortWeekdaySymbols[n - 1]
                    Toggle(
                        title,
                        isOn: Binding(
                            get: { weekdays.contains(n) },
                            set: { on in
                                if on { weekdays.insert(n) } else { weekdays.remove(n) }
                            })
                    ).toggleStyle(.button)
                }
            }
            Button(l("Every day", "Todos os dias")) { weekdays = Set(1...7) }
        }
    }
}

private struct RoutinePatterns: View {
    @ObservedObject var model: Monitor
    let plan: Routine
    let change: ((inout Routine) -> Void) -> Void
    @State private var insight: RoutineInsights?
    @State private var failure = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let insight {
                outlook(insight)
                focusHours(insight)
                if let hour = plan.suggestion(insight.hours) {
                    focusOffer(hour)
                }
                if plan.feedback != nil {
                    Button(l("Reset suggestion preferences", "Redefinir preferências de sugestões")) {
                        change { $0.resetFeedback() }
                    }.buttonStyle(.link)
                }
                changes(insight)
                associations(insight)
            } else if failure.isEmpty {
                ProgressView()
            } else {
                Text(failure).foregroundStyle(Color.rose)
            }
        }.task(id: model.revision) {
            let db = model.store
            let minutes = model.focus
            let task = Task.detached(priority: .utility) { try RoutineInsights(store: db, focus: minutes) }
            do {
                let value = try await withTaskCancellationHandler {
                    try await task.value
                } onCancel: {
                    task.cancel()
                }
                guard !Task.isCancelled, model.unlocked else { return }
                insight = value
            } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }

    private func outlook(_ insight: RoutineInsights) -> some View {
        panel(l("Today’s outlook", "Previsão para hoje")) {
            HStack {
                stat(l("Recorded", "Registrado"), insight.observed.elapsed, "desktopcomputer")
                if let estimate = insight.prediction {
                    stat(
                        l("By end of day", "Até o fim do dia"),
                        estimate.lowerBound.elapsed + " – " + estimate.upperBound.elapsed, "sunset")
                }
            }
            hint(
                l(
                    "Adds the lowest and highest remaining use on previous matching weekdays. Requires three active days. Samples",
                    "Soma o menor e o maior uso restante no mesmo dia da semana. Requer três dias ativos. Amostras"
                ) + " · \(insight.forecastSamples)")
        }
    }
    private func focusHours(_ insight: RoutineInsights) -> some View {
        panel(l("Best focus hours", "Melhores horários de foco")) {
            if insight.hours.isEmpty {
                hint(l("No recurring focus window yet.", "Ainda não há um horário recorrente de foco."))
            }
            ForEach(insight.hours.prefix(4)) { hour in
                studioValue(
                    clockLabel(hour.id * 60) + " – " + clockLabel((hour.id + 1) * 60),
                    hour.mean.elapsed + " · \(hour.observed)/\(insight.samples) " + l("days", "dias"),
                    "scope")
            }
            hint(
                l(
                    "Mean focus per active matching weekday over eight weeks. Hours must have focus on at least two days.",
                    "Foco médio por dia ativo no mesmo dia da semana, em oito semanas. Cada horário exige foco em pelo menos dois dias."
                ))
        }
    }
    private func changes(_ insight: RoutineInsights) -> some View {
        panel(l("Routine changes", "Mudanças na rotina")) {
            if insight.shifts.isEmpty {
                hint(
                    l("No change meets the threshold yet.", "Nenhuma mudança atingiu o limite até agora."))
            }
            ForEach(insight.shifts.prefix(6)) { row in
                studioValue(
                    shiftName(row),
                    (row.delta > 0 ? "+" : "−") + abs(row.delta).elapsed + " · \(row.samples) "
                        + l("pairs", "pares"),
                    row.delta > 0 ? "arrow.up.right" : "arrow.down.right", .sky)
            }
            hint(
                l(
                    "Last 14 complete days versus the previous 14. Shows mean changes of 15 minutes or more across at least four matching weekday pairs.",
                    "Últimos 14 dias completos ante os 14 anteriores. Exibe variações médias de pelo menos 15 minutos em quatro ou mais pares de dias equivalentes."
                ))
        }
    }
    private func associations(_ insight: RoutineInsights) -> some View {
        panel(l("Habits and interruptions", "Hábitos e interrupções")) {
            if insight.habits.isEmpty {
                hint(l("More check-ins needed.", "Faltam registros para a comparação."))
            }
            ForEach(insight.habits) { row in
                Text(row.name).font(.headline)
                studioValue(
                    l("Target met", "Meta atingida") + " · \(row.counts[0]) " + l("days", "dias"),
                    clockLabel(row.firstUseMinutes[0]) + " · " + rate(row.complete), "checkmark.circle")
                studioValue(
                    l("Below target", "Abaixo da meta") + " · \(row.counts[1]) " + l("days", "dias"),
                    clockLabel(row.firstUseMinutes[1]) + " · " + rate(row.missed), "circle", .apricot)
            }
            hint(
                l(
                    "Median first use and interruptions per recorded hour over 28 days. Each group requires three days with at least 15 minutes recorded. Rest days are skipped. Associations cannot establish cause.",
                    "Mediana do primeiro uso e interrupções por hora registrada nos últimos 28 dias. Cada grupo requer três dias com pelo menos 15 minutos de uso. Folgas são excluídas. A relação não indica causa."
                ))
        }
    }

    private func focusOffer(_ hour: Int) -> some View {
        let now = Date()
        let weekday = now.formatted(.dateTime.locale(uiLocale).weekday(.wide))
        let title = l("Focus", "Foco")
        return panel(l("Try a weekly focus block", "Experimente um bloco semanal de foco")) {
            HStack {
                Text(
                    weekday.capitalized(with: uiLocale) + " · " + clockLabel(hour * 60) + " – "
                        + clockLabel((hour + 1) * 60)
                )
                .font(.headline)
                Spacer()
                Button(l("Dismiss", "Dispensar")) {
                    change { $0.respond(.dismiss, hour: hour, title: title, now: now) }
                }
                Button(l("Add to ideal day", "Adicionar ao dia ideal")) {
                    change { $0.respond(.accept, hour: hour, title: title, now: now) }
                }.buttonStyle(.borderedProminent)
            }
            hint(
                l(
                    "Based on recurring focus and your choices. Dismiss to hide this hour for two weeks. Leaving it unanswered lowers its priority.",
                    "Usa seu foco recorrente e suas escolhas. Dispensar oculta o horário por duas semanas. Ignorar reduz a prioridade."
                ))
        }
        .background(
            OfferExposure(hour: hour) {
                guard model.enabled, model.unlocked, !model.changingHistory, !model.preview,
                    plan.suggestion(insight?.hours ?? []) == hour, (try? model.store.routine()) == plan
                else { return }
                change { $0.respond(.skip, hour: hour, title: title, now: now) }
            })
    }

    private func rate(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(uiLocale)) + " / h"
    }
    private func shiftName(_ row: RoutineInsights.Shift) -> String {
        switch row.kind {
        case .firstUse: l("First use", "Primeiro uso")
        case .category: categoryName(row.name)
        case .app: model.apps[row.name]?.name ?? l("Application", "Aplicativo")
        }
    }
}

// Count only suggestions visible in the scroll viewport for at least ten seconds.
private struct OfferExposure: View {
    let hour: Int
    let skipped: () -> Void
    @State private var visible = false
    @State private var eligible = false
    var body: some View {
        GeometryReader { proxy in
            Color.clear.onChange(of: proxy.frame(in: .scrollView), initial: true) { _, frame in
                guard let bounds = proxy.bounds(of: .scrollView) else { return }
                let visible = bounds.intersection(CGRect(origin: .zero, size: frame.size))
                self.visible = frame.height > 0 && visible.height >= frame.height * 0.6
            }
        }.task(id: visible) {
            guard visible else { return }
            do {
                try await Task.sleep(for: .seconds(10))
                if NSApp.isActive && !Task.isCancelled { eligible = true }
            } catch {}
        }.onDisappear {
            if eligible { skipped() }
        }
    }
}

private struct WeekDraft: View {
    @ObservedObject var model: Monitor
    let day: Date
    let options: [String]
    let plan: Routine
    let save: (Routine) throws -> Void
    @State private var expanded = false
    @State private var priorities = [String]()
    @State private var category = ""
    @State private var days = Set<Int>()
    @State private var start = 540
    @State private var end = 1020
    @State private var duration = 60
    @State private var results = [IdealBlock]()
    @State private var status = ""
    @State private var request: UUID?
    @State private var generated = false
    private var draft: Routine {
        var next = plan
        next.blocks += results
        return next
    }
    private var available: [String] { options.filter { !priorities.contains($0) } }
    var body: some View {
        DisclosureGroup(l("Draft recurring blocks", "Sugerir blocos recorrentes"), isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                hint(
                    l(
                        "Choose up to seven priorities in order. Alternate one per day. The last two complete weeks inform the time. Otherwise use the first opening. Existing blocks and days off in the selected week are skipped.",
                        "Escolha até sete prioridades em ordem. O plano alterna uma por dia. O horário segue as últimas duas semanas completas ou a primeira vaga. Blocos existentes e descansos da semana selecionada ficam de fora."
                    ))
                if generated { review } else { fields.disabled(request != nil) }
                if !status.isEmpty { hint(status) }
            }.padding(.top, 12)
        }.padding(14).surface()
            .onAppear {
                days = model.workdays
                category = available.first ?? ""
                #if DEBUG
                    if model.preview, let view = ProcessInfo.processInfo.environment["CHRONA_DRAFT"] {
                        expanded = true
                        priorities = ["Development", "Design"]
                        category = available.first ?? ""
                        if view == "review" { request = UUID() }
                    }
                #endif
            }
            .onChange(of: day) { _, _ in reset() }
            .onChange(of: plan) { _, _ in reset() }
            .onChange(of: expanded) { _, open in if !open { reset() } }
            .task(id: request) { [id = request] in
                guard let id, request == id, model.unlocked else { return }
                await generate(id)
            }
    }
    private func reset() {
        results = []
        request = nil
        status = ""
        generated = false
    }
    private var fields: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker(l("Priority", "Prioridade"), selection: $category) {
                    ForEach(available, id: \.self) { key in Text(categoryName(key)).tag(key) }
                }
                Button(l("Add", "Adicionar")) {
                    priorities.append(category)
                    category = available.first ?? ""
                }.disabled(priorities.count >= 7 || category.isEmpty || !available.contains(category))
            }
            ForEach(priorities, id: \.self) { key in
                HStack {
                    Text(categoryName(key))
                    Spacer()
                    Button(l("Remove", "Remover")) {
                        priorities.removeAll { $0 == key }
                        category = key
                    }
                }
            }
            HStack {
                ForEach(1...7, id: \.self) { n in
                    Toggle(
                        uiLocale.calendar.shortWeekdaySymbols[n - 1],
                        isOn: Binding(
                            get: { days.contains(n) },
                            set: { flag in
                                if flag { days.insert(n) } else { days.remove(n) }
                            })
                    ).toggleStyle(.button)
                }
            }
            HStack {
                Stepper(l("From ", "De ") + clockLabel(start), value: $start, in: 0...1425, step: 15)
                Spacer()
                Stepper(l("To ", "Até ") + clockLabel(end), value: $end, in: 15...1440, step: 15)
                Spacer()
                Stepper("\(duration) min", value: $duration, in: 15...240, step: 15)
            }
            Button(l("Prepare draft", "Criar rascunho")) { request = UUID() }
                .disabled(days.isEmpty || priorities.isEmpty || start + duration > end)
        }
    }
    private var canSave: Bool {
        let cal = Calendar.current
        guard draft.valid, !results.isEmpty, let week = cal.dateInterval(of: .weekOfYear, for: day) else {
            return false
        }
        return results.allSatisfy { block in
            guard let weekday = block.weekdays.first,
                let date = cal.date(byAdding: .day, value: (weekday - cal.firstWeekday + 7) % 7, to: week.start)
            else { return false }
            return block.matchesClock(on: date, calendar: cal)
        }
    }
    private var review: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach($results) { $block in
                HStack {
                    let id = block.id
                    let weekday = block.weekdays.first ?? 1
                    Text(uiLocale.calendar.shortWeekdaySymbols[weekday - 1]).frame(width: 42, alignment: .leading)
                    TextField(l("Name", "Nome"), text: $block.title).textFieldStyle(.roundedBorder)
                    Stepper(
                        clockLabel(block.start) + " – " + clockLabel(block.end),
                        value: Binding(
                            get: { block.start },
                            set: {
                                block.start = $0
                                block.end = $0 + duration
                            }
                        ), in: start...(end - duration), step: 15)
                    Button {
                        results.removeAll { $0.id == id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .accessibilityLabel(l("Remove block", "Remover bloco"))
                }
            }
            if !results.isEmpty && !canSave {
                hint(l("Check names and time conflicts.", "Confira nomes e conflitos de horário."))
            }
            HStack {
                Button(l("Edit priorities", "Editar prioridades")) { reset() }
                Spacer()
                Button(l("Save recurring blocks", "Salvar blocos recorrentes")) {
                    do {
                        try save(draft)
                        reset()
                        expanded = false
                    } catch { status = error.localizedDescription }
                }.disabled(!canSave)
            }
        }
    }
    private func generate(_ id: UUID) async {
        let db = model.store
        let focus = model.focus
        let selection = priorities
        let weekdays = days
        let low = start
        let high = end
        let minutes = duration
        let work = Task.detached(priority: .userInitiated) { [plan, day] in
            let brief = try WeeklyBrief(store: db, focus: focus)
            return try brief.draft(
                for: day, plan: plan, priorities: selection, weekdays: weekdays, earliest: low, latest: high,
                duration: minutes)
        }
        defer { if id == request { request = nil } }
        do {
            var next = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, id == request, model.unlocked else { return }
            for i in next.indices { next[i].title = categoryName(next[i].title) }
            generated = !next.isEmpty
            results = next
            status =
                next.count < days.count
                ? l(
                    "Some days have no opening or are set aside for rest.",
                    "Alguns dias estão sem vaga ou reservados para descanso.") : ""
        } catch { if !Task.isCancelled { status = error.localizedDescription } }
    }
}
