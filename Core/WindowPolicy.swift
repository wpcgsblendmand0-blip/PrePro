import Foundation

// Private tabs exist in the running library only. All app-owned storage and
// export paths pass through this projection before encoding.
extension Library {
    var durable: Library {
        var copy = self
        copy.workspace.panels.removeAll { $0.browser && $0.savedProfile == nil }
        if let selected = workspace.selection, !copy.workspace.panels.contains(where:{ $0.id == selected }) {
            copy.workspace.selection = nil
        }
        return copy
    }
    func alarmRecords(at now:Date) -> [Record] {
        active.filter { !$0.status.closed && ($0.reminder ?? .distantPast) > now }
            .sorted { ($0.reminder ?? .distantFuture) < ($1.reminder ?? .distantFuture) }
    }
}

struct WindowPolicy {
    static let limit = 5
    private(set) var live = [UUID]()
    mutating func update(panels:[Panel],selected:UUID?) {
        let available = panels.filter { $0.browser && !$0.hidden }.map(\.id)
        live.removeAll { !available.contains($0) || $0 == selected }
        if let selected, available.contains(selected) { live.insert(selected,at:0) }
        for id in available where live.count < Self.limit && !live.contains(id) { live.append(id) }
        live = Array(live.prefix(Self.limit))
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
            scale = min(3,scale * 1.38)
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
