import ChronaCore
import SwiftUI

extension Monitor {
    private var allowPlanWatch: Bool {
        professional && enabled && !preview && unlocked && !hub.locked && canRegister && !changingHistory
    }

    func beginPlanWatch(first: PlanImport, token: String, database: String) throws {
        guard planWatch == nil, savedPlanGrant == nil, allowPlanWatch else { throw HistoryError.disabled }
        let watch = try PlanWatch(store: store, first: first, token: token, database: database)
        planWatch = watch
        planWatchExpiry = Task { [weak self, id = watch.id] in
            do { try await Task.sleep(for: .seconds(7200)) } catch { return }
            guard self?.planWatch?.id == id else { return }
            self?.endPlanWatch()
        }
    }

    func followPublicIssues(first: PlanImport, path: String) throws {
        guard allowPlanWatch, planWatch == nil, savedPlanGrant == nil, first.source.supportsPublicIssues else {
            throw HistoryError.disabled
        }
        let device = storage.device
        let grant = try SavedPlanSource(path: path, device: device, source: first.source)
        try store.configureRepository(grant, device: device)
        savedPlanGrant = grant
        do {
            planWatch = try PlanWatch(store: store, repository: grant, device: device, first: first)
        } catch {
            try revokePlanSource(grant)
            throw error
        }
    }

    func followProtectedSource(first: PlanImport, token: String, path: String, password: String) async throws {
        guard allowPlanWatch, planWatch == nil, savedPlanGrant == nil else { throw HistoryError.disabled }
        let current = store
        let device = storage.device
        let job = Task.detached(priority: .userInitiated) {
            let grant = try SavedPlanSource(
                source: first.source, token: token, destination: path, password: password, device: device)
            let access = try grant.unlock(password: password, device: device)
            return (grant, access)
        }
        let (grant, access) = try await withTaskCancellationHandler {
            try await job.value
        } onCancel: {
            job.cancel()
        }
        try Task.checkCancellation()
        guard allowPlanWatch, planWatch == nil, savedPlanGrant == nil, current === store, storage.device == device
        else { throw HistoryError.disabled }
        try store.configureRepository(grant, device: device)
        savedPlanGrant = grant
        do {
            planWatch = try PlanWatch(
                store: store, repository: grant, device: device, first: first, access: access)
        } catch {
            try revokePlanSource(grant)
            throw error
        }
    }

    func unlockPlanSource(_ grant: SavedPlanSource, password: String) async throws {
        guard allowPlanWatch, planWatch == nil, savedPlanGrant == grant else { throw HistoryError.disabled }
        let current = store
        let device = storage.device
        let job = Task.detached(priority: .userInitiated) { try grant.unlock(password: password, device: device) }
        let access = try await withTaskCancellationHandler {
            try await job.value
        } onCancel: {
            job.cancel()
        }
        try Task.checkCancellation()
        guard allowPlanWatch, planWatch == nil, savedPlanGrant == grant, store === current,
            storage.device == device
        else { throw HistoryError.disabled }
        planWatch = try PlanWatch(store: store, repository: grant, device: device, access: access)
        checkPlanWatch(.now)
    }

    func revokePlanSource(_ grant: SavedPlanSource) throws {
        guard enabled, professional, !preview, unlocked, !hub.locked, !changingHistory else {
            throw HistoryError.disabled
        }
        try store.configureRepository(grant, device: storage.device, revoke: true)
        endPlanWatch()
        savedPlanGrant = nil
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
        if planWatch == nil, let saved = savedPlanGrant, !saved.needsUnlock, now >= saved.next,
            now >= repositoryRetryAfter,
            allowPlanWatch, let active, active.app != Confidential.id, saved.device == storage.device
        {
            do {
                // A cancellation can leave our in-memory deadline behind the committed one.
                savedPlanGrant = try store.savedPlanSource()
                guard let grant = savedPlanGrant, grant.id == saved.id, now >= grant.next else { return }
                planWatch = try PlanWatch(store: store, repository: grant, device: storage.device, now: now)
            } catch {
                savedPlanGrant = nil
                errorMessage = l(
                    "Reopen Planner to check public issue access.",
                    "Reabra o planejamento para conferir o acesso às issues públicas.")
            }
        }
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
                if watch.repository != nil { savedPlanGrant = try store.savedPlanSource() }
                objectWillChange.send()
            } catch {
                guard !Task.isCancelled, planWatch?.id == watch.id else { return }
                endPlanWatch()
                if watch.repository != nil {
                    // A storage error before claiming the hour must not retry on every tracking tick.
                    repositoryRetryAfter = Date().addingTimeInterval(60)
                    savedPlanGrant = try? store.savedPlanSource()
                    errorMessage =
                        watch.source.name + " · "
                        + l(
                            "Check failed. Review access or disconnect in Planner.",
                            "Falha na consulta. Confira o acesso ou desconecte no planejamento.")
                    return
                }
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
                if let grant = watch.repository {
                    if grant.needsUnlock {
                        let next = model.savedPlanGrant?.next ?? grant.next
                        let status =
                            watch.fetching
                            ? l("Checking", "Consultando")
                            : l("Next check from ", "Próxima consulta a partir de ") + time(next)
                        Text(status).font(.callout).foregroundStyle(.secondary)
                    } else {
                        let label = watch.latest == nil ? l("Checking", "Consultando") : l("Hourly", "A cada hora")
                        Text(verbatim: label + " · " + grant.path).lineLimit(1).help(grant.path)
                            .font(.callout).foregroundStyle(.secondary)
                    }
                } else {
                    Text(
                        l("Checked ", "Consulta ") + time(watch.checked) + l(" · Ends ", " · Fim ")
                            + time(watch.expires)
                    )
                    .font(.callout).foregroundStyle(.secondary)
                }
            }.accessibilityElement(children: .combine)
            Spacer()
            if allowReview, watch.latest != nil {
                Button(l("Review results", "Ver resultados")) {
                    if watch.available(at: .now), let incoming = watch.latest { review(incoming) }
                }
            }
            if watch.repository?.needsUnlock == true {
                Button(l("Lock", "Bloquear")) { model.endPlanWatch() }
            }
            Button(l("Disconnect", "Desconectar")) {
                if let grant = watch.repository {
                    model.attempt { try model.revokePlanSource(grant) }
                } else {
                    model.endPlanWatch()
                }
            }
        }.padding(10).surface()
    }

    private func time(_ date: Date) -> String { date.formatted(.dateTime.locale(uiLocale).hour().minute()) }
}
