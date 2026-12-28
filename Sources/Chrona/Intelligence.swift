import AppKit
import ChronaCore
import SwiftUI
import UniformTypeIdentifiers

func studioDate(_ date: Date) -> String {
    date.formatted(.dateTime.locale(uiLocale).day().month(.abbreviated).year())
}
func studioValue(_ text: String, _ value: String, _ icon: String = "circle.fill", _ hue: Color = .sea) -> some View
{
    HStack(spacing: 10) {
        Image(systemName: icon).font(.system(size: 12)).foregroundStyle(hue).frame(width: 20)
        Text(text).lineLimit(2)
        Spacer()
        Text(value).monospacedDigit().fontWeight(.medium).multilineTextAlignment(.trailing).textSelection(.enabled)
    }
}
func hint(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
}
@MainActor func saveCard<V: View>(_ card: V, _ name: String) throws {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.png]
    panel.nameFieldStringValue = "Chrona-\(name).png"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    try cardData(card).write(to: url, options: .atomic)
}
@MainActor func cardData<V: View>(_ card: V) throws -> Data {
    let render = ImageRenderer(
        content: card.foregroundStyle(Color.ink).padding(32).frame(width: 960).background(Color.page).environment(
            \.locale, uiLocale))
    render.scale = 3
    guard let cg = render.cgImage,
        let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    else { throw CocoaError(.fileWriteUnknown) }
    return png
}

