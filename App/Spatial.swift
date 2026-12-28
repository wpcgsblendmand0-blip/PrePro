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
    @State private var session = UUID()
    @State private var clean = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private func setClean(_ hidden:Bool) {
        guard hidden != clean else { return }
        if hidden {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
        }
        let motion: Animation? = (reduceMotion || store.prefs.reduceMotion) ? nil : .easeInOut(duration:0.24)
        withAnimation(motion) { clean = hidden }
    }
    private var hideGesture:some Gesture {
        DragGesture(minimumDistance:22).onEnded { value in
            if PortalSwipe.matches(value.translation,restoring:false) { setClean(true) }
        }
    }
    @Environment(\.openURL) var open
    var panels: [Panel] { store.db.workspace.panels }
    var chosen: Panel? { panels.first { $0.id == selected } }
    var full: Bool { panels.count >= store.prefs.panelLimit }
    var available: Bool { ARWorldTrackingConfiguration.isSupported && permission == .authorized }
    var body: some View {
        ZStack {
            if store.page == .ar && phase == .active && available && !store.locked {
                RoomView(store:store,selected:$selected,status:$status,focus:$focus,format:$format,panels:panels,signal:store.signal,paused:focus != nil || inFocus || adding || listing || close || reset,showingFocus:focus != nil || inFocus,pages:browser.pages,browse:browse,request:$request,clean:clean,hideControls:{ setClean(true) })
                    .id(session).ignoresSafeArea()
            } else if !available {
                CanvasLight()
                VStack {
                    ContentUnavailableView("Spatial panel list",systemImage:"viewfinder",description:Text(ARWorldTrackingConfiguration.isSupported ? "Allow camera access to place panels." : "World tracking needs a supported iPhone."))
                        .frame(maxHeight:220).contentShape(Rectangle()).simultaneousGesture(hideGesture)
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
                        .accessibilityIdentifier("panelCount")
                    Button("Hide controls",systemImage:"rectangle.inset.filled") { setClean(true) }
                        .labelStyle(.iconOnly).buttonStyle(.glass).accessibilityIdentifier("hideControls")
                    Button("Add panel",systemImage:"plus") { adding = true }.labelStyle(.iconOnly).buttonStyle(.glassProminent)
                        .controlSize(.large).disabled(full).accessibilityIdentifier("addPanel")
                }.contentShape(Rectangle()).simultaneousGesture(hideGesture)
                if full { Text("Close a panel to add another.").padding(8).glassEffect() }
                if available {
                    Text(status).font(.subheadline).multilineTextAlignment(.center).padding(12).crystal().allowsHitTesting(false)
                    if !format.isEmpty { Text(format).font(.footnote.monospacedDigit()).padding(9).glassEffect() }
                }
                Spacer()
                if let p = chosen {
                    if let page = browser.current, page.panelID == p.id && available {
                        PlaneSearch(session:page,browse:$browse,request:request).id(p.id)
                    }
                    HStack {
                        Button("Focus",systemImage:"arrow.up.left.and.arrow.down.right") { focus = p }.disabled(p.hidden).accessibilityLabel("Focus")
                        Button(p.locked ? "Unlock" : "Lock",systemImage:p.locked ? "lock.open" : "lock") { edit(p) { $0.locked.toggle() } }
                        Menu("More",systemImage:"ellipsis") {
                            Button(p.normalScale == nil ? "Zoom in" : "Zoom out") { edit(p) { $0.toggleZoom() } }.disabled(p.locked)
                            Button("Duplicate") {
                                var copy = p; copy.id = UUID(); copy.transform = []; copy.hidden = false; copy.locked = false
                                copy.centerOnPlacement = nil
                                add(copy)
                            }.disabled(full)
                            Button(p.hidden ? "Show" : "Minimize") { edit(p) { $0.hidden.toggle() } }
                            Button("Place in front") {
                                edit(p) { $0.requestFrontPlacement() }
                            }.disabled(p.locked).accessibilityIdentifier("placeInFront")
                            Button("Close panel",role:.destructive) { close = true }
                        }.accessibilityIdentifier("panelOptions")
                    }.buttonStyle(.glass).padding(6).simultaneousGesture(hideGesture)
                }
            }.padding()
                .opacity(clean ? 0 : 1)
                .allowsHitTesting(!clean)
                .accessibilityHidden(clean)
            if clean {
                // Consume the first tap so a link behind it cannot open.
                Color.clear.ignoresSafeArea().contentShape(Rectangle())
                    .onTapGesture { setClean(false) }
                    .simultaneousGesture(DragGesture(minimumDistance:18).onEnded { value in
                        if PortalSwipe.matches(value.translation,restoring:true) { setClean(false) }
                    })
                    .accessibilityElement(children:.ignore)
                    .accessibilityLabel("Show AR controls")
                    .accessibilityIdentifier("showARControls")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { setClean(false) }
                    .accessibilityAction(.escape) { setClean(false) }
                    .accessibilityAddTraits(.isModal)
            }
        }.toolbar(.hidden,for:.navigationBar)
        .toolbar(clean ? .hidden : .visible,for:.tabBar)
        .statusBarHidden(clean)
        .persistentSystemOverlays(clean ? .hidden : .automatic)
        .task(id:store.page == .ar && phase == .active) {
            guard store.page == .ar && phase == .active else { return }
            if chosen == nil {
                let remembered = panels.first { $0.id == store.db.workspace.selection && !$0.hidden }
                selected = remembered?.id ?? panels.first(where:{ !$0.hidden })?.id
            }
            guard ARWorldTrackingConfiguration.isSupported else { return }
            if AVCaptureDevice.authorizationStatus(for:.video) == .notDetermined { _ = await AVCaptureDevice.requestAccess(for:.video) }
            permission = AVCaptureDevice.authorizationStatus(for:.video)
        }
        .sheet(isPresented:$adding) { PanelBuilder { add($0) } }
        .onChange(of:chosen?.id,initial:true) { _,_ in
            guard store.page == .ar else { return }
            browse = false
            browser.select(chosen,in:store)
            if let selected, chosen != nil { store.change { $0.workspace.selection = selected } }
        }
        .onChange(of:panels.filter { !$0.hidden }.map(\.id)) { _,_ in
            if store.page == .ar { browser.select(chosen,in:store) }
        }
        .onChange(of:phase) { _,p in
            if p != .active { clean = false; browser.suspend() }
        }
        .onChange(of:store.page) { _,page in
            if page != .ar { clean = false; browser.suspend() }
            else { browser.select(chosen,in:store) }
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
                        Label("Automatic tracking",systemImage:"viewfinder").glassRow(.teal)
                        Text("PrePro detects surfaces and restores your layout. Move slowly while it locates the room.").glassRow()
                    }
                    Button("Reset workspace",role:.destructive) { listing = false; reset = true }
                    Text("Swipe down on the camera background to hide controls. Tap anywhere or swipe up to restore them.").glassRow()
                    Text("Tap a browser to type. Double-tap for Focus, then swipe down to return the live page to its panel. Choose Browse to use website controls or Move to drag, pinch and rotate. In Settings → Assistant and AR, enable Vector gestures. Pinch once to select, hold to move or pinch twice to zoom.")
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
                Section("Quick pick") {
                    HStack {
                        Button("Web") { kind = .web }.buttonStyle(.glass)
                        Button("Projects") { kind = .projects }.buttonStyle(.glass).accessibilityIdentifier("projectsPanel")
                        Button("Renders") { kind = .renders }.buttonStyle(.glass)
                    }
                }.glassRow()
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
    @State private var draft: Record?
    var newKind: Kind? {
        switch panel.type {
        case .projects,.detail: return .project
        case .daily,.custom,.completed,.pending: return .task
        case .milestones: return .milestone
        case .notes: return .note
        case .renders: return .render
        case .stories: return .story
        case .focus: return .focus
        case .planner: return .block
        default: return nil
        }
    }
    var body: some View {
        NavigationStack {
            Group {
                switch panel.type {
                case .web,.search:
                    if let page = browser.current, page.panelID == panel.id {
                        Browser(address:panel.url,panel:panel.id,session:page)
                    } else if panel.hidden { Text("Show this panel to browse.") }
                    else { ProgressView() }
                case .detail:
                    if let id = panel.project, store.db.get(id)?.deleted == nil, store.db.get(id) != nil { Detail(id:id) }
                    else { ContentUnavailableView("Choose a project",systemImage:"folder",description:Text("Open the Projects panel to choose your work.")) }
                case .analytics: Analytics(project:panel.project)
                default:
                    let rows = store.db.panelData(panel)
                    List {
                        if let kind = newKind {
                            Button("New "+kind.rawValue,systemImage:"plus") { draft = store.draft(kind,project:panel.project) }
                                .accessibilityIdentifier("panelCreate").glassRow(.blue)
                        }
                        if rows.isEmpty { ContentUnavailableView("No matching work",systemImage:"rectangle").glassRow() }
                        ForEach(rows) { r in
                            NavigationLink { Detail(id:r.id) } label: {
                                RecordRow(r:r,showJobs:false).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                            }.glassRow(r.kind.hue).accessibilityIdentifier("focusItem")
                        }
                    }.litPage()
                }
            }.navigationTitle(panel.type.rawValue).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Done") { dismiss() } } }
                .sheet(item:$draft) { Editor(r:$0) }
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
    let paused: Bool
    let showingFocus: Bool
    let pages: [UUID:WebSession]
    let browse: Bool
    @Binding var request: Int
    let clean: Bool
    let hideControls: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame:.zero,cameraMode:.ar,automaticallyConfigureSession:false)
        context.coordinator.run(view)
        return view
    }
    func updateUIView(_ uiView: ARView,context: Context) {
        let c = context.coordinator
        if paused && !c.owner.paused { c.endHand() }
        c.owner = self
        c.refresh()
        c.projection.update()
    }
    static func dismantleUIView(_ view: ARView,coordinator: Coordinator) {
        coordinator.endHand()
        coordinator.view = nil
        coordinator.projection.stop()
        coordinator.tick?.invalidate(); view.session.pause(); view.session.delegate = nil
        view.scene.anchors.removeAll()
    }
    @MainActor final class Coordinator: NSObject, ARSessionDelegate, UIGestureRecognizerDelegate {
        let projection = WindowProjector()
        var owner: RoomView
        weak var view: ARView?
        var tick: Timer?
        var anchored = [UUID:AnchorEntity]()
        var positions = [UUID:[Float]]()
        var adequate = false
        var gesture: Panel?
        var backgroundPan = false
        var offset = SIMD3<Float>.zero
        var vector = VectorGesture()
        var pointer: CGPoint?
        var handPanel: Panel?
        var handOffset = SIMD3<Float>.zero
        var handDistance:Float = 1
        var start = CACurrentMediaTime()
        var tryingMap = false
        var needsPlacement = false
        var placing = false
        var saving = false
        var lastMap:Double = -100
        var lastRetry:Double = -100
        init(_ owner: RoomView) { self.owner = owner }
        func run(_ view: ARView) {
            self.view = view
            let config = ARWorldTrackingConfiguration()
            config.planeDetection = [.horizontal,.vertical]
            config.isAutoFocusEnabled = true
            if owner.store.prefs.usesLayering {
                if ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth) {
                    config.frameSemantics.insert(.personSegmentationWithDepth)
                } else if ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentation) {
                    config.frameSemantics.insert(.personSegmentation)
                }
            }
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
            if owner.store.prefs.rememberRoom != false && !owner.panels.isEmpty {
                config.initialWorldMap = RoomMap.read()
            }
            tryingMap = config.initialWorldMap != nil
            needsPlacement = !tryingMap && owner.panels.contains { !$0.transform.isEmpty }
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
            tick = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
                Task { @MainActor in self?.maintain() }
            }
        }
        func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer, shouldReceive touch:UITouch) -> Bool {
            if owner.paused || owner.clean { return false }
            if owner.browse, let target = touch.view, projection.isBrowsing(target) { return false }
            return true
        }
        nonisolated func session(_ session: ARSession,cameraDidChangeTrackingState camera: ARCamera) {
            let good: Bool, message: String
            switch camera.trackingState {
            case .normal: good = true; message = "Tap to select · Double-tap to open"
            case .limited(.relocalizing): good = false; message = "Finding your room…"
            case .limited: good = false; message = "Tracking limited. Move slowly in better light."
            case .notAvailable: good = false; message = "Looking for a surface…"
            }
            Task { @MainActor in
                self.adequate = good
                if good { self.tryingMap = false }
                self.owner.status = message
                self.refresh()
            }
        }
        nonisolated func sessionWasInterrupted(_ session: ARSession) {
            Task { @MainActor in self.adequate = false; self.owner.status = "Waiting for camera access…" }
        }
        nonisolated func sessionInterruptionEnded(_ session: ARSession) {
            Task { @MainActor in self.owner.status = "Recovering your layout…" }
        }
        nonisolated func session(_ session: ARSession,didFailWithError error: Error) {
            Task { @MainActor in self.adequate = false; self.owner.status = "Restoring camera tracking…"; self.restart() }
        }
        func restart() {
            guard let view, let config = view.session.configuration as? ARWorldTrackingConfiguration,
                  CACurrentMediaTime()-lastRetry > 8 else { return }
            lastRetry = CACurrentMediaTime()
            tryingMap = false; needsPlacement = true
            adequate = false
            endHand(); gesture = nil
            config.initialWorldMap = nil
            // Let the system pick a compatible format after a session failure.
            let automatic = ARWorldTrackingConfiguration()
            automatic.planeDetection = config.planeDetection
            automatic.frameSemantics = config.frameSemantics
            let f = automatic.videoFormat
            owner.format = "\(Int(f.imageResolution.width)) × \(Int(f.imageResolution.height)) · \(f.framesPerSecond) fps camera"
            view.session.run(automatic,options:[.resetTracking,.removeExistingAnchors])
            for node in anchored.values { node.removeFromParent() }
            anchored.removeAll(); positions.removeAll()
            projection.update()
        }

        func maintain() {
            guard let view else { return }
            let now = CACurrentMediaTime()
            if RoomRecovery.shouldRestart(tryingMap:tryingMap,normal:adequate,elapsed:now-start) {
                restart()
                return
            }
            if let frame = view.session.currentFrame, case .normal = frame.camera.trackingState {
                if !adequate { adequate = true; tryingMap = false; owner.status = "Tracking ready" }
                if !needsPlacement && !placing && !owner.panels.isEmpty && !saving &&
                    owner.store.prefs.rememberRoom != false && now-lastMap > 24 &&
                    (frame.worldMappingStatus == .mapped || frame.worldMappingStatus == .extending) {
                    saving = true
                    lastMap = now
                    let workspace = owner.store.db.workspace.id
                    let retry = lastRetry
                    view.session.getCurrentWorldMap { [weak self] map,_ in
                        let data = map.flatMap { try? NSKeyedArchiver.archivedData(withRootObject:$0,requiringSecureCoding:true) }
                        Task { @MainActor in
                            guard let self else { return }
                            self.saving = false
                            guard self.view != nil, self.lastRetry == retry, self.owner.store.prefs.rememberRoom != false,
                                  self.owner.store.db.workspace.id == workspace else { return }
                            do {
                                guard let data else { self.lastMap = 0; return }
                                try data.write(to:RoomMap.url,options:[.atomic,.completeFileProtection])
                                var url = RoomMap.url
                                var attrs = URLResourceValues(); attrs.isExcludedFromBackup = true
                                try? url.setResourceValues(attrs)
                            } catch { self.owner.status = "Couldn't save the room on this iPhone." }
                        }
                    }
                }
            }
            if !adequate { endHand() }
            refresh()
            projection.update()
        }

        func place(_ rows:[Panel],in view:ARView) {
            guard !placing else { return }
            let camera = view.session.currentFrame?.camera.viewMatrix(for:.portrait).inverse ?? view.cameraTransform.matrix
            var base = camera
            let point = CGPoint(x:view.bounds.midX,y:view.bounds.midY)
            let hit = view.raycast(from:point,allowing:.estimatedPlane,alignment:.any).first
            if let hit, (0.8...1.8).contains(simd_distance(hit.worldTransform.columns.3,base.columns.3)) {
                base.columns.3 = hit.worldTransform.columns.3
            } else { base.columns.3 = base * SIMD4<Float>(0,0,-1.18,1) }
            let reset = needsPlacement
            var centers = rows.compactMap { p -> SIMD4<Float>? in
                !reset && p.transform.count == 16 ? simd_float4x4(values:p.transform).columns.3 : nil
            }
            let chosen = owner.selected ?? owner.store.db.workspace.selection
            let targets = rows.filter { reset || $0.transform.isEmpty }.sorted { $0.id == chosen && $1.id != chosen }
            let frontRequests = Set(targets.filter { $0.centerOnPlacement == true }.map(\.id))
            var changes = [UUID:[Float]]()
            let reference = targets.first.flatMap { $0.transform.count == 16 ? simd_float4x4(values:$0.transform) : nil }
            for p in targets {
                if frontRequests.contains(p.id) {
                    let pose = RoomRecovery.frontPose(camera:camera,nearby:centers)
                    changes[p.id] = pose.numbers
                    centers.append(pose.columns.3)
                    continue
                }
                var t = base
                // In an unfamiliar room keep the arrangement relative to
                // the selected window, while retaining scale and rotation.
                if reset, let reference, p.transform.count == 16 {
                    let relocated = base * reference.inverse * simd_float4x4(values:p.transform)
                    if relocated.numbers.allSatisfy({ $0.isFinite && abs($0) < 10000 }) {
                        changes[p.id] = relocated.numbers
                        centers.append(relocated.columns.3)
                        continue
                    }
                }
                for n in 0..<15 {
                    let slot = RoomRecovery.slot(n)
                    t.columns.3 = base.columns.3 + base.columns.0 * (Float(slot.column)*0.60) + base.columns.1 * (Float(slot.row)*0.38)
                    let position = t.columns.3
                    if !centers.contains(where:{ simd_distance(position,$0) < 0.33 }) { break }
                }
                centers.append(t.columns.3)
                changes[p.id] = t.numbers
            }
            placing = true
            Task { @MainActor [weak self] in
                guard let self, self.view != nil else { return }
                defer { self.placing = false }
                if reset { RoomMap.remove() }
                self.needsPlacement = false
                self.owner.store.change { db in
                    for i in db.workspace.panels.indices {
                        let id = db.workspace.panels[i].id
                        // Let a reset requested after this calculation run on
                        // the next update with the current camera pose.
                        if db.workspace.panels[i].centerOnPlacement == true && !frontRequests.contains(id) { continue }
                        if let t = changes[id] {
                            db.workspace.panels[i].transform = t
                            db.workspace.panels[i].centerOnPlacement = nil
                        }
                        else if reset { db.workspace.panels[i].transform = [] }
                    }
                }
            }
        }
        func refresh() {
            guard let view else { return }
            // A previous drag must not write an old pose over an explicit reset.
            for p in owner.panels where p.centerOnPlacement == true {
                if gesture?.id == p.id { gesture = nil }
                if handPanel?.id == p.id || vector.held == p.id {
                    handPanel = nil; _ = vector.reset(); pointer = nil
                }
            }
            guard adequate, !owner.paused, !view.bounds.isEmpty else { return }
            let visible = owner.panels.filter { !$0.hidden }
            for id in Array(anchored.keys) where !visible.contains(where:{ $0.id == id }) {
                anchored.removeValue(forKey:id)?.removeFromParent()
                positions.removeValue(forKey:id)
            }
            if needsPlacement || visible.contains(where:{ $0.transform.isEmpty }) {
                place(visible,in:view)
                if needsPlacement { return }
            }
            for p in visible where p.transform.count == 16 {
                // Replacing the anchor also resets its local axes. Otherwise
                // the previous anchor's orientation survives a front reset.
                if let old = anchored[p.id], positions[p.id] != p.transform {
                    let previous = positions[p.id] ?? old.transformMatrix(relativeTo:nil).numbers
                    if previous.prefix(12) != p.transform.prefix(12) {
                        anchored.removeValue(forKey:p.id)?.removeFromParent()
                        positions.removeValue(forKey:p.id)
                    }
                }
                if anchored[p.id] == nil {
                    let anchor = AnchorEntity(world:simd_float4x4(values:p.transform))
                    let model = Entity()
                    model.name = p.id.uuidString
                    anchor.addChild(model)
                    view.scene.addAnchor(anchor)
                    anchored[p.id] = anchor
                    positions[p.id] = p.transform
                }
                guard let model = anchored[p.id]?.children.first, p.id != gesture?.id, p.id != handPanel?.id else { continue }
                if positions[p.id] != p.transform {
                    let t = simd_float4x4(values:p.transform)
                    model.setTransformMatrix(t,relativeTo:nil)
                    positions[p.id] = p.transform
                }
                model.scale = SIMD3(repeating:p.scale)
                model.orientation = simd_quatf(angle:p.angle,axis:[0,0,1])
            }
        }

        func handle(_ sample:HandSample?) {
            guard let view, adequate, !owner.paused, gesture == nil, owner.store.prefs.vectorGestures == true else {
                endHand(); return
            }
            if let p = sample?.cursor {
                let previous = pointer ?? p
                let alpha:CGFloat = hypot(previous.x-p.x,previous.y-p.y) > 45 ? 0.82 : 0.46
                pointer = CGPoint(x:previous.x+(p.x-previous.x)*alpha,y:previous.y+(p.y-previous.y)*alpha)
            }
            let id = pointer.flatMap { projection.hit(at:$0) }
            let time = sample?.time ?? view.session.currentFrame?.timestamp ?? CACurrentMediaTime()
            let event = vector.input(at:time,ratio:sample?.ratio,hit:id)
            if sample == nil && vector.held == nil { pointer = nil }
            guard let event else { return }
            switch event {
            case .select(let id):
                owner.selected = id
                guard let p = owner.panels.first(where:{ $0.id == id }), !p.locked, p.transform.count == 16,
                      let aim = pointer, let ray = view.ray(through:aim), let model = anchored[id]?.children.first else { return }
                let origin = model.position(relativeTo:nil)
                handDistance = max(0.2,simd_distance(ray.origin,origin))
                handOffset = origin - (ray.origin + ray.direction*handDistance)
            case .drag(let id):
                guard var p = handPanel ?? owner.panels.first(where:{ $0.id == id }), !p.locked, p.id == id, p.transform.count == 16,
                      let aim = pointer, let ray = view.ray(through:aim), let model = anchored[id]?.children.first else { return }
                let target = ray.origin + ray.direction*handDistance + handOffset
                let world = simd_mix(model.position(relativeTo:nil),target,SIMD3<Float>(repeating:0.56))
                model.setPosition(world,relativeTo:nil)
                var t = simd_float4x4(values:p.transform)
                t.columns.3 = SIMD4<Float>(world,1)
                p.transform = t.numbers
                handPanel = p
            case .release: finishMove()
            case .zoom(let id):
                guard var p = owner.panels.first(where:{ $0.id == id }), !p.locked else { return }
                p.toggleZoom(); commit(p)
            }
        }
        func finishMove() {
            if let p = handPanel {
                handPanel = nil
                commit(p)
            }
        }
        func endHand() {
            _ = vector.reset()
            pointer = nil
            finishMove()
        }
        func hit(_ g: UIGestureRecognizer) -> Panel? {
            guard let view, let id = projection.hit(at:g.location(in:view)) else { return nil }
            return owner.panels.first { $0.id == id }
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
            guard let view else { return }
            if let pan = g as? UIPanGestureRecognizer {
                let delta = pan.translation(in:view)
                if pan.state == .began {
                    let point = pan.location(in:view)
                    let origin = CGPoint(x:point.x-delta.x,y:point.y-delta.y)
                    backgroundPan = projection.hit(at:origin) == nil
                }
                if backgroundPan {
                    if pan.state == .ended && PortalSwipe.matches(CGSize(width:delta.x,height:delta.y),restoring:false) {
                        owner.hideControls()
                    }
                    if [.ended,.failed,.cancelled].contains(pan.state) { backgroundPan = false }
                    return
                }
            }
            guard adequate else { return }
            if g.state == .began {
                endHand()
                let fallback = g is UIPanGestureRecognizer ? nil : owner.panels.first { $0.id == owner.selected && !$0.hidden }
                guard let p = hit(g) ?? fallback, !p.locked, p.transform.count == 16 else { return }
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
                p.normalScale = nil
                p.scale = min(3,max(0.35,p.scale*Float(pinch.scale))); model.scale = SIMD3(repeating:p.scale)
            }
            if let rotate = g as? UIRotationGestureRecognizer {
                p.angle -= Float(rotate.rotation); model.orientation = simd_quatf(angle:p.angle,axis:[0,0,1])
            }
            if [.ended,.cancelled,.failed].contains(g.state) {
                gesture = nil; positions.removeValue(forKey:p.id)
                if g.state == .ended { commit(p) } else { refresh() }
            }
        }
        func commit(_ p: Panel) {
            owner.store.change { db in
                guard let i = db.workspace.panels.firstIndex(where:{ $0.id == p.id }),
                      db.workspace.panels[i].centerOnPlacement != true else { return }
                // A page may finish loading while a drag is in progress.
                db.workspace.panels[i].transform = p.transform
                db.workspace.panels[i].scale = p.scale
                db.workspace.panels[i].angle = p.angle
                db.workspace.panels[i].normalScale = p.normalScale
            }
        }
    }
}
private extension SIMD4 where Scalar == Float {
    var xyzValue: SIMD3<Float> { [x,y,z] }
}
