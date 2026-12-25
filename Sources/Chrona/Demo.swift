import ChronaCore
import Foundation

enum Demo {
    static func seed(_ db: Store) throws {
        let apps = [
            AppInfo("com.apple.dt.Xcode", "Xcode"), AppInfo("com.apple.Safari", "Safari"),
            AppInfo("com.apple.Terminal", "Terminal"), AppInfo("com.figma.Desktop", "Figma"),
            AppInfo("com.tinyspeck.slackmacgap", "Slack"),
        ]
        let cal = Calendar.current
        var rows: [Session] = []
        for offset in -45...0 {
            let date = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: Date()))!
            let count = cal.isDateInWeekend(date) ? 5 : 17
            for n in 0..<count {
                let start = date.addingTimeInterval(8 * 3600 + Double(n) * 1800)
                guard start < Date() else { continue }
                let app = apps[(n * n + n / 3 + abs(offset)) % 5]
                rows.append(
                    Session(app.id, start, min(Date(), start.addingTimeInterval(Double(1300 + n * 127 % 501)))))
            }
        }
        try db.restore(Archive(apps: apps, sessions: rows))
    }
}