struct IntelligenceView: View {
    @ObservedObject var model: Monitor
    let data: Report
    let revision: Int
    let scope: UsageFilter?
    @State var profile: Behavior?
    @State var forecasting = false
    @State private var reviewing = false
    var body: some View {
        Picker(l("Analysis", "Análise"), selection: $forecasting) {
            Text(l("Attention", "Atenção")).tag(false)
            Text(l("Simulations", "Simulações")).tag(true)
        }.pickerStyle(.segmented).labelsHidden().frame(width: 310)
            #if DEBUG
                .onAppear {
                    if model.preview && ProcessInfo.processInfo.environment["CHRONA_SCENARIO"] != nil {
                        forecasting = true
                    }
                }
            #endif
        if data.sessions.isEmpty {
            hint(l("Choose a period with activity.", "Escolha um período com atividade."))
        } else if forecasting {
            ForecastView(model: model, data: data, scope: scope).id(revision)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                if let profile { content(profile) } else { ProgressView() }
            }
            .sheet(isPresented: $reviewing) {
                if let profile { DetourReview(model: model, analysis: profile) }
            }
            .task(id: revision) {
                reviewing = false
                profile = nil
                do {
                    let result = try await Behavior.analyze(data, apps: model.apps)
                    guard !Task.isCancelled else { return }
                    profile = result
                    #if DEBUG
                        if model.preview, ProcessInfo.processInfo.environment["CHRONA_DETOURS"] != nil,
                            result.detours > 0
                        {
                            reviewing = true
                        }
                    #endif
                } catch { if !Task.isCancelled { model.errorMessage = error.localizedDescription } }
            }
        }
    }
    @ViewBuilder func content(_ p: Behavior) -> some View {
        HStack {
            stat(l("Sustained focus", "Foco contínuo"), p.flow.elapsed, "scope")
            stat(
                l("Changes per hour", "Trocas por hora"),
                p.fragmented?.formatted(.number.precision(.fractionLength(1))) ?? "—", "arrow.triangle.swap")
            stat(l("Focus peak", "Pico de foco"), p.peak.map { "\($0)h" } ?? "—", "sun.max")
        }
        panel(l("Your attention profile", "Seu perfil de atenção")) {
            let ratio = Double(p.shortVisits) / Double(max(1, p.visits))
            studioValue(
                l("Visits under a minute", "Visitas de menos de um minuto"),
                ratio.formatted(.percent.precision(.fractionLength(1))), "bolt", .apricot)
            Track(ratio: ratio, color: .apricot)
            studioValue(
                l("Time in sustained blocks", "Tempo em blocos de foco"),
                (p.flow / max(data.total, 0.001)).formatted(.percent.precision(.fractionLength(1))), "scope")
            Track(ratio: p.flow / max(data.total, 0.001))
            hint(
                l(
                    "Flow is estimated from uninterrupted app or focus group blocks of at least \(model.focus) minutes. Switch rate uses at least ten recorded minutes.",
                    "O foco é estimado por blocos de pelo menos \(model.focus) min no mesmo app ou grupo. A taxa de trocas exige dez minutos de uso."
                ))
        }
        panel(l("How long until you return?", "Quanto tempo até você voltar?")) {
            hint(
                l(
                    "Average time away by the first app opened after leaving. Gaps end the sequence. Switching apps can be part of the same task.",
                    "Tempo médio até voltar, por primeiro app aberto após sair. Lacunas encerram a sequência. As trocas podem fazer parte da mesma tarefa."
                ))
            ForEach(p.returns.prefix(10)) { route in
                HStack {
                    AppBadge(id: route.id, model: model)
                    Spacer()
                    Text(
                        "\(route.count) " + (route.count == 1 ? l("return", "retorno") : l("returns", "retornos"))
                    ).foregroundStyle(Color.quiet)
                    Text(route.mean.elapsed).monospacedDigit().frame(width: 100, alignment: .trailing)
                }
            }
            if p.returns.isEmpty { hint(l("No completed returns.", "Nenhum retorno registrado.")) }
        }
        panel(l("Before a distraction", "Antes da distração")) {
            hint(
                l(
                    "Apps immediately before a switch to one you rated distracting. This describes a sequence, not a cause.",
                    "Apps que antecederam uma troca para algo marcado como distração. A sequência não indica causa."
                ))
            ForEach(p.preceding.keys.sorted { p.preceding[$0]! > p.preceding[$1]! }.prefix(10), id: \.self) {
                key in
                studioValue(model.apps[key]?.name ?? key, "\(p.preceding[key]!)×", "arrow.turn.down.right", .lilac)
            }
            if p.preceding.isEmpty {
                hint(
                    l(
                        "Rate apps in Applications to identify these transitions.",
                        "Classifique as distrações em Aplicativos para identificar essas trocas."))
            }
            studioValue(
                l("Continuous distractions ≥ 10 min", "Distrações contínuas ≥ 10 min"),
                "\(p.detours) · " + p.detourSeconds.elapsed, "hourglass", .apricot)
            if !p.longestDetours.isEmpty {
                Button(l("Review longest sequences…", "Ver sequências mais longas…")) { reviewing = true }
            }
        }
        panel(l("Rhythm and breaks", "Ritmo e pausas")) {
            studioValue(l("Midnight to 6 am", "Da meia-noite às 6h"), p.night.elapsed, "moon.stars", .lilac)
            studioValue(l("Longest continuous run", "Maior período sem pausa"), p.continuous.elapsed, "timer")
            studioValue(
                l("Runs of 90 min or more", "Períodos de 90 min ou mais"), String(p.longRuns), "cup.and.saucer",
                .apricot)
            hint(
                l(
                    "Consider a break after long runs. These signals cannot establish fatigue. Unusual days differ by more than 30 minutes and two standard deviations across at least seven active days.",
                    "Considere uma pausa após longos períodos. Esses sinais não diagnosticam fadiga. Dias atípicos diferem da média por mais de 30 min e dois desvios padrão em pelo menos sete dias ativos."
                ))
            ForEach(p.atypicalDays.prefix(20), id: \.self) { date in
                studioValue(
                    studioDate(date), data.daily[date, default: 0].elapsed, "chart.line.uptrend.xyaxis", .sky)
            }
        }
    }
}

