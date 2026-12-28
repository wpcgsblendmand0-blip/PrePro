import SwiftUI
import ARKit
import WebKit
import RealityKit
import AVFoundation

enum RoomMap {
    static var url: URL { URL.applicationSupportDirectory.appendingPathComponent("PreProRoom.map") }
    static func remove() { try? FileManager.default.removeItem(at:url) }
    static func read() -> ARWorldMap? {
        guard let bytes = try? Data(contentsOf:url) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass:ARWorldMap.self,from:bytes)
    }
}
extension Library {
    func panelData(_ p: Panel) -> [Record] {
        let rows = scoped(p.project)
        switch p.type {
        case .web,.search: return []
        case .projects,.detail,.analytics: return rows.filter { $0.kind == .project }
        case .daily: return self.rows(for:.today,project:p.project)
        case .stories: return self.rows(for:.stories,project:p.project)
        case .notes: return rows.filter { $0.kind == .note }
        case .renders: return self.rows(for:.renders,project:p.project)
        case .completed: return rows.filter { $0.status == .done }
        case .pending: return rows.filter { $0.kind.taskLike && !$0.status.closed }
        case .milestones: return self.rows(for:.milestones,project:p.project)
        case .focus: return self.rows(for:.focus,project:p.project)
        case .planner: return self.rows(for:.deadlines,project:p.project)
        case .custom: return self.rows(for:.brief,project:p.project)
        }
    }
}
struct SpatialView: View {
    @Environment(Store.self) var store
    @Environment(\.scenePhase) var phase
    @State private var permission = AVCaptureDevice.authorizationStatus(for:.video)
    @State private var status = "Move slowly to find a surface."
    @State private var selected: UUID?
    @State private var focus: Panel?
    @StateObject private var browser = PanelBrowser()
    @State private var inFocus = false
    @State private var browse = false
    @State private var request = 0
    @State private var format = ""
    @State private var adding = false
    @State private var listing = false
    @State private var reset = false
    @State private var close = false
    @State private var rebase = false
    @State private var missing = Set<UUID>()
    @State private var session = UUID()
    @State private var save = 0
    @Environment(\.openURL) var open
    var panels: [Panel] { store.db.workspace.panels }
    var chosen: Panel? { panels.first { $0.id == selected } }
    var full: Bool { panels.count >= store.prefs.panelLimit }
    var available: Bool { ARWorldTrackingConfiguration.isSupported && permission == .authorized }
    var body: some View {
        ZStack {
            if store.page == .ar && phase == .active && available && !store.locked {
                RoomView(store:store,selected:$selected,status:$status,focus:$focus,format:$format,panels:panels,signal:store.signal,save:save,paused:focus != nil || inFocus,web:browser.current,browse:browse,request:$request,missing:$missing)
                    .id(session).ignoresSafeArea()
            } else if !available {
                CanvasLight()
                VStack {
                    ContentUnavailableView("Spatial panel list",systemImage:"viewfinder",description:Text(ARWorldTrackingConfiguration.isSupported ? "Allow camera access to place panels." : "World tracking needs a supported iPhone."))
                        .frame(maxHeight:220)
                    if permission == .denied { Button("Open Settings") { if let url = URL(string:UIApplication.openSettingsURLString) { open(url) } } }
                    List(panels) { p in
                        Button(p.type.rawValue) { selected = p.id; focus = p }.glassRow().accessibilityIdentifier("panelEntry")
                    }
                }.padding(.vertical,80)
            }
            VStack {
                HStack {
                    Button("Panels",systemImage:"square.stack.3d.up") { listing = true }.buttonStyle(.glass)
                    Spacer()
                    Text("\(panels.count)/\(store.prefs.panelLimit)").padding(10).glassEffect()
                    Button("Add panel",systemImage:"plus") { adding = true }.labelStyle(.iconOnly).buttonStyle(.glassProminent)
                        .controlSize(.large).disabled(full).accessibilityIdentifier("addPanel")
                }
                if full { Text("Close a panel to add another.").padding(8).glassEffect() }
                if available {
                    if !missing.isEmpty {
                        Button("Reposition saved panels",systemImage:"move.3d") { rebase = true }.buttonStyle(.glass)
                    }
                    Text(status).font(.subheadline).multilineTextAlignment(.center).padding(12).crystal().allowsHitTesting(false)
                    if !format.isEmpty { Text(format).font(.footnote.monospacedDigit()).padding(9).glassEffect() }
                }
                Spacer()
                if let p = chosen {
                    if missing.contains(p.id) && available && !p.locked {
                        Button("Place here",systemImage:"viewfinder") { edit(p) { $0.transform = []; $0.hidden = false } }
                            .buttonStyle(.glassProminent)
                    } else if let page = browser.current, page.panelID == p.id && available {
                        PlaneSearch(session:page,browse:$browse,request:request).id(p.id)
                    }
                    HStack {
                        Button("Focus",systemImage:"arrow.up.left.and.arrow.down.right") { focus = p }.disabled(p.hidden).accessibilityLabel("Focus")
                        Button(p.locked ? "Unlock" : "Lock",systemImage:p.locked ? "lock.open" : "lock") { edit(p) { $0.locked.toggle() } }
                        Menu("More",systemImage:"ellipsis") {
                            Button("Duplicate") {
                                var copy = p; copy.id = UUID(); copy.transform = []; copy.hidden = false; copy.locked = false
                                add(copy)
                            }.disabled(full)
                            Button(p.hidden ? "Show" : "Minimize") { edit(p) { $0.hidden.toggle() } }
                            Button("Place in front") { edit(p) { $0.transform = []; $0.hidden = false; $0.angle = 0; $0.scale = 1 } }.disabled(p.locked)
                            Button("Close panel",role:.destructive) { close = true }
                        }
                    }.buttonStyle(.glass).padding(6)
                }
            }.padding()
        }.toolbar(.hidden,for:.navigationBar)
        .task(id:store.page == .ar && phase == .active) {
            guard store.page == .ar && phase == .active && ARWorldTrackingConfiguration.isSupported else { return }
            if AVCaptureDevice.authorizationStatus(for:.video) == .notDetermined { _ = await AVCaptureDevice.requestAccess(for:.video) }
            permission = AVCaptureDevice.authorizationStatus(for:.video)
        }
        .sheet(isPresented:$adding) { PanelBuilder { add($0) } }
        .onChange(of:chosen?.id,initial:true) { _,_ in
            browse = false
            browser.select(chosen,in:store)
        }
        .onChange(of:chosen?.hidden) { _,_ in browser.select(chosen,in:store) }
        .onChange(of:phase) { _,p in
            if p != .active { browser.current?.view.pauseAllMediaPlayback() }
        }
        .onChange(of:store.page) { _,page in
            if page != .ar { browser.current?.view.pauseAllMediaPlayback() }
        }
        .sheet(item:$focus,onDismiss:{
            inFocus = false
            browse = false
        }) { p in
            PanelFocus(panel:p,browser:browser)
                .onAppear {
                    inFocus = true
                    browser.select(p,in:store)
                }.presentationDragIndicator(.visible)
        }
        .sheet(isPresented:$listing) {
            NavigationStack {
                List {
                    ForEach(panels) { p in
                        Button {
                            selected = p.id; listing = false
                        } label: {
                            Label(p.type.rawValue,systemImage:p.hidden ? "eye.slash" : p.locked ? "lock" : "rectangle")
                            if let r = store.db.get(p.project) { Text(r.title).font(.caption) }
                        }
                    }
                    if available {
                        Button("Save room map") { save += 1; listing = false }
                        Button("Retry tracking") { session = UUID(); listing = false }
                        Button("Reposition in this room") { listing = false; rebase = true }
                    }
                    Button("Reset workspace",role:.destructive) { listing = false; reset = true }
                    Text("Tap a browser to type. Double-tap for Focus, then swipe down to return the live page to its panel. Choose Browse to use website controls or Move to drag, pinch and rotate. The top edge stays draggable. Save a room map on this iPhone to restore positions on your next visit.")
                }.litPage().navigationTitle("Panels")
                .toolbar { ToolbarItem { Button("Done") { listing = false } } }
            }
        }
        .confirmationDialog("Close this panel?",isPresented:$close,titleVisibility:.visible) {
            Button("Close panel",role:.destructive) { store.change { $0.workspace.panels.removeAll { $0.id == selected } }; selected = nil }
        }
        .confirmationDialog("Remove all panels and the saved map?",isPresented:$reset,titleVisibility:.visible) {
            Button("Reset",role:.destructive) { if store.change({ $0.workspace = Workspace() }) { RoomMap.remove(); session = UUID(); selected = nil } }
        }
        .confirmationDialog("Clear the map and reposition all panels, including locked panels?",isPresented:$rebase,titleVisibility:.visible) {
            Button("Reposition",role:.destructive) {
                if store.change({ db in for i in db.workspace.panels.indices { db.workspace.panels[i].transform = [] } }) { RoomMap.remove(); session = UUID() }
            }
        }
    }
    func add(_ panel: Panel) {
        if store.change({ try $0.workspace.add(panel,limit:$0.settings.panelLimit) }) { selected = panel.id; adding = false }
    }
    func edit(_ panel: Panel, _ block: (inout Panel) -> Void) {
        store.change { db in if let i = db.workspace.panels.firstIndex(where:{ $0.id == panel.id }) { block(&db.workspace.panels[i]) } }
    }
}
struct PanelBuilder: View {
    @Environment(\.dismiss) var dismiss
    @State private var kind = PanelType.web
    @Environment(Store.self) var store
    @State private var project: UUID?
    @State private var address = ""
    @State private var message = ""
    let add: (Panel) -> Void
    var body: some View {
        NavigationStack {
            Form {
                Picker("Content",selection:$kind) { ForEach(PanelType.allCases,id:\.self) { Text($0.rawValue) } }.glassRow(.blue)
                if kind == .web || kind == .search {
                    TextField("Google or HTTPS address",text:$address).keyboardType(.webSearch).textInputAutocapitalization(.never).autocorrectionDisabled().glassRow()
                    Text("Leave blank for Google. Tap to type or double-tap to open Focus. Swipe down to return the page to AR.").foregroundStyle(.secondary).glassRow()
                } else { ProjectPicker(value:$project).glassRow() }
                if !message.isEmpty { Text(message) }
            }.litPage().navigationTitle("New panel")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("Place") {
                        var p = Panel(type:kind,project:project)
                        if kind == .web || kind == .search {
                            p.muted = store.prefs.mute
                            guard let url = WebSession.url(address.isEmpty ? WebSession.startPage : address) else { message = "Enter an HTTPS page or search."; return }
                            p.url = url.absoluteString
                        }
                        if kind == .detail && project == nil { message = "Choose a project."; return }
                        add(p)
                    }
                }
            }
        }
    }
}
struct PanelFocus: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    var panel: Panel
    @ObservedObject var browser: PanelBrowser
    var body: some View {
        NavigationStack {
            Group {
                switch panel.type {
                case .web,.search:
                    if let page = browser.current, page.panelID == panel.id {
                        Browser(address:panel.url,panel:panel.id,session:page)
                    } else if panel.hidden { Text("Show this panel to browse.") }
                    else { ProgressView() }
                case .detail: if let id = panel.project { Detail(id:id) }
                case .analytics: Analytics(project:panel.project)
                default:
                    let rows = store.db.panelData(panel)
                    List(rows) { RecordLink(r:$0) }
                        .overlay { if rows.isEmpty { ContentUnavailableView("No matching work",systemImage:"rectangle") } }
                }
            }.navigationTitle(panel.type.rawValue).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private extension simd_float4x4 {
    var numbers: [Float] { (0..<16).map { self[$0/4][$0%4] } }
    init(values: [Float]) {
        self = matrix_identity_float4x4
        for i in values.indices.prefix(16) { self[i/4][i%4] = values[i] }
    }
}
struct RoomView: UIViewRepresentable {
    let store: Store
    @Binding var selected: UUID?
    @Binding var status: String
    @Binding var focus: Panel?
    @Binding var format: String
    let panels: [Panel]
    let signal: Int
    let save: Int
    let paused: Bool
    let web: WebSession?
    let browse: Bool
    @Binding var request: Int
    @Binding var missing: Set<UUID>
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame:.zero,cameraMode:.ar,automaticallyConfigureSession:false)
        context.coordinator.run(view)
        return view
    }
    func updateUIView(_ uiView: ARView,context: Context) {
        let c = context.coordinator
        let capture = c.owner.save != save
        let change = c.owner.paused != paused
        c.owner = self
        // Keep tracking during Focus. A sheet transition must not reset the room.
        if change && !paused { c.keys.removeAll() }
        c.projection.update()
        if capture { c.capture() }
        c.refresh()
    }
    static func dismantleUIView(_ view: ARView,coordinator: Coordinator) {
        for work in coordinator.textures.values { work.cancel() }
        coordinator.projection.stop()
        coordinator.tick?.invalidate(); view.session.pause(); view.session.delegate = nil
        view.scene.anchors.removeAll()
    }
    @MainActor final class Coordinator: NSObject, ARSessionDelegate, UIGestureRecognizerDelegate {
        let projection = ProjectedBrowser()
        var owner: RoomView
        weak var view: ARView?
        var tick: Timer?
        var anchored = [UUID:AnchorEntity]()
        var keys = [UUID:String]()
        var textures = [UUID:Task<Void,Never>]()
        var unplaced = Set<UUID>()
        var adequate = false
        var gesture: Panel?
        var offset = SIMD3<Float>.zero
        var lastThermal = ProcessInfo.processInfo.thermalState
        init(_ owner: RoomView) { self.owner = owner }
        func run(_ view: ARView) {
            self.view = view
            let config = ARWorldTrackingConfiguration()
            config.planeDetection = [.horizontal,.vertical]
            let priority = owner.store.prefs.cameraPreference ?? 0
            let formats = ARWorldTrackingConfiguration.supportedVideoFormats
            if priority != 2 {
                let best = formats.max { a,b in
                    let left = a.imageResolution.width*a.imageResolution.height
                    let right = b.imageResolution.width*b.imageResolution.height
                    if priority == 1 && (a.framesPerSecond >= 60) != (b.framesPerSecond >= 60) {
                        return a.framesPerSecond < b.framesPerSecond
                    }
                    if left != right { return left < right }
                    return a.framesPerSecond < b.framesPerSecond
                }
                if let best { config.videoFormat = best }
            }
            let f = config.videoFormat
            let formatLabel = "\(Int(f.imageResolution.width)) × \(Int(f.imageResolution.height)) · \(f.framesPerSecond) fps camera"
            Task { @MainActor in self.owner.format = formatLabel }
            config.initialWorldMap = RoomMap.read()
            // Old transforms have no meaning in a fresh world. Defer only
            // those panels so the user can still place a new browser.
            if config.initialWorldMap == nil {
                unplaced = Set(owner.panels.filter { !$0.transform.isEmpty }.map(\.id))
            }
            Task { @MainActor in self.owner.missing = self.unplaced }
            view.session.delegate = self
            view.session.run(config)
            let single = UITapGestureRecognizer(target:self,action:#selector(tap(_:)))
            let double = UITapGestureRecognizer(target:self,action:#selector(openPanel(_:)))
            double.numberOfTapsRequired = 2
            single.require(toFail:double)
            let pan = UIPanGestureRecognizer(target:self,action:#selector(manipulate(_:)))
            pan.maximumNumberOfTouches = 1
            let pinch = UIPinchGestureRecognizer(target:self,action:#selector(manipulate(_:)))
            let rotate = UIRotationGestureRecognizer(target:self,action:#selector(manipulate(_:)))
            for recognizer:UIGestureRecognizer in [single,double,pan,pinch,rotate] {
                recognizer.delegate = self
                view.addGestureRecognizer(recognizer)
            }
            projection.install(in:view,room:self)
            tick = Timer.scheduledTimer(withTimeInterval:2,repeats:true) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer, shouldReceive touch:UITouch) -> Bool {
            if owner.paused { return false }
            if owner.browse, let target = touch.view, target.isDescendant(of:projection.host) { return false }
            return true
        }
        nonisolated func session(_ session: ARSession,cameraDidChangeTrackingState camera: ARCamera) {
            let good: Bool, message: String
            switch camera.trackingState {
            case .normal: good = true; message = "Tap to select · Double-tap to open"
            case .limited(.relocalizing): good = false; message = "Scan the saved room or choose Reposition."
            case .limited: good = false; message = "Tracking limited. Move slowly in better light."
            case .notAvailable: good = false; message = "Tracking unavailable. Retry from Panels."
            }
            Task { @MainActor in
                self.adequate = good
                self.owner.status = message
                self.refresh()
            }
        }
        nonisolated func sessionWasInterrupted(_ session: ARSession) {
            Task { @MainActor in self.adequate = false; self.owner.status = "Tracking interrupted. Retry from Panels." }
        }
        nonisolated func sessionInterruptionEnded(_ session: ARSession) {
            Task { @MainActor in self.owner.status = "Scan the room or retry tracking." }
        }
        nonisolated func session(_ session: ARSession,didFailWithError error: Error) {
            Task { @MainActor in self.adequate = false; self.owner.status = "Session failed. Retry from Panels." }
        }
        func capture() {
            guard unplaced.isEmpty else {
                Task { @MainActor in self.owner.status = "Reposition the saved panels before saving this room." }
                return
            }
            guard adequate else { Task { @MainActor in self.owner.status = "Scan more of the room first." }; return }
            view?.session.getCurrentWorldMap { [weak self] map,error in
                Task { @MainActor in
                    guard let self, self.view != nil else { return }
                    do {
                        guard let map else { throw Issue("Scan more of the room and retry.") }
                        let data = try NSKeyedArchiver.archivedData(withRootObject:map,requiringSecureCoding:true)
                        try data.write(to:RoomMap.url,options:[.atomic,.completeFileProtection])
                        self.owner.status = "Room map saved."
                    } catch { self.owner.status = error.localizedDescription }
                }
            }
        }
        func refresh() {
            guard let view, adequate, gesture == nil, !owner.paused, view.bounds.width > 0 else { return }
            let thermal = ProcessInfo.processInfo.thermalState
            if thermal != lastThermal {
                lastThermal = thermal
                Task { @MainActor in self.owner.status = thermal.rawValue >= 2 ? "Device warm. Reduced panel quality." : "Tracking ready." }
            }
            unplaced.formIntersection(owner.panels.filter { !$0.transform.isEmpty }.map(\.id))
            if owner.missing != unplaced { Task { @MainActor in self.owner.missing = self.unplaced } }
            let visible = owner.panels.filter { !$0.hidden && !unplaced.contains($0.id) }
            for id in Array(anchored.keys) where !visible.contains(where:{ $0.id == id }) {
                textures.removeValue(forKey:id)?.cancel()
                anchored.removeValue(forKey:id)?.removeFromParent(); keys.removeValue(forKey:id)
            }
            for (i,p) in visible.enumerated() {
                if p.transform.isEmpty {
                    var t = view.session.currentFrame?.camera.viewMatrix(for:.portrait).inverse ?? view.cameraTransform.matrix
                    let point = CGPoint(x:view.bounds.midX,y:view.bounds.midY)
                    let hit = view.raycast(from:point,allowing:.estimatedPlane,alignment:.any).first
                    if let hit, (0.65...2.25).contains(simd_distance(hit.worldTransform.columns.3,t.columns.3)) { t.columns.3 = hit.worldTransform.columns.3 }
                    else { t.columns.3 = t * SIMD4<Float>(0,0,-1.35,1) }
                    if visible.filter({ $0.transform.isEmpty }).count > 1 {
                        t.columns.3 += t.columns.0 * (Float(i%5)-2)*0.62 + t.columns.1 * (1-Float(i/5))*0.39
                    }
                    // Keep consecutive placements apart when the phone has not moved.
                    if !visible.contains(where:{ $0.id != p.id && $0.transform.isEmpty }) {
                        let origin = t.columns.3
                        for n in 0..<15 {
                            let col = [0,1,-1,2,-2][n%5]
                            let row = [0,1,-1][n/5]
                            t.columns.3 = origin + t.columns.0 * (Float(col)*0.62) + t.columns.1 * (Float(row)*0.39)
                            let position = t.columns.3
                            if !visible.contains(where:{ $0.transform.count == 16 && simd_distance(simd_float4x4(values:$0.transform).columns.3,position) < 0.35 }) { break }
                        }
                    }
                    var copy = p; copy.transform = t.numbers
                    Task { @MainActor in self.commit(copy,onlyEmpty:true) }
                    continue
                }
                let timed = p.type == .renders || p.type == .focus
                let refreshSlot = timed ? Int(Date().timeIntervalSince1970) / (thermal.rawValue >= 2 ? 30 : 5) : 0
                let items = owner.store.db.panelData(p).prefix(4)
                let content = items.map { r in
                    let progress = r.kind == .project ? owner.store.db.progress(r.id) ?? -1 : -1
                    return "\(r.id)-\(r.updated.timeIntervalSince1970)-\(progress)"
                }.joined()
                let preview = p.browser ? PagePreviews.cache.object(forKey:p.id as NSUUID).map { ObjectIdentifier($0).hashValue } ?? 0 : 0
                let key = "\(preview)-\(p)-\(content)-\(owner.store.prefs.theme)-\(owner.selected == p.id)-\(thermal.rawValue)-\(refreshSlot)"
                if keys[p.id] == key { continue }
                let anchor = AnchorEntity(world:simd_float4x4(values:p.transform))
                let model = ModelEntity(mesh:.generatePlane(width:0.56,height:0.34,cornerRadius:0.024))
                model.name = p.id.uuidString
                model.scale = SIMD3(repeating:p.scale)
                model.orientation = simd_quatf(angle:p.angle,axis:[0,0,1])
                model.collision = CollisionComponent(shapes:[.generateBox(size:[0.56,0.34,0.012])])
                guard let cg = draw(p,small:thermal.rawValue >= 2 || owner.store.prefs.quality == 0) else { continue }
                textures[p.id]?.cancel()
                keys[p.id] = key
                textures[p.id] = Task { @MainActor [weak self,weak view] in
                    do {
                        let texture = try await TextureResource(image:cg,options:.init(semantic:.color))
                        guard !Task.isCancelled,let self,let view,self.keys[p.id] == key else { return }
                        var material = UnlitMaterial()
                        material.color = .init(tint:.white,texture:.init(texture))
                        model.model?.materials = [material]
                        self.anchored[p.id]?.removeFromParent()
                        anchor.addChild(model); view.scene.addAnchor(anchor)
                        self.anchored[p.id] = anchor
                        self.textures[p.id] = nil
                    } catch {
                        if !Task.isCancelled {
                            self?.keys[p.id] = nil
                            self?.owner.status = "Panel preview unavailable. Use the panel list."
                        }
                    }
                }
            }
        }
        func draw(_ p: Panel,small: Bool) -> CGImage? {
            let format = UIGraphicsImageRendererFormat()
            format.scale = small ? 0.75 : 1.5; format.opaque = true
            let rows = owner.store.db.panelData(p)
            let selected = owner.selected == p.id
            let accent = UIColor(Theme.all[owner.store.prefs.theme].accent)
            return UIGraphicsImageRenderer(size:CGSize(width:560,height:340),format:format).image { ctx in
                UIColor(red:0.06,green:0.09,blue:0.16,alpha:1).setFill(); ctx.fill(CGRect(x:0,y:0,width:560,height:340))
                if selected { accent.setStroke(); let border = UIBezierPath(roundedRect:CGRect(x:6,y:6,width:548,height:328),cornerRadius:22); border.lineWidth = 10; border.stroke() }
                func line(_ text: String,_ y: CGFloat,_ size: CGFloat,_ color: UIColor = .white) {
                    (text as NSString).draw(in:CGRect(x:32,y:y,width:496,height:size*1.35),withAttributes:[.font:UIFont.systemFont(ofSize:size,weight:.semibold),.foregroundColor:color])
                }
                line(p.browser ? (URL(string:p.url)?.host ?? "Browser") : p.type.rawValue,22,32)
                if p.browser {
                    if let image = PagePreviews.cache.object(forKey:p.id as NSUUID) {
                        let scale = max(530 / image.size.width,250 / image.size.height)
                        ctx.cgContext.saveGState()
                        ctx.cgContext.clip(to:CGRect(x:15,y:75,width:530,height:250))
                        image.draw(in:CGRect(x:15,y:75,width:image.size.width*scale,height:image.size.height*scale))
                        ctx.cgContext.restoreGState()
                    } else { line("Tap to browse · Double-tap for Focus",164,22,.lightGray) }
                } else if rows.isEmpty { line("No matching work",104,25,.lightGray) }
                for (i,r) in rows.prefix(4).enumerated() {
                    let detail = r.kind.timer ? clockText(r.left(.now)) : owner.store.db.progress(r.id)?.formatted(.percent) ?? r.status.rawValue
                    line(detail+"  ·  "+r.title,98+CGFloat(i)*54,24)
                }
            }.cgImage
        }
        func hit(_ g: UIGestureRecognizer) -> Panel? {
            guard let view, let name = view.entity(at:g.location(in:view))?.name else { return nil }
            return owner.panels.first { $0.id.uuidString == name }
        }
        @objc func tap(_ g: UITapGestureRecognizer) {
            guard let p = hit(g) else {
                view?.endEditing(true)
                return
            }
            let active = owner.selected == p.id
            owner.selected = p.id
            if active && p.browser { owner.request += 1 }
        }
        @objc func openPanel(_ g: UITapGestureRecognizer) {
            guard let panel = hit(g) else { return }
            owner.selected = panel.id; owner.focus = panel
        }
        @objc func manipulate(_ g: UIGestureRecognizer) {
            guard let view, adequate else { return }
            if g.state == .began {
                let fallback = g is UIPanGestureRecognizer ? nil : owner.panels.first { $0.id == owner.selected && !$0.hidden }
                guard let p = hit(g) ?? fallback, !p.locked else { return }
                owner.selected = p.id; gesture = p
            }
            guard var p = gesture, let anchor = anchored[p.id], let model = anchor.children.first else { return }
            if let pan = g as? UIPanGestureRecognizer, let ray = view.ray(through:pan.location(in:view)) {
                let depth = simd_distance(view.cameraTransform.translation,simd_float4x4(values:p.transform).columns.3.xyzValue)
                let point = ray.origin + ray.direction * depth
                if g.state == .began { offset = simd_float4x4(values:p.transform).columns.3.xyzValue - point }
                let world = point + offset
                var m = simd_float4x4(values:p.transform)
                m.columns.3 = SIMD4<Float>(world,1); p.transform = m.numbers
                model.setPosition(world,relativeTo:nil)
            }
            if let pinch = g as? UIPinchGestureRecognizer {
                p.scale = min(3,max(0.35,p.scale*Float(pinch.scale))); model.scale = SIMD3(repeating:p.scale)
            }
            if let rotate = g as? UIRotationGestureRecognizer {
                p.angle -= Float(rotate.rotation); model.orientation = simd_quatf(angle:p.angle,axis:[0,0,1])
            }
            if [.ended,.cancelled,.failed].contains(g.state) {
                gesture = nil; keys.removeValue(forKey:p.id)
                if g.state == .ended { commit(p) } else { refresh() }
            }
        }
        func commit(_ p: Panel,onlyEmpty: Bool = false) {
            owner.store.change { db in
                guard let i = db.workspace.panels.firstIndex(where:{ $0.id == p.id }), !onlyEmpty || db.workspace.panels[i].transform.isEmpty else { return }
                // A page may finish loading while a drag is in progress.
                db.workspace.panels[i].transform = p.transform
                db.workspace.panels[i].scale = p.scale
                db.workspace.panels[i].angle = p.angle
            }
        }
    }
}
private extension SIMD4 where Scalar == Float {
    var xyzValue: SIMD3<Float> { [x,y,z] }
}
