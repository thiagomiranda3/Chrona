import Foundation

/// A temporary read grant. Neither the key nor the responses are part of a portable history.
@MainActor
public final class PlanWatch {
    public let id = UUID()
    public let source: PlanImport.Source
    public let started: Date
    public let expires: Date
    public private(set) var checked: Date
    public private(set) var changed = false
    public private(set) var latest: PlanImport?
    public private(set) var fetching = false
    private var token: String
    private var database: String
    private let store: Store
    private var job: Task<PlanImport, Error>?
    private var next: Date

    public init(store: Store, first: PlanImport, token: String, database: String, now: Date = .now) throws {
        guard store.mode == .professional, first.source != .tasks else { throw HistoryError.disabled }
        _ = try PlanConnection.request(first.source, token: token, database: database, cursor: nil)
        self.store = store
        self.token = token
        self.database = database
        source = first.source
        latest = first
        started = now
        checked = now
        expires = now.addingTimeInterval(7200)
        next = now.addingTimeInterval(900)
    }

    public func close() {
        job?.cancel()
        job = nil
        latest = nil
        token = ""
        database = ""
        changed = false
        fetching = false
    }

    public func available(at now: Date) -> Bool {
        latest != nil && now >= started && now < expires
    }

    public func due(at now: Date) -> Bool {
        available(at: now) && !fetching && now >= next
    }

    public func reviewed(_ batch: PlanImport) {
        if batch == latest { changed = false }
    }

    public func refresh() async throws {
        try await refresh(clock: { Date() }) { source, token, database in
            try await PlanConnection.read(source, token: token, database: database)
        }
    }

    func refresh(
        clock: () -> Date, read: @escaping @Sendable (PlanImport.Source, String, String) async throws -> PlanImport
    )
        async throws
    {
        try Task.checkCancellation()
        let start = clock()
        guard available(at: start) else {
            close()
            throw HistoryError.disabled
        }
        guard due(at: start) else { return }
        try store.auditPlanRead(source, at: start)
        fetching = true
        next = start.addingTimeInterval(900)
        let request = Task { [source, token, database] in
            try Task.checkCancellation()
            return try await read(source, token, database)
        }
        job = request
        defer {
            fetching = false
            job = nil
        }
        do {
            let value = try await withTaskCancellationHandler {
                try await request.value
            } onCancel: {
                request.cancel()
            }
            try Task.checkCancellation()
            let end = clock()
            guard !request.isCancelled, available(at: end), end >= start, value.source == source
            else { throw HistoryError.disabled }
            changed = changed || latest != value
            latest = value
            checked = end
        } catch {
            close()
            throw error
        }
    }
}