private struct DetourReview: View {
    @ObservedObject var model: Monitor
    let analysis: Behavior
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    var body: some View {
        let rows = analysis.longestDetours
        VStack(alignment: .leading, spacing: 14) {
            Label(l("Distraction sequences", "Sequências de distração"), systemImage: "hourglass")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            hint(
                l(
                    "Review up to 20 of the longest stretches of 10 minutes or more in apps you rated distracting. Breaks and private activity end a stretch.",
                    "Veja até 20 períodos de 10 minutos ou mais em apps que você marcou como distração. Uma pausa ou atividade privada encerra o período."
                ))
            if rows.indices.contains(index) {
                let item = rows[index]
                HStack {
                    Button {
                        index -= 1
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel(l("Previous sequence", "Sequência anterior"))
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(index == 0)
                    Text("\(index + 1) / \(rows.count)").monospacedDigit()
                    Button {
                        index += 1
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .accessibilityLabel(l("Next sequence", "Próxima sequência"))
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(index + 1 >= rows.count)
                    Spacer()
                    Text(item.seconds.elapsed).font(.title2.bold()).monospacedDigit()
                }
                let format = Date.FormatStyle().day().month().year().hour().minute().locale(uiLocale)
                let end = Calendar.current.isDate(item.start, inSameDayAs: item.end)
                    ? item.end.formatted(.dateTime.hour().minute().locale(uiLocale)) : item.end.formatted(format)
                Text(item.start.formatted(format) + " – " + end).font(.headline)
                neighbor(l("Before", "Antes"), item.before)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 11) {
                        ForEach(ranking(item.apps), id: \.key) { pair in
                            HStack {
                                AppBadge(id: pair.key, model: model)
                                Spacer()
                                Track(ratio: pair.value / item.seconds, color: .apricot)
                                    .frame(width: 125).accessibilityHidden(true)
                                Text(pair.value.elapsed).monospacedDigit().frame(width: 82, alignment: .trailing)
                            }.accessibilityElement(children: .combine)
                        }
                    }.padding(12)
                }.frame(height: CGFloat(min(3, item.apps.count)) * 34 + 18).surface().id(item.id)
                neighbor(l("After", "Depois"), item.after)
            }
            HStack {
                hint(
                    l(
                        "Only adjacent activity inside your selection is shown.",
                        "Apenas atividades consecutivas dentro da seleção."))
                Spacer()
                Button(l("Close", "Fechar")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width: 535).background(Color.page)
    }
    private func neighbor(_ title: String, _ id: String?) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
            if let id {
                AppBadge(id: id, model: model)
            } else {
                Text(l("No activity recorded", "Sem atividade registrada")).foregroundStyle(.secondary)
            }
        }.frame(height: 26).accessibilityElement(children: .combine)
    }
}

