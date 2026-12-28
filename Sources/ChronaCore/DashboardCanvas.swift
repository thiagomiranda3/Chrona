import Foundation

/// A presentation-only document. No app names, profile names, dates, settings grants or history.
public struct DashboardCanvas: Codable, Equatable, Sendable {
    public enum Panel: String, Codable, Sendable, CaseIterable {
        case summary, activity, apps, categories, hours, sessions, rhythm, timer, comparison
        public var minimumWidth: Double {
            switch self {
            case .summary, .comparison: 656
            case .rhythm, .sessions, .timer: 486
            case .activity: 452
            default: 305
            }
        }
        public var minimumRows: Int {
            switch self {
            case .summary, .sessions, .rhythm: 3
            case .activity: 5
            case .apps, .categories, .hours: 7
            case .timer: 4
            case .comparison: 6
            }
        }
    }
    public struct Tile: Codable, Identifiable, Equatable, Sendable {
        public let id: Panel
        public var x, y, width, height: Int
        public init(_ id: Panel, x: Int = 0, y: Int, width: Int = 12, height: Int? = nil) {
            self.id = id
            self.x = x
            self.y = y
            self.width = width
            self.height = height ?? id.minimumRows
        }
        public var valid: Bool {
            (0...9).contains(x) && (0...96).contains(y) && (3...12).contains(width) && width + x <= 12
                && (id.minimumRows...16).contains(height)
        }
    }
    public var enabled = false
    public var tiles: [Tile] = [
        Tile(.summary, y: 0), Tile(.activity, y: 3, height: 6), Tile(.apps, y: 9, width: 6),
        Tile(.categories, x: 6, y: 9, width: 6),
        Tile(.comparison, y: 16, height: 8),
    ]
    public init() {}
    public var valid: Bool {
        !tiles.isEmpty && tiles.count <= Panel.allCases.count && Set(tiles.map(\.id)).count == tiles.count
            && tiles.allSatisfy(\.valid)
    }
    public func position(_ id: Panel) -> Tile? { tiles.first { $0.id == id } }
    public mutating func adjust(_ tile: Tile) {
        guard tile.valid else { return }
        if let index = tiles.firstIndex(where: { $0.id == tile.id }) {
            tiles[index] = tile
        } else {
            tiles.append(tile)
        }
    }
    public static func read(_ data: Data) -> Self {
        guard data.count < 16384, let result = try? JSONDecoder().decode(Self.self, from: data), result.valid
        else { return Self() }
        return result
    }
    public func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
    /// Resolve collisions downwards. Compact windows widen cards that would truncate controls.
    public func placement(width: Double, row: Double = 44, gap: Double = 12, minimums: [Panel: Double] = [:])
        -> [Panel: CGRect]
    {
        guard valid, width > 0, width.isFinite, row > gap, gap >= 0 else { return [:] }
        let step = (width + gap) / 12
        var frames = [Panel: CGRect]()
        for tile in tiles.sorted(by: { a, b in
            if a.y != b.y { return a.y < b.y }
            if a.x != b.x { return a.x < b.x }
            return a.id.rawValue < b.id.rawValue
        }) {
            let w = min(width, max(tile.id.minimumWidth, Double(tile.width) * step - gap))
            let x = min(width - w, Double(tile.x) * step)
            let height = max(Double(tile.height) * row - gap, minimums[tile.id] ?? 0)
            var rect = CGRect(x: x, y: Double(tile.y) * row, width: w, height: height)
            for other in frames.values.sorted(by: { $0.maxY < $1.maxY }) {
                if rect.minX < other.maxX + gap - 0.01 && rect.maxX + gap > other.minX + 0.01
                    && rect.minY < other.maxY + gap - 0.01 && rect.maxY + gap > other.minY + 0.01
                {
                    rect.origin.y = other.maxY + gap
                }
            }
            frames[tile.id] = rect
        }
        return frames
    }
}

public struct LayoutFile: Codable, Equatable, Sendable {
    public let schema: Int
    public let canvas: DashboardCanvas
    public let sections: [String]
    public let compact: Bool
    public let accent: Int
    public let extra: Double
    public let rows: Int
    public let stacked: Bool
    public init(
        canvas: DashboardCanvas, sections: [String], compact: Bool, accent: Int, extra: Double, rows: Int,
        stacked: Bool
    ) {
        self.schema = 1
        self.canvas = canvas
        self.sections = sections
        self.compact = compact
        self.accent = accent
        self.extra = extra
        self.rows = rows
        self.stacked = stacked
    }
    private var valid: Bool {
        let known = Set(["activity", "breakdown", "sessions", "comparison", "rhythm", "timer"])
        return schema == 1 && canvas.valid && (-1...0xffffff).contains(accent) && (0...5).contains(rows)
            && (-32...240).contains(extra) && Set(sections).isSubset(of: known)
            && Set(sections).count == sections.count
    }
    public static func read(_ data: Data) throws -> Self {
        guard data.count <= 32768, let value = try? JSONDecoder().decode(Self.self, from: data), value.valid else {
            throw HistoryError.invalid
        }
        return value
    }
    public func export() throws -> Data {
        guard valid else { throw HistoryError.invalid }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(self)
    }
}
