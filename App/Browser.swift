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
    var changed: ((URL) -> Void)?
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
        message = ""; loading = true; view.load(URLRequest(url:url))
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
        if let url = view.url { address = url.absoluteString; changed?(url) }
    }
    func webView(_ webView: WKWebView,didFail navigation: WKNavigation!,withError error: Error) { fail(error) }
    func webView(_ webView: WKWebView,didFailProvisionalNavigation navigation: WKNavigation!,withError error: Error) { fail(error) }
    func fail(_ error: Error) { loading = false; if (error as NSError).code != NSURLErrorCancelled { message = error.localizedDescription } }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { message = "Page closed by iOS. Reload to continue." }
}
struct WebSurface: UIViewRepresentable {
    let session: WebSession
    func makeUIView(context: Context) -> WKWebView { session.view }
    func updateUIView(_ uiView: WKWebView,context: Context) {}
    static func dismantleUIView(_ uiView: WKWebView,coordinator: ()) { uiView.stopLoading(); uiView.pauseAllMediaPlayback() }
}
struct Safari: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url:url) }
    func updateUIViewController(_ uiViewController:SFSafariViewController,context:Context) {}
}
struct Browser: View {
    let address: String
    var panel: UUID?
    @Environment(Store.self) var store
    @Environment(\.scenePhase) var phase
    @StateObject private var session = WebSession()
    @FocusState private var typing: Bool
    @State private var query = ""
    @State private var safari = false
    @State private var started = false
    @State private var muted = true
    @State private var bookmark: Record?
    var body: some View {
        VStack(spacing:6) {
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("Search Google or type a URL",text:$query).focused($typing).keyboardType(.webSearch)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.go).onSubmit(submit)
                    .accessibilityIdentifier("browserAddress")
                if typing && !query.isEmpty {
                    Button("Clear",systemImage:"xmark.circle.fill") { query = "" }.labelStyle(.iconOnly)
                }
                Button("Go") { submit() }.buttonStyle(.glassProminent)
            }.padding(.leading,16).padding(.trailing,5).padding(.vertical,5).glassEffect().padding(.horizontal,12)
            if session.loading { ProgressView().accessibilityLabel("Loading page") }
            if session.offline { Text("Offline · reconnect to browse") }
            if !session.message.isEmpty { Text(session.message).foregroundStyle(.red).font(.caption) }
            WebSurface(session:session)
            HStack(spacing:20) {
                Button("Back",systemImage:"chevron.left") { session.view.goBack() }.disabled(!session.canBack)
                Button("Forward",systemImage:"chevron.right") { session.view.goForward() }.disabled(!session.canForward)
                Button("Reload",systemImage:"arrow.clockwise") { session.view.reload() }.disabled(session.view.url == nil)
                Button("Safari",systemImage:"safari") { session.view.pauseAllMediaPlayback(); safari = true }.disabled(session.view.url == nil)
                Button("Bookmark",systemImage:"bookmark") {
                    var r = store.draft(.link); r.title = session.view.title ?? session.address; r.url = session.view.url?.absoluteString ?? ""; bookmark = r
                }.disabled(session.view.url == nil)
                Menu("Media",systemImage:"speaker.wave.2") {
                    Button("Pause all") { session.view.pauseAllMediaPlayback() }
                    if let panel {
                        Button("Use visible page as panel preview") {
                            let options = WKSnapshotConfiguration()
                            options.snapshotWidth = 320
                            session.view.takeSnapshot(with:options) { image,_ in
                                if let image {
                                    PagePreviews.cache.setObject(image,forKey:panel as NSUUID,cost:Int(image.size.width * image.size.height * image.scale * image.scale * 4))
                                    session.message = "Preview held in memory. Protected media may be blank."
                                } else { session.message = "Preview unavailable. Focus to browse." }
                            }
                        }.disabled(session.view.url == nil)
                    }
                    Button(muted ? "Unmute page" : "Mute page") { muted.toggle(); muteMedia() }
                    Text("Use the player and iPhone volume controls. Some players require Safari.")
                }
            }.labelStyle(.iconOnly).buttonStyle(.borderless).padding(.horizontal,18).padding(.vertical,14).glassEffect().padding(.bottom,5)
        }.navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !started else { return }; started = true
            muted = store.db.workspace.panels.first(where:{ $0.id == panel })?.muted ?? store.prefs.mute
            let owner = store, panelID = panel
            session.changed = { [weak owner] url in
                guard let store = owner else { return }
                if let panelID { PagePreviews.cache.removeObject(forKey:panelID as NSUUID) }
                store.change { db in
                    if let i = db.workspace.panels.firstIndex(where:{ $0.id == panelID }) { db.workspace.panels[i].url = url.absoluteString }
                    if db.settings.history { db.visits = Array(([url.absoluteString] + db.visits).prefix(100)) }
                }
            }
            session.address = address.isEmpty ? WebSession.startPage : address
            query = session.address == WebSession.startPage ? "" : session.address
            session.go()
        }
        .onChange(of:session.address) { _,address in if !typing { query = address == WebSession.startPage ? "" : address } }
        .task {
            if panel != nil {
                try? await Task.sleep(for:.milliseconds(350))
                if !Task.isCancelled { typing = true; query = "" }
            }
        }
        .onChange(of:store.page) { _,_ in session.view.pauseAllMediaPlayback() }
        .onChange(of:session.loading) { _,loading in if !loading && muted { muteMedia() } }
        .onChange(of:phase) { _,v in if v != .active { session.view.pauseAllMediaPlayback() } }
        .onDisappear { session.changed = nil; session.view.pauseAllMediaPlayback() }
        .sheet(isPresented:$safari) { if let url = session.view.url { Safari(url:url) } }
        .sheet(item:$bookmark) { Editor(r:$0) }
    }
    func submit() {
        typing = false
        session.address = query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? WebSession.startPage : query
        session.go()
    }
    func muteMedia() {
        let js = "Array.from(document.querySelectorAll('video,audio')).map(m=>m.muted=" + (muted ? "true" : "false") + ").length"
        session.view.evaluateJavaScript(js) { output,error in
            if error != nil || (output as? Int) == 0 && !muted { session.message = "No accessible player. Use site controls or Safari." }
        }
        if let panel { store.change { db in if let i = db.workspace.panels.firstIndex(where:{ $0.id == panel }) { db.workspace.panels[i].muted = muted } } }
    }
}
