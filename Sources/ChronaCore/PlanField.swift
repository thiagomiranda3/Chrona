import Foundation

/// Typed task metadata. Deliberately kept out of entries, invoice lines and review packets.
public struct PlanField: Codable, Sendable, Identifiable, Equatable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case text, number, date, check, choice
    }
    public let id: UUID
    public var name: String
    public let kind: Kind
    public var value: String
    public var options: [String]

    public init(_ name: String, kind: Kind, value: String = "", options: [String] = []) {
        self.id = UUID()
        self.name = name
        self.kind = kind
        self.options = options
        switch kind {
        case .check: self.value = value.isEmpty ? "0" : value
        case .date: self.value = value.isEmpty ? String(Habit.key(.now)) : value
        default: self.value = value
        }
    }

    private static func label(_ text: String, limit: Int) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= limit
            && text.utf8.count <= limit * 8 && text.rangeOfCharacter(from: .controlCharacters) == nil
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    public var date: Date? {
        guard kind == .date, value.utf8.count == 8, let key = Int(value), Habit.validDate(key) else { return nil }
        return Calendar(identifier: .gregorian).date(
            from: DateComponents(year: key / 10000, month: key / 100 % 100, day: key % 100, hour: 12))
    }

    public var valid: Bool {
        guard Self.label(name, limit: 50), kind == .choice || options.isEmpty else { return false }
        switch kind {
        case .text: return Self.label(value, limit: 200)
        case .check: return value == "0" || value == "1"
        case .date: return date != nil
        case .number:
            return value.utf8.count <= 23
                && value.range(
                    of: #"\A-?[0-9]{1,15}(\.[0-9]{1,6})?\z"#, options: .regularExpression) != nil
        case .choice:
            return (1...25).contains(options.count) && options.allSatisfy { Self.label($0, limit: 60) }
                && Set(options.map(Self.normalized)).count == options.count && options.contains(value)
        }
    }

    public static func valid(_ fields: [Self]) -> Bool {
        fields.count <= 16 && fields.allSatisfy(\.valid) && Set(fields.map(\.id)).count == fields.count
            && Set(fields.map { normalized($0.name) }).count == fields.count
    }
}
