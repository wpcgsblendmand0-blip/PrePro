import SwiftUI
import WebKit
import RealityKit
import ARKit

@MainActor final class PanelBrowser: ObservableObject {
    @Published private(set) var current: WebSession?
    @Published private(set) var pages = [UUID:WebSession]()
    private var policy = WindowPolicy()
    private var temporary = [UUID:WKWebsiteDataStore]()
    private var saving = Set<UUID>()

    func select(_ panel:Panel?, in store:Store) {
        guard !store.locked else { suspend(); return }
        let panels = store.db.workspace.panels
        let target = panels.first { $0.id == panel?.id && $0.browser && !$0.hidden }
        policy.update(panels:panels,selected:target?.id)
        for (id,session) in pages where id != target?.id { session.select(false) }
        for id in Array(pages.keys) where !policy.live.contains(id) {
            pages.removeValue(forKey:id)?.retire()
        }
        for p in panels where policy.live.contains(p.id) && pages[p.id] == nil {
            let profile:WKWebsiteDataStore
            if let id = p.savedProfile { profile = WKWebsiteDataStore(forIdentifier:id) }
            else {
                profile = temporary[p.id] ?? .nonPersistent()
                temporary[p.id] = profile
            }
            let page = WebSession(profile:profile,spatial:true,initiallyQuiet:p.muted || p.id != target?.id)
            page.start(p.url,panel:p.id,store:store)
            pages[p.id] = page
        }
        current = target.flatMap { pages[$0.id] }
        current?.select(true)
    }
    func suspend() { for page in pages.values { page.view.pauseAllMediaPlayback() } }

