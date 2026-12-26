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
                    .simultaneousGesture(TapGesture().onEnded { _ in store.lastTouch = .now })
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
    @Environment(\.accessibilityReduceTransparency) var opaque
    @State private var visited: Set<Page> = [.home]
    @State private var generation = [Page:Int]()
    var body: some View {
        ZStack {
            ForEach(Page.allCases,id:\.self) { p in
                if visited.contains(p) || p == store.page {
                    NavigationStack {
                        Group {
                            switch p {
                            case .home: Home()
                            case .projects: Records(kind:.project)
                            case .studio: Studio()
                            case .planner: Planner()
                            case .ar: SpatialView()
                            case .settings: SettingsView()
                            }
                        }.background(StackPop(token:p == store.page ? generation[p, default:0] : -1))
                    }.zIndex(p == store.page ? 1 : 0).opacity(p == store.page ? 1 : 0).allowsHitTesting(p == store.page).accessibilityHidden(p != store.page)
                }
            }
        }.safeAreaInset(edge:.bottom,spacing:0) {
            GeometryReader { geo in
                HStack(spacing:0) {
                    ForEach(Page.allCases,id:\.self) { p in
                        Button {
                            if p == store.page { generation[p, default:0] += 1 }
                            store.page = p
                        } label: {
                            VStack(spacing:3) {
                                Image(systemName:p.icon).font(.system(size:18,weight:.medium))
                                Text(p.rawValue).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.65)
                            }.frame(maxWidth:.infinity,minHeight:52).contentShape(Rectangle())
                                .background(p == store.page ? Color.accentColor.opacity(0.18) : Color.clear,in:Capsule())
                        }.buttonStyle(.plain).foregroundStyle(p == store.page ? Color.accentColor : .primary)
                        .accessibilityLabel(p.rawValue).accessibilityIdentifier("tab."+p.rawValue)
                        .accessibilityAddTraits(p == store.page ? .isSelected : [])
                    }
                }.padding(4).background(opaque ? Color(uiColor:.systemBackground) : .clear,in:Capsule()).glassEffect()
                .simultaneousGesture(DragGesture(minimumDistance:12).onChanged { value in
                    let i = min(5,max(0,Int(value.location.x*6/max(1,geo.size.width))))
                    store.page = Page.allCases[i]
                })
            }.frame(height:60).padding(.horizontal,10).padding(.bottom,4)
        }
        .onChange(of:store.page) { _,page in visited.insert(page); UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil) }
        .sensoryFeedback(.selection,trigger:store.page)
    }
}
private struct StackPop: UIViewControllerRepresentable {
    var token: Int
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ vc: Controller, context: Context) {
        guard token >= 0, vc.applied != token else { return }
        let first = vc.applied == nil
        vc.applied = token
        if !first { vc.navigationController?.popToRootViewController(animated:false) }
    }
    final class Controller: UIViewController {
        var applied: Int?
        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }
    }
}
