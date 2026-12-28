import ChronaCore
import Foundation
import Testing

@Test func yearKeyboardAndPointerReachEveryDayAndSkipPadding() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    for year in [2023, 2024, 2028] {
        for weekday in [1, 2, 7] {
            cal.firstWeekday = weekday
            let date = try #require(cal.date(from: DateComponents(year: year, month: 3, day: 10, hour: 15)))
            let yearGrid = ActivityYear(anchor: date, calendar: cal)
            #expect(yearGrid.dates.count == (year == 2023 ? 365 : 366))
            #expect(yearGrid.dates[yearGrid.initial] == cal.startOfDay(for: date))
            #expect(yearGrid.move(yearGrid.initial, days: -7) == yearGrid.initial - 7)
            #expect(yearGrid.move(2, days: -7) == 0)
            #expect(yearGrid.move(yearGrid.dates.count - 1, days: 7) == yearGrid.dates.count - 1)
            #expect(yearGrid.hit(x: -1, y: 0, width: 540, height: 70) == nil)
            #expect(yearGrid.hit(x: 540, y: 0, width: 540, height: 70) == nil)
            #expect(yearGrid.hit(x: 0, y: .nan, width: 540, height: 70) == nil)
            var hits = [Int]()
            for col in 0..<yearGrid.columns {
                for row in 0..<7 {
                    if let index = yearGrid.hit(
                        x: Double(col * 10 + 5), y: Double(row * 10 + 5),
                        width: Double(yearGrid.columns * 10), height: 70)
                    {
                        hits.append(index)
                        let actual = cal.component(.weekday, from: yearGrid.dates[index])
                        #expect(actual == (weekday - 1 + row) % 7 + 1)
                    }
                }
            }
            #expect(hits == Array(yearGrid.dates.indices))
        }
    }
}
