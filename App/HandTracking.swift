import ARKit
import Vision
import Accelerate
import UIKit

struct HandSample {
    let palm: CGFloat
    let joints: [CGPoint?]
    let time: Double

    static func detect(_ pixels:CVPixelBuffer, transform:CGAffineTransform, size:CGSize, time:Double) -> Self? {
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 1
        let handler = VNImageRequestHandler(cvPixelBuffer:pixels,orientation:.right,options:[:])
        do { try handler.perform([request]) } catch { return nil }
        guard let hand = request.results?.first else { return nil }
        let keys: [VNHumanHandPoseObservation.JointName] = [
            .wrist, .thumbCMC,.thumbMP,.thumbIP,.thumbTip,
            .indexMCP,.indexPIP,.indexDIP,.indexTip, .middleMCP,.middlePIP,.middleDIP,.middleTip,
            .ringMCP,.ringPIP,.ringDIP,.ringTip, .littleMCP,.littlePIP,.littleDIP,.littleTip]
        let points: [CGPoint?] = keys.map { key in
            guard let pt = try? hand.recognizedPoint(key), pt.confidence >= 0.38 else { return nil }
            // Undo Vision's portrait rotation and bottom-left origin, then
            // account for ARKit's crop into the portrait view.
            let c = CGPoint(x:1-pt.location.y,y:1-pt.location.x).applying(transform)
            return CGPoint(x:c.x*size.width,y:c.y*size.height)
        }
        guard let base = points[5], let edge = points[17] ?? points[0] else { return nil }
        let width = hypot(base.x-edge.x,base.y-edge.y)
        guard width > 17 else { return nil }
        return Self(palm:width,joints:points,time:time)
    }
    func stabilized(after last:HandSample?) -> Self {
        guard let last, time-last.time < 0.12 else { return self }
        let filtered:[CGPoint?] = zip(joints,last.joints).map { pair in
            guard let current = pair.0, let old = pair.1 else { return pair.0 }
            return PlaneProjection.stabilize(current,previous:old)
        }
        return Self(palm:palm*0.72+last.palm*0.28,joints:filtered,time:time)
    }
}

// Retain a single immutable camera image until the synchronous Vision request
// completes. Only detect() can access its pixels. HandTracker allows one
// outstanding request and delivers the resulting points on the main queue.
private final class VisionInput: @unchecked Sendable {
    private let pixels: CVPixelBuffer
    init(_ frame:ARFrame) { pixels = frame.capturedImage }
    func detect(transform:CGAffineTransform,size:CGSize,time:Double) -> HandSample? {
        HandSample.detect(pixels,transform:transform,size:size,time:time)
    }
}

@MainActor final class HandTracker {
    private var busy = false
    private var last = -1.0
    private(set) var sample: HandSample?
    private var generation = 0
    func stop() { generation += 1; sample = nil }
    func update(frame:ARFrame, size:CGSize) {
        let time = frame.timestamp
        let hot = ProcessInfo.processInfo.thermalState.rawValue >= 2
        guard !busy, time-last >= (hot ? 0.11 : 0.048) else { return }
        busy = true; last = time
        let token = generation
        let matrix = frame.displayTransform(for:.portrait,viewportSize:size)
        let input = VisionInput(frame)
        DispatchQueue.global(qos:.userInitiated).async {
            let result = input.detect(transform:matrix,size:size,time:time)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                guard token == self.generation else { return }
                if let result { self.sample = result.stabilized(after:self.sample) }
                else if time - (self.sample?.time ?? 0) > 0.14 { self.sample = nil }
            }
        }
    }
}

// ARView's built-in occlusion does not cover a native web view. Sample the
// same camera matte in each window's own coordinates. Masked pixels expose
// the actual camera image, including fingers above the live WebKit layer.
struct PeopleMatte {
    let labels:CVPixelBuffer?
    let depths:CVPixelBuffer?
    let screenToImage:CGAffineTransform
    let size:CGSize
    let hand:HandSample?
    init(hand:HandSample,size:CGSize) {
        self.hand = hand; self.size = size
        labels = nil; depths = nil; screenToImage = .identity
    }
    init(labels:CVPixelBuffer,depths:CVPixelBuffer,size:CGSize) {
        self.labels = labels; self.depths = depths
        self.size = size; self.hand = nil
        screenToImage = .identity
    }
    init(frame:ARFrame,size:CGSize,hand:HandSample?) {
        labels = frame.segmentationBuffer
        depths = frame.estimatedDepthData
        self.hand = hand
        self.size = size
        screenToImage = frame.displayTransform(for:.portrait,viewportSize:size).inverted()
    }

