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
            && !existing.contains { $0.event.end > event.start && $0.event.start < event.end }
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
