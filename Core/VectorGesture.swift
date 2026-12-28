import Foundation

/// Distances are fractions of the visible palm width. Different thresholds on
/// contact and release prevent noisy fingertips from generating extra clicks.
struct VectorGesture {
    enum Event: Equatable {
        case select(UUID), drag(UUID), release(UUID), zoom(UUID)
    }
    var held: UUID?
    private var candidate: UUID?
    private var closedAt = 0.0
    private var moving = false
    private var lastClick: (UUID,Double)?
    private var open = true
    private var lastSeen = -1.0

    mutating func reset() -> Event? {
        let event = moving ? held.map(Event.release) : nil
        self = Self()
        return event
    }
    mutating func input(at t:Double, ratio:Double?, hit:UUID?) -> Event? {
        guard let ratio, ratio.isFinite else {
            if t - lastSeen > 0.18 { return reset() }
            return nil
        }
        lastSeen = t
        if let id = held {
            if ratio >= 0.53 {
                held = nil
                open = true
                if moving { moving = false; lastClick = nil; return .release(id) }
                if let last = lastClick, last.0 == id, t-last.1 < 0.58 {
                    lastClick = nil
                    return .zoom(id)
                }
                lastClick = (id,t)
            } else if t-closedAt >= 0.23 {
                moving = true
                return .drag(id)
            }
            return nil
        }
        if ratio >= 0.53 { candidate = nil; open = true }
        if open && ratio <= 0.29 {
            guard let id = hit else { open = false; candidate = nil; return nil }
            if candidate != id { candidate = id; closedAt = t; return nil }
            if t-closedAt >= 0.025 {
                held = id
                candidate = nil
                open = false
                return .select(id)
            }
        }
        return nil
    }
}

extension Panel {
    mutating func toggleZoom() {
        guard !locked else { return }
        if let normalScale {
            scale = normalScale
            self.normalScale = nil
        } else {
            normalScale = scale
            scale = min(3, scale * 1.38)
        }
    }
}

enum RoomRecovery {
    static func shouldRestart(tryingMap:Bool, normal:Bool, elapsed:Double) -> Bool {
        tryingMap && !normal && elapsed > 12
    }
    static func slot(_ index:Int) -> (column:Int,row:Int) {
        let i = min(14,max(0,index))
        return ([0,1,-1,2,-2][i%5],[0,1,-1][i/5])
    }
}
