import Foundation

// Map points in a flat browser to the camera image. Each anchor corner has
// an independent camera-space depth, so the far edge shrinks in perspective.
struct PlaneProjection {
    // Smooth tiny projection noise only. Large movements stay in sync with
    // the camera, and the actual world transform is never filtered.
    static func stabilize(_ point:CGPoint,previous:CGPoint) -> CGPoint {
        let dx = point.x-previous.x, dy = point.y-previous.y
        let delta = hypot(dx,dy)
        guard delta.isFinite, delta < 3 else { return point }
        let amount = 0.28 + 0.72 * delta / 3
        return CGPoint(x:previous.x+dx*amount,y:previous.y+dy*amount)
    }
    struct Corner {
        var point: CGPoint
        var depth: CGFloat
    }
    let a, b, c, d, tx, ty, u, v: CGFloat

    init?(size: CGSize, origin:Corner, right:Corner, bottom:Corner) {
        guard size.width > 0, size.height > 0,
              [origin,right,bottom].allSatisfy({ $0.depth > 0.04 && $0.depth.isFinite &&
                  $0.point.x.isFinite && $0.point.y.isFinite }),
              right.depth + bottom.depth - origin.depth > 0.04 else { return nil }
        let rx = right.depth / origin.depth
        let ry = bottom.depth / origin.depth
        tx = origin.point.x
        ty = origin.point.y
        a = (right.point.x * rx - tx) / size.width
        b = (right.point.y * rx - ty) / size.width
        c = (bottom.point.x * ry - tx) / size.height
        d = (bottom.point.y * ry - ty) / size.height
        u = (rx - 1) / size.width
        v = (ry - 1) / size.height
        let horizontal = CGPoint(x:right.point.x-tx,y:right.point.y-ty)
        let vertical = CGPoint(x:bottom.point.x-tx,y:bottom.point.y-ty)
        guard horizontal.x * vertical.y - vertical.x * horizontal.y > 1 else { return nil }
    }

    func unproject(_ point:CGPoint) -> CGPoint? {
        let ax = a-point.x*u, bx = c-point.x*v
        let ay = b-point.y*u, by = d-point.y*v
        let det = ax*by-bx*ay
        guard abs(det) > 1e-9 else { return nil }
        let x = point.x-tx, y = point.y-ty
        return CGPoint(x:(by*x-bx*y)/det,y:(ax*y-ay*x)/det)
    }

    func project(_ p:CGPoint) -> CGPoint {
        let w = p.x * u + p.y * v + 1
        return CGPoint(x:(a*p.x + c*p.y + tx)/w,y:(b*p.x + d*p.y + ty)/w)
    }
}
