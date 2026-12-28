import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

extension StaffMember {
    var displayName: String { isLocal ? l("This Mac", "Este Mac") : name }
}

private struct MemberForm: View {
    @ObservedObject var model: Monitor
    let original: BusinessBook
    @State var member: StaffMember
    @State private var error = ""
    @State private var removing = false
    @State private var review: StaffReview?
    @State private var reading = false
    @State private var date = Date.now
    @Environment(\.dismiss) private var dismiss

    private var weekdays: some View {
        var cal = Calendar.current
        cal.locale = uiLocale
        let names = cal.shortStandaloneWeekdaySymbols
        let order = (0..<7).map { ($0 + cal.firstWeekday - 1) % 7 }
        return HStack(spacing: 5) {
            ForEach(order, id: \.self) { index in
                let selected = Binding<Bool>(
                    get: { member.weekdays.contains(index + 1) },
                    set: { on in
                        if on { member.weekdays.insert(index + 1) } else { member.weekdays.remove(index + 1) }
                    })
                Toggle(names[index], isOn: selected).toggleStyle(.button)
            }
        }
    }
    private var canRead: Bool {
        model.unlocked && model.professional && model.enabled && !model.preview && !model.changingHistory
            && !model.hub.locked && !member.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (original.roster.first(where: { $0.id == member.id })?.reported ?? []) == member.reported
    }
    private func read(signed: Bool) {
        guard canRead && !reading else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let url = panel.url, canRead else { return }
        member.name = member.name.trimmingCharacters(in: .whitespacesAndNewlines)
        member.role = member.role.trimmingCharacters(in: .whitespacesAndNewlines)
        reading = true
        error = ""
        Task {
            defer { reading = false }
            do {
                let key = signed ? try ReviewIdentity.key().publicKey.rawRepresentation : nil
                guard canRead else { return }
                let job = Task.detached(priority: .userInitiated) { [member, store = model.store] in
                    try store.staffReview(file: url, person: member, approver: key)
                }
                let item = try await job.value
                if canRead { review = item }
            } catch {
                self.error =
                    signed
                    ? l(
                        "Use an approval signed on this Mac for an authorized contributor with this exact name.",
                        "Use uma aprovação assinada neste Mac para um colaborador autorizado com este nome exato.")
                    : l(
                        "Choose an approved unsigned review. Check the person's name and availability.",
                        "Escolha uma revisão aprovada sem assinatura. Confira nome e disponibilidade.")
            }
        }
    }

