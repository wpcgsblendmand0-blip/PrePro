import XCTest
@testable import PrePro

final class PlanningTests: XCTestCase {
    func testSaveProjectAcrossStatusesWithoutWebAddress() throws {
        var library = Library()
        var work = Record(.project,"  Pilot  ")
        for (i,status) in Kind.project.states.enumerated() {
            work.status = status
            work.priority = i % 4
            work.color = 14 - i
            work.body = "Location and timing"
            library.settings.theme = i
            library.settings.textScale = i % 4
            try library.save(work)
            library = try Library.decode(JSONEncoder().encode(library))
            XCTAssertEqual(library.items.count,1)
            XCTAssertEqual(library.get(work.id)?.title,"Pilot")
            XCTAssertEqual(library.get(work.id)?.status,status)
            XCTAssertEqual(library.settings.theme,i)
        }
    }
    func testOnlyResearchLinksAskForHTTPS() throws {
        var library = Library()
        var project = Record(.project," ")
        try library.save(project)
        XCTAssertThrowsError(try library.validate()) { XCTAssertTrue($0.localizedDescription.contains("title")) }
        project.title = "Location"; project.start = Date(); project.due = project.start! - 100
        try library.save(project)
        XCTAssertThrowsError(try library.validate()) { XCTAssertTrue($0.localizedDescription.contains("due date")) }
        project.due = nil
        try library.save(project)
        var link = Record(.link,"Reference")
        link.url = "http://example.org"
        try library.save(link)
        XCTAssertThrowsError(try library.validate()) { XCTAssertTrue($0.localizedDescription.contains("HTTPS")) }
        link.url = "https://example.org"
        try library.save(link)
        XCTAssertNoThrow(try library.validate())
    }
    func testCalendar() throws {
        var rule = RecurrenceRule(unit:.daily,zone:"America/Los_Angeles")
        let spring = rule.calendar.date(from:.init(year:2026,month:3,day:7,hour:10))!
        XCTAssertEqual(rule.next(after:spring),spring+23*3600)
        rule.unit = .monthly
        let jan = rule.calendar.date(from:.init(year:2028,month:1,day:31,hour:10))!
        rule.anchor = jan
        let feb = try XCTUnwrap(rule.next(after:jan))
        XCTAssertEqual(rule.calendar.component(.day,from:feb),29)
        rule.index += 1
        XCTAssertEqual(rule.calendar.component(.day,from:try XCTUnwrap(rule.next(after:feb))),31)
        var db = Library(), r = Record(.task,"Recurring")
        r.due = spring; r.rule.unit = .weekly; r.status = .done
        try db.save(r); try db.save(r)
        XCTAssertEqual(db.items.count,2)
    }
    func testRetention() throws {
        let cal = Calendar(identifier:.gregorian)
        let leap = cal.date(from:.init(year:2024,month:2,day:29))!
        let cutoff = cal.date(from:.init(year:2029,month:2,day:28))!
        var db = Library()
        let a = Record(.task,"Keep"), b = Record(.note,"Expire")
        try db.save(a,now:leap); try db.save(b,now:leap)
        db.trash(b.id,now:leap)
        try db.reconcile(now:cutoff-1)
        XCTAssertEqual(db.items.count,2)
        try db.reconcile(now:cutoff)
        XCTAssertEqual(db.items.map(\.id),[a.id])
    }
    func testQueueAndOverlaps() throws {
        var db = Library()
        let t = Date()
        for i in 1...80 {
            var r = Record(.task,"Work \(i)")
            r.start = t; r.end = t+300; r.due = t+Double(i)*60
            try db.save(r)
        }
        XCTAssertEqual(db.conflicts(db.active).count,80)
        XCTAssertTrue(db.reminders(at:t).isEmpty)
        db.settings.notices["task"] = NoticeRule(enabled:true)
        XCTAssertEqual(db.reminders(at:t).count,48)
        XCTAssertEqual(Set(db.reminders(at:t).map(\.key)).count,48)
        XCTAssertEqual(try frames(1.1,24),27)
        XCTAssertNil(safeURL("file:///etc/hosts"))
        XCTAssertNil(safeURL("https://name:password@example.org"))
    }
    func testPlannerDragKeepsTimesAndEditsNothingBeforeApproval() throws {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier:"America/New_York"))
        let start = try XCTUnwrap(calendar.date(from:.init(year:2026,month:3,day:7,hour:9)))
        var r = Record(.task,"Camera test")
        r.start = start; r.end = start+1800; r.due = start+3600; r.reminder = start-900
        let next = try XCTUnwrap(r.moving(to:start+86400,calendar:calendar))
        XCTAssertEqual(r.start,start)
        XCTAssertEqual(next.start,start+23*3600)
        XCTAssertEqual(next.end,next.start!+1800)
        XCTAssertEqual(next.reminder,next.start!-900)
        r.status = .done
        XCTAssertNil(r.moving(to:start+86400,calendar:calendar))
    }
    func testDisplayPreferenceCompatibility() throws {
        var db = Library()
        let data = try JSONEncoder().encode(db)
        XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("textScale"))
        XCTAssertEqual(try Library.decode(data),db)
        db.settings.textScale = 2; db.settings.showLive = true; db.settings.cameraPreference = 1
        XCTAssertEqual(try Library.decode(JSONEncoder().encode(db)),db)
    }
    func testEmptyDashboardAndFilteredWork() throws {
        var db = Library()
        for card in Card.allCases where card != .quick { XCTAssertTrue(db.rows(for:card,project:nil).isEmpty) }
        let film = Record(.project,"Test")
        try db.save(film)
        XCTAssertTrue(db.rows(for:.renders,project:nil).isEmpty)
        XCTAssertTrue(db.rows(for:.health,project:nil).isEmpty)
        XCTAssertEqual(db.rows(for:.projects,project:nil).count,1)
        var task = Record(.task,"Camera",project:film.id)
        task.due = .now
        try db.save(task)
        XCTAssertEqual(db.rows(for:.today,project:film.id).count,1)
        XCTAssertTrue(db.rows(for:.today,project:UUID()).isEmpty)
        db.trash(film.id)
        for card in Card.allCases where card != .quick { XCTAssertTrue(db.rows(for:card,project:nil).isEmpty) }
    }
}
