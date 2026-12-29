import ChronaCore
import Foundation

enum Demo {
    static func seed(_ db: Store) throws {
        #if DEBUG
            if ProcessInfo.processInfo.environment["CHRONA_WINDOWS"] != nil {
                let ids = ["SkyRacers.exe", "wine", "wineloader", "com.valvesoftware.steam",
                           "com.codeweavers.CrossOverHelper.demo", "steamwebhelper.exe"]
                let games = ids.enumerated().map { index, id in
                    var app = AppInfo(id, index < 3 ? ids[0] : (index == 5 ? id : "Steam"), category: "Games")
                    app.automaticCategory = true
                    return app
                }
                let rows = ids.enumerated().map { index, id in
                    let start = Date.now.addingTimeInterval(Double(index - ids.count) * 1200)
                    return Session(id, start, start.addingTimeInterval(900))
                }
                try db.restore(Archive(apps: games, sessions: rows, mode: db.mode))
                return
            }
            if ProcessInfo.processInfo.environment["CHRONA_EMPTY"] == "1" { return }
        #endif
        var apps = [
            AppInfo("com.apple.dt.Xcode", "Xcode"), AppInfo("com.apple.Safari", "Safari"),
            AppInfo("com.apple.Terminal", "Terminal"),
            AppInfo("com.apple.Notes", "Notes", category: "Productivity"),
            AppInfo("com.tinyspeck.slackmacgap", "Slack"),
            AppInfo("com.apple.Preview", "Preview", category: "Design"),
        ]
        #if DEBUG
            if ProcessInfo.processInfo.environment["CHRONA_GOALS"] != nil || ProcessInfo.processInfo.environment["CHRONA_ASK"] != nil || ProcessInfo.processInfo.environment["CHRONA_SCENARIO"] != nil {
                apps[0].tags = "Studio, Mac"
                apps[1].tags = "Research, Mac"
                apps[2].tags = "Studio, Mac"
                apps[3].tags = "Research"
                apps[5].tags = "Studio"
            }
            if ProcessInfo.processInfo.environment["CHRONA_CATEGORIES"] != nil {
                apps[2] = AppInfo("fiction.tools", "Asset Browser", category: AppInfo.uncategorized)
                apps[3].category = AppInfo.uncategorized
                apps[4] = AppInfo("fiction.meeting", "Zoom Workplace", category: AppInfo.uncategorized)
                apps[5].category = AppInfo.uncategorized
            }
        #endif
        apps[0].rating = "Productive"
        apps[4].rating = "Distracting"
        let cal = Calendar.current
        var rows = [Session]()
        for offset in -56...0 {
            let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: Date()))!
            if offset != 0 && offset.isMultiple(of: 11) { continue }
            let count = cal.isDateInWeekend(day) ? 6 : 21
            for i in 0..<count {
                if i == 9 || i == 10 { continue }
                let start = day.addingTimeInterval(8 * 3600 + Double(i) * 1800)
                guard start < Date() else { continue }
                let n = abs(offset) * 123 + i * 37
                let duration = [1800, 1200, 1560, 790, 1650, 1790, 1420, 660, 1330][n % 9]
                let end = min(Date(), start.addingTimeInterval(Double(duration)))
                let app = [1, 0, 0, 3, 5, 1, 2, 0, 4, 3, 0, 5, 1][n % 13]
                let mid = min(end, start.addingTimeInterval(Double(240 + n % 400)))
                if i % 3 != 1 && mid < end {
                    rows.append(Session(apps[(app + 2) % 6].id, start, mid))
                    rows.append(Session(apps[app].id, mid, end))
                } else {
                    if i.isMultiple(of: 2), start.addingTimeInterval(125) < end {
                        let exit = start.addingTimeInterval(100)
                        let back = exit.addingTimeInterval(Double(3 + n % 6))
                        rows.append(Session(apps[app].id, start, exit))
                        rows.append(Session(apps[(app + 1) % apps.count].id, exit, back))
                        rows.append(Session(apps[app].id, back, end))
                    } else {
                        rows.append(Session(apps[app].id, start, end))
                    }
                }
            }
        }
        #if DEBUG
            if ProcessInfo.processInfo.environment["CHRONA_REVIEW"] == "1" {
                for (n, i) in rows.indices.reversed().prefix(8).enumerated() {
                    rows[i].reason = ["meeting", "checkpoint", "playback", "clock"][n % 4]
                }
            }
        #endif
        var projects = [Project]()
        if db.mode == .professional {
            projects = [
                Project("Atlas", client: "Orbit Studio", rate: 150, workspace: "Studio", budget: 500),
                Project("Aurora", client: "Lume", rate: 120),
                Project("Mobile", client: "Orbit Studio", rate: 180, workspace: "Studio"),
            ]
            rows.removeAll { $0.app == "com.apple.Notes" }
            for i in rows.indices {
                rows[i].project = ["Atlas", "Aurora", "Atlas", "Mobile", "Atlas", "Aurora", ""][i % 7]
            }
        }
        try db.restore(Archive(apps: apps, sessions: rows, projects: projects, mode: db.mode))
        #if DEBUG
            if let view = ProcessInfo.processInfo.environment["CHRONA_GOALS"], view != "new" {
                try db.set("goals", [
                    Goal("Focus", minutes: 120, period: "day", isLimit: false),
                    Goal("com.apple.Safari", minutes: 420, period: "week", isLimit: true)
                ])
                _ = try db.saveDailyLimit(selection: GoalSelection(scope: nil, subject: .tag("Studio")),
                    minutes: 75, rest: 30, mode: db.mode)
            }
            if db.mode == .professional
                && ["tasks", "planning", "timesheet"].contains(
                    ProcessInfo.processInfo.environment["CHRONA_PAGE"] ?? "")
            {
                let now = Date()
                var book = BusinessBook()
                var plan = WorkPlan("Interface audit", project: "Atlas", due: now, minutes: 90)
                plan.steps = ["Navigation", "Keyboard", "Contrast"]
                plan.checked = [0]
                if ProcessInfo.processInfo.environment["CHRONA_PLANNER"] == "fields" {
                    plan.fields = [
                        PlanField("Sprint", kind: .number, value: "14"),
                        PlanField("Status", kind: .choice, value: "Review", options: ["Draft","Review","Done"]),
                        PlanField("QA", kind: .check)
                    ]
                }
                book.plans = [plan, WorkPlan("Prototype", project: "Mobile", due: now, minutes: 45)]
                if ProcessInfo.processInfo.environment["CHRONA_PAGE"] == "planning" || ProcessInfo.processInfo.environment["CHRONA_BUDGET"] != nil {
                    if ProcessInfo.processInfo.environment["CHRONA_PLANNER"] == "capacity" || ProcessInfo.processInfo.environment["CHRONA_WEEK"] != nil {
                        let member = StaffMember(name:"Alex",role:"Design",minutes:30)
                        try book.configure(member)
                        book.plans[1].member = member.id
                    }
                    let today = Calendar.current.startOfDay(for: now)
                    let start = Calendar.current.date(byAdding: .day, value: -14, to: today)!.addingTimeInterval(9 * 3600)
                    try book.schedule(plan.id, at: start, minutes: 75, repeatEvery: .weekly, times: 4)
                    try book.schedule(book.plans[1].id, at: start.addingTimeInterval(14400), minutes: 45, repeatEvery: .daily, times: 18)
                }
                if let preview = ProcessInfo.processInfo.environment["CHRONA_PLANNER"], ["estimates", "accuracy"].contains(preview) {
                    book.plans.append(WorkPlan("Handoff", project: "Aurora", due: now, minutes: 45))
                    book.plans[1].minutes = 20
                    if preview == "accuracy" {
                        for i in book.plans.indices {
                            book.plans[i].done = true
                            book.plans[i].checked = Set(book.plans[i].steps.indices)
                            book.plans[i].blocks = nil
                        }
                    }
                    try db.saveWork(WorkEntry(title: "Prototype", project: "Mobile", start: now.addingTimeInterval(-15500),
                                              end: now.addingTimeInterval(-12800), planID: book.plans[1].id))
                }
                book.expenses = [Expense("Materials", project: "Atlas", date: now, amount: 12)]
                if ProcessInfo.processInfo.environment["CHRONA_PROFIT"] != nil {
                    var member = book.roster[0]
                    member.hourlyCost = 45
                    try book.configure(member)
                }
                if let code = ProcessInfo.processInfo.environment["CHRONA_PROFIT"], ["fee", "task"].contains(code) {
                    let start = cal.date(byAdding: .day, value: -8, to: now)!
                    try book.setFee(FixedFee(project: "Atlas", currency: Locale.current.currency?.identifier ?? "USD",
                                              amount: 2700, start: start, end: now))
                }
                var links: PlanFileEdit?
                if ProcessInfo.processInfo.environment["CHRONA_PLANNER"] == "files" {
                    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    defer { try? FileManager.default.removeItem(at: folder) }
                    let files = try ["Design review.txt", "Checklist.md"].map { name in
                        let file = folder.appending(path: name)
                        try Data("Sample".utf8).write(to: file)
                        return try PlanFile(url: file)
                    }
                    links = PlanFileEdit(planID: plan.id, replacing: [], with: files)
                }
                try db.saveBusiness(book, replacing: BusinessBook(), fileEdit: links)
                for (i, name) in ["Interface audit", "Accessibility review", "Prototype"].enumerated() {
                    let begin = now.addingTimeInterval(-Double(3 - i) * 3600)
                    try db.saveWork(
                        WorkEntry(
                            title: name, project: projects[i % projects.count].id, start: begin,
                            end: begin.addingTimeInterval(1800), timed: i != 1, billable: i != 1,
                            planID: i == 0 ? plan.id : nil, tags: i == 1 ? "Design" : "Review, Mac",
                            team: i == 1 ? "Studio" : "Core"))
                }
                if let gaps = ProcessInfo.processInfo.environment["CHRONA_AGENDA_GAPS"],
                    let block = book.plans.first?.blocks?.dropFirst().first {
                    let periods = gaps == "empty" ? [(0, 75)] : [(15, 25), (40, 60)]
                    for (from, to) in periods {
                        try db.saveWork(WorkEntry(title: "Review", project: "Mobile",
                            start: block.start.addingTimeInterval(Double(from) * 60),
                            end: block.start.addingTimeInterval(Double(to) * 60)))
                    }
                }
                if ProcessInfo.processInfo.environment["CHRONA_AUTOMATE"] != nil {
                    for offset in 1...5 {
                        let day = cal.date(byAdding: .day, value: -offset, to: now)!
                        let begin = cal.date(bySettingHour: 10, minute: 0, second: 0, of: day)!
                        try db.saveWork(WorkEntry(title: l("Client report", "Relatório do cliente"),
                            project: projects[0].id, start: begin, end: begin.addingTimeInterval(offset >= 4 ? 1500 : 900), team: "Core"))
                    }
                }
                if ProcessInfo.processInfo.environment["CHRONA_PLAN_CHANGES"] != nil {
                    let data = Data(#"{"results":[{"id":"a","title":"Initial review","minutes":90,"day":"2026-10-10"}]}"#.utf8)
                    let incoming = try PlanImport(data: data, source: .tasks)
                    try db.importPlans(incoming, selection: Set(incoming.items.map(\.id)), project: "Atlas",
                                       due: now, minutes: 30, expectedProjects: projects)
                }
                if ProcessInfo.processInfo.environment["CHRONA_SHEET"] == "2" {
                    let billed = try db.workEntries(in: nil).filter { $0.project == "Atlas" }
                    let mode = ProcessInfo.processInfo.environment["CHRONA_ACCOUNT"] ?? ""
                    let item = try Invoice(entries: billed, projects: projects, currency: mode.hasPrefix("books") ? "USD" : "BRL")
                    var next = book
                    try next.issue(item)
                    if !["draftReview","xeroDraft","booksPost","booksReview"].contains(mode) { try next.recordPayment(item.id, amount: 30) }
                    try db.saveBusiness(next, replacing: book)
                }
            }
        #endif
        if db.mode == .personal {
            let first = cal.date(byAdding: .day, value: -40, to: cal.startOfDay(for: Date()))!
            #if DEBUG
                var routine = Routine()
                routine.blocks = [
                    IdealBlock("Deep work", category: "Development", start: 480, end: 630),
                    IdealBlock("Reading", category: "Browsing", start: 660, end: 720),
                    IdealBlock("Design", category: "Design", start: 840, end: 960),
                ]
                routine.budgets = ["Development": 180, "Browsing": 90, "Design": 60]
                for (i, label) in ["Reading", "Guitar"].enumerated() {
                    var habit = Habit(label, start: first, target: 20 + 10 * i, hours: 12)
                    for n in 1...30 {
                        let k = Habit.key(cal.date(byAdding: .day, value: -n, to: Date())!)
                        if n % 7 == 0 {
                            habit.rest.insert(k)
                        } else if n % 6 != i {
                            habit.minutes[k] = n % 5 == 0 ? 10 : 40
                        }
                    }
                    if ProcessInfo.processInfo.environment["CHRONA_ROUTINE"] == "5" {
                        var target = Practice(i == 0 ? .learning : .hobby, hours: i == 0 ? 60 : 30)
                        target.steps = [
                            .init(l("First chapter", "Primeiro capítulo"), hours: 10),
                            .init(l("Finish a book", "Terminar um livro"), hours: 40),
                        ]
                        if i == 0 { target.apps = [apps[5].id] } else { target.steps = [] }
                        habit.practice = target
                    }
                    routine.habits.append(habit)
                }
                if let ratings = ProcessInfo.processInfo.environment["CHRONA_RATINGS"], ratings != "empty", ratings != "activityEmpty" {
                    for offset in 0..<110 where offset % 6 != 2 {
                        let date = cal.date(byAdding: .day, value: -offset, to: Date())!
                        for period in 0..<3 {
                            var value = Reflection()
                            value.quality = offset % 7 == 3 ? 0 : 1 + (offset * 3 + period + 2) % 5
                            value.mood = offset % 4 == 1 ? 0 : 1 + (offset + period + 3) % 5
                            value.energy = offset % 7 == 4 ? 0 : 1 + (offset * offset + period + 3) % 5
                            routine.reflect(value, on: date, period: period)
                        }
                    }
                }
                if let example = ProcessInfo.processInfo.environment["CHRONA_OUTCOMES"], example != "empty" {
                    if example == "written" {
                        var value = Reflection()
                        try value.outcome("Finish the mockup", done: false)
                        routine.reflect(value, on: Date(), period: 0)
                    }
                    let outcomes = [
                        (1, "Write the first draft", false), (2, "Review the new layout", true),
                        (4, "Sketch the calendar", true), (6, "Read the final chapter", false),
                        (9, "Organize notes", true), (18, "Complete the illustration", true),
                        (46, "Collect references", true),
                    ]
                    for (offset, title, done) in outcomes {
                        var reflection = Reflection()
                        try reflection.outcome(title, done: done)
                        let date = cal.date(byAdding: .day, value: -offset, to: Date())!
                        routine.reflect(reflection, on: date, period: 0)
                    }
                }
                try db.saveRoutine(routine, replacing: Routine())
                if ProcessInfo.processInfo.environment["CHRONA_JOURNAL"] != nil {
                    let today = cal.startOfDay(for: Date())
                    let day = cal.date(byAdding: .day, value: -2, to: today)!
                    let middle = cal.date(byAdding: .day, value: -14, to: today)!
                    try db.saveJournal(
                        .init(
                            .milestone, start: day, end: day.addingTimeInterval(1),
                            text: l("My first Swift app", "Meu primeiro app em Swift")))
                    try db.saveJournal(
                        .init(
                            .note, start: day.addingTimeInterval(36000), end: day.addingTimeInterval(37800),
                            text: l("Swift practice", "Prática de Swift")))
                    try db.saveJournal(
                        .init(.capsule, start: today, end: today.addingTimeInterval(86400), text: "Sealed"))
                    try db.saveJournal(
                        .init(.phase, start: first, end: middle, text: l("Learning", "Aprendizado")))
                    try db.saveJournal(.init(.phase, start: middle, end: today, text: l("Building", "Construção")))
                }
            #endif
            #if DEBUG
                if ProcessInfo.processInfo.environment["CHRONA_LAB"] != nil {
                    try db.set(
                        "equipment",
                        [
                            Equipment("MacBook", kind: .mac, date: first, amount: 7500),
                            Equipment("Studio", kind: .accessory, date: first, amount: 840),
                        ])
                }
            #endif
            try db.set(
                "licenses",
                [
                    LicenseCost(app: apps[0].id, amount: 34, cycle: .monthly, start: first),
                    LicenseCost(app: apps[5].id, amount: 99, cycle: .lifetime, start: first),
                ])
            try db.set(
                "experiments",
                [Experiment("Morning", app: apps[4].id, start: first, days: 14, hour: 12, limit: 10)])
        }
    }
}
