#if os(iOS)
import XCTest
import CoreVideo
@testable import PrePro

final class LayeringTests: XCTestCase {
    func testNearPeopleOccludeAndDistantPeopleStayBehind() throws {
        func buffer(_ format:OSType) throws -> CVPixelBuffer {
            var result: CVPixelBuffer?
            let status = CVPixelBufferCreate(nil,16,16,format,nil,&result)
            XCTAssertEqual(status,kCVReturnSuccess)
            return try XCTUnwrap(result)
        }
        let mask = try buffer(kCVPixelFormatType_OneComponent8)
        let z = try buffer(kCVPixelFormatType_DepthFloat32)
        CVPixelBufferLockBaseAddress(mask,[])
        CVPixelBufferLockBaseAddress(z,[])
        for y in 0..<16 {
            for x in 0..<16 {
                let foreground:Float = x < 8 ? 0.5 : 2
                CVPixelBufferGetBaseAddress(mask)!.storeBytes(of:UInt8(255),toByteOffset:y*CVPixelBufferGetBytesPerRow(mask)+x,as:UInt8.self)
                CVPixelBufferGetBaseAddress(z)!.storeBytes(of:foreground,toByteOffset:y*CVPixelBufferGetBytesPerRow(z)+4*x,as:Float.self)
            }
        }
        CVPixelBufferUnlockBaseAddress(z,[])
        CVPixelBufferUnlockBaseAddress(mask,[])
        let size = CGSize(width:128,height:78)
        let people = PeopleMatte(labels:mask,depths:z,size:size)
        let map = try XCTUnwrap(PlaneProjection(size:size,origin:.init(point:.zero,depth:1),
            right:.init(point:CGPoint(x:128,y:0),depth:1),bottom:.init(point:CGPoint(x:0,y:78),depth:1)))
        XCTAssertNil(people.mask(map,depth:0.25,window:size))
        // A person two centimetres beyond the plane sits halfway through
        // the depth transition, far from the spatial boundary at x = 64.
        let halfway = try XCTUnwrap(people.mask(map,depth:0.48,window:size))
        let halfData = try XCTUnwrap(halfway.dataProvider?.data)
        let halfBytes = try XCTUnwrap(CFDataGetBytePtr(halfData))
        XCTAssertTrue((126...129).contains(Int(halfBytes[4*12+3])))
        let image = try XCTUnwrap(people.mask(map,depth:1,window:size))
        let bytes = try XCTUnwrap(image.dataProvider?.data)
        let raw = try XCTUnwrap(CFDataGetBytePtr(bytes))
        XCTAssertEqual(raw[4*12+3],0)
        XCTAssertEqual(raw[4*112+3],255)
        let edge = (59...68).map { raw[4*$0+3] }
        XCTAssertEqual(edge,edge.sorted())
        XCTAssertGreaterThanOrEqual(edge.filter { $0 != 0 && $0 != 255 }.count,3)
    }
    func testHandEdgesFeatherWhileSolidAreasRemainIntact() throws {
        let size = CGSize(width:256,height:156)
        var joints = [CGPoint?](repeating:nil,count:21)
        joints[0] = CGPoint(x:128,y:125)
        joints[1] = CGPoint(x:60,y:80)
        joints[5] = CGPoint(x:80,y:40)
        joints[9] = CGPoint(x:126,y:36)
        joints[13] = CGPoint(x:150,y:45)
        joints[17] = CGPoint(x:180,y:80)
        let hand = HandSample(cursor:.zero,ratio:0.2,palm:100,joints:joints,time:0)
        let matte = PeopleMatte(hand:hand,size:size)
        let map = try XCTUnwrap(PlaneProjection(size:size,origin:.init(point:.zero,depth:1),
            right:.init(point:CGPoint(x:256,y:0),depth:1),bottom:.init(point:CGPoint(x:0,y:156),depth:1)))
        let image = try XCTUnwrap(matte.mask(map,depth:1,window:size,fine:true))
        XCTAssertEqual(image.width,256)
        let data = try XCTUnwrap(image.dataProvider?.data)
        let pixels = try XCTUnwrap(CFDataGetBytePtr(data))
        let start = 78*image.bytesPerRow+3
        let row = (0..<256).map { pixels[start+4*$0] }
        XCTAssertEqual(row[0],255)
        XCTAssertEqual(row[127],0)
        XCTAssertGreaterThanOrEqual(row.filter { $0 > 0 && $0 < 255 }.count,6)
        let crossing = 0.082 * size.width / hand.palm
        let half = try XCTUnwrap(matte.mask(map,depth:crossing,window:size,fine:true))
        let halfData = try XCTUnwrap(half.dataProvider?.data)
        let halfPixels = try XCTUnwrap(CFDataGetBytePtr(halfData))
        XCTAssertTrue((124...131).contains(Int(halfPixels[start+4*127])))
        XCTAssertNil(matte.mask(map,depth:crossing-0.06,window:size,fine:true))
    }
}
#endif
