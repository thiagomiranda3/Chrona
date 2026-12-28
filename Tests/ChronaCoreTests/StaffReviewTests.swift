import CryptoKit
import Foundation
import Testing

@testable import ChronaCore

private func totals(_ values: [(Int, Int)]) throws -> SheetReview {
    let rows = values.map { (day, seconds) in
        let date = Date(timeIntervalSince1970: 1_735_689_600 + Double(day * 86400) + 43200)
        return WorkEntry(
            title: "Private task", project: "Hidden", start: date, end: date.addingTimeInterval(Double(seconds)),
            billable: true)
    }
    let timesheet = Timesheet(entries: rows, projects: [], book: BusinessBook(), range: nil)
    return try SheetReview(timesheet, title: "Weekly totals")
}

@Test func reportedDaysPreviewShowsConflictAndKeepsHistoryByDefault() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let db = try Store(url: dir.appending(path: "work.sqlite"), mode: .professional)
    var original = BusinessBook()
    var member = StaffMember(name: "Alex")
    var past = try totals([(1, 600), (2, 600)])
    past.decision = .approved
    try member.replaceTotals(with: past)
    try original.configure(member)
    try db.saveBusiness(original, replacing: BusinessBook())
    var incoming = try totals([(2, 900), (3, 300)])
    let unapproved = try JSONEncoder().encode(incoming)
    #expect(throws: WorkError.invalid) { try db.staffReview(data: unapproved, person: member, approver: nil) }
    incoming.decision = .approved
    let data = try JSONEncoder().encode(incoming)
    let preview = try db.staffReview(data: data, person: member, approver: nil)
    #expect(preview.removedByReplacement == [past.days[0]])
    #expect(preview.additions == 1 && preview.conflicts == 1 && preview.absent == 1)
    #expect(try preview.merged(.keep).reported.map(\.milliseconds) == [600000, 600000, 300000])
    #expect(try preview.merged(.update).reported.map(\.milliseconds) == [600000, 900000, 300000])
    #expect(try preview.merged(.replace).reported == incoming.days)
    #expect(try db.business() == original)
    let local = try #require(original.roster.first)
    #expect(throws: WorkError.invalid) { try db.staffReview(data: data, person: local, approver: nil) }
    try db.applyStaffReview(preview, policy: .keep, approver: nil, replacing: original)
    #expect(throws: WorkError.stale) {
        try db.applyStaffReview(preview, policy: .replace, approver: nil, replacing: original)
    }
    #expect(try db.business().roster.last?.reported.count == 3)
    #expect(try db.workEntries().isEmpty)
}

@Test func approvedFileRoundTripChecksBothMacsAndRevalidatesContact() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let sender = try Store(url: dir.appending(path: "author.sqlite"), mode: .professional)
    let lead = try Store(url: dir.appending(path: "approver.sqlite"), mode: .professional)
    let home = try Store(url: dir.appending(path: "home.sqlite"))
    let author = Curve25519.Signing.PrivateKey()
    let manager = Curve25519.Signing.PrivateKey()
    let own = manager.publicKey.rawRepresentation
    let approver = try ReviewContact(
        workspace: "Studio", name: "Lead", role: .approver, code: own.base64EncodedString())
    let contributor = try ReviewContact(
        workspace: "Studio", name: "Alex", role: .contributor,
        code: author.publicKey.rawRepresentation.base64EncodedString())
    try sender.authorizeReview(approver)
    try lead.authorizeReview(contributor)
    let member = StaffMember(name: "Alex")
    let file = dir.appending(path: "request.json")
    let response = dir.appending(path: "decision.json")
    let packet = try sender.requestReview(totals([(1, 600)]), from: approver, key: author)
    try packet.data.write(to: file)
    let received = try SignedReview.read(Data(contentsOf: file))
    #expect(throws: HistoryError.disabled) { try lead.staffReview(file: file, person: member, approver: own) }
    let decision = try lead.signReview(received, as: .approved, key: manager)
    try decision.data.write(to: response)
    let approved = try SignedReview.read(Data(contentsOf: response))
    #expect(try sender.reviewSource(approved, own: author.publicKey.rawRepresentation) == approver)
    #expect(throws: ModeError.wrongHistory) { try home.staffReview(file: response, person: member, approver: own) }
    #expect(throws: HistoryError.disabled) {
        try lead.staffReview(file: response, person: StaffMember(name: "Other"), approver: own)
    }
    #expect(throws: HistoryError.disabled) {
        try lead.staffReview(file: response, person: member, approver: author.publicKey.rawRepresentation)
    }
    let staged = try lead.staffReview(file: response, person: member, approver: own)
    #expect(staged.contributor == contributor)
    let original = BusinessBook()
    #expect(throws: HistoryError.disabled) {
        try lead.applyStaffReview(
            staged, policy: .keep, approver: own, replacing: original,
            now: packet.created.addingTimeInterval(31 * 86400))
    }
    try lead.authorizeReview(contributor, removing: true)
    #expect(throws: HistoryError.disabled) {
        try lead.applyStaffReview(staged, policy: .keep, approver: own, replacing: original)
    }
    #expect(try lead.business() == original)
    try lead.authorizeReview(contributor)
    try lead.applyStaffReview(staged, policy: .keep, approver: own, replacing: original)
    #expect(try lead.business().roster.last?.reported == received.sheet.days)
    #expect(try lead.business().invoices.isEmpty)
    #expect(try lead.workEntries().isEmpty)
    #expect(try sender.business() == original)
}
