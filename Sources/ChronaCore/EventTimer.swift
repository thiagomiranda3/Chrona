import Foundation

/// One occurrence, held only while this instance of Professional is enabled.
public struct EventTimer: Identifiable, Sendable, Equatable {
    public let event: WorkEntry
    public let calendar: String
    public let item: String
    public var id: String { event.id }

    public init(event: WorkEntry, calendar: String, item: String) {
        self.event = event
        self.calendar = calendar
        self.item = item
    }

    public func canQueue(among existing: [Self], at now: Date) -> Bool {
        !calendar.isEmpty && !item.isEmpty && event.title.isWorkLabel && event.start > now
            && (1...86400).contains(event.seconds) && existing.count < 20
            && !existing.contains { $0.id == id || ($0.event.end > event.start && $0.event.start < event.end) }
    }

    /// Validate the whole selection against the live queue before publishing a single change.
    public enum QueueError: Error { case full, changed, conflict, project }

    public static func adding(
        _ selection: [Self], to existing: [Self], projects: [Project], at now: Date
    ) throws -> [Self] {
        guard !selection.isEmpty else { throw QueueError.changed }
        guard existing.count + selection.count <= 20 else { throw QueueError.full }
        var result = existing
        for slot in selection {
            let row = slot.event
            guard slot.canQueue(among: [], at: now), row.billable != true, row.planID == nil,
                row.tags == nil, row.team == nil, !row.timed
            else { throw QueueError.changed }
            guard row.project.isEmpty || projects.contains(where: { $0.id == row.project }) else {
                throw QueueError.project
            }
            guard slot.canQueue(among: result, at: now) else { throw QueueError.conflict }
            result.append(slot)
        }
        return result.sorted { $0.event.start < $1.event.start }
    }

    public func assigned(to project: String) -> Self {
        var row = event
        row.project = project
        return Self(event: row, calendar: calendar, item: item)
    }

    public func canStart(at now: Date, projects: [Project]) -> Bool {
        event.start <= now && now < event.end && now.timeIntervalSince(event.start) < 30
            && (event.project.isEmpty || projects.contains { $0.id == event.project })
    }

    public func matches(item: String, title: String, start: Date, end: Date) -> Bool {
        self.item == item && start == event.start && end == event.end
            && event.title == String(title.prefix(200)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
