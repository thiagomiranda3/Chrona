import Foundation
import GRDB

/// Gaps in one person's scheduled blocks. Suggestions never count as saved work on their own.
public struct WorkBlockReview: Sendable {
    public struct Gap: Identifiable, Sendable {
        public let entry: WorkEntry
        public var id: Date { entry.start }
    }
    public let day: DateInterval
    public let cutoff: Date
    public let rows: [Gap]
    public let elapsed: TimeInterval
    public var available: TimeInterval { rows.reduce(0) { $0 + $1.entry.seconds } }
    fileprivate let blocks: [WorkCalendar.Slice]

    fileprivate init(day: DateInterval, blocks: [WorkCalendar.Slice], cutoff: Date, occupied: [WorkEntry]) throws {
        self.day = day
        self.cutoff = min(day.end, cutoff)
        self.blocks = blocks
        var elapsed = 0.0
        var result = [Gap]()
        var index = 0
        var last = day.start
        for slice in blocks {
            try Task.checkCancellation()
            let span = slice.interval
            guard slice.plan.member == nil, span.start >= last, span.end <= day.end, span.duration > 0,
                slice.block.start <= span.start, span.end <= slice.block.end
            else { throw WorkError.invalid }
            last = span.end
            guard span.start < self.cutoff else { break }
            elapsed += min(span.end, self.cutoff).timeIntervalSince(span.start)
            while index < occupied.count, occupied[index].end <= span.start { index += 1 }
            var end = index
            while end < occupied.count, occupied[end].start < span.end { end += 1 }
            let gaps = availableWork(
                event: span, day: day, entries: Array(occupied[index..<end]), until: self.cutoff)
            for gap in gaps where gap.duration >= 0.001 {
                var entry = slice.draft()
                entry.start = gap.start
                entry.end = gap.end
                entry.cleanLabels()
                result.append(Gap(entry: entry))
            }
        }
        rows = result
        self.elapsed = elapsed
    }
}

extension Store {
    private static func verifyBlocks(_ db: Database, slices: [WorkCalendar.Slice]) throws {
        let current = try value(db, "business", BusinessBook())
        let plans = Dictionary(current.plans.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var checked = Set<String>()
        for slice in slices where checked.insert(slice.plan.id).inserted {
            guard plans[slice.plan.id] == slice.plan, slice.plan.member == nil else { throw WorkError.stale }
        }
    }

    public func reviewBlocks(
        day: Date, blocks: [WorkCalendar.Slice], before cutoff: Date = .now, calendar: Calendar = .current
    ) async throws -> WorkBlockReview {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard let window = calendar.dateInterval(of: .day, for: day) else { throw WorkError.invalid }
        let selected = blocks.filter { $0.plan.member == nil }.sorted { $0.interval.start < $1.interval.start }
        try Task.checkCancellation()
        // Read all workspaces so a hidden project can never become a suggested free interval.
        let occupied = try await db.read { db in
            try Self.verifyBlocks(db, slices: selected)
            try Task.checkCancellation()
            return try Self.workRows(in: window, excluding: nil).fetchAll(db)
        }
        try Task.checkCancellation()
        return try WorkBlockReview(day: window, blocks: selected, cutoff: min(cutoff, Date()), occupied: occupied)
    }

    public func logBlocks(_ selection: Set<Date>, from review: WorkBlockReview, before cutoff: Date = .now)
        async throws
    {
        guard mode == .professional else { throw ModeError.wrongHistory }
        guard (1...200).contains(selection.count) else { throw WorkError.invalid }
        let selected = review.rows.filter { selection.contains($0.id) }
        guard selected.count == selection.count else { throw WorkError.invalid }
        let until = min(review.cutoff, cutoff, Date())
        let ids = Set(selected.compactMap { $0.entry.planID })
        try Task.checkCancellation()
        try await db.write { db in
            try Task.checkCancellation()
            try Self.verifyBlocks(db, slices: review.blocks.filter { ids.contains($0.plan.id) })
            let cursor = try Self.workRows(in: review.day, excluding: nil).fetchCursor(db)
            var busy = try cursor.next()
            for gap in selected {
                try Task.checkCancellation()
                let row = gap.entry
                guard row.valid(at: until), row.billable == false else { throw WorkError.invalid }
                while let other = busy, other.end <= row.start {
                    try Task.checkCancellation()
                    busy = try cursor.next()
                }
                if let other = busy, other.start < row.end { throw WorkError.overlap }
            }
            for gap in selected {
                try Task.checkCancellation()
                try gap.entry.insert(db)
            }
        }
    }
}
