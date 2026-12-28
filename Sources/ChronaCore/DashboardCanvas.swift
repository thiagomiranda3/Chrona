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
    public let style: BoardStyle?
    public init(
        canvas: DashboardCanvas, sections: [String], compact: Bool, accent: Int, extra: Double, rows: Int,
        stacked: Bool, style: BoardStyle? = nil
    ) {
        self.schema = 1
        self.canvas = canvas
        self.sections = sections
        self.compact = compact
        self.accent = accent
        self.extra = extra
        self.rows = rows
        self.stacked = stacked
        self.style = style
    }
    private var valid: Bool {
        let known = Set(["activity", "breakdown", "sessions", "comparison", "rhythm", "timer"])
        return schema == 1 && style?.valid != false && canvas.valid && (-1...0xffffff).contains(accent)
            && (0...5).contains(rows)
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

public struct BoardStyle: Codable, Equatable, Sendable {
    public enum Theme: String, Codable, CaseIterable, Sendable {
        case automatic, tide, orchid, amber, forest, sky, slate
        public var accent: Int? {
            switch self {
            case .automatic: nil
            case .tide: 0x06796c
            case .orchid: 0xc19aff
            case .amber: 0xe6a252
            case .forest: 0x317047
            case .sky: 0x316ec2
            case .slate: 0x92bed7
            }
        }
        public var dark: Bool? {
            switch self {
            case .automatic: nil
            case .tide, .forest, .sky: false
            default: true
            }
        }
    }
    public enum Plot: String, Codable, CaseIterable, Sendable { case gradient, solid, line }
    public enum Measure: String, Codable, CaseIterable, Sendable { case activity, focus, short }
    public var theme = Theme.automatic
    public var second = Theme.slate
    public var scheduled = false
    public var start = 7
    public var end = 19
    public var plot = Plot.gradient
    public var measure = Measure.activity
    public init() {}
    public var valid: Bool { (0...23).contains(start) && (0...23).contains(end) && (!scheduled || start != end) }
    public func active(hour: Int) -> Theme {
        guard scheduled, valid else { return theme }
        let inside = start < end ? (start..<end).contains(hour) : (hour >= start || hour < end)
        return inside ? theme : second
    }
    public static func read(_ data: Data) -> Self {
        guard data.count < 4096, let decoded = try? JSONDecoder().decode(Self.self, from: data), decoded.valid
        else { return Self() }
        return decoded
    }
    public func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
}

extension TimeBin {
    /// Partial first/last hours must not set the spacing of an entire axis.
    public static func axisLabels(_ bins: [TimeBin], limit: Int, calendar: Calendar = .current) -> [Int] {
        guard limit > 0, let first = bins.first, let last = bins.last else { return [] }
        if bins.count <= limit { return Array(bins.indices) }
        let step = max(1, Int(ceil(Double(bins.count) / Double(limit))))
        let span = last.end.timeIntervalSince(first.start)
        if bins.count >= 15, span < 3600 * Double(bins.count) {
            let minGap = span / Double(limit)
            let every = [60, 120, 180, 300, 600, 900, 1200, 1800, 3600, 7200, 10800, 14400, 21600]
                .first { Double($0) >= minGap } ?? 21600
            var indices = [Int]()
            for index in bins.indices {
                if let previous = indices.last, index - previous < step { continue }
                let parts = calendar.dateComponents([.hour, .minute, .second], from: bins[index].start)
                let seconds = (parts.hour ?? 0) * 3600 + (parts.minute ?? 0) * 60 + (parts.second ?? 0)
                if seconds % every == 0 { indices.append(index) }
            }
            if indices.count >= 3 { return indices }
        }
        return bins.indices.filter { $0 % step == 0 }
    }


    /// Preserve the time axis even if the alternate measure has no records.
    public static func measured(
        _ report: Report, interval: DateInterval?, isDay: Bool, measure: BoardStyle.Measure,
        calendar cal: Calendar = .current
    ) -> [Self] {
        measured(report, interval: interval, isDay: isDay, measure: measure, calendar: cal, checking: {})
    }

    public static func measured(
        _ report: Report, interval: DateInterval?, isDay: Bool, measure: BoardStyle.Measure,
        calendar cal: Calendar = .current, checking check: () throws -> Void
    ) rethrows -> [Self] {
        try check()
        guard measure != .activity, let first = report.sessions.first, let last = report.sessions.last else {
            return try series(report, interval: interval, isDay: isDay, calendar: cal, checking: check)
        }
        var spans = [(Date, Date, String)]()
        spans.append((first.start, first.start, ""))
        if measure == .focus {
            for (index, block) in report.focus.enumerated() {
                if index.isMultiple(of: 1024) { try check() }
                spans.append((block.start, block.end, "Focus"))
            }
        } else {
            for (index, visit) in report.sessions.enumerated() {
                if index.isMultiple(of: 1024) { try check() }
                guard visit.seconds < 60 else { continue }
                spans.append((visit.start, visit.end, report.appCategories[visit.app] ?? AppInfo.otherApps))
            }
        }
        spans.append((last.end, last.end, ""))
        return try series(spans, interval: interval, isDay: isDay, calendar: cal, checking: check) { $0 }
    }
}

public struct CardTemplate: Codable, Equatable, Sendable {
    public let schema: Int
    public let focus: Bool
    public let hours: Bool
    public let apps: Bool
    public let categories: Bool
    public let rows: Int
    public init(focus: Bool, hours: Bool, apps: Bool, categories: Bool, rows: Int) {
        self.schema = 1
        self.focus = focus
        self.hours = hours
        self.apps = apps
        self.categories = categories
        self.rows = rows
    }
    private var valid: Bool { schema == 1 && (1...15).contains(rows) }
    public static func read(_ data: Data) throws -> Self {
        guard data.count <= 1024, let value = try? JSONDecoder().decode(Self.self, from: data), value.valid,
            let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            fields.count == 6
        else { throw HistoryError.invalid }
        return value
    }
    public func export() throws -> Data {
        guard valid else { throw HistoryError.invalid }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

public enum CommunityBoard: String, CaseIterable, Sendable {
    case concentration, balance, rhythm
    public var layout: LayoutFile {
        var canvas = DashboardCanvas()
        canvas.enabled = true
        var style = BoardStyle()
        switch self {
        case .concentration:
            style.measure = .focus
            style.theme = .forest
            style.plot = .line
            canvas.tiles = [
                .init(.summary, y: 0), .init(.activity, y: 3, height: 6), .init(.sessions, y: 9),
                .init(.timer, y: 12),
            ]
        case .balance:
            style.theme = .orchid
            canvas.tiles = [
                .init(.summary, y: 0), .init(.apps, y: 3, width: 6), .init(.categories, x: 6, y: 3, width: 6),
                .init(.comparison, y: 10, height: 8),
            ]
        case .rhythm:
            style.theme = .tide
            style.measure = .short
            style.plot = .solid
            canvas.tiles = [.init(.rhythm, y: 0), .init(.activity, y: 3), .init(.hours, y: 8)]
        }
        return LayoutFile(
            canvas: canvas, sections: ["activity", "breakdown", "sessions"], compact: false,
            accent: -1, extra: 0, rows: 0, stacked: true, style: style)
    }
    public var card: CardTemplate {
        CardTemplate(
            focus: self != .rhythm, hours: self == .rhythm, apps: self == .balance,
            categories: self == .balance, rows: 4)
    }
}
