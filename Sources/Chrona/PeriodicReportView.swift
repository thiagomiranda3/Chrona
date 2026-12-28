import ChronaCore
import SwiftUI

extension Monitor {
    func refreshPeriodicReports() throws {
        let reports = try store.periodicReports()
        deliveries = reports
        deliveryRetry = .distantPast
        deliveryIssues = deliveryIssues.intersection(reports.map(\.id))
    }

    func scheduleReport(_ report: PeriodicReport, remove: Bool = false) throws {
        guard professional, enabled, !preview, unlocked, !hub.locked, !changingHistory else {
            throw HistoryError.disabled
        }
        if remove { deliveryJob?.cancel() }
        try store.configureReport(report, remove: remove)
        try refreshPeriodicReports()
    }

    func exportDueReports(_ now: Date) {
        guard professional, !deliveries.isEmpty, now >= deliveryRetry, deliveryJob == nil,
            !preview, !needsAuth || unlocked, !hub.locked, canRegister, !changingHistory
        else { return }
        let device = storage.device
        let due = deliveries.filter { $0.due <= now && $0.device == device }
        guard !due.isEmpty else {
            deliveryRetry = now.addingTimeInterval(300)
            return
        }
        let db = store
        let running = workTimer
        let job = Task.detached(priority: .utility) {
            var issues = Set<UUID>()
            for report in due {
                if Task.isCancelled { break }
                do { try db.deliverReport(report, device: device, at: now, running: running) } catch {
                    issues.insert(report.id)
                }
            }
            return issues
        }
        deliveryJob = job
        Task {
            let failed = await job.value
            deliveryJob = nil
            guard enabled, !changingHistory else { return }
            deliveryIssues = failed
            do { try refreshPeriodicReports() } catch { errorMessage = workMessage(error) }
            deliveryRetry = now.addingTimeInterval(failed.isEmpty ? 300 : 900)
        }
    }
}

extension PeriodicReport.Frequency {
    fileprivate var title: String {
        switch self {
        case .daily: l("Day", "Dia")
        case .weekly: l("Week", "Semana")
        case .monthly: l("Month", "Mês")
        }
    }
}

struct PeriodicReportView: View {
    @ObservedObject var model: Monitor
    let workspace: String?
    let client: String?
    let project: String?
    let filtered: Bool
    @State private var expanded = false
    @State private var frequency = PeriodicReport.Frequency.weekly
    @State private var proposal: PeriodicReport?
    @State private var example = ""
    @State private var message = ""

