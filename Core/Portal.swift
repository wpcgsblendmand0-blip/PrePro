import Foundation
import simd

enum PortalSwipe {
    static func matches(_ translation:CGSize, restoring:Bool) -> Bool {
        let vertical = restoring ? -translation.height : translation.height
        return vertical >= 56 && vertical > abs(translation.width)*1.35
    }
}

extension Panel {
    mutating func requestFrontPlacement() {
        guard !locked else { return }
        hidden = false
        transform = []
        normalScale = nil
        scale = 1
        angle = 0
        centerOnPlacement = true
    }
}

extension RoomRecovery {
    // In portrait camera coordinates the center ray points down negative Z.
    // Ignore plane snapping and grid offsets on an explicit reset.
    static func frontPose(camera:simd_float4x4, nearby:[SIMD4<Float>]) -> simd_float4x4 {
        let inverse = camera.inverse
        var depth:Float = 1.04
        for position in nearby {
            let point = inverse * position
            if point.z < 0 && abs(point.x) < 0.5 && abs(point.y) < 0.35 {
                depth = min(depth,max(0.80,-point.z-0.06))
            }
        }
        var result = camera
        result.columns.3 = camera * SIMD4<Float>(0,0,-depth,1)
        return result
    }
}
