import ChronaCore
import SwiftUI

private func currency(_ amount: Double) -> String {
    amount.formatted(.currency(code: Locale.current.currency?.identifier ?? "USD").locale(uiLocale))
}
private func numeric(_ amount: Double) -> String {
    amount.formatted(.number.grouping(.never).precision(.fractionLength(0...6)).locale(uiLocale))
}
private func price(_ text: String) -> Double? {
    guard let value = try? Double(text, format: .number.locale(uiLocale), lenient: false),
        (0.01...1e10).contains(value)
    else { return nil }
    return value
}

struct PriceHistory: View {
    let item: LicenseCost
    let save: (LicenseCost) -> Void
    @State private var input = ""
    @State private var date = Calendar.current.startOfDay(for: Date())
    @State private var show = false
    private var effective: Date { Calendar.current.startOfDay(for: date) }
    private var rates: [LicenseCost.Change] { item.changes ?? [] }
    var body: some View {
        DisclosureGroup(l("Usefulness and price history", "Utilidade e histórico de preços"), isExpanded: $show) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(l("Usefulness", "Utilidade"))
                    Spacer()
                    ForEach(1...5, id: \.self) { n in
                        Button {
                            var next = item
                            next.usefulness = item.usefulness == n ? nil : n
                            save(next)
                        } label: {
                            Image(systemName: (item.usefulness ?? 0) >= n ? "star.fill" : "star")
                                .foregroundStyle(Color.apricot)
                        }.buttonStyle(.plain).accessibilityLabel("\(n) / 5")
                    }
                }
                studioValue(studioDate(item.start), currency(item.amount), "calendar")
                ForEach(rates) { rate in
                    HStack {
                        Text(studioDate(rate.date))
                        Spacer()
                        Text(currency(rate.amount))
                        Button {
                            date = rate.date
                            input = numeric(rate.amount)
                        } label: {
                            Image(systemName: "pencil")
                        }.accessibilityLabel(l("Edit", "Editar"))
                        Button {
                            var next = item
                            next.changes = rates.filter { $0.id != rate.id }
                            save(next)
                        } label: {
                            Image(systemName: "minus.circle")
                        }.accessibilityLabel(l("Remove price", "Remover preço"))
                    }
                }
                if item.cycle != .lifetime {
                    HStack {
                        DatePicker(
                            l("From", "A partir de"), selection: $date, in: ...Date(), displayedComponents: .date)
                        TextField("0", text: $input)
                            .accessibilityLabel(l("Price", "Preço")).frame(width: 96).textFieldStyle(.roundedBorder)
                        Button(l("Save price", "Salvar preço")) {
                            guard let amount = price(input), effective > item.start else { return }
                            var next = item
                            var list = rates.filter { $0.date != effective }
                            list.append(.init(effective, amount: amount))
                            next.changes = list.sorted { $0.date < $1.date }
                            save(next)
                            input = ""
                        }.disabled(price(input) == nil || effective <= item.start)
                    }
                    hint(
                        l(
                            "Changes affect renewals on or after this date. Use the pencil on the license to correct its initial price.",
                            "O reajuste vale para renovações a partir dessa data. Para corrigir o preço inicial, use o lápis da licença."
                        ))
                }
            }.padding(.top, 10)
        }
    }
}

