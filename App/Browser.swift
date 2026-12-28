import SwiftUI
import WebKit
import SafariServices
import Network

@MainActor enum PagePreviews {
    static let cache: NSCache<NSUUID,UIImage> = {
        let previews = NSCache<NSUUID,UIImage>()
        previews.countLimit = 15
        previews.totalCostLimit = 6 * 1024 * 1024
        return previews
    }()
}
@MainActor final class WebSession: NSObject, ObservableObject, WKNavigationDelegate {
    let view: WKWebView
    @Published var address = ""
    @Published var message = ""
    @Published var loading = false
    @Published var offline = false
    @Published var canBack = false
    @Published var canForward = false
    let network = NWPathMonitor()
    private(set) var panelID: UUID?
    private weak var store: Store?
    var muted = true
    private var started = false
    func start(_ address:String, panel:UUID?, store:Store) {
        guard !started else { return }
        started = true
        self.store = store
        panelID = panel
        muted = store.db.workspace.panels.first(where:{ $0.id == panel })?.muted ?? store.prefs.mute
        self.address = address.isEmpty ? Self.startPage : address
        go()
    }
    func retire() {
        snapshot()
        store = nil
        view.stopLoading()
        view.pauseAllMediaPlayback()
        view.endEditing(true)
    }
    func snapshot(report:Bool = false) {
        guard let id = panelID, let url = view.url, !view.bounds.isEmpty, view.window != nil else { return }
        let options = WKSnapshotConfiguration()
        options.snapshotWidth = 360
        view.takeSnapshot(with:options) { [weak self, weak store = self.store] image,_ in
            guard let store, !store.locked, UIApplication.shared.applicationState == .active,
                  store.db.workspace.panels.contains(where:{ $0.id == id && $0.url == url.absoluteString }) else { return }
            if let image {
                PagePreviews.cache.setObject(image,forKey:id as NSUUID,cost:Int(image.size.width * image.size.height * image.scale * image.scale * 4))
                if report { self?.message = "Preview held in memory. Protected media may be blank." }
            } else if report { self?.message = "Preview unavailable. Open the live page to browse." }
        }
    }
    func applyMute() {
        let js = "Array.from(document.querySelectorAll('video,audio')).map(m=>m.muted=" + (muted ? "true" : "false") + ").length"
        view.evaluateJavaScript(js) { [weak self] output,error in
            if let self, !self.muted && (error != nil || (output as? Int) == 0) {
                self.message = "No accessible player. Use site controls or Safari."
            }
        }
    }
    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.allowsPictureInPictureMediaPlayback = false
        view = WKWebView(frame:.zero,configuration:config)
        super.init()
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true
        network.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.offline = path.status != .satisfied }
        }
        network.start(queue:DispatchQueue(label:"prepro.network"))
    }
    deinit { network.cancel() }
    static let startPage = "https://www.google.com/"
    static func url(_ text: String) -> URL? {
        let s = text.trimmingCharacters(in:.whitespacesAndNewlines)
        if let url = safeURL(s) { return url }
        guard !s.isEmpty, !s.contains(":") else { return nil }
        if s.contains(".") && !s.contains(" ") { return safeURL("https://"+s) }
        var search = URLComponents(string:"https://www.google.com/search")
        search?.queryItems = [URLQueryItem(name:"q",value:s)]
        return search?.url
    }
    func go() {
        guard let url = Self.url(address) else { message = "Enter a search or a secure HTTPS address."; return }
        message = ""; loading = true; address = url.absoluteString; view.load(URLRequest(url:url))
    }
    func webView(_ webView: WKWebView,decidePolicyFor action: WKNavigationAction,decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, safeURL(url.absoluteString) != nil else {
            if action.targetFrame?.isMainFrame != false { message = "Only HTTPS pages can open here." }
            decisionHandler(.cancel); return
        }
        if action.targetFrame == nil { webView.load(action.request); decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView,didStartProvisionalNavigation navigation: WKNavigation!) { loading = true; message = "" }
    func webView(_ webView: WKWebView,didFinish navigation: WKNavigation!) {
        loading = false; canBack = view.canGoBack; canForward = view.canGoForward
        guard let url = view.url, safeURL(url.absoluteString) != nil, let store, !store.locked else { return }
        address = url.absoluteString
        if muted { applyMute() }
        if let panelID { PagePreviews.cache.removeObject(forKey:panelID as NSUUID) }
        store.change { db in
            if let panelID {
                guard let i = db.workspace.panels.firstIndex(where:{ $0.id == panelID }) else { return }
                db.workspace.panels[i].url = url.absoluteString
            }
            if db.settings.history { db.visits = Array(([url.absoluteString] + db.visits).prefix(100)) }
        }
        snapshot()
    }
    func webView(_ webView: WKWebView,didFail navigation: WKNavigation!,withError error: Error) { fail(error) }
    func webView(_ webView: WKWebView,didFailProvisionalNavigation navigation: WKNavigation!,withError error: Error) { fail(error) }
    func fail(_ error: Error) { loading = false; if (error as NSError).code != NSURLErrorCancelled { message = error.localizedDescription } }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { message = "Page closed by iOS. Reload to continue." }
}
// Both the sheet and the projected plane host the same WKWebView. Only
// detach children still owned by this host when a swipe completes.
final class BrowserHost: UIView {
    func mount(_ page:WKWebView) {
        guard page.superview !== self else { return }
        page.removeFromSuperview()
        page.translatesAutoresizingMaskIntoConstraints = true
        page.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        page.frame = bounds
        addSubview(page)
    }
    func detach() { subviews.compactMap { $0 as? WKWebView }.forEach { $0.removeFromSuperview() } }
}
struct WebSurface: UIViewRepresentable {
    let session: WebSession
    func makeUIView(context: Context) -> BrowserHost {
        let host = BrowserHost()
        host.mount(session.view)
        return host
    }
    func updateUIView(_ host: BrowserHost,context: Context) { host.mount(session.view) }
    static func dismantleUIView(_ host: BrowserHost,coordinator: ()) { host.detach() }
}
struct Safari: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url:url) }
    func updateUIViewController(_ uiViewController:SFSafariViewController,context:Context) {}
}
private struct BrowserControlStyle: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    @Environment(\.studioInk) var ink
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.medium))
            .foregroundStyle(enabled ? ink : .secondary)
            .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}