    private func save(remove: Bool = false) {
        member.name = member.name.trimmingCharacters(in: .whitespacesAndNewlines)
        member.role = member.role.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try model.updateBusiness(original) { try $0.configure(member, removing: remove) }
            dismiss()
        } catch { self.error = workMessage(error) }
    }

    @ViewBuilder private var totals: some View {
        Divider()
        Text(l("Reported time", "Horas informadas")).font(.headline)
        if let first = member.reported.first, let last = member.reported.last {
            let total = member.reported.reduce(0.0) { $0 + Double($1.milliseconds) / 1000 }
            Text(first.date + " – " + last.date + "  ·  " + total.elapsed).monospacedDigit()
        }
        HStack {
            Menu(l("Import totals…", "Importar totais…")) {
                Button(l("Signed approval…", "Aprovação assinada…")) { read(signed: true) }
                Button(l("Unsigned approval…", "Aprovação sem assinatura…")) { read(signed: false) }
            }.fixedSize().disabled(!canRead)
            if reading { ProgressView().controlSize(.small) }
            if !member.reported.isEmpty {
                Button(l("Clear totals", "Limpar totais")) { try? member.replaceTotals(with: nil) }
            }
        }
        hint(
            l(
                "Enter the person's name before importing. Review new days and conflicts before saving.",
                "Preencha o nome antes de importar. Confira dias novos e conflitos antes de salvar."
            ))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label(l("Availability", "Disponibilidade"), systemImage: "person.crop.circle").sectionTitle()
            Form {
                if member.isLocal {
                    Text(member.displayName).bold()
                } else {
                    TextField(l("Name", "Nome"), text: $member.name)
                }
                TextField(l("Role", "Função"), text: $member.role)
                TextField(
                    l("Minutes per day", "Minutos por dia"), value: $member.minutes,
                    format: .number.grouping(.never))
            }
            weekdays
            HStack {
                DatePicker(l("Day off", "Folga"), selection: $date, displayedComponents: .date)
                Button(l("Add", "Adicionar")) { member.daysOff.insert(StaffMember.dayKey(date)) }
                if !member.daysOff.isEmpty {
                    Menu(l("Remove", "Remover") + " (\(member.daysOff.count))") {
                        ForEach(member.daysOff.sorted(), id: \.self) { day in
                            Button(day) { member.daysOff.remove(day) }
                        }
                    }.fixedSize()
                }
            }
            if !member.isLocal { totals }
            if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            HStack {
                if let previous = original.roster.first(where: { $0.id == member.id && !$0.isLocal }) {
                    Button(l("Remove person", "Remover pessoa"), role: .destructive) { removing = true }
                        .disabled(original.plans.contains { $0.member == member.id })
                        .help(l("Reassign tasks before removal", "Reatribua as tarefas antes de remover"))
                        .confirmationDialog(
                            l("Remove person and reported totals?", "Remover pessoa e totais informados?"),
                            isPresented: $removing
                        ) {
                            Button(l("Remove", "Remover"), role: .destructive) {
                                member = previous
                                save(remove: true)
                            }
                        }
                }
                Spacer()
                Button(l("Cancel", "Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l("Save", "Salvar")) { save() }.keyboardShortcut(.defaultAction)
                    .disabled(
                        !(0...1440).contains(member.minutes) || member.role.count > 80 || member.name.count > 80
                            || (!member.isLocal
                                && member.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    )
            }
        }.padding(22).frame(width: 465).background(Color.page).disabled(reading)
            .sheet(item: $review) { staged in
                StaffReviewView(model: model, original: original, review: staged) {
                    review = nil
                    dismiss()
                }
            }
            #if DEBUG
                .onAppear {
                    guard model.preview, ProcessInfo.processInfo.environment["CHRONA_STAFF"] == "review" else {
                        return
                    }
                    let raw = """
                        {"version":1,"title":"Studio","decision":"approved","days":[
                        {"date":"2026-01-05","milliseconds":3600000,"billable":1800000},
                        {"date":"2026-01-06","milliseconds":4200000,"billable":2400000}]}
                        """
                    if let old = try? SheetReview.read(Data(raw.utf8)) { try? member.replaceTotals(with: old) }
                    let incoming = raw.replacingOccurrences(of: "3600000", with: "5000000")
                    .replacingOccurrences(of: "2026-01-06", with: "2026-01-07")
                    review = try? model.store.staffReview(data: Data(incoming.utf8), person: member, approver: nil)
                }
            #endif
    }
}

private struct MemberLoad: View {
    let row: StaffForecast.Load
    let edit: () -> Void
    private var usage: String {
        guard row.member.isLocal || row.reportedDays > 0, let value = row.utilization else { return "—" }
        return value.formatted(.percent.precision(.fractionLength(1)).locale(uiLocale))
    }
    @State private var details = false
    private var availability: String {
        if row.free < 0 { return (-row.free).elapsed + l(" over", " a mais") }
        return row.free.elapsed + l(" below capacity", " abaixo da capacidade")
    }
    private func metric(_ title: String, _ amount: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(Color.quiet)
            Text(amount).font(.headline).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    var body: some View {
        let missing = !row.member.isLocal && row.reportedDays == 0
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: row.member.isLocal ? "desktopcomputer" : "person").foregroundStyle(Color.lilac)
                Text(row.member.displayName).font(.headline).lineLimit(1)
                Text(row.member.role).foregroundStyle(Color.quiet).lineLimit(1)
                Spacer()
                Text(availability).foregroundStyle(row.free < 0 ? Color.rose : Color.sea).monospacedDigit()
                Button(l("Edit", "Editar"), action: edit).accessibilityHint(row.member.displayName)
            }
            Track(
                ratio: row.capacity > 0 ? row.expected / row.capacity : (row.expected > 0 ? 1 : 0),
                color: row.free < 0 ? .rose : .lilac
            )
            .frame(height: 6).accessibilityLabel(l("Expected load", "Carga prevista")).accessibilityValue(
                row.expected.elapsed)
            HStack {
                metric(l("Capacity", "Capacidade"), row.capacity.elapsed)
                metric(l("Logged", "Registrado"), missing ? "—" : row.logged.elapsed)
                metric(l("Upcoming", "A cumprir"), row.remaining.elapsed)
                metric(l("Expected", "Previsão"), row.expected.elapsed)
                metric(l("Billable share", "Uso faturável"), usage)
            }
            if !row.member.isLocal {
                hint(
                    missing
                        ? l(
                            "No reported hours. Forecast uses future blocks only.",
                            "Sem horas informadas. Previsão baseada apenas nos blocos futuros.")
                        : l("Days with reported totals · ", "Dias com totais informados · ")
                            + String(row.reportedDays))
            }
            DisclosureGroup(isExpanded: $details) {
                daily
            } label: {
                let over = row.days.filter(\.over).count
                HStack {
                    Text(l("Daily breakdown", "Detalhes por dia"))
                    if over > 0 {
                        Text(l("Days over capacity · \(over)", "Dias acima da capacidade · \(over)"))
                            .foregroundStyle(Color.rose)
                    }
                }.accessibilityElement(children: .combine)
            }
            #if DEBUG
                .onAppear {
                    if ProcessInfo.processInfo.arguments.contains("--preview"), row.member.isLocal,
                        ProcessInfo.processInfo.environment["CHRONA_DAILY_LOAD"] != nil
                    {
                        details = true
                    }
                }
            #endif
        }.padding(16).surface()
    }

    private var daily: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                column(l("Date", "Data"))
                column(l("Capacity", "Capacidade"))
                column(l("Logged", "Registrado"))
                column(l("Upcoming", "A cumprir"))
                column(l("Overrun", "Excedente"))
            }.font(.callout).foregroundStyle(.secondary)
            ForEach(row.days) { day in
                HStack {
                    column(day.id.formatted(.dateTime.weekday(.abbreviated).day().month().locale(uiLocale)))
                    column(day.capacity.elapsed)
                    column(day.logged?.elapsed ?? "—")
                    column(day.remaining.elapsed)
                    column(day.over ? (day.expected - day.capacity).elapsed : "—")
                        .foregroundStyle(day.over ? Color.rose : Color.quiet)
                }.monospacedDigit().accessibilityElement(children: .ignore)
                    .accessibilityLabel(daySummary(day))
            }
        }.padding(.vertical, 8)
    }

    private func column(_ value: String) -> some View {
        Text(value).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func daySummary(_ day: StaffForecast.Day) -> String {
        let logged = day.logged?.elapsed ?? l("No report", "Sem registro")
        let extra = day.over ? (day.expected - day.capacity).elapsed : "0"
        return [
            studioDate(day.id), l("Capacity ", "Capacidade ") + day.capacity.elapsed,
            l("Logged ", "Registrado ") + logged, l("Upcoming ", "A cumprir ") + day.remaining.elapsed,
            l("Overrun ", "Excedente ") + extra,
        ].joined(separator: ", ")
    }
}