struct EquipmentView: View {
    let gear: [Equipment]
    let seconds: [UUID: Double]
    let save: ([Equipment]) -> Void
    @State private var title = ""
    @State private var input = ""
    @State private var date = Calendar.current.startOfDay(for: Date())
    @State private var kind = Equipment.Kind.mac
    @State private var edit: UUID?
    @State private var removal: Equipment?
    private func clear() {
        title = ""
        input = ""
        date = .now
        edit = nil
    }
    private var next: Equipment {
        Equipment(
            title.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind,
            date: Calendar.current.startOfDay(for: date),
            amount: price(input) ?? 0, id: edit ?? UUID())
    }
    var body: some View {
        panel(l("Equipment and upgrades", "Equipamentos e melhorias")) {
            Picker(l("Type", "Tipo"), selection: $kind) {
                Text("Mac").tag(Equipment.Kind.mac)
                Text(l("Accessory", "Acessório")).tag(Equipment.Kind.accessory)
                Text(l("Upgrade", "Melhoria")).tag(Equipment.Kind.upgrade)
            }.pickerStyle(.segmented)
            HStack {
                TextField(l("Name", "Nome"), text: $title).textFieldStyle(.roundedBorder)
                DatePicker(l("Purchase", "Compra"), selection: $date, in: ...Date(), displayedComponents: .date)
                    .labelsHidden()
                Text(Locale.current.currency?.identifier ?? "USD")
                TextField("0", text: $input)
                    .accessibilityLabel(l("Price", "Preço")).textFieldStyle(.roundedBorder).frame(width: 88)
                Button(l("Save", "Salvar")) {
                    let value = next
                    save(gear.filter { $0.id != value.id } + [value])
                    clear()
                }.disabled(!next.valid(at: .now))
                if edit != nil { Button(l("Cancel", "Cancelar")) { clear() } }
            }
            hint(
                l(
                    "Each Mac uses all visible Personal hours kept since its purchase. Missing data raises the estimate. Chrona cannot separate hours from different computers in the same history.",
                    "Cada Mac usa todas as horas visíveis do modo Pessoal desde a compra. Lacunas aumentam a estimativa. O Chrona não separa computadores no mesmo histórico."
                ))
            ForEach(gear.sorted { $0.date > $1.date }) { item in
                Divider()
                HStack {
                    Image(
                        systemName: item.kind == .mac
                            ? "desktopcomputer" : item.kind == .upgrade ? "memorychip" : "keyboard"
                    )
                    .foregroundStyle(Color.sea)
                    Text(item.name).fontWeight(.medium)
                    Text(studioDate(item.date)).foregroundStyle(Color.quiet)
                    Spacer()
                    Text(currency(item.amount)).monospacedDigit()
                    Button {
                        edit = item.id
                        title = item.name
                        input = numeric(item.amount)
                        date = item.date
                        kind = item.kind
                    } label: {
                        Image(systemName: "pencil")
                    }.accessibilityLabel(l("Edit", "Editar"))
                    Button {
                        removal = item
                    } label: {
                        Image(systemName: "trash")
                    }.accessibilityLabel(l("Remove", "Remover"))
                }
                if item.kind == .mac {
                    let time = seconds[item.id, default: 0]
                    let value =
                        item.hourly(seconds: time).map { currency($0) + "/h" } ?? l("No hours", "Sem horas")
                    studioValue(time.elapsed, value, "clock")
                }
            }
        }.confirmationDialog(
            l("Remove this purchase?", "Excluir esta compra?"),
            isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }), presenting: removal
        ) { item in
            Button(item.name, role: .destructive) {
                save(gear.filter { $0.id != item.id })
                if edit == item.id { clear() }
            }
        }
    }
}

