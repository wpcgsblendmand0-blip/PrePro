import XCTest
@testable import PrePro

final class WindowPolicyTests: XCTestCase {
    func testFiveLiveSlotsAndEviction() {
        var tabs = (0..<15).map { _ in Panel(type:.web) }
        var policy = WindowPolicy()
        for i in 0..<5 { policy.update(panels:tabs,selected:tabs[i].id) }
        let original = Set(tabs.prefix(5).map(\.id))
        XCTAssertEqual(Set(policy.live),original)
        policy.update(panels:tabs,selected:tabs[0].id)
        XCTAssertEqual(Set(policy.live),original)
        policy.update(panels:tabs,selected:tabs[5].id)
        XCTAssertEqual(policy.live.first,tabs[5].id)
        XCTAssertTrue(policy.live.contains(tabs[0].id))
        XCTAssertFalse(policy.live.contains(tabs[1].id))
        tabs[5].hidden = true
        policy.update(panels:tabs,selected:nil)
        XCTAssertEqual(Set(policy.live),original)
        for tab in tabs where !tab.hidden {
            policy.update(panels:tabs,selected:tab.id)
            XCTAssertEqual(policy.live.first,tab.id)
            XCTAssertEqual(Set(policy.live).count,5)
        }
    }
    func testPrivateTabsAreNotDurable() throws {
        var db = Library()
        var a = Panel(type:.web), b = Panel(type:.search)
        a.url = "https://private.example.org/secret"
        b.url = "https://saved.example.org/"
        b.savedProfile = UUID()
        try db.workspace.add(a); try db.workspace.add(b)
        db.workspace.selection = a.id
        let data = try JSONEncoder().encode(db.durable)
        let text = String(decoding:data,as:UTF8.self)
        XCTAssertFalse(text.contains("private.example.org"))
        XCTAssertFalse(text.contains(a.id.uuidString))
        XCTAssertFalse(text.contains("visits"))
        let result = try Library.decode(data)
        XCTAssertNil(result.workspace.selection)
        XCTAssertEqual(result.workspace.panels,[b])
        XCTAssertEqual(db.workspace.panels.count,2)
        a.savedProfile = b.savedProfile
        db.workspace.panels[0] = a
        XCTAssertThrowsError(try db.validate())
    }
    func testSavedLibraryIsIndependentOfRoomLimit() throws {
        var room = Workspace()
        room.savedTabs = (0..<150).map { SavedTab(id:UUID(),url:"https://example.org/\($0)",title:"") }
        let tab = room.saved[99]
        try room.openSaved(tab.id,limit:1)
        let id = room.selection
        try room.openSaved(tab.id,limit:1)
        XCTAssertEqual(room.selection,id)
        XCTAssertEqual(room.panels.count,1)
        XCTAssertThrowsError(try room.openSaved(room.saved[1].id,limit:1))
        room.panels.removeAll()
        try room.openSaved(tab.id,limit:1)
        XCTAssertEqual(room.panels.first?.savedProfile,tab.id)
        XCTAssertEqual(room.saved.count,150)
        room.deleteSaved(tab.id)
        XCTAssertEqual(room.saved.count,149)
        XCTAssertTrue(room.panels.isEmpty)
        XCTAssertNil(room.selection)
    }
    func testAlarmFollowsReminder() throws {
        let now = Date()
        var db = Library(), task = Record(.task,"Sound")
        task.due = now+1000
        try db.save(task)
        XCTAssertTrue(db.alarmRecords(at:now).isEmpty)
        task.reminder = now+120
        try db.save(task)
        XCTAssertEqual(db.alarmRecords(at:now).map(\.id),[task.id])
        XCTAssertTrue(db.alarmRecords(at:now+121).isEmpty)
        task.reminder = nil
        try db.save(task)
        XCTAssertTrue(db.alarmRecords(at:now).isEmpty)
        task.reminder = now+90; task.status = .done
        try db.save(task)
        XCTAssertTrue(db.alarmRecords(at:now).isEmpty)
    }
    func testSmallJitterIsDampedButLargeMotionTracks() {
        let small = PlaneProjection.stabilize(CGPoint(x:0.6,y:0),previous:.zero)
        XCTAssertGreaterThan(small.x,0)
        XCTAssertLessThan(small.x,0.6)
        let large = CGPoint(x:120,y:32)
        XCTAssertEqual(PlaneProjection.stabilize(large,previous:.zero),large)
    }
    func testTouchZoomAndRoomRecovery() throws {
        var p = Panel(type:.web)
        p.scale = 1.2
        p.toggleZoom(); XCTAssertEqual(p.scale,1.656,accuracy:0.001)
        p.toggleZoom(); XCTAssertEqual(p.scale,1.2)
        p.locked = true; p.toggleZoom(); XCTAssertEqual(p.scale,1.2)
        XCTAssertTrue(Preferences().usesLayering)
        XCTAssertFalse(Preferences().mute)
        XCTAssertFalse(RoomRecovery.shouldRestart(tryingMap:true,normal:true,elapsed:13))
        XCTAssertTrue(RoomRecovery.shouldRestart(tryingMap:true,normal:false,elapsed:13))
        XCTAssertEqual(Set((0..<15).map { RoomRecovery.slot($0).row*10+RoomRecovery.slot($0).column }).count,15)
    }
}
