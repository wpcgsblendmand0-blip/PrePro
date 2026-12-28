import XCTest
@testable import PrePro

final class VectorTests: XCTestCase {
    func testContactDoublePinchAndRestore() {
        var g = VectorGesture(), p = Panel(type:.web)
        p.scale = 1.2
        for time in [0.0,0.27] {
            XCTAssertNil(g.input(at:time,ratio:0.18,hit:p.id))
            XCTAssertEqual(g.input(at:time+0.05,ratio:0.27,hit:p.id),.select(p.id))
            XCTAssertNil(g.input(at:time+0.08,ratio:0.43,hit:p.id))
            let end = g.input(at:time+0.13,ratio:0.6,hit:nil)
            if time > 0 { XCTAssertEqual(end,.zoom(p.id)) } else { XCTAssertNil(end) }
        }
        p.toggleZoom(); XCTAssertEqual(p.scale,1.656,accuracy:0.001)
        p.toggleZoom(); XCTAssertEqual(p.scale,1.2)
        p.locked = true; p.toggleZoom(); XCTAssertEqual(p.scale,1.2)
    }
    func testDragKeepsSelectionAndReleasesOnLoss() {
        var g = VectorGesture()
        let a = UUID(), b = UUID()
        XCTAssertNil(g.input(at:0,ratio:0.15,hit:a))
        XCTAssertEqual(g.input(at:0.04,ratio:0.15,hit:a),.select(a))
        XCTAssertEqual(g.input(at:0.33,ratio:0.25,hit:b),.drag(a))
        XCTAssertNil(g.input(at:0.4,ratio:nil,hit:nil))
        XCTAssertEqual(g.input(at:0.61,ratio:nil,hit:nil),.release(a))
        XCTAssertNil(g.held)
    }
    func testGestureAndRoomPreferencesRoundTrip() throws {
        var db = Library()
        XCTAssertFalse(db.settings.usesLayering)
        db.settings.vectorGestures = true
        XCTAssertTrue(db.settings.usesLayering)
        db.settings.peopleLayering = false
        var p = Panel(type:.web)
        p.toggleZoom()
        try db.workspace.add(p)
        db.workspace.selection = p.id
        XCTAssertEqual(try Library.decode(JSONEncoder().encode(db)),db)
        XCTAssertFalse(RoomRecovery.shouldRestart(tryingMap:true,normal:true,elapsed:13))
        XCTAssertTrue(RoomRecovery.shouldRestart(tryingMap:true,normal:false,elapsed:13))
        XCTAssertEqual(RoomRecovery.slot(0).column,0)
        XCTAssertEqual(Set((0..<15).map { RoomRecovery.slot($0).row * 10 + RoomRecovery.slot($0).column }).count,15)
    }
}
