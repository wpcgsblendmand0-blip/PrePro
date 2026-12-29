import SwiftUI
import SwiftData
import WidgetKit
import LocalAuthentication
import CommonCrypto
import Security

enum DataV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1,0,0)
    static var models: [any PersistentModel.Type] { [Journal.self] }
    @Model final class Journal {
        @Attribute(.unique) var key: String
        var data: Data
        init(data: Data) { self.key = "library"; self.data = data }
    }
}
enum Migrations: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [DataV1.self] }
    static var stages: [MigrationStage] { [] }
}

struct Credential: Codable {
    var salt: Data
    var verifier: Data
    var face: Bool
    var length: Int?
    var failures = 0
    var retry = Date.distantPast
    static func derive(_ password: String, salt: Data) async throws -> Data {
        try await Task.detached(priority:.userInitiated) {
            let secret = Array(password.utf8)
            var result = [UInt8](repeating:0,count:32)
            let status = salt.withUnsafeBytes { raw in
                secret.withUnsafeBytes { key in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),key.bindMemory(to:Int8.self).baseAddress,
                        key.count,raw.bindMemory(to:UInt8.self).baseAddress,raw.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),600000,&result,32)
                }
            }
            guard status == kCCSuccess else { throw Issue("Key derivation failed.") }
            return Data(result)
        }.value
    }
    static var query: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"PrePro.Lock", kSecAttrAccount as String:"local"]
    }
    static func read() throws -> Self? {
        var q = query; q[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary,&value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else { throw Issue("Keychain unavailable. Unlock your iPhone and retry.") }
        return try JSONDecoder().decode(Self.self,from:data)
    }
    static func write(_ value: Self?) throws {
        let status: OSStatus
        if let value {
            let fields = [kSecValueData as String:try JSONEncoder().encode(value),
                          kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly] as [String:Any]
            let update = SecItemUpdate(query as CFDictionary,fields as CFDictionary)
            status = update == errSecItemNotFound ? SecItemAdd(query.merging(fields){$1} as CFDictionary,nil) : update
        } else { status = SecItemDelete(query as CFDictionary) }
        guard status == errSecSuccess else { throw Issue("Could not update Keychain.") }
    }
}

enum Page: String, CaseIterable, Hashable {
    case home = "Home", studio = "Studio", planner = "Planner", ar = "AR", settings = "Settings"
    var icon: String {
        switch self {
        case .home: return "house"
        case .studio: return "film"
        case .planner: return "calendar"
        case .ar: return "viewfinder"
        case .settings: return "gearshape"
        }
    }
}