struct Memories: View {
    @ObservedObject var model: Monitor
    let revision: Int
    @State private var snapshot: MemorySnapshot?
    private var milestones: [JournalEntry] { snapshot?.milestones ?? [] }
    private struct Request: Equatable {
        let revision: Int
        let focus: Int
    }
    private var request: Request { Request(revision: revision, focus: model.focus) }
    private struct Challenge: Equatable {
        let id: UUID?
        let hours, minutes, days: Int
        let enabled: Bool
    }
    private var challenge: Challenge {
        Challenge(id: snapshot?.id, hours: restGoal, minutes: distractionGoal, days: challengeDays, enabled: badges)
    }
    @State private var journalEdit: JournalEdit?
    private func correct(_ event: MemoryBook.ReturningInterest?) {
        model.attempt {
            let plan = try model.store.routine()
            var changed = plan
            if let event { changed.dismissReturn(event) } else { changed.resetReturns() }
            try model.store.saveRoutine(changed, replacing: plan)
            model.revision &+= 1
        }
    }
    @ViewBuilder private func returning(_ book: MemoryBook) -> some View {
        if !book.interests.isEmpty || book.hasDismissals {
            panel(l("Interests revisited", "Possíveis interesses retomados")) {
                hint(
                    l(
                        "At least 15 minutes on two earlier days, then another 15-minute day after 30 or more days below that mark. Gaps in tracking may affect this suggestion.",
                        "Pelo menos 15 minutos em dois dias anteriores e outro dia com 15 minutos após 30 ou mais dias abaixo desse tempo. Lacunas no registro podem influenciar a sugestão."
                    ))
                ForEach(book.interests) { event in
                    HStack {
                        studioValue(
                            categoryName(event.category),
                            studioDate(event.date) + " · " + String(event.gap) + l(" days", " dias"),
                            "arrow.uturn.backward")
                        Button(l("Not an interest", "Não é um interesse")) { correct(event) }
                    }
                }
                if book.hasDismissals {
                    Button(l("Restore dismissed suggestions", "Restaurar sugestões descartadas")) { correct(nil) }
                }
            }
        }
    }
    private var personalMilestones: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(milestones) { entry in
                Button {
                    journalEdit = JournalEdit(entry, existing: true)
                } label: {
                    studioValue(entry.text, studioDate(entry.start), "flag.fill", .sea)
                }.buttonStyle(HoverButton())
            }
            Button {
                let date = Date()
                journalEdit = JournalEdit(.init(.milestone, start: date, end: date.addingTimeInterval(1)))
            } label: {
                Label(l("Add milestone", "Adicionar marco"), systemImage: "plus")
            }
        }.sheet(item: $journalEdit) { JournalEditor(model: model, edit: $0) }
    }
    @AppStorage("challengeDays") var challengeDays = 7
    @AppStorage("badges") var badges = false
    @AppStorage("restGoal") var restGoal = 8
    @AppStorage("distractionGoal") var distractionGoal = 30
    @State private var result: (key: Challenge, balance: MemorySnapshot.Balance)?
    var body: some View {
        Group {
            if let book = snapshot?.book {
                if previewBalance { balancePanel }
                HStack {
                    stat(l("Active days", "Dias ativos"), String(book.daily.count), "calendar")
                    stat(
                        l("First recorded day", "Primeiro registro"),
                        book.daily.keys.min().map(studioDate) ?? "—", "clock.arrow.circlepath")
                    stat(l("Apps rediscovered", "Apps redescobertos"), String(book.rediscovered.count), "sparkles")
                }
                panel(l("On this day", "Neste dia")) {
                    if book.anniversaries.isEmpty {
                        hint(
                            l(
                                "No activity on this date in previous years.",
                                "Não há registros nesta data nos anos anteriores."))
                    }
                    ForEach(book.anniversaries.keys.sorted(by: >), id: \.self) { day in
                        Text(studioDate(day)).bold()
                        ForEach(ranking(book.anniversaries[day]!), id: \.key) { item in
                            studioValue(model.apps[item.key]?.name ?? item.key, item.value.elapsed)
                        }
                    }
                }
                if !book.years.isEmpty { yearTimeline(book.years) }
                panel(l("Digital eras", "Fases digitais")) {
                    hint(
                        l(
                            "Consecutive months led by the same category. Figures show time in that category.",
                            "Meses seguidos com a mesma categoria na liderança e o tempo dedicado a ela."))
                    ForEach(book.eras.reversed()) { era in
                        HStack {
                            Circle().fill(shade(era.category)).frame(width: 10, height: 10)
                            Text(categoryName(era.category)).fontWeight(.medium)
                            Spacer()
                            Text(
                                era.id.formatted(.dateTime.locale(uiLocale).month().year()) + " – "
                                    + era.end.addingTimeInterval(-1).formatted(
                                        .dateTime.locale(uiLocale).month().year())
                            ).foregroundStyle(Color.quiet)
                            Text(era.seconds.elapsed)
                        }
                    }
                }
                panel(l("Milestones", "Marcos pessoais")) {
                    if !model.professional { personalMilestones }
                    if let day = book.topDay {
                        studioValue(
                            l("Most recorded time", "Maior tempo registrado"),
                            studioDate(day) + " · " + book.daily[day, default: 0].elapsed, "calendar")
                    }
                    if let block = book.longestFocus {
                        studioValue(
                            l("Longest focus", "Maior foco"),
                            studioDate(block.start) + " · " + block.duration.elapsed, "scope")
                    }
                    if let top = book.variety.max(by: { $0.value < $1.value }) {
                        studioValue(
                            l("Most different apps", "Maior variedade de apps"),
                            studioDate(top.key) + " · \(top.value) apps", "square.grid.2x2")
                    }
                    ForEach(book.milestones.keys.sorted(), id: \.self) { key in
                        studioValue(key, studioDate(book.milestones[key]!), "flag", .apricot)
                    }
                    ForEach(book.records.keys.sorted(), id: \.self) { key in
                        studioValue(
                            model.apps[key]?.name ?? key,
                            l("Day 100", "Dia 100") + " · " + studioDate(book.records[key]!), "medal", .apricot)
                    }
                    DisclosureGroup(l("First uses", "Primeiros usos")) {
                        ForEach(book.first.keys.sorted { book.first[$0]! > book.first[$1]! }, id: \.self) { key in
                            studioValue(model.apps[key]?.name ?? key, studioDate(book.first[key]!))
                        }
                    }
                }
                if !model.professional { returning(book) }
                panel(l("Back after 30 days", "Retornos após 30 dias")) {
                    ForEach(book.rediscovered.keys.sorted(), id: \.self) { key in
                        studioValue(
                            model.apps[key]?.name ?? key, studioDate(book.rediscovered[key]!),
                            "arrow.uturn.backward")
                    }
                    if book.rediscovered.isEmpty {
                        hint(l("No long absences yet.", "Nenhum retorno após ausência longa."))
                    }
                }
                panel(l("Dormant for 30+ days", "Sem uso há 30 dias ou mais")) {
                    ForEach(book.dormant, id: \.self) { key in
                        studioValue(
                            model.apps[key]?.name ?? key,
                            book.appSeconds[key, default: 0].elapsed + " · " + studioDate(book.lastUse[key]!),
                            "moon", .lilac)
                    }
                    if book.dormant.isEmpty {
                        hint(
                            l(
                                "All recorded apps were used recently.",
                                "Todos os apps registrados tiveram uso recente."))
                    }
                }
                if !previewBalance { balancePanel }
            } else {
                ProgressView()
            }
        }.task(id: request) { await load(request) }
        #if DEBUG
            .onAppear {
                if previewBalance { badges = true; showDays = true; restGoal = 5 }
            }
        #endif
    }

    @State private var showDays = false
    private var previewBalance: Bool {
        #if DEBUG
            model.preview && ProcessInfo.processInfo.environment["CHRONA_BALANCE"] != nil
        #else
            false
        #endif
    }
    private var balancePanel: some View {
        panel(l("Balance challenge", "Desafio de equilíbrio")) {
            Toggle(
                l("Show personal medals and streaks", "Mostrar medalhas e sequências pessoais"),
                isOn: $badges)
            if badges {
                Picker(l("Challenge length", "Duração do desafio"), selection: $challengeDays) {
                    ForEach([7, 14, 30, 90], id: \.self) { n in Text("\(n) " + l("days", "dias")).tag(n) }
                }.pickerStyle(.segmented)
                Stepper(
                    l("Daily screen limit", "Limite diário de uso") + " · \(restGoal)h", value: $restGoal,
                    in: 1...23)
                Stepper(
                    l("Distraction limit", "Limite de distrações") + " · \(distractionGoal) min",
                    value: $distractionGoal, in: 0...720, step: 5)
                if let result, result.key == challenge {
                    award(result.balance)
                    DisclosureGroup(l("Review days", "Conferir dias"), isExpanded: $showDays) {
                        ForEach(result.balance.days) { day in
                            balanceDay(day)
                        }
                    }
                    Button(l("Save share card", "Salvar cartão para compartilhar")) {
                        model.attempt { try saveCard(award(result.balance), "Balance") }
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        }.task(id: challenge) { await loadBalance(challenge) }
    }

    private func balanceDay(_ day: MemorySnapshot.Balance.Day) -> some View {
        let pass = !day.overTotal && !day.overDistraction
        let label: String
        if day.total == nil { label = l("No records", "Sem registros") }
        else if pass { label = l("Within limits", "Dentro dos limites") }
        else if day.overTotal && day.overDistraction { label = l("Both exceeded", "Acima dos dois limites") }
        else if day.overTotal { label = l("Screen limit exceeded", "Uso acima do limite") }
        else { label = l("Distraction limit exceeded", "Distrações acima do limite") }
        return HStack(spacing: 10) {
            Image(systemName: day.total == nil ? "minus.circle" : (pass ? "checkmark.circle.fill" : "arrow.up.circle"))
                .foregroundStyle(day.total == nil ? Color.quiet : (pass ? Color.sea : Color.apricot))
                .accessibilityHidden(true)
            Text(studioDate(day.id))
            Text(label).foregroundStyle(.secondary)
            Spacer()
            if let total = day.total {
                Text(l("Use", "Uso") + " · " + total.elapsed)
                Text(l("Distracting", "Distrações") + " · " + day.distracted.elapsed)
            }
        }.font(.callout).monospacedDigit().padding(.vertical, 4).accessibilityElement(children: .combine)
    }

    private func loadBalance(_ key: Challenge) async {
        guard !Task.isCancelled, key.enabled, let snapshot, key.id == snapshot.id else { return }
        do {
            let balance = try await snapshot.balance(days: key.days, hours: key.hours, minutes: key.minutes)
            guard !Task.isCancelled, key == challenge else { return }
            result = (key, balance)
        } catch {
            guard !Task.isCancelled, key == challenge else { return }
            model.errorMessage = error.localizedDescription
        }
    }

    private func load(_ key: Request) async {
        do {
            let page = try await model.store.memorySnapshot(focusMinutes: key.focus)
            guard !Task.isCancelled, key == request, model.revision == key.revision else { return }
            snapshot = page
        } catch {
            guard !Task.isCancelled, key == request, model.revision == key.revision else { return }
            model.errorMessage = error.localizedDescription
        }
    }
    private func yearTimeline(_ years: [MemoryBook.Year]) -> some View {
        panel(l("Through the years", "Ao longo dos anos")) {
            ForEach(years) { year in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(String(year.id)).font(.title2.bold())
                        Spacer()
                        Text("\(year.days) " + l("active days", "dias ativos") + " · " + year.seconds.elapsed)
                            .foregroundStyle(Color.quiet)
                    }
                    ForEach(Array(ranking(year.categories).prefix(3)), id: \.key) { row in
                        HStack {
                            Text(categoryName(row.key)).frame(width: 148, alignment: .leading)
                            Track(ratio: row.value / max(year.seconds, 1), color: shade(row.key))
                            Text(row.value.elapsed).monospacedDigit().frame(width: 90, alignment: .trailing)
                        }
                    }
                    ForEach(year.habits.keys.sorted(), id: \.self) { name in
                        studioValue(name, Double((year.habits[name] ?? 0) * 60).elapsed, "leaf", .sea)
                    }
                }
                if year.id != years.last?.id { Divider() }
            }
            hint(
                l(
                    "Top categories by recorded Mac time. Habit minutes are separate.",
                    "Principais categorias por uso do Mac. Minutos dos hábitos são contabilizados à parte."))
        }
    }
    private func award(_ balance: MemorySnapshot.Balance) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Chrona · " + l("Balance", "Equilíbrio"), systemImage: "leaf.fill").foregroundStyle(Color.sea)
                .font(.headline)
            Text("\(balance.wins) / \(challengeDays) " + l("days within limits", "dias dentro dos limites"))
                .font(
                    .title.bold())
            Text(l("Consecutive days", "Dias seguidos") + " · \(balance.streak)")
            if balance.missing > 0 {
                Text(l("Days without records", "Dias sem registros") + " · \(balance.missing)")
                    .foregroundStyle(.secondary)
            }
            HStack {
                ForEach([1, challengeDays / 2, challengeDays * 3 / 4, challengeDays], id: \.self) { n in
                    Label("\(n)", systemImage: "medal.fill").foregroundStyle(
                        n <= balance.wins ? Color.apricot : Color.quiet)
                }
            }
            hint(
                l(
                    "Only completed days with recorded activity earn credit.",
                    "Só contam dias completos com atividade registrada."))
        }.padding(20).surface()
    }
}
