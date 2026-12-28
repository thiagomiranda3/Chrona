import Foundation

/// A column is one local week. Leading and trailing cells are outside the selected year.
public struct ActivityYear: Sendable {
    public let dates: [Date]
    public let leading: Int
    public var columns: Int { (leading + dates.count + 6) / 7 }
    public let initial: Int

    public init(anchor: Date, calendar: Calendar = .current) {
        let year = calendar.dateInterval(of: .year, for: anchor)
        let start = year?.start ?? calendar.startOfDay(for: anchor)
        leading = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        var values = [start]
        if let year {
            while let previous = values.last,
                let next = calendar.date(byAdding: .day, value: 1, to: previous),
                next > previous && next < year.end
            {
                values.append(calendar.startOfDay(for: next))
            }
        }
        dates = values
        initial = values.lastIndex(where: { $0 <= anchor }) ?? 0
    }

    public func move(_ index: Int, days: Int) -> Int {
        let (value, overflow) = index.addingReportingOverflow(days)
        if overflow { return days < 0 ? 0 : dates.count - 1 }
        return min(dates.count - 1, max(0, value))
    }

    public func hit(x: Double, y: Double, width: Double, height: Double) -> Int? {
        guard x >= 0, x < width, y >= 0, y < height, width.isFinite, height.isFinite else { return nil }
        let column = min(columns - 1, Int(x / width * Double(columns)))
        let row = min(6, Int(y / height * 7))
        let value = column * 7 + row - leading
        return dates.indices.contains(value) ? value : nil
    }
}
