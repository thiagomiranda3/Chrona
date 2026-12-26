import Foundation

public enum TrackingMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case personal, professional
    public var id: Self { self }
    public var namespace: String { self == .personal ? "" : ".professional" }
    public func location(relativeTo personal: URL = Store.location) -> URL {
        switch self {
        case .personal: personal
        case .professional: personal.deletingLastPathComponent().appending(path: "Professional/history.sqlite")
        }
    }
    public var syncExtension: String { self == .personal ? "chronasync" : "chronaworksync" }
    public func validate(_ archive: Archive) throws {
        guard (archive.mode ?? .personal) == self else { throw ModeError.wrongHistory }
    }
}

public enum ModeChoice: String, CaseIterable, Sendable, Identifiable {
    case personal, professional, both
    public var id: Self { self }
    public var modes: [TrackingMode] {
        switch self {
        case .personal: [.personal]
        case .professional: [.professional]
        case .both: TrackingMode.allCases
        }
    }
    public static func initial(saved: String?, hasPersonal: Bool, hasProfessional: Bool) -> Self? {
        if let saved { return Self(rawValue: saved) }
        if hasPersonal && !hasProfessional { return .personal }
        return nil
    }
}
public enum ModeError: LocalizedError {
    case wrongHistory
    public var errorDescription: String? {
        Locale.preferredLanguages.first?.hasPrefix("pt") == true
            ? "O histórico pertence a outro modo do Chrona." : "This history belongs to another Chrona mode."
    }
}

extension WorkSchedule {
    public func includes(_ date: Date, calendar: Calendar = .current) -> Bool {
        contains(weekday: calendar.component(.weekday, from: date), hour: calendar.component(.hour, from: date))
    }
    /// Earliest local hour where the schedule changes, including overnight shifts and DST.
    public func nextBoundary(after now: Date, calendar: Calendar = .current) -> Date? {
        guard start != end, !workdays.isEmpty else { return nil }
        let current = includes(now, calendar: calendar)
        var cursor = now
        for _ in 0..<194 {
            guard let next = calendar.dateInterval(of: .hour, for: cursor)?.end, next > cursor else { return nil }
            if includes(next, calendar: calendar) != current { return next }
            cursor = next
        }
        return nil
    }
}
