import XCTest
@testable import PrePro

final class DomainTests: XCTestCase {
    func testRange() throws {
        var p = RenderPlan()
        XCTAssertEqual(try p.estimate().duration,172500)
        p.last = 16000; p.seconds = 12
        XCTAssertEqual(try p.estimate().duration,192000)
        p.step = 3; p.last = 11; p.seconds = 0.5; p.completed = 1
        XCTAssertEqual(try p.estimate().duration,1.5)
        p.step = 0; XCTAssertThrowsError(try p.estimate())
        p.step = 1; p.seconds = .nan; XCTAssertThrowsError(try p.estimate())
        p.first = Int.min; p.last = Int.max; XCTAssertThrowsError(try p.estimate())
    }
    func testClockAndRevision() throws {
        var db = Library(), job = Record(.render,"Film")
        let t = Date()
        job.render.last = 10; job.status = .running
        try db.save(job,now:t)
        job = db.items[0]
        XCTAssertEqual(job.left(t-90),150)
        job.status = .paused; try db.save(job,now:t+25)
        job = db.items[0]; XCTAssertEqual(job.left(t+100),125)
        job.render.completed = 6; job.status = .running; try db.save(job,now:t+100)
        XCTAssertEqual(db.items[0].left(t+110),50)
        try db.reconcile(now:t+180)
        XCTAssertEqual(db.items[0].status,.confirm)
    }
    func testIntegrity() throws {
        var db = Library()
        let p = Record(.project,"Feature")
        var a = Record(.task,"Storyboard",project:p.id), b = Record(.task,"Shoot",project:p.id)
        try db.save(p); XCTAssertNil(db.progress(p.id))
        a.status = .done; b.status = .cancelled
        try db.save(a); try db.save(b); XCTAssertEqual(db.progress(p.id),1)
        db.trash(p.id); XCTAssertTrue(db.active.isEmpty)
        db.restore(p.id); XCTAssertEqual(db.active.count,3)
        XCTAssertEqual(try Library.decode(JSONEncoder().encode(db)),db)
        XCTAssertThrowsError(try Library.decode(Data()))
        db.items[1].dependencies = [b.id]; db.items[2].dependencies = [a.id]
        XCTAssertThrowsError(try db.validate())
        db.purge(p.id); XCTAssertTrue(db.items.isEmpty)
    }
    func testReportingFramesUsesActualCount() throws {
        var db = Library(), job = Record(.render,"Sequence")
        let start = Date()
        job.status = .running; job.render.last = 12; job.render.seconds = 5
        try db.save(job,now:start)
        try db.reportFrames(7,for:job.id,now:start+10)
        XCTAssertEqual(db.get(job.id)?.left(start+11),24)
        XCTAssertThrowsError(try db.reportFrames(13,for:job.id))
        try db.reportFrames(12,for:job.id,now:start+17)
        XCTAssertEqual(db.get(job.id)?.status,.confirm)
        XCTAssertNil(db.get(job.id)?.watch.since)
        try db.validate()
    }
    func testPanels() throws {
        var db = Library()
        for kind in PanelType.allCases { try db.workspace.add(Panel(type:kind)) }
        XCTAssertEqual(db.workspace.panels.count,15)
        XCTAssertThrowsError(try db.workspace.add(Panel(type:.web)))
        XCTAssertEqual(try Library.decode(JSONEncoder().encode(db)),db)
    }
}
