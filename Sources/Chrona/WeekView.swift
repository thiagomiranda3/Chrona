import ChronaCore
import SwiftUI

struct WeekView: View {
    @ObservedObject var model: Monitor
    @Binding var day: Date
    let plan: Routine
    let add: (Date) -> Void
    let edit: (IdealBlock) -> Void
    let update: (Routine) throws -> Void
    @State private var review: WeeklyPlan?
    @State private var failure = ""
    @State private var off = false
    @State private var start = Date.now
    @State private var end = Date.now
    @State private var periodError = ""
    @State private var selected: TimeOff?
    private let calendar = Calendar.current
    private var interval: DateInterval? { calendar.dateInterval(of: .weekOfYear, for: day) }

    private struct Request: Equatable {
        let week: DateInterval?
        let revision: Int
        let plan: Routine
    }
    private func load(_ key: Request) async {
        let store = model.store
        guard let interval = key.week else { return }
        let work = Task.detached(priority: .userInitiated) {
            let raw = try store.dashboard(interval)
            let apps = raw.apps.filter { !$0.ignored && $0.id != Confidential.id }
            let report = Report(Archive(apps: apps, sessions: raw.sessions), in: interval)
            return try WeeklyPlan(plan: key.plan, report: report, date: interval.start)
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            if !Task.isCancelled {
                review = result
                failure = ""
            }
        } catch is CancellationError { return } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    private func move(_ direction: Int) {
        if let next = calendar.date(byAdding: .weekOfYear, value: direction, to: day) { day = next }
    }
    private var controls: some View {
        HStack {
            Button {
                move(-1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel(l("Previous week", "Semana anterior"))
            if let interval {
                Text(studioDate(interval.start) + " – " + studioDate(interval.end.addingTimeInterval(-1)))
                    .font(.headline)
            }
            Button {
                move(1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .accessibilityLabel(l("Next week", "Próxima semana"))
            Spacer()
            Button(l("Last week", "Semana passada")) {
                day = calendar.date(byAdding: .weekOfYear, value: -1, to: .now) ?? .now
            }
            Button(l("Time off", "Descanso")) {
                start = day
                end = day
                periodError = ""
                off = true
            }
        }
    }

    private func slotRow(_ slot: WeeklyPlan.Slot) -> some View {
        let item = slot.block
        let clock = String(
            format: "%02d:%02d – %02d:%02d", item.start / 60, item.start % 60, item.end / 60, item.end % 60)
        return Button {
            edit(item)
        } label: {
            HStack(spacing: 12) {
                Capsule().fill(shade(item.category ?? "Development")).frame(width: 4, height: 30)
                Text(clock).font(.callout).monospacedDigit()
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.body.bold()).lineLimit(1)
                    Text(item.category.map(categoryName) ?? l("Any app", "Qualquer app"))
                        .font(.caption).foregroundStyle(Color.quiet)
                }
                Spacer()
                if slot.due > 0 {
                    Track(ratio: slot.matched / slot.due).frame(width: 78)
                    Text(slot.matched.elapsed + " / " + slot.due.elapsed).monospacedDigit().font(.callout)
                } else {
                    Text(l("Upcoming", "Agendado")).foregroundStyle(Color.faint)
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.quiet)
            }.padding(.vertical, 5).padding(.horizontal, 6)
        }.buttonStyle(HoverButton()).help(l("Edit weekly block", "Editar bloco semanal"))
    }

    private func dayRow(_ row: WeeklyPlan.Day) -> some View {
        let title = row.id.formatted(.dateTime.locale(uiLocale).weekday(.wide).day().month(.abbreviated))
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(calendar.isDateInToday(row.id) ? Color.sea : Color.ink)
                if row.planned > 0 {
                    Text(row.planned.elapsed).font(.callout).foregroundStyle(Color.quiet)
                }
            }.frame(width: 148, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                if row.resting {
                    Label(l("Rest day", "Descanso"), systemImage: "leaf").foregroundStyle(Color.sea)
                } else if row.slots.isEmpty {
                    Text(l("No blocks", "Sem blocos")).foregroundStyle(Color.faint)
                } else {
                    ForEach(row.slots) { slot in slotRow(slot) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if !row.resting {
                Button {
                    add(row.id)
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(l("Add block on ", "Adicionar bloco em ") + title)
                .help(l("Add weekly block", "Adicionar bloco semanal"))
            }
        }
    }

    private func summary(_ week: WeeklyPlan) -> some View {
        let percent = week.coverage?.formatted(.percent.precision(.fractionLength(0))) ?? "—"
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                stat(l("Planned", "Planejado"), week.planned.elapsed, "calendar")
                stat(l("Within plan", "Dentro do plano"), week.matched.elapsed, "checkmark.circle")
                stat(l("Elapsed coverage", "Do tempo decorrido"), percent, "chart.bar")
            }
            panel(
                week.interval.end <= .now
                    ? l("Week in review", "Revisão da semana") : l("Week plan", "Plano da semana")
            ) {
                HStack {
                    Label(
                        l("Other activity", "Outra atividade") + " · " + week.other.elapsed,
                        systemImage: "square.grid.2x2")
                    Spacer()
                    Label(
                        l("No record", "Sem registro") + " · " + week.missing.elapsed, systemImage: "circle.dotted"
                    )
                    Spacer()
                    Label(
                        l("Upcoming", "Por vir") + " · " + max(0, week.planned - week.due).elapsed,
                        systemImage: "clock")
                }.font(.callout)
                hint(
                    l(
                        "Comparisons use your current recurring plan and elapsed blocks only. Editing a block changes every selected weekday.",
                        "A comparação usa o plano recorrente atual e só o tempo já decorrido. A edição altera todos os dias selecionados."
                    ))
                ForEach(week.days) { item in
                    Divider()
                    dayRow(item)
                }
            }
        }
    }

    private func saveBreak() {
        var changed = plan
        let value = TimeOff(from: start, through: end)
        changed.breaks = (plan.breaks ?? []) + [value]
        guard changed.valid else {
            periodError = l(
                "Check the dates and avoid overlapping breaks.", "Confira as datas e evite períodos sobrepostos.")
            return
        }
        do {
            try update(changed)
            off = false
        } catch { periodError = error.localizedDescription }
    }
    private var breakSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(l("Plan time off", "Planejar descanso")).font(.title2.bold())
            hint(
                l(
                    "Includes both dates. Pauses Personal blocks, goal progress and scheduled reminders. Activity is still recorded.",
                    "Inclui as duas datas. Suspende blocos, progresso das metas e lembretes pessoais. O registro de atividade continua."
                ))
            DatePicker(l("From", "De"), selection: $start, displayedComponents: .date)
                .onChange(of: start) { if end < start { end = start } }
            DatePicker(
                l("Through", "Até"), selection: $end, in: calendar.startOfDay(for: start)...,
                displayedComponents: .date)
            if !periodError.isEmpty { Text(periodError).foregroundStyle(Color.rose) }
            HStack {
                Spacer()
                Button(l("Cancel", "Cancelar")) { off = false }.keyboardShortcut(.cancelAction)
                Button(l("Save", "Salvar")) { saveBreak() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 440)
    }
    @ViewBuilder private var breaks: some View {
        if let entries = plan.breaks, !entries.isEmpty {
            panel(l("Time off", "Descanso")) {
                ForEach(entries.sorted { $0.start < $1.start }) { value in
                    if let a = value.date(value.start), let b = value.date(value.end) {
                        HStack {
                            Text(studioDate(a) + " – " + studioDate(b))
                            Spacer()
                            Button(l("Remove…", "Remover…")) { selected = value }
                        }
                    }
                }
            }
        }
    }
    var body: some View {
        let key = Request(week: interval, revision: model.revision, plan: plan)
        VStack(alignment: .leading, spacing: 16) {
            controls
            if !failure.isEmpty { Text(failure).foregroundStyle(Color.rose) }
            breaks
            if let review, review.interval == interval {
                summary(review)
            } else if failure.isEmpty {
                ProgressView()
            }
        }
        .task(id: key) { await load(key) }
        .sheet(isPresented: $off) { breakSheet }
        .confirmationDialog(
            l("Remove this break?", "Remover este descanso?"),
            isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
            titleVisibility: .visible, presenting: selected
        ) { value in
            Button(l("Remove", "Remover"), role: .destructive) {
                var next = plan
                next.breaks?.removeAll { $0.id == value.id }
                if next.breaks?.isEmpty == true { next.breaks = nil }
                do { try update(next) } catch { failure = error.localizedDescription }
            }
        }
    }
}
