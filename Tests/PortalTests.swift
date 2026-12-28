import XCTest
import simd
@testable import PrePro

final class PortalTests:XCTestCase {
    func testVerticalIntent() {
        XCTAssertTrue(PortalSwipe.matches(CGSize(width:18,height:80),restoring:false))
        XCTAssertTrue(PortalSwipe.matches(CGSize(width:18,height:-80),restoring:true))
        XCTAssertFalse(PortalSwipe.matches(CGSize(width:0,height:80),restoring:true))
        XCTAssertFalse(PortalSwipe.matches(CGSize(width:90,height:81),restoring:false))
        XCTAssertFalse(PortalSwipe.matches(CGSize(width:0,height:12),restoring:false))
    }
    func testExplicitFrontPlacementIgnoresOccupiedGrid() throws {
        var camera = simd_float4x4(simd_quatf(angle:1.2,axis:[0,1,0]))
        camera.columns.3 = [4,1.5,-5,1]
        let occupied = camera * SIMD4<Float>(0,0,-1,1)
        let t = RoomRecovery.frontPose(camera:camera,nearby:[occupied])
        let local = camera.inverse * t
        XCTAssertEqual(local.columns.3.x,0,accuracy:0.0001)
        XCTAssertEqual(local.columns.3.y,0,accuracy:0.0001)
        XCTAssertEqual(local.columns.3.z,-0.94,accuracy:0.0001)
        XCTAssertEqual(local.columns.0.x,1,accuracy:0.0001)
        XCTAssertEqual(local.columns.1.y,1,accuracy:0.0001)
    }
    func testFrontResetKeepsPageAndRespectsLock() throws {
        var p = Panel(type:.web)
        p.url = "https://example.org/"
        p.transform = [Float](repeating:1,count:16)
        p.hidden = true; p.scale = 2.5; p.normalScale = 1.7; p.angle = 1.4
        p.locked = true
        let old = p
        p.requestFrontPlacement()
        XCTAssertEqual(p,old)
        p.locked = false; p.requestFrontPlacement()
        XCTAssertEqual(p.id,old.id); XCTAssertEqual(p.url,old.url)
        XCTAssertEqual(p.angle,0); XCTAssertEqual(p.scale,1); XCTAssertNil(p.normalScale)
        XCTAssertFalse(p.hidden); XCTAssertTrue(p.transform.isEmpty)
        XCTAssertEqual(p.centerOnPlacement,true)
        let copy = try JSONDecoder().decode(Panel.self,from:JSONEncoder().encode(p))
        XCTAssertEqual(copy,p)
    }
}