    // Closing a private tab retires the view immediately, even if the AR scene
    // is inactive. Demoting it from the five live views keeps its memory store.
    func reconcile(previous:Workspace,workspace:Workspace) {
        for p in previous.panels where p.browser {
            let replacement = workspace.panels.first { $0.id == p.id && $0.browser }
            guard replacement == nil || replacement?.savedProfile != p.savedProfile else { continue }
            if current?.panelID == p.id { current = nil }
            pages.removeValue(forKey:p.id)?.retire()
            if let store = temporary.removeValue(forKey:p.id) { Self.clear(store) }
        }
        if previous.savedTabs != workspace.savedTabs {
            let keep = Set(workspace.saved.map(\.id))
            for tab in previous.saved where !keep.contains(tab.id) { Self.purge(tab.id) }
        }
    }
    private static func clear(_ store:WKWebsiteDataStore) {
        store.removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast,completionHandler:{})
    }
    private static func purge(_ id:UUID,attempt:Int = 0) {
        if attempt == 0 { clear(WKWebsiteDataStore(forIdentifier:id)) }
        // WebKit can retain the outgoing view briefly during sheet dismissal.
        DispatchQueue.main.asyncAfter(deadline:.now() + (attempt == 0 ? 0.4 : 2)) {
            WKWebsiteDataStore.remove(forIdentifier:id) { error in
                if error != nil && attempt < 3 { Self.purge(id,attempt:attempt+1) }
            }
        }
    }
    func removeOrphanedProfiles(store:Store) {
        WKWebsiteDataStore.fetchAllDataStoreIdentifiers { [weak store] ids in
            guard let store else { return }
            let saved = Set(store.db.workspace.saved.map(\.id))
            for id in ids where !saved.contains(id) { Self.purge(id) }
        }
    }
    func save(_ panel:Panel,in store:Store) async {
        guard panel.browser, panel.savedProfile == nil, saving.insert(panel.id).inserted else { return }
        defer { saving.remove(panel.id) }
        let profile = UUID()
        let target = WKWebsiteDataStore(forIdentifier:profile)
        // Explicit opt-in only. Keep the same site's cookies in WebKit, without
        // logging, exporting or extending their lifetime.
        if let memory = temporary[panel.id], let url = safeURL(panel.url), let host = url.host?.lowercased() {
            for cookie in await memory.httpCookieStore.allCookies() {
                let domain = cookie.domain.trimmingCharacters(in:CharacterSet(charactersIn:".")).lowercased()
                guard !domain.isEmpty, host == domain || host.hasSuffix("." + domain) else { continue }
                await target.httpCookieStore.setCookie(cookie)
            }
        }
        guard !store.locked, !Task.isCancelled,
              let p = store.db.workspace.panels.first(where:{ $0.id == panel.id }),
              p.savedProfile == nil, p.url == panel.url,
              store.change({ db in
                  guard let i = db.workspace.panels.firstIndex(where:{ $0.id == p.id }) else { return }
                  db.workspace.panels[i].savedProfile = profile
                  let title = self.pages[panel.id]?.view.title ?? ""
                  db.workspace.savedTabs = db.workspace.saved + [SavedTab(id:profile,url:panel.url,title:title)]
              }) else {
            Self.purge(profile)
            if !store.locked { store.error = "Tab changed. Wait for the page to finish loading and save again." }
            return
        }
        if store.page == .ar {
            select(store.db.workspace.panels.first(where:{ $0.id == store.db.workspace.selection }),in:store)
        }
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
                TextField("Search or type a URL",text:$text)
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


@MainActor final class GlassWindow: UIView {
    let glass = UIVisualEffectView(effect:UIGlassEffect(style:.regular))
    let web = BrowserHost()
    let title = UILabel()
    let rows = (0..<4).map { _ in UILabel() }
    let matte = CALayer()
    var mapping: PlaneProjection?
    var originDepth:CGFloat = 0
    var distance:CGFloat = 0
    var onScreen = false

    init() {
        super.init(frame:CGRect(x:0,y:0,width:560,height:340))
        layer.anchorPoint = .zero
        layer.position = .zero
        layer.cornerRadius = 19
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        layer.allowsEdgeAntialiasing = true
        isUserInteractionEnabled = false
        isHidden = true
        glass.frame = bounds
        glass.layer.cornerRadius = 19
        glass.clipsToBounds = true
        addSubview(glass)
        web.frame = bounds.insetBy(dx:3,dy:3)
        web.clipsToBounds = true; web.layer.cornerRadius = 16
        title.frame = CGRect(x:25,y:19,width:510,height:49)
        title.font = .systemFont(ofSize:31,weight:.bold)
        title.textColor = .label
        for (i,row) in rows.enumerated() {
            row.frame = CGRect(x:25,y:78+i*61,width:510,height:57)
            row.font = .systemFont(ofSize:23,weight:.medium); row.textColor = .label
            glass.contentView.addSubview(row)
        }
        glass.contentView.addSubview(title)
        glass.contentView.addSubview(web)
        matte.frame = bounds
        matte.magnificationFilter = .linear
        matte.minificationFilter = .linear
    }
    required init?(coder:NSCoder) { fatalError("Use init()") }
    func configure(_ p:Panel,room:RoomView.Coordinator) {
        let state = room.owner, active = p.id == state.selected
        let accent = UIColor(Theme.all[state.store.prefs.theme].accent)
        let highlight = active && !state.clean
        layer.borderColor = (highlight ? accent : UIColor.white.withAlphaComponent(0.55)).cgColor
        layer.borderWidth = highlight ? 2.2 : 0.9
        let page = state.pages[p.id]
        let visible = page != nil && !(active && state.showingFocus)
        if visible, let page {
            if page.view.superview !== web { web.detach(); web.mount(page.view) }
        } else { web.detach() }
        web.isHidden = !visible
        isUserInteractionEnabled = visible && (state.clean || (active && state.browse))
        title.isHidden = p.browser
        title.text = p.type.rawValue
        let items = state.store.db.panelData(p)
        for (i,row) in rows.enumerated() {
            row.text = nil
            if i < items.count {
                let r = items[i]
                let progress = r.kind == .project ? state.store.db.progress(r.id)?.formatted(.percent) : nil
                let label = r.kind.timer ? clockText(r.left(.now)) : progress ?? r.status.rawValue
                row.text = label+"   ·   "+r.title
            } else if i == 0 && !p.browser { row.text = "Open Focus to view or add work" }
            else if i == 1 && p.browser && page == nil { row.text = "Tap to activate this tab" }
        }
    }

    func position(model:Entity, view:ARView, frame:ARFrame, camera:simd_float4x4, eye:SIMD3<Float>) {
        let world = model.transformMatrix(relativeTo:nil)
        let localEye = world.inverse * SIMD4<Float>(eye,1)
        // Reverse the horizontal axis when walking behind the plane so the
        // same page remains readable and points map to their actual targets.
        let side: Float = localEye.z < 0 ? -1 : 1
        func corner(_ x:Float,_ y:Float) -> PlaneProjection.Corner? {
            let p = world * SIMD4<Float>(x*side,y,0,1)
            let depth = -(camera * p).z
            guard depth > 0.04 else { return nil }
            var point = frame.camera.projectPoint(SIMD3<Float>(p.x,p.y,p.z),orientation:.portrait,viewportSize:view.bounds.size)
            if !isHidden, let mapping {
                let local = CGPoint(x:x < 0 ? 0 : bounds.width,y:y > 0 ? 0 : bounds.height)
                point = PlaneProjection.stabilize(point,previous:mapping.project(local))
            }
            return .init(point:point,depth:CGFloat(depth))
        }
        guard let tl = corner(-0.28,0.17), let tr = corner(0.28,0.17), let bl = corner(-0.28,-0.17),
              let m = PlaneProjection(size:bounds.size,origin:tl,right:tr,bottom:bl) else {
            mapping = nil; onScreen = false; isHidden = true; return
        }
        let br = m.project(CGPoint(x:bounds.width,y:bounds.height))
        onScreen = max(tl.point.x,tr.point.x,bl.point.x,br.x) > 0 && min(tl.point.x,tr.point.x,bl.point.x,br.x) < view.bounds.width
            && max(tl.point.y,tr.point.y,bl.point.y,br.y) > 0 && min(tl.point.y,tr.point.y,bl.point.y,br.y) < view.bounds.height
        mapping = m; originDepth = tl.depth; distance = (tr.depth+bl.depth)*0.5
        var t = CATransform3DIdentity
        t.m11 = m.a; t.m12 = m.b; t.m14 = m.u
        t.m21 = m.c; t.m22 = m.d; t.m24 = m.v
        t.m41 = m.tx; t.m42 = m.ty
        layer.transform = t
        isHidden = !onScreen
    }

    func apply(_ people:PeopleMatte?, fine:Bool) {
        guard let map = mapping, let people, let image = people.mask(map,depth:originDepth,window:bounds.size,fine:fine) else {
            layer.mask = nil; return
        }
        matte.contents = image
        if layer.mask == nil { layer.mask = matte }
    }
}

@MainActor final class WindowProjector: NSObject {
    private weak var room: RoomView.Coordinator?
    private var frames: CADisplayLink?
    private var windows = [UUID:GlassWindow]()
    private var order = [UUID]()
    private let tracker = HandTracker()
    private var lastMask = -1.0
    private var lastFrame = -1.0
    private var lastGood = -1.0

    func install(in view:ARView,room:RoomView.Coordinator) {
        self.room = room
        let link = CADisplayLink(target:self,selector:#selector(project))
        let fps:Float = room.owner.store.prefs.quality == 0 ? 30 : 60
        link.preferredFrameRateRange = CAFrameRateRange(minimum:24,maximum:fps,preferred:fps)
        link.add(to:.main,forMode:.common)
        frames = link
    }
    func update() {
        guard let room, let view = room.view else { return }
        for id in Array(windows.keys) where room.anchored[id] == nil {
            windows[id]?.web.detach()
            windows.removeValue(forKey:id)?.removeFromSuperview()
        }
        for p in room.owner.panels where room.anchored[p.id] != nil {
            if windows[p.id] == nil {
                let content = GlassWindow()
                windows[p.id] = content
                view.addSubview(content)
                order.removeAll()
            }
            windows[p.id]?.configure(p,room:room)
        }
        if room.owner.paused { tracker.stop() }
    }
    func stop() {
        tracker.stop()
        frames?.invalidate(); frames = nil
        for window in windows.values { window.web.detach(); window.removeFromSuperview() }
        windows.removeAll()
    }
    func hit(at point:CGPoint) -> UUID? {
        // A shared inverse projection keeps tap, pinch and drag hit tests in
        // agreement, including when viewing the back of a rotated window.
        for id in order.reversed() {
            guard let w = windows[id], !w.isHidden, let local = w.mapping?.unproject(point) else { continue }
            if w.bounds.contains(local) { return id }
        }
        return nil
    }
    func isBrowsing(_ target:UIView) -> Bool {
        windows.values.contains { $0.isUserInteractionEnabled && target.isDescendant(of:$0.web) }
    }
    @objc private func project() {
        guard let room,let view = room.view, let frame = view.session.currentFrame,
              !view.bounds.isEmpty, frame.timestamp != lastFrame else { return }
        lastFrame = frame.timestamp
        if !room.adequate {
            if lastFrame-lastGood > 1.2 { windows.values.forEach { $0.isHidden = true } }
            return
        }
        lastGood = lastFrame
        let prefs = room.owner.store.prefs
        if !room.owner.paused && prefs.usesLayering {
            tracker.update(frame:frame,size:view.bounds.size)
        }
        // Derive visibility, screen coordinates and depth from the same frame.
        let pose = frame.camera.transform
        let camera = frame.camera.viewMatrix(for:.portrait)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id,window) in windows {
            guard let entity = room.anchored[id]?.children.first else { continue }
            window.position(model:entity,view:view,frame:frame,camera:camera,eye:SIMD3<Float>(pose.columns.3.x,pose.columns.3.y,pose.columns.3.z))
        }
        let sorted = windows.keys.sorted {
            let da = ((windows[$0]?.distance ?? 0)*100).rounded()
            let db = ((windows[$1]?.distance ?? 0)*100).rounded()
            if da == db {
                // Put the selected window on top when two panels have equal depth.
                if $0 == room.owner.selected { return false }
                if $1 == room.owner.selected { return true }
                return $0.uuidString < $1.uuidString
            }
            return da > db
        }
        if sorted != order {
            order = sorted
            for id in sorted { if let w = windows[id] { view.bringSubviewToFront(w) } }
        }
        if lastFrame-lastMask >= (windows.count > 5 ? 0.09 : 0.045) {
            lastMask = lastFrame
            let people = prefs.usesLayering ? PeopleMatte(frame:frame,size:view.bounds.size,hand:tracker.sample) : nil
            let fine = prefs.quality != 0 && ProcessInfo.processInfo.thermalState.rawValue < 2
            for (id,window) in windows where !window.isHidden {
                window.apply(people,fine:fine && id == room.owner.selected)
            }
        }
        CATransaction.commit()
    }
}
