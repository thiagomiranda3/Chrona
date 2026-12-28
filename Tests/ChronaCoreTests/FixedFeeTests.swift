import Foundation
import Testing

@testable import ChronaCore

@Test func fixedRevenueAddsToTheCentOverShortDaysAndRejectsInvalidSettings() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let start = try #require(cal.date(from: DateComponents(year: 2025, month: 3, day: 8)))
    let end = try #require(cal.date(byAdding: .day, value: 2, to: start))
    let fee = FixedFee(project: "A", currency: "USD", amount: 100, start: start, end: end, calendar: cal)
    var values = [Decimal]()
    for offset in -1...3 {
        let date = try #require(cal.date(byAdding: .day, value: offset, to: start))
        let day = try #require(cal.dateInterval(of: .day, for: date))
        values.append(fee.revenue(day, invoiced: 0, calendar: cal))
    }
    #expect(values.map { $0 * 100 } == [0, 3333, 3334, 3333, 0])
    #expect(fee.revenue(nil, invoiced: 125, calendar: cal) == 125)
    var book = BusinessBook()
    for bad in [
        FixedFee(project: "A", currency: "USD", amount: 20, start: end, end: start),
        FixedFee(project: "A", currency: "USD", amount: 0, start: start, end: end),
        FixedFee(project: "A", currency: "USD", amount: 0.001, start: start, end: end),
        FixedFee(project: "A", currency: "US", amount: 100, start: start, end: end),
    ] {
        #expect(throws: BillingError.invalid) { try book.setFee(bad) }
    }
    try book.setFee(fee)
    try book.setFee(fee)
    #expect(book.fixedFees == [fee])
    #expect(try JSONDecoder().decode(BusinessBook.self, from: JSONEncoder().encode(book)) == book)
    book.clearFee("A")
    #expect(book == BusinessBook())
    #expect(try JSONDecoder().decode(BusinessBook.self, from: JSONEncoder().encode(book)).fixedFees == nil)
}

@Test func fixedFeesReconcileAcrossDimensionsWhileKeepingInvoiceRatesIndependent() throws {
    let now = Date(timeIntervalSince1970: 1_722_150_000)
    let projects = [Project("A", client: "One", rate: 150), Project("B", client: "Two", rate: 20)]
    let entries = [
        WorkEntry(
            title: "Review", project: "A", start: now, end: now.addingTimeInterval(3600),
            billable: true, tags: "First", team: "X"),
        WorkEntry(
            title: "Design", project: "A", start: now.addingTimeInterval(3600),
            end: now.addingTimeInterval(14400), billable: false, tags: "Second", team: "Y"),
    ]
    var book = BusinessBook()
    var local = book.roster[0]
    local.hourlyCost = 10
    try book.configure(local)
    book.expenses = [Expense("Tools", project: "B", date: now, amount: 8)]
    try book.setFee(FixedFee(project: "A", currency: "USD", amount: 120, start: now, end: now))
    try book.setFee(FixedFee(project: "B", currency: "USD", amount: 60, start: now, end: now))
    func snapshot(_ client: String? = nil) -> Timesheet {
        Timesheet(entries: entries, projects: projects, book: book, range: nil, client: client)
    }
    let sheet = snapshot()
    #expect(sheet.value == 150)
    #expect(sheet.pending.count == 1)
    for group in ProfitReport.Group.allCases {
        let report = ProfitReport(sheet: sheet, roster: book.roster, group: group, currency: "USD")
        #expect(report.total.revenue == 180)
        #expect(report.total.profit == 132)
        #expect(report.feeCount == 2 && !report.raisedFee)
        if group == .task || group == .tag || group == .team || group == .person {
            #expect(report.rows.first { $0.id == .unattributed }?.revenue == 60)
        }
    }
    let time = ProfitReport(sheet: snapshot("One"), roster: book.roster, group: .task, currency: "USD")
    #expect(time.rows.map(\.revenue) == [90, 30])
    let even = ProfitReport(sheet: snapshot("One"), roster: book.roster, group: .task, currency: "USD", even: true)
    #expect(even.rows.map(\.revenue) == [60, 60])
    let unknown = ProfitReport(sheet: sheet, roster: book.roster, group: .client, currency: "BRL")
    #expect(unknown.currencyMismatch && unknown.total.profit == nil)
    let invoice = try Invoice(entries: sheet.pending, projects: projects, currency: "USD")
    try book.issue(invoice)
    let adjusted = ProfitReport(sheet: snapshot(), roster: book.roster, group: .client, currency: "USD")
    #expect(adjusted.total.revenue == 210 && adjusted.raisedFee)
    #expect(snapshot().pending.isEmpty && invoice.total == 150)
    book.expenses = []
    for group in ProfitReport.Group.allCases {
        let empty = ProfitReport(sheet: snapshot("Two"), roster: book.roster, group: group, currency: "USD")
        #expect(empty.total.revenue == 60 && empty.total.seconds == 0)
    }
}

@Test func feeEstimatesStayInFullProfessionalBackupsAndRejectStaleEdits() throws {
    let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    let db = try Store(url: temp.appending(path: "professional.sqlite"), mode: .professional)
    let personal = try Store(url: temp.appending(path: "personal.sqlite"))
    let original = try db.business()
    let now = Date.now
    let first = FixedFee(project: "Selected", currency: "BRL", amount: 125, start: now, end: now)
    var updated = original
    try updated.setFee(first)
    try db.saveBusiness(updated, replacing: original)
    #expect(throws: BillingError.stale) { try db.saveBusiness(original, replacing: original) }
    let archive = try db.history()
    #expect(archive.business?.fixedFees == [first])
    #expect(throws: ModeError.self) { try personal.restore(archive) }
    try db.saveBusiness(original, replacing: updated)
    try db.restore(archive)
    #expect(try db.business() == updated)
    try db.set("mcp", true)
    #expect(try db.history(mcp: true).business == nil)
    var bad = archive
    bad.business?.fixedFees = [first, first]
    #expect(throws: HistoryError.invalid) { try db.restore(bad) }
    #expect(try db.business() == updated)
}