struct StaffingView: View {
    @ObservedObject var model: Monitor
    let book: BusinessBook
    @State private var date = Date.now
    @State private var period = StaffForecast.Period.week
    @State private var forecast: StaffForecast?
    @State private var editing: StaffMember?
    @State private var directory = false
    private struct Request: Equatable {
        let date: Date
        let period: StaffForecast.Period
        let revision: Int
        let book: BusinessBook
        let running: String?
    }
    private func load(_ key: Request) async {
        let store = model.store
        do {
            let next = try await store.capacityForecast(
                book: key.book, anchor: key.date, period: key.period, running: key.running)
            if !Task.isCancelled, key == request {
                forecast = next
                #if DEBUG
                    if model.preview, ProcessInfo.processInfo.environment["CHRONA_DIRECTORY"] != nil {
                        directory = true
                    } else if model.preview, ProcessInfo.processInfo.environment["CHRONA_STAFF"] != nil {
                        editing = key.book.roster.first { !$0.isLocal }
                    }
                #endif
            }
        } catch { if !Task.isCancelled { model.errorMessage = workMessage(error) } }
    }
    private func move(_ interval: Int) {
        date = Calendar.current.date(byAdding: period.component, value: interval, to: date) ?? date
    }
    private var request: Request {
        Request(date: date, period: period, revision: model.revision, book: book, running: model.workTimer?.id)
    }

    private var month: Bool { period == .month }
    private var periodTitle: String {
        if month { return date.formatted(.dateTime.month(.wide).year().locale(uiLocale)) }
        guard let interval = Calendar.current.dateInterval(of: .weekOfYear, for: date) else {
            return studioDate(date)
        }
        return studioDate(interval.start) + " – " + studioDate(interval.end.addingTimeInterval(-1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Picker(l("Period", "Período"), selection: $period) {
                    Text(l("Week", "Semana")).tag(StaffForecast.Period.week)
                    Text(l("Month", "Mês")).tag(StaffForecast.Period.month)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Button {
                    move(-1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel(
                    month ? l("Previous month", "Mês anterior") : l("Previous week", "Semana anterior"))
                Text(periodTitle).fontWeight(.medium).fixedSize()
                Button {
                    move(1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel(month ? l("Next month", "Próximo mês") : l("Next week", "Próxima semana"))
                Button(l("Today", "Hoje")) { date = .now }
                Spacer()
                Menu {
                    Button(l("Enter manually…", "Preencher manualmente…")) { editing = StaffMember(name: "") }
                    Button(l("From Linear…", "Do Linear…")) { directory = true }
                } label: {
                    Label(l("Add person", "Adicionar pessoa"), systemImage: "person.badge.plus")
                }
                .disabled(book.roster.count >= 100)
            }
            if let forecast, forecast.period == period, date >= forecast.range.start, date < forecast.range.end {
                hint(
                    l(
                        "Across all workspaces. Expected hours combine recorded time and upcoming blocks. Billable share uses capacity for this period.",
                        "Todos os espaços. A previsão soma horas registradas e blocos futuros. O uso faturável considera a capacidade do período."
                    ))
                ForEach(forecast.loads) { row in MemberLoad(row: row) { editing = row.member } }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: request) { [key = request] in await load(key) }
        #if DEBUG
            .onAppear {
                if model.preview && ProcessInfo.processInfo.environment["CHRONA_CAPACITY"] == "month" {
                    period = .month
                }
            }
        #endif
        .sheet(isPresented: $directory) { LinearDirectoryView(model: model, book: book) }
        .sheet(item: $editing) { member in MemberForm(model: model, original: book, member: member) }
    }
}