    func mask(_ map:PlaneProjection, depth:CGFloat, window:CGSize, fine:Bool = false) -> CGImage? {
        guard labels != nil || hand != nil else { return nil }
        let w = fine ? 256 : 128, h = fine ? 156 : 78
        let stepX = window.width / CGFloat(w), stepY = window.height / CGFloat(h)
        guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let raw = ctx.data else { return nil }
        memset(raw,255,w*h*4)
        var occluded = false
        if let labels, CVPixelBufferLockBaseAddress(labels,.readOnly) == kCVReturnSuccess {
            defer { CVPixelBufferUnlockBaseAddress(labels,.readOnly) }
            let zBuffer = depths.flatMap { CVPixelBufferLockBaseAddress($0,.readOnly) == kCVReturnSuccess ? $0 : nil }
            defer { if let zBuffer { CVPixelBufferUnlockBaseAddress(zBuffer,.readOnly) } }
            let grid = Pixels(labels)
            let z = zBuffer.map(Pixels.init)
            for row in 0..<h {
                for col in 0..<w {
                    let local = CGPoint(x:(CGFloat(col)+0.5)*stepX,y:(CGFloat(row)+0.5)*stepY)
                    let p = map.project(local)
                    let uv = CGPoint(x:p.x/size.width,y:p.y/size.height).applying(screenToImage)
                    guard uv.x >= 0, uv.y >= 0, uv.x < 1, uv.y < 1, grid.label(uv) else { continue }
                    let panelDepth = depth * (1+map.u*local.x+map.v*local.y)
                    // Ease the transition at a depth crossing instead of
                    // flipping a pixel every time estimated depth jitters.
                    var value:UInt32 = 0
                    if let distance = z?.distance(uv) {
                        if distance >= panelDepth+0.045 { continue }
                        let fraction = max(0,min(1,(distance-panelDepth+0.005)/0.05))
                        let alpha = fraction*fraction*(3-2*fraction)
                        value = UInt32((alpha*255).rounded()) * 0x01010101
                    }
                    raw.storeBytes(of:value,toByteOffset:(row*w+col)*4,as:UInt32.self)
                    occluded = true
                }
            }
        }
        if let hand {
            // A detached hand is sometimes absent from the person matte.
            // Palm width provides a coarse proximity estimate without LiDAR.
            let estimate = 0.082 * size.width / max(1,hand.palm)
            // Palm size is a coarse depth cue. Fade through the crossing
            // instead of toggling the entire hand silhouette in one frame.
            let fraction = max(0,min(1,(depth-estimate+0.04)/0.08))
            if fraction > 0 {
                func local(_ screen:CGPoint) -> CGPoint? {
                    guard let p = map.unproject(screen) else { return nil }
                    return CGPoint(x:p.x/stepX,y:p.y/stepY)
                }
                let joints = hand.joints.map { $0.flatMap(local) }
                let polygon = [0,1,5,9,13,17].compactMap { joints[$0] }
                ctx.translateBy(x:0,y:CGFloat(h)); ctx.scaleBy(x:1,y:-1)
                ctx.setAllowsAntialiasing(true)
                ctx.setShouldAntialias(true)
                ctx.setBlendMode(.destinationOut)
                ctx.setAlpha(fraction*fraction*(3-2*fraction))
                ctx.setLineCap(.round); ctx.setLineJoin(.round)
                let span = hypot(map.a-map.tx*map.u,map.b-map.ty*map.u)
                ctx.setLineWidth(min(fine ? 56 : 28,max(1,0.19*hand.palm/max(span*stepX,0.01))))
                if polygon.count >= 3 {
                    ctx.addLines(between:polygon); ctx.closePath(); ctx.fillPath()
                }
                for finger in 0..<5 {
                    let first = 1+finger*4
                    let line = (first...first+3).compactMap { joints[$0] }
                    if line.count >= 2 { ctx.addLines(between:line); ctx.strokePath() }
                }
                occluded = true
            }
        }
        guard occluded else { return nil }
        return Self.feather(ctx)
    }

    // A normalized binomial filter softens only coverage at the silhouette.
    // The page, glass and camera image never pass through the filter.
    private static let kernel:[Int16] = [
        1, 4, 6, 4, 1,
        4,16,24,16, 4,
        6,24,36,24, 6,
        4,16,24,16, 4,
        1, 4, 6, 4, 1
    ]
    private static func feather(_ source:CGContext) -> CGImage? {
        let w = source.width, h = source.height
        guard let from = source.data,
              let output = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let to = output.data else { return source.makeImage() }
        var input = vImage_Buffer(data:from,height:vImagePixelCount(h),width:vImagePixelCount(w),rowBytes:source.bytesPerRow)
        var target = vImage_Buffer(data:to,height:vImagePixelCount(h),width:vImagePixelCount(w),rowBytes:output.bytesPerRow)
        let result = vImageConvolve_ARGB8888(&input,&target,nil,0,0,kernel,5,5,256,nil,vImage_Flags(kvImageEdgeExtend))
        return result == kvImageNoError ? output.makeImage() : source.makeImage()
    }

    private struct Pixels {
        let address:UnsafeMutableRawPointer?
        let width,height,stride:Int
        let format:OSType
        init(_ buffer:CVPixelBuffer) {
            address = CVPixelBufferGetBaseAddress(buffer)
            width = CVPixelBufferGetWidth(buffer); height = CVPixelBufferGetHeight(buffer)
            stride = CVPixelBufferGetBytesPerRow(buffer)
            format = CVPixelBufferGetPixelFormatType(buffer)
        }
        func label(_ uv:CGPoint) -> Bool {
            let offset = Int(uv.y*CGFloat(height))*stride+Int(uv.x*CGFloat(width))
            return (address?.load(fromByteOffset:offset,as:UInt8.self) ?? 0) > 0
        }
        func distance(_ uv:CGPoint) -> CGFloat? {
            guard format == kCVPixelFormatType_DepthFloat32 || format == kCVPixelFormatType_OneComponent32Float else { return nil }
            let offset = Int(uv.y*CGFloat(height))*stride+4*Int(uv.x*CGFloat(width))
            guard let z = address?.load(fromByteOffset:offset,as:Float.self), z.isFinite, z > 0 else { return nil }
            return CGFloat(z)
        }
    }
}
