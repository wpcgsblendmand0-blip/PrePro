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
        let image = try XCTUnwrap(people.mask(map,depth:1,window:size))
        let bytes = try XCTUnwrap(image.dataProvider?.data)
        let raw = try XCTUnwrap(CFDataGetBytePtr(bytes))
        XCTAssertEqual(raw[4*12+3],0)
        XCTAssertEqual(raw[4*112+3],255)
    }
}
#endif
