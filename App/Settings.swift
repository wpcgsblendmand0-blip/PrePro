import SwiftUI
import UniformTypeIdentifiers
import FoundationModels
import UserNotifications

struct BackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(_ bytes: Data) { data = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw Issue("Invalid file.") }; data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}
struct BackupSettings: View {
    @Environment(Store.self) var store
    @State private var exporting = false
    @State private var importing = false
    @State private var preview = false
    @State private var candidate: Library?
    @State private var document: BackupFile?
    @State private var secure = true
    @State private var busy = false
    @State private var pass = ""
    @State private var repeatPass = ""
    @State private var message = ""
    var body: some View {
        Form {
            Text("Your library stays on this iPhone. Uninstalling or losing it may lose your work. PrePro provides no cloud restore.")
            Text("Backups include text, panel settings and browsing history. Use On My iPhone. Credentials and room scans are excluded.")
            Toggle("Encrypted backup",isOn:$secure)
            if secure {
                SecureField("Backup passphrase",text:$pass)
                SecureField("Repeat for export only",text:$repeatPass)
                Text("Keep this passphrase separately. There is no recovery if you forget it. Enter only the first field to inspect a protected backup.")
            } else { Text("Plain JSON can be read by anyone with the file.").foregroundStyle(.orange) }
            Button("Export local backup") {
                guard !secure || pass == repeatPass else { message = "Passphrases must match."; return }
                busy = true
                Task {
                    defer { busy = false }
                    do {
                        document = BackupFile(try await Backup.export(store.db,passphrase:secure ? pass : nil))
                        pass = ""; repeatPass = ""; exporting = true
                    } catch { message = error.localizedDescription }
                }
            }
            Button("Inspect PrePro backup") { importing = true }
            if !message.isEmpty { Text(message) }
        }.navigationTitle("Backup").disabled(busy).overlay { if busy { ProgressView("Processing backup") } }
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"PrePro-backup") { outcome in
            do { _ = try outcome.get(); message = "Export finished." } catch { message = error.localizedDescription }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max) <= 90*1024*1024 else { throw Issue("Backup too large.") }
                let data = try Data(contentsOf:url)
                busy = true
                Task {
                    defer { busy = false }
                    do {
                        var checked = try await Backup.inspect(data,passphrase:secure ? pass : nil)
                        checked.settings.privateWidgets = true; checked.settings.privateNotices = true; checked.settings.spotlight = false
                        checked.settings.notices = [:]
                        for i in checked.items.indices { checked.items[i].alarm = false }
                        for i in checked.workspace.panels.indices { checked.workspace.panels[i].transform = [] }
                        pass = ""; repeatPass = ""; candidate = checked; preview = true
                    } catch { message = error.localizedDescription }
                }
            } catch { message = error.localizedDescription }
        }.confirmationDialog("Replace library with \(candidate?.items.count ?? 0) records and \(candidate?.workspace.panels.count ?? 0) panels?",isPresented:$preview,titleVisibility:.visible) {
            Button("Replace entire library",role:.destructive) {
                if let candidate, store.change({ $0 = candidate }) { message = "Restored. Re-enable reminders and reposition panels."; RoomMap.remove() }
            }
            Button("Cancel",role:.cancel) { candidate = nil }
        } message: { Text("Current work will be overwritten. Back up first. Alerts, indexing and shared widget details will be disabled.") }
    }
}
struct HistorySettings: View {
    @Environment(Store.self) var store
    @State private var years = 5
    @State private var confirm = false
    var body: some View {
        Form {
            NavigationLink("History") { Records(scope:.history) }
            NavigationLink("Deleted work") { Records(scope:.deleted) }
            NavigationLink("Back up before cleanup") { BackupSettings() }
            Text("Expiry starts on deletion, completion, cancellation, failure, archive or version creation. PrePro permanently clears up to 50 expired groups per check. Containers with unexpired work remain. Active work has no age limit.")
            Stepper("Keep for \(years) years",value:$years,in:1...5)
            Button("Apply retention") { confirm = true }.disabled(years == store.prefs.years)
            Section("Expiring within 90 days at this setting") {
                ForEach(store.db.items.filter { ($0.expiry(years:years) ?? .distantFuture) <= Date()+90*86400 }) { r in
                    NavigationLink { Detail(id:r.id) } label: { LabeledContent(r.title,value:r.expiry(years:years)?.formatted() ?? "") }
                }
            }
        }.navigationTitle("History and retention").onAppear { years = store.prefs.years }
        .confirmationDialog("Apply this expiry policy? Expired work can be permanently removed.",isPresented:$confirm,titleVisibility:.visible) {
            Button("Apply policy",role:.destructive) { store.change { $0.settings.years = years; try $0.reconcile(now:.now) } }
        }
    }
}
struct SettingsView: View {
    @Environment(Store.self) var store
    @State private var erase = false
    @State private var reset = false
    @State private var history = false
    @Environment(\.openURL) var open
    var body: some View {
        Form {
            Section("Workspace") {
                NavigationLink("Appearance and app icons") { Appearance() }
                NavigationLink("Dashboard") { DashboardSettings() }
                NavigationLink("Notifications and alarms") { NotificationSettings() }
                NavigationLink("Planner, writing and render") { DefaultsSettings() }
                NavigationLink("Assistant and AR") { IntelligenceSettings() }
            }
            Section("Security and privacy") {
                NavigationLink("App lock and Face ID") { SecuritySettings() }
                Toggle("Hide widget and Live Activity details",isOn:store.binding(\.privateWidgets))
                Toggle("Hide notification text",isOn:store.binding(\.privateNotices))
                Toggle("Index in Spotlight",isOn:store.binding(\.spotlight))
                Text("App lock always hides shared details and disables search indexing. iOS controls when existing previews refresh.")
                Toggle("Remember last 100 web pages",isOn:store.binding(\.history))
                NavigationLink("Browser history") {
                    List {
                        ForEach(Array(store.db.visits.enumerated()),id:\.offset) { _,url in NavigationLink(url) { Browser(address:url) } }
                        Button("Clear history",role:.destructive) { history = true }
                    }.confirmationDialog("Clear browser history?",isPresented:$history) {
                        Button("Clear",role:.destructive) { store.change { $0.visits.removeAll() } }
                    }
                }
                Button("System permissions") { if let url = URL(string:UIApplication.openSettingsURLString) { open(url) } }
            }
            Section("Accessibility") {
                Toggle("Emphasize text",isOn:store.binding(\.bold))
                Toggle("Reduce motion",isOn:store.binding(\.reduceMotion))
            }
            Section("Storage and diagnostics") {
                NavigationLink("History and retention") { HistorySettings() }
                NavigationLink("Local backup and restore") { BackupSettings() }
                LabeledContent("Library size",value:ByteCountFormatter.string(fromByteCount:Int64((try? JSONEncoder().encode(store.db).count) ?? 0),countStyle:.file))
                LabeledContent("Records",value:"\(store.db.items.count)")
                Text(store.diagnostic).font(.caption)
                Button("Refresh reminders and widgets") { store.publish() }
                Button("Reset preferences",role:.destructive) { reset = true }
                Button("Erase local work",role:.destructive) { erase = true }
            }
        }.navigationTitle("Settings")
        .confirmationDialog("Reset settings and turn off reminders? Work and lock remain.",isPresented:$reset,titleVisibility:.visible) {
            Button("Reset preferences",role:.destructive) { store.change { $0.settings = Preferences() } }
        }.confirmationDialog("Erase all local work, history and room data permanently? Your lock remains.",isPresented:$erase,titleVisibility:.visible) {
            Button("Erase local work",role:.destructive) {
                if store.change({ $0 = Library() }) {
                    RoomMap.remove()
                    UNUserNotificationCenter.current().removeAllDeliveredNotifications()
                }
            }
        }
    }
}
struct DefaultsSettings: View {
    @Environment(Store.self) var store
    var body: some View {
        Form {
            Stepper("Start · \(store.prefs.workStart) h",value:store.binding(\.workStart),in:0...(store.prefs.workEnd-1))
            Stepper("End · \(store.prefs.workEnd) h",value:store.binding(\.workEnd),in:(store.prefs.workStart+1)...24)
            Stepper("Repeat every \(store.prefs.recurrence) units",value:store.binding(\.recurrence),in:1...365)
            Stepper("Narration · \(store.prefs.wpm) wpm",value:store.binding(\.wpm),in:40...400,step:5)
            Stepper("Default FPS · \(store.prefs.fps.formatted())",value:store.binding(\.fps),in:1...240)
            Stepper("Seconds/frame · \(store.prefs.seconds.formatted())",value:store.binding(\.seconds),in:0.25...3600,step:0.25)
            Stepper("Buffer · \(store.prefs.buffer.formatted())%",value:store.binding(\.buffer),in:0...500,step:5)
        }.navigationTitle("Defaults")
    }
}
struct IntelligenceSettings: View {
    @Environment(Store.self) var store
    var body: some View {
        Form {
            Section("Intelligence") {
                Toggle("On-device language suggestions",isOn:store.binding(\.intelligence))
                Text(SystemLanguageModel.default.isAvailable ? "On-device model available" : "Using local rules and excerpts")
                Toggle("Speak review",isOn:store.binding(\.spoken))
                Picker("Dictation",selection:store.binding(\.language)) {
                    Text("English").tag("en-US"); Text("Hindi").tag("hi-IN"); Text("Punjabi").tag("pa-IN")
                }
                Text("Available languages depend on installed on-device recognition.")
            }
            Section("Spatial workspace") {
                Picker("Texture quality",selection:store.binding(\.quality)) { Text("Economy").tag(0); Text("Standard").tag(1) }
                Toggle("Mute page media initially",isOn:store.binding(\.mute))
                Stepper("Panel limit · \(store.prefs.panelLimit)",value:store.binding(\.panelLimit),in:max(1,store.db.workspace.panels.count)...15)
                Text("Only the focused browser can play audio. Some sites control their own media.")
            }
        }.navigationTitle("Assistant and AR")
    }
}
