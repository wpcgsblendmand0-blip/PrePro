import SwiftUI
import CoreSpotlight

@MainActor private enum AppPrivacy {
    private static let shieldTag = 8_526_913
    static func cover(_ covered: Bool) {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows where window.isKeyWindow || window.viewWithTag(shieldTag) != nil {
                if !covered { window.viewWithTag(shieldTag)?.removeFromSuperview(); continue }
                guard window.viewWithTag(shieldTag) == nil else { continue }
                let shield = UIView(frame:window.bounds)
                shield.tag = shieldTag
                shield.autoresizingMask = [.flexibleHeight,.flexibleWidth]
                shield.backgroundColor = .systemBackground
                shield.accessibilityViewIsModal = true
                window.addSubview(shield)
            }
        }
    }
}

@main struct PreProApp: App {
    @State private var store = Store.shared
    init() { Responses.shared.register() }
    var body: some Scene {
        WindowGroup { Root().environment(store) }
    }
}
struct Root: View {
    @Environment(Store.self) var store
    @Environment(\.scenePhase) var phase
    @Environment(\.accessibilityReduceMotion) var lowMotion
    var body: some View {
        @Bindable var state = store
        let theme = Theme.all[store.prefs.theme]
        Group {
            if let message = store.loadError {
                ContentUnavailableView {
                    Label("Cannot open library",systemImage:"lock.doc")
                } description: { Text(message) } actions: { Button("Retry") { store.load() } }
            } else if !store.loaded { ProgressView("Opening PrePro") }
            else if store.locked { LockView() }
            else {
                Shell()
                    .fontWeight(store.prefs.bold ? .semibold : nil)
                    .background(ActivityObserver(store:store))
                    .sheet(item:$state.editing) { Editor(r:$0) }
                    .sheet(isPresented:Binding(get:{ store.opened != nil },set:{ if !$0 { store.opened = nil } })) {
                        NavigationStack { if let id = store.opened { Detail(id:id) } }
                    }
                    .alert("PrePro",isPresented:Binding(get:{store.error != nil},set:{ if !$0 { store.error = nil } })) {
                        Button("OK") { store.error = nil }
                    } message: { Text(store.error ?? "") }
            }
        }
        .tint(theme.accent).preferredColorScheme(theme.mode)
        .environment(\.studioInk,theme.accent)
        .fontDesign(store.prefs.typeface)
        .dynamicTypeSize(store.prefs.minimumSize...)
        .transaction { if lowMotion || store.prefs.reduceMotion { $0.disablesAnimations = true } }
        .overlay { if phase != .active { Color(uiColor:.systemBackground).ignoresSafeArea().overlay(Image(systemName:"lock.fill").font(.largeTitle)) } }
        .task { if !store.loaded { store.load() }; route() }
        .task(id:phase) {
            if phase == .background { store.lock() }
            guard phase == .active else { return }
            if store.loaded { store.reconcile() }
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(5)) } catch { return }
                guard !store.locked else { continue }
                if store.protected && Date().timeIntervalSince(store.lastTouch) >= Double(store.prefs.timeout)*60 { store.lock() }
                else if store.db.active.contains(where:{ $0.kind.timer && $0.status == .running && $0.left(.now) <= 0 }) { store.reconcile() }
            }
        }
        .onChange(of:phase) { _,p in AppPrivacy.cover(p != .active) }
        .onChange(of:store.locked) { _,locked in if !locked { route() } }
        .onOpenURL { url in store.pending = url; route() }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String { store.pending = URL(string:"prepro://item/"+id); route() }
        }
    }
    func route() {
        guard !store.locked else { return }
        let action = store.delayed; store.delayed = nil; action?()
        guard let url = store.pending, url.scheme == "prepro" else { return }
        store.pending = nil
        if url.host == "capture" { store.editing = store.draft(.task) }
        else if url.host == "item", let id = UUID(uuidString:url.lastPathComponent), let r = store.db.get(id), r.deleted == nil { store.opened = id }
        else { store.page = .home; if url.host == "item" { store.error = "This item is unavailable." } }
    }
}
struct Shell: View {
    @Environment(Store.self) var store
    var body: some View {
        @Bindable var state = store
        TabView(selection:$state.page) {
            Tab("Home",systemImage:"house.fill",value:Page.home) { NavigationStack { Home() } }
            Tab("Studio",systemImage:"movieclapper.fill",value:Page.studio) {
                NavigationStack { Records(kind:.project,title:"Studio",hub:true) }
            }
            Tab("Planner",systemImage:"calendar",value:Page.planner) { NavigationStack { Planner() } }
            Tab("AR",systemImage:"viewfinder",value:Page.ar) { NavigationStack { SpatialView() } }
            Tab("Settings",systemImage:"gearshape.fill",value:Page.settings) { NavigationStack { SettingsView() } }
        }
        .tabBarMinimizeBehavior(.never)
        .onChange(of:store.page) { _,_ in
            store.lastTouch = .now
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
        }
        .sensoryFeedback(.selection,trigger:store.page)
    }
}

// Observe touches on the host window without participating in SwiftUI gesture selection.
private struct ActivityObserver: UIViewRepresentable {
    let store: Store
    func makeUIView(context:Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.recorder.onTouch = { [weak store] in store?.lastTouch = .now }
        return probe
    }
    func updateUIView(_ uiView:Probe,context:Context) {}
    final class Probe: UIView {
        let recorder = Recorder(target:nil,action:nil)
        override func willMove(toWindow newWindow:UIWindow?) {
            window?.removeGestureRecognizer(recorder)
            super.willMove(toWindow:newWindow)
            recorder.cancelsTouchesInView = false
            recorder.delaysTouchesBegan = false
            recorder.delaysTouchesEnded = false
            newWindow?.addGestureRecognizer(recorder)
        }
    }
    final class Recorder: UIGestureRecognizer {
        var onTouch: (() -> Void)?
        override func touchesBegan(_ touches: Set<UITouch>,with event:UIEvent) {
            onTouch?()
            state = .failed
        }
        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    }
}
