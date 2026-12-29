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
    // A reset always returns to the same portrait-camera-relative pose.
    static func frontPose(camera:simd_float4x4) -> simd_float4x4 {
        var result = camera
        result.columns.3 = camera * SIMD4<Float>(0,0,-1.04,1)
        return result
    }
}
