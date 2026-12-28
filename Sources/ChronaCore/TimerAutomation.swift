import Foundation

/// Each manual timer action has its own local authorization and data selection.
public struct TimerAutomation: Equatable, Codable, Identifiable, Sendable {
    public enum Event: String, CaseIterable, Codable, Sendable { case started, saved }
    public enum Input: String, CaseIterable, Codable, Sendable { case none, totals, task }
    public let event: Event
    public let name: String
    public let input: Input
    public let project: String?
    public var id: Event { event }
    public var valid: Bool {
        PersonalRules.safeName(name) && (project?.isWorkLabel ?? true)
    }
    public init(event: Event, name: String, input: Input, project: String? = nil) throws {
        self.event = event
        self.name = name
        self.input = input
        self.project = project
        guard valid else { throw HistoryError.invalid }
    }

    public var scopes: [String] {
        switch input {
        case .none: ["timer.trigger"]
        case .totals: ["timer.trigger", "work.seconds", "work.billable"]
        case .task: ["timer.trigger", "work.seconds", "work.billable", "work.title", "work.project"]
        }
    }

    public func accepts(_ row: WorkEntry, at action: Event, manual: Bool) -> Bool {
        valid && manual && row.timed && action == event && (project == nil || project == row.project)
            && (action == .started ? row.seconds == 0 : row.seconds > 0)
    }

    public func payload(_ row: WorkEntry) throws -> Data? {
        guard accepts(row, at: event, manual: true) else { throw HistoryError.disabled }
        guard input != .none else { return nil }
        struct Message: Encodable {
            let version = 1
            let event: Event
            let seconds: Double
            let billable: Bool
            let title: String?
            let project: String?
        }
        let message = Message(
            event: event, seconds: (row.seconds * 1000).rounded() / 1000, billable: row.billable == true,
            title: input == .task ? row.title : nil, project: input == .task ? row.project : nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(message)
        guard data.count <= 4096 else { throw HistoryError.invalid }
        return data
    }
}

extension Store {
    public func auditTimerAutomation(_ automation: TimerAutomation, at now: Date = .now) throws {
        guard mode == .professional, automation.valid else { throw HistoryError.disabled }
        try db.write { db in
            try Self.recordAccess(
                db, client: "Shortcuts", operation: "timer." + automation.event.rawValue,
                permissions: automation.scopes, now: now)
        }
    }
}
