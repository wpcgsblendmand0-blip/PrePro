import XCTest
@testable import PrePro

final class ProjectionTests: XCTestCase {
    func testTiltedBrowser() throws {
        let size = CGSize(width:500,height:250)
        let transform = try XCTUnwrap(PlaneProjection(size:size,
            origin:.init(point:CGPoint(x:100,y:50),depth:1),
            right:.init(point:CGPoint(x:300,y:25),depth:2),
            bottom:.init(point:CGPoint(x:100,y:300),depth:1)))
        let center = CGPoint(x:154,y:96)
        let local = try XCTUnwrap(transform.unproject(transform.project(center)))
        XCTAssertEqual(local.x,center.x,accuracy:0.001)
        XCTAssertEqual(local.y,center.y,accuracy:0.001)
        XCTAssertEqual(transform.project(.zero),CGPoint(x:100,y:50))
        XCTAssertEqual(transform.project(CGPoint(x:500,y:250)),CGPoint(x:300,y:150))
        XCTAssertEqual(transform.project(CGPoint(x:250,y:125)).x,350/1.5,accuracy:0.001)
    }
    func testRotatedAndBehindCamera() throws {
        let size = CGSize(width:500,height:250)
        let top = PlaneProjection.Corner(point:CGPoint(x:250,y:0),depth:1)
        let right = PlaneProjection.Corner(point:CGPoint(x:250,y:500),depth:1)
        var bottom = PlaneProjection.Corner(point:.zero,depth:1)
        let transform = try XCTUnwrap(PlaneProjection(size:size,origin:top,right:right,bottom:bottom))
        XCTAssertEqual(transform.project(CGPoint(x:500,y:250)),CGPoint(x:0,y:500))
        bottom.depth = -1
        XCTAssertNil(PlaneProjection(size:size,origin:top,right:right,bottom:bottom))
        bottom.depth = 0.3
        var far = right; far.depth = 0.4
        XCTAssertNil(PlaneProjection(size:size,origin:top,right:far,bottom:bottom))
    }
}
