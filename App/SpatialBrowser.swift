import SwiftUI
import WebKit
import RealityKit
import ARKit

extension Panel {
    var browser: Bool { type == .web || type == .search }
}

@MainActor final class PanelBrowser: ObservableObject {
    @Published private(set) var current: WebSession?
    func select(_ panel:Panel?, in store:Store) {
        let target = panel.flatMap { $0.browser && !$0.hidden ? $0 : nil }
        guard current?.panelID != target?.id else { return }
        current?.retire()
        current = nil
        guard let target, !store.locked else { return }
        let page = WebSession()
        page.start(target.url,panel:target.id,store:store)
        current = page
    }
}

struct PlaneSearch: View {
    @ObservedObject var session:WebSession
    @Binding var browse: Bool
    let request: Int
    @State private var text = ""
    @FocusState private var typing: Bool
    var body: some View {
        VStack(spacing:6) {
            if session.offline || !session.message.isEmpty {
                Text(session.offline ? "Reconnect to browse" : session.message)
                    .font(.subheadline).padding(10).crystal()
            }
            HStack(spacing:8) {
                if session.loading { ProgressView() }
                else { Image(systemName:"magnifyingglass").foregroundStyle(.secondary) }
                TextField(URL(string:session.address)?.host ?? "Search Google or type a URL",text:$text)
                    .focused($typing).keyboardType(.webSearch).submitLabel(.go)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onSubmit(go).accessibilityIdentifier("planeAddress")
                if typing {
                    Button("Go",action:go).buttonStyle(.glassProminent)
                    Button("Cancel",systemImage:"xmark") { typing = false; text = "" }
                        .labelStyle(.iconOnly).buttonStyle(.glass)
                } else {
                    Button {
                        browse.toggle()
                        if !browse { session.view.endEditing(true) }
                    } label: {
                        Label(browse ? "Move" : "Browse",systemImage:browse ? "arrow.up.and.down.and.arrow.left.and.right" : "hand.tap")
                    }.buttonStyle(.glass)
                }
            }.padding(.leading,16).padding(.trailing,6).padding(.vertical,6).crystal(radius:32)
        }
        .onChange(of:request) { _,_ in typing = true }
    }
    func go() {
        guard WebSession.url(text) != nil else {
            session.message = "Type a search or an HTTPS address."
            return
        }
        typing = false
        session.address = text
        session.go()
        text = ""
        browse = true
    }
}

// UIKit keeps WebKit's own touch handling and video compositing. Project
// the actual view with ARKit poses, never a stream of screen captures.
@MainActor final class ProjectedBrowser: NSObject {
    let host = BrowserHost()
    private weak var room: RoomView.Coordinator?
    private var frames: CADisplayLink?

    func install(in view: ARView, room:RoomView.Coordinator) {
        self.room = room
        host.isHidden = true
        host.bounds = CGRect(x:0,y:0,width:530,height:250)
        host.layer.anchorPoint = .zero
        host.layer.position = .zero
        host.layer.cornerRadius = 14
        host.clipsToBounds = true
        view.addSubview(host)
        let link = CADisplayLink(target:self,selector:#selector(project))
        link.preferredFrameRateRange = CAFrameRateRange(minimum:24,maximum:60,preferred:60)
        link.isPaused = true
        link.add(to:.main,forMode:.common)
        frames = link
    }

    func update() {
        guard let room, !room.owner.paused, let page = room.owner.web,
              page.panelID == room.owner.selected else {
            frames?.isPaused = true
            host.isHidden = true
            host.detach()
            return
        }
        if page.view.superview !== host {
            host.detach()
            host.mount(page.view)
        }
        host.isUserInteractionEnabled = room.owner.browse
        frames?.isPaused = false
        project()
    }

    func stop() {
        frames?.invalidate()
        frames = nil
        host.detach()
        host.removeFromSuperview()
    }

    @objc private func project() {
        guard let room, let view = room.view, room.adequate, !room.waiting,
              let id = room.owner.selected, let model = room.anchored[id]?.children.first,
              model.isAnchored, !room.owner.paused else { host.isHidden = true; return }
        let world = model.transformMatrix(relativeTo:nil)
        let camera = view.cameraTransform.matrix.inverse
        func corner(_ x:Float,_ y:Float) -> PlaneProjection.Corner? {
            let p = world * SIMD4<Float>(x,y,0.001,1)
            let depth = -(camera * p).z
            guard depth > 0.04, let point = view.project(SIMD3<Float>(p.x,p.y,p.z)) else { return nil }
            return .init(point:point,depth:CGFloat(depth))
        }
        guard let top = corner(-0.265,0.095), let right = corner(0.265,0.095),
              let bottom = corner(-0.265,-0.155),
              let m = PlaneProjection(size:host.bounds.size,origin:top,right:right,bottom:bottom) else {
            host.isHidden = true
            return
        }
        var t = CATransform3DIdentity
        t.m11 = m.a; t.m12 = m.b; t.m14 = m.u
        t.m21 = m.c; t.m22 = m.d; t.m24 = m.v
        t.m41 = m.tx; t.m42 = m.ty
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.layer.transform = t
        host.isHidden = false
        CATransaction.commit()
    }
}