struct Browser: View {
    let address: String
    var panel: UUID?
    @Environment(Store.self) var store
    @Environment(\.scenePhase) var phase
    @StateObject private var session: WebSession
    init(address:String,panel:UUID? = nil,session:WebSession? = nil) {
        self.address = address
        self.panel = panel
        _session = StateObject(wrappedValue:session ?? WebSession())
    }
    @FocusState private var typing: Bool
    @State private var query = ""
    @State private var safari = false
    @State private var started = false
    @State private var muted = true
    @State private var bookmark: Record?
    private var prompt: String {
        if typing || session.address.isEmpty || session.address == WebSession.startPage {
            return "Search Google or type a URL"
        }
        return session.address
    }
    var body: some View {
        VStack(spacing:6) {
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                // Navigation callbacks can update the prompt, never the user's draft.
                TextField("Address",text:$query,prompt:Text(prompt).foregroundColor(typing ? .secondary : .primary))
                    .focused($typing).keyboardType(.webSearch)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.go).onSubmit(submit)
                    .accessibilityLabel("Search Google or type a URL").accessibilityIdentifier("browserAddress")
                if !query.isEmpty {
                    Button("Clear",systemImage:"xmark.circle.fill") { query = "" }.labelStyle(.iconOnly)
                }
                Button("Go") { submit() }.buttonStyle(.glassProminent)
            }.padding(.leading,16).padding(.trailing,5).padding(.vertical,5).crystal(radius:32).padding(.horizontal,12)
            if session.loading { ProgressView().accessibilityLabel("Loading page") }
            if session.offline { Text("Offline · reconnect to browse") }
            if !session.message.isEmpty { Text(session.message).foregroundStyle(.red).font(.caption) }
            WebSurface(session:session)
            HStack(spacing:0) {
                Button("Back",systemImage:"chevron.left") { session.view.goBack() }.disabled(!session.canBack)
                Button("Forward",systemImage:"chevron.right") { session.view.goForward() }.disabled(!session.canForward)
                Button("Reload",systemImage:"arrow.clockwise") { session.view.reload() }.disabled(session.view.url == nil)
                Button("Safari",systemImage:"safari") { session.view.pauseAllMediaPlayback(); safari = true }.disabled(session.view.url == nil)
                Button("Bookmark",systemImage:"bookmark") {
                    var r = store.draft(.link); r.title = session.view.title ?? session.address; r.url = session.view.url?.absoluteString ?? ""; bookmark = r
                }.disabled(session.view.url == nil)
                Menu("Browser options",systemImage:"ellipsis.circle") {
                    Button("Edit current address") {
                        if let url = session.view.url { query = url.absoluteString; typing = true }
                    }.disabled(session.view.url == nil)
                    Button("Pause all") { session.view.pauseAllMediaPlayback() }
                    if panel != nil {
                        Button("Use visible page as panel preview") {
                            session.snapshot(report:true)
                        }.disabled(session.view.url == nil)
                    }
                    Button(muted ? "Unmute page" : "Mute page") { muted.toggle(); muteMedia() }
                    Text("Use the player and iPhone volume controls. Some players require Safari.")
                }.accessibilityIdentifier("browserOptions")
            }.labelStyle(.iconOnly).buttonStyle(BrowserControlStyle()).padding(.horizontal,8).padding(.vertical,4).crystal(radius:32).padding(.horizontal,10).padding(.bottom,5)
        }.navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !started else { return }; started = true
            session.start(address,panel:panel,store:store)
            muted = session.muted
        }
        .task {
            if panel != nil {
                await Task.yield()
                if !Task.isCancelled { typing = true }
            }
        }
        .onChange(of:store.page) { _,_ in session.view.pauseAllMediaPlayback() }
        .onChange(of:phase) { _,v in if v != .active { session.view.pauseAllMediaPlayback() } }
        .onDisappear {
            if panel == nil { session.view.pauseAllMediaPlayback() }
            else { session.snapshot() }
        }
        .sheet(isPresented:$safari) { if let url = session.view.url { Safari(url:url) } }
        .sheet(item:$bookmark) { Editor(r:$0) }
    }
    func submit() {
        let input = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let url = WebSession.url(input.isEmpty ? WebSession.startPage : input) else {
            session.message = "Enter a search or a secure HTTPS address."
            return
        }
        typing = false
        query = ""
        session.address = url.absoluteString
        session.go()
    }
    func muteMedia() {
        session.muted = muted
        session.applyMute()
        if let panel { store.change { db in if let i = db.workspace.panels.firstIndex(where:{ $0.id == panel }) { db.workspace.panels[i].muted = muted } } }
    }
}