@MainActor @Observable final class Store {
    static let shared = Store()
    @ObservationIgnored let windows = PanelBrowser()
    var db = Library()
    var page = Page.home
    var voiceRequest: String?
    var error: String?
    var loadError: String?
    var locked = true
    var credential: Credential?
    var pending: URL?
    var editing: Record?
    var opened: UUID?
    var signal = 0
    var loaded: Bool { context != nil }
    var delayed: (() -> Void)?
    var diagnostic = ""
    private var updates: Task<Void,Never>?
    var lastTouch = Date()
    private var container: ModelContainer?
    private var context: ModelContext?
    private var journal: DataV1.Journal?
    var prefs: Preferences { db.settings }
    var protected: Bool { credential != nil }
    func load() {
        do {
            credential = try Credential.read()
            let schema = Schema(versionedSchema:DataV1.self)
            let config = ModelConfiguration(schema:schema,groupContainer:.none,cloudKitDatabase:.none)
            try FileManager.default.createDirectory(at:config.url.deletingLastPathComponent(),withIntermediateDirectories:true,
                attributes:[.protectionKey:FileProtectionType.complete])
            let container = try ModelContainer(for:schema,migrationPlan:Migrations.self,configurations:[config])
            let c = container.mainContext
            c.autosaveEnabled = false
            journal = try c.fetch(FetchDescriptor<DataV1.Journal>()).first
            if let journal {
                let old = try Library.decode(journal.data)
                db = old.durable
                // Remove prior versions' stored browsing log and unsaved URLs.
                if old != db || journal.data.range(of:Data("\"visits\"".utf8)) != nil {
                    journal.data = try JSONEncoder().encode(db.durable)
                    try c.save()
                }
            }
            windows.removeOrphanedProfiles(store:self)
            self.container = container
            context = c
            loadError = nil; locked = protected
            if !locked { reconcile() }
        } catch { loadError = error.localizedDescription; locked = true }
    }
    @discardableResult func change(_ body: (inout Library) throws -> Void) -> Bool {
        do {
            guard !locked, let context else { throw Issue("Unlock PrePro first.") }
            var copy = db
            try body(&copy)
            if copy == db { return true }
            try copy.validate()
            let persist = copy.durable
            // Changes confined to private windows do not write a journal or
            // cause fresh alarm requests, widget reloads or Spotlight indexing.
            if persist == db.durable {
                let prior = db.workspace
                db = copy; lastTouch = .now
                windows.reconcile(previous:prior,workspace:copy.workspace)
                return true
            }
            let bytes = try JSONEncoder().encode(persist)
            guard bytes.count <= 64*1024*1024 else { throw Issue("Library limit reached. Back up and remove unused history.") }
            let row = journal ?? DataV1.Journal(data:bytes)
            if journal == nil { context.insert(row) }
            row.data = bytes
            try context.save()
            let prior = db.workspace
            journal = row; db = copy; lastTouch = .now
            windows.reconcile(previous:prior,workspace:copy.workspace)
            publish()
            return true
        } catch { context?.rollback(); self.error = error.localizedDescription; return false }
    }
    func save(_ r: Record) -> Bool { change { try $0.save(r) } }
    func binding<T>(_ key: WritableKeyPath<Preferences,T>) -> Binding<T> {
        Binding(get:{ self.prefs[keyPath:key] },set:{ value in self.change { $0.settings[keyPath:key] = value } })
    }
    func draft(_ kind: Kind, project: UUID? = nil) -> Record {
        var r = Record(kind,project:kind == .project ? nil : project)
        r.render.seconds = prefs.seconds; r.render.buffer = prefs.buffer; r.fps = prefs.fps; r.rule.interval = prefs.recurrence
        if kind == .block || kind == .render { r.start = .now }
        if kind == .block { r.end = Date().addingTimeInterval(3600) }
        if kind == .focus { r.title = "Focus"; r.status = .running }
        return r
    }
    func publish() {
        signal += 1
        do { try Snapshot.write(db,hidden:protected || prefs.privateWidgets); diagnostic = "Widget snapshot updated" }
        catch { diagnostic = error.localizedDescription }
        updates?.cancel()
        updates = Task {
            do {
                try await Task.sleep(for:.milliseconds(350))
                try await Services.sync(db,privateMode:protected,active:UIApplication.shared.applicationState == .active)
            } catch is CancellationError {} catch { diagnostic = error.localizedDescription }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
    func reconcile() {
        if !locked { change { try $0.reconcile(now:.now) }; publish() }
    }
    func authenticate(_ pin: String) async throws {
        guard var c = credential else { return }
        guard c.retry <= .now else { throw Issue("Try again \(c.retry.formatted()).") }
        let data = try await Credential.derive(pin,salt:c.salt)
        let diff = zip(data,c.verifier).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) }
        guard data.count == c.verifier.count && diff == 0 else {
            c.failures = min(20,c.failures+1)
            c.retry = Date().addingTimeInterval(min(900,pow(2,Double(c.failures))))
            credential = c; try Credential.write(c)
            throw Issue("Incorrect code. Try again \(c.retry.formatted()).")
        }
        c.failures = 0; c.retry = .distantPast
        try Credential.write(c); credential = c
    }
    func setLock(_ pin: String?, face: Bool) async throws {
        var c: Credential?
        if let pin {
            guard [4,6].contains(pin.count), pin.allSatisfy(\.isNumber) else { throw Issue("Choose four or six digits.") }
            var salt = [UInt8](repeating:0,count:32)
            guard SecRandomCopyBytes(kSecRandomDefault,32,&salt) == errSecSuccess else { throw Issue("Cannot create salt.") }
            c = Credential(salt:Data(salt),verifier:try await Credential.derive(pin,salt:Data(salt)),face:face,length:pin.count)
        }
        try Credential.write(c)
        if pin == nil, try Credential.read() != nil { throw Issue("The password is still enabled. Please retry.") }
        credential = c; publish()
    }
    func unlock() { lastTouch = .now; locked = false; reconcile() }
    func lock() {
        windows.suspend()
        if protected { editing = nil; opened = nil; locked = true; publish() }
    }
}
