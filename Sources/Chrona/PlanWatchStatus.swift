import ChronaCore
import SwiftUI

extension Monitor {
    private var allowPlanWatch: Bool {
        professional && enabled && !preview && unlocked && !hub.locked && canRegister && !changingHistory
    }

    func beginPlanWatch(first: PlanImport, token: String, database: String) throws {
        guard planWatch == nil, allowPlanWatch else { throw HistoryError.disabled }
        let watch = try PlanWatch(store: store, first: first, token: token, database: database)
        planWatch = watch
        planWatchExpiry = Task { [weak self, id = watch.id] in
            do { try await Task.sleep(for: .seconds(7200)) } catch { return }
            guard self?.planWatch?.id == id else { return }
            self?.endPlanWatch()
        }
    }

    func endPlanWatch() {
        guard let watch = planWatch else { return }
        planWatchExpiry?.cancel()
        planWatchExpiry = nil
        planWatchJob?.cancel()
        planWatchJob = nil
        watch.close()
        planWatch = nil
    }

    func checkPlanWatch(_ now: Date) {
        guard let watch = planWatch else { return }
        guard allowPlanWatch && watch.available(at: now) else {
            endPlanWatch()
            return
        }
        guard planWatchJob == nil, watch.due(at: now), let active, active.app != Confidential.id else { return }
        planWatchJob = Task { [weak self] in
            guard let self, !Task.isCancelled, planWatch?.id == watch.id else { return }
            guard allowPlanWatch else {
                endPlanWatch()
                return
            }
            defer { if planWatch?.id == watch.id { planWatchJob = nil } }
            guard let interval = self.active, interval.app != Confidential.id else { return }
            do {
                try await watch.refresh()
                guard !Task.isCancelled, planWatch?.id == watch.id else { return }
                guard allowPlanWatch else {
                    endPlanWatch()
                    return
                }
                objectWillChange.send()
            } catch {
                guard !Task.isCancelled, planWatch?.id == watch.id else { return }
                endPlanWatch()
                errorMessage = l(
                    "Temporary planning checks stopped. Reconnect to try again.",
                    "As consultas temporárias do planejamento pararam. Reconecte para tentar novamente.")
            }
        }
    }
}

struct PlanWatchStatus: View {
    @ObservedObject var model: Monitor
    let watch: PlanWatch
    let allowReview: Bool
    let review: (PlanImport) -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Label(
                    watch.source.name + (watch.changed ? l(" · Changes", " · Alterações") : ""),
                    systemImage: "arrow.triangle.2.circlepath"
                ).font(.headline)
                Text(
                    l("Checked ", "Consulta ") + time(watch.checked) + l(" · Ends ", " · Fim ")
                        + time(watch.expires)
                )
                .font(.callout).foregroundStyle(.secondary)
            }.accessibilityElement(children: .combine)
            Spacer()
            if allowReview {
                Button(l("Review results", "Ver resultados")) {
                    if watch.available(at: .now), let incoming = watch.latest { review(incoming) }
                }
            }
            Button(l("Disconnect", "Desconectar")) { model.endPlanWatch() }
        }.padding(10).surface()
    }

    private func time(_ date: Date) -> String { date.formatted(.dateTime.locale(uiLocale).hour().minute()) }
}