struct TechScenarios: View {
    let licenses: [LicenseCost]
    let gear: [Equipment]
    let apps: [String: AppInfo]
    @State private var removed = Set<String>()
    @State private var years = 3
    @State private var increase = 0
    @State private var percent = 100
    @State private var allowance = "0"
    private var budget: Double? {
        if allowance == "0" { return 0 }
        return price(allowance)
    }
    var body: some View {
        let totals = TechSpending(licenses: licenses, equipment: gear)
        panel(l("Spending by calendar year", "Gastos por ano")) {
            hint(
                l(
                    "Estimated charges through today, using your purchase dates and price history. Assumes continuous subscriptions.",
                    "Cobranças estimadas até hoje pelas datas das compras e reajustes registrados. Supõe assinaturas contínuas."
                ))
            if totals.years.isEmpty {
                hint(l("Add a license or purchase to begin.", "Adicione uma licença ou compra para começar."))
            }
            ForEach(totals.years) { year in
                HStack {
                    Text(String(year.id)).font(.headline)
                    Spacer()
                    Text(currency(year.total)).font(.title3.weight(.semibold)).monospacedDigit()
                }
                parts(year)
            }
        }
        panel(l("Compare future spending", "Comparar gastos futuros")) {
            hint(
                l(
                    "Select subscriptions to reduce in this simulation. The full plan and real subscriptions are unchanged.",
                    "Marque as assinaturas para reduzir na simulação. O plano original e as assinaturas reais ficam intactos."
                ))
            ForEach(licenses.filter { $0.cycle != .lifetime }) { item in
                Toggle(
                    isOn: Binding(
                        get: { removed.contains(item.id) },
                        set: { flag in
                            if flag { removed.insert(item.id) } else { removed.remove(item.id) }
                        })
                ) {
                    HStack {
                        Text(apps[item.id]?.name ?? item.id)
                        if let score = item.usefulness { Text("★ \(score)/5").foregroundStyle(Color.quiet) }
                        Spacer()
                        Text(currency(item.annual) + l("/yr", "/ano"))
                    }
                }
            }
            Stepper(
                l("Reduce selected plans", "Reduzir planos marcados") + " · \(percent)%", value: $percent,
                in: 0...100, step: 5)
            Stepper(
                l("Annual price change", "Reajuste anual") + " · \(increase)%", value: $increase, in: -50...100)
            HStack {
                Text(l("New purchases per year", "Compras por ano"))
                TextField("0", text: $allowance)
                    .accessibilityLabel(l("Annual purchase budget", "Orçamento anual de compras"))
                    .frame(width: 95).textFieldStyle(.roundedBorder)
                Spacer()
                Stepper("\(years) " + l("years", "anos"), value: $years, in: 1...20)
            }
            if let budget {
                projection(
                    totals.project(
                        years: years, growth: increase, purchases: budget, selected: removed, reduction: percent))
            } else {
                hint(l("Check the purchase budget.", "Confira o orçamento de compras."))
            }
        }
    }
    private func parts(_ year: TechSpending.Year) -> some View {
        let values = [year.subscriptions, year.purchases, year.equipment]
        let labels = [l("Subscriptions", "Assinaturas"), l("Licenses", "Licenças"), l("Hardware", "Equipamentos")]
        let colors: [Color] = [.sea, .sky, .lilac]
        return HStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { index in
                VStack(alignment: .leading, spacing: 6) {
                    Text(labels[index]).font(.callout).foregroundStyle(Color.quiet)
                    Text(currency(values[index])).monospacedDigit()
                    Track(ratio: values[index] / max(year.total, 0.01), color: colors[index])
                }
            }
        }
    }
    @ViewBuilder private func projection(_ rows: [TechSpending.Projection]) -> some View {
        let baseline = rows.reduce(0) { $0 + $1.standard }
        let projected = rows.reduce(0) { $0 + $1.adjusted }
        Divider()
        studioValue(l("Projected savings", "Economia projetada"), currency(baseline - projected), "leaf")
        Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 9) {
            GridRow {
                Text(l("Year", "Ano"))
                Text(l("Current", "Atual"))
                Text(l("Simulation", "Simulação"))
                Text(l("Savings", "Economia"))
            }.foregroundStyle(Color.quiet)
            ForEach(rows) { item in
                GridRow {
                    Text(String(item.id))
                    Text(currency(item.standard))
                    Text(currency(item.adjusted))
                    Text(currency(item.difference))
                }
            }
            GridRow {
                Text("Total")
                Text(currency(baseline))
                Text(currency(projected))
                Text(currency(baseline - projected))
            }.fontWeight(.semibold)
        }.monospacedDigit()
        hint(
            l(
                "Each year covers twelve months from today. Price changes start in year two, on subscriptions only.",
                "Cada ano cobre doze meses a partir de hoje. O reajuste começa no segundo ano e afeta apenas assinaturas."
            ))
    }
}
