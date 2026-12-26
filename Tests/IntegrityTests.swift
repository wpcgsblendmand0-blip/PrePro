import XCTest
@testable import PrePro
final class IntegrityTests: XCTestCase {
    func testCorruptImportLeavesOriginalUntouched() throws {
        var local = Library()
        try local.save(Record(.task,"Work"))
        var imported = local
        imported.settings.workStart = 23
        imported.settings.workEnd = 1
        let before = local
        do { local = try Library.decode(JSONEncoder().encode(imported)); XCTFail() } catch {}
        XCTAssertEqual(local,before)
        imported = local
        imported.items.append(imported.items[0])
        XCTAssertThrowsError(try Library.decode(JSONEncoder().encode(imported)))
        imported = local; imported.version = 99
        XCTAssertThrowsError(try Library.decode(JSONEncoder().encode(imported)))
        imported = local; imported.workspace.panels = (0...15).map { _ in Panel(type:.web) }
        XCTAssertThrowsError(try Library.decode(JSONEncoder().encode(imported)))
    }
    func testIndependentDeletionAndDuplication() throws {
        var db = Library()
        let project = Record(.project,"P")
        let a = Record(.task,"A",project:project.id)
        var b = Record(.task,"B",project:project.id)
        b.dependencies = [a.id]
        let story = Record(.story,"Draft",project:project.id)
        for r in [project,a,b,story] { try db.save(r) }
        db.snapshot(story)
        db.trash(story.id)
        db.trash(project.id)
        db.restore(project.id)
        XCTAssertNotNil(db.get(story.id)?.deleted)
        db.restore(story.id)
        try db.duplicate(project,tasks:true)
        try db.validate()
        let newProject = try XCTUnwrap(db.active.first { $0.kind == .project && $0.id != project.id })
        let copied = db.active.filter { $0.project == newProject.id }
        XCTAssertEqual(copied.count,2)
        XCTAssertEqual(copied[1].dependencies,[copied[0].id])
        db.purge(project.id); try db.validate()
        XCTAssertEqual(db.items.count,3)
    }
    func testParallelOnlyByConsentAndDeadline() throws {
        var p = RenderPlan()
        p.workers = 4; p.buffer = 10
        XCTAssertEqual(try p.estimate().duration,189750,accuracy:0.001)
        p.parallel = true
        XCTAssertEqual(try p.estimate().duration,47437.5,accuracy:0.001)
        p.completed = 11500; XCTAssertEqual(try p.estimate().duration,0)
        p.completed += 1; XCTAssertThrowsError(try p.estimate())
        p.seconds = 0; XCTAssertThrowsError(try p.estimate())
        var r = Record(.task,"Overdue"); r.due = Date()-1
        XCTAssertTrue(r.overdue(Date()))
        r.status = .cancelled; XCTAssertFalse(r.overdue(Date()))
    }
}