    private var projects: [String] {
        model.projects.filter {
            ($0.workspace ?? "") == workspace && $0.client == client && (project == nil || project == $0.id)
        }
        .map(\.id).sorted()
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
                if let workspace, let client, !client.isEmpty, !filtered, !projects.isEmpty {
                    schedule(workspace, client)
                } else {
                    hint(
                        l(
                            "Select one workspace and a named client. Clear team and tag filters to schedule a report.",
                            "Escolha um espaço e um cliente com nome. Limpe os filtros de equipe e etiqueta para agendar."
                        ))
                }
                if !message.isEmpty { Text(message).foregroundStyle(Color.rose) }
                ForEach(model.deliveries) { report in
                    Divider()
                    existing(report)
                }
            }.padding(.top, 10)
        } label: {
            Label(
                l("Scheduled reports", "Relatórios agendados") + " · \(model.deliveries.count)",
                systemImage: "calendar.badge.clock"
            )
            .fontWeight(.medium)
        }
        .padding(14).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        .onChange(of: frequency) { clear() }
        .onChange(of: workspace) { clear() }
        .onChange(of: client) { clear() }
        .onChange(of: project) { clear() }
        .onChange(of: filtered) { clear() }
        #if DEBUG
            .onAppear {
                if model.preview { expanded = ProcessInfo.processInfo.environment["CHRONA_REPORTS"] != nil }
            }
        #endif
    }

    @ViewBuilder private func schedule(_ workspace: String, _ client: String) -> some View {
        Picker(l("Completed period", "Período encerrado"), selection: $frequency) {
            ForEach(PeriodicReport.Frequency.allCases, id: \.self) { frequency in
                Text(frequency.title).tag(frequency)
            }
        }.pickerStyle(.segmented)
        Text(client + " · " + projects.joined(separator: ", ")).fontWeight(.medium)
        hint(
            l(
                "Save daily totals in seconds for these projects, including billable and non-billable time. Each CSV covers the most recent completed period, regardless of the dashboard dates. Empty periods are skipped.",
                "Salve totais diários em segundos para estes projetos, com tempo faturável e não faturável. Cada CSV cobre o último período completo, independentemente das datas do painel. Períodos vazios são ignorados."
            ))
        hint(
            l(
                "Files are readable by anyone with folder access. A synced folder can share them automatically.",
                "Quem tem acesso à pasta poderá ler os arquivos. Uma pasta sincronizada pode compartilhá-los automaticamente."
            ))
        Button(l("Choose folder and preview…", "Escolher pasta e conferir…")) {
            selectFolder(workspace, client)
        }.disabled(model.preview || model.changingHistory || !model.unlocked)
        if let proposal {
            Text(proposal.folder.path).textSelection(.enabled)
            hint(l("First due", "Primeira entrega") + " · " + displayDate(proposal.due) + " · " + proposal.zone)
            Text(l("Preview of the previous period", "Prévia do período anterior")).fontWeight(.medium)
            ScrollView([.horizontal, .vertical]) {
                Text(example).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            }.frame(height: 90)
            HStack {
                Button(l("Cancel", "Cancelar")) { clear() }
                Button(l("Authorize automatic CSV files", "Autorizar arquivos CSV automáticos")) {
                    do {
                        guard proposal.projects == projects, proposal.workspace == workspace,
                            proposal.client == client,
                            proposal.frequency == frequency, proposal.due > Date()
                        else { throw WorkError.stale }
                        try model.scheduleReport(proposal)
                        clear()
                    } catch {
                        message = l(
                            "Check the selection and existing schedules.",
                            "Confira a seleção e os agendamentos existentes.")
                    }
                }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func existing(_ report: PeriodicReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(report.client + " · " + report.frequency.title).fontWeight(.medium)
                Spacer()
                Button(l("Revoke", "Revogar"), role: .destructive) {
                    do { try model.scheduleReport(report, remove: true) } catch { message = workMessage(error) }
                }.disabled(model.preview)
            }
            hint(
                [report.workspace, report.projects.joined(separator: ", "), report.zone].filter { !$0.isEmpty }
                    .joined(separator: " · "))
            Text(report.folder.path).textSelection(.enabled).font(.caption)
            if model.deliveryIssues.contains(report.id) || report.device != model.storage.device {
                Text(
                    l(
                        "Pending. Check the original Mac, projects, folder and running timer.",
                        "Pendente. Verifique o Mac de origem, os projetos, a pasta e o cronômetro.")
                ).foregroundStyle(Color.rose)
            }
            if let date = report.checked {
                hint(displayDate(date) + " · " + (report.lastFile ?? l("No hours", "Sem horas")))
            }
            hint(l("Next due", "Próxima entrega") + " · " + displayDate(report.due))
        }
    }
    private func clear() {
        message = ""
        proposal = nil
        example = ""
    }
    private func selectFolder(_ workspace: String, _ client: String) {
        guard !model.preview, model.unlocked, model.enabled else { return }
        clear()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let folder = panel.url, model.unlocked, !model.changingHistory else {
            return
        }
        do {
            let proposal = try PeriodicReport(
                workspace: workspace, client: client, projects: projects, frequency: frequency,
                folder: ReportFolder(folder), device: model.storage.device)
            example =
                try model.store.reportPreview(proposal) ?? PeriodicReport.header + "\n"
                + l("No hours", "Sem horas")
            self.proposal = proposal
        } catch { message = l("Check the local folder and projects.", "Confira a pasta local e os projetos.") }
    }
}
