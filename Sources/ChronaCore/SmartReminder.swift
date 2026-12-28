import Foundation

public struct SmartReminder: Codable, Sendable, Identifiable, Equatable {
    public enum Target: String, CaseIterable, Codable, Sendable { case any, app, category }
    public let id: UUID
    public var message: String
    public var target: Target = .any
    public var match = ""
    public var weekdays = Set(1...7)
    public var minute = 540
    public var sustained = 0
    public var reveal = false
    public var enabled = true
    public var handled: Date?
    public var snooze: Date?

    public init(_ message: String = "") {
        id = UUID()
        self.message = message
    }

    public var valid: Bool {
        !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && message.count <= 140
            && message.rangeOfCharacter(from: .controlCharacters) == nil
            && !weekdays.isEmpty && weekdays.isSubset(of: Set(1...7))
            && (0..<1440).contains(minute) && (0...120).contains(sustained)
            && (target == .any ? match.isEmpty : !match.isEmpty && match != Confidential.id)
    }

    public func due(at now: Date, app: AppInfo, since start: Date, calendar cal: Calendar = .current) -> Bool {
        guard enabled, !app.ignored, app.id != Confidential.id, start <= now, valid,
            target == .any || match == (target == .app ? app.id : app.category),
            weekdays.contains(cal.component(.weekday, from: now)),
            handled.map({ !cal.isDate($0, inSameDayAs: now) }) ?? true,
            snooze.map({ now >= $0 }) ?? true
        else { return false }
        let clock = cal.dateComponents([.hour, .minute], from: now)
        guard let hour = clock.hour, let mins = clock.minute, hour * 60 + mins >= minute else { return false }
        return now.timeIntervalSince(max(start, cal.startOfDay(for: now))) >= Double(sustained * 60)
    }
}

extension Store {
    public func smartReminders() throws -> [SmartReminder] {
        guard mode == .personal else { throw ModeError.wrongHistory }
        let rules = try get("reminders.v1", [SmartReminder]())
        guard Self.validReminders(rules) else { throw HistoryError.invalid }
        return rules
    }

    static func validReminders(_ rules: [SmartReminder]) -> Bool {
        rules.count <= 20 && rules.allSatisfy(\.valid) && Set(rules.map(\.id)).count == rules.count
    }

    public func saveReminders(_ rules: [SmartReminder], replacing prior: [SmartReminder]) throws {
        guard mode == .personal else { throw ModeError.wrongHistory }
        guard Self.validReminders(rules) else { throw HistoryError.invalid }
        try db.write { db in
            guard try Self.value(db, "reminders.v1", [SmartReminder]()) == prior else {
                throw HistoryError.invalid
            }
            try Self.put(db, "reminders.v1", JSONEncoder().encode(rules))
        }
    }
}
