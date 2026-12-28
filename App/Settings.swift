import SwiftUI
import ActivityKit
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
            Section("Protection") {
                Text("Your library stays on this iPhone. Uninstalling or losing it may lose your work. PrePro provides no cloud restore.")
                Text("Backups include text, panel settings and browsing history. Use On My iPhone. Credentials and room scans are excluded.")
                Toggle("Encrypted backup",isOn:$secure)
                if secure {
                    SecureField("Backup passphrase",text:$pass)
                    SecureField("Repeat for export only",text:$repeatPass)
                    Text("Keep this passphrase separately. There is no recovery if you forget it. Enter only the first field to inspect a protected backup.")
                } else { Text("Plain JSON can be read by anyone with the file.").foregroundStyle(.orange) }
            }.glassRow(.indigo)
            Section("Files") {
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
            }.glassRow(.blue)
        }.litPage().navigationTitle("Backup").disabled(busy).overlay { if busy { ProgressView("Processing backup") } }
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
                        checked.settings.showLive = false; checked.settings.privateWidgets = true; checked.settings.privateNotices = true; checked.settings.spotlight = false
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
            Section("Records") {
                NavigationLink("History") { Records(scope:.history) }
                NavigationLink("Deleted work") { Records(scope:.deleted) }
                NavigationLink("Back up before cleanup") { BackupSettings() }
            }.glassRow(.teal)
            Section("Retention") {
                Text("Expiry starts on deletion, completion, cancellation, failure, archive or version creation. PrePro permanently clears up to 50 expired groups per check. Containers with unexpired work remain. Active work has no age limit.")
                Stepper("Keep for \(years) years",value:$years,in:1...5)
                Button("Apply retention") { confirm = true }.disabled(years == store.prefs.years)
            }.glassRow(.orange)
            Section("Expiring within 90 days at this setting") {
                ForEach(store.db.items.filter { ($0.expiry(years:years) ?? .distantFuture) <= Date()+90*86400 }) { r in
                    NavigationLink { Detail(id:r.id) } label: { LabeledContent(r.title,value:r.expiry(years:years)?.formatted() ?? "") }
                }
            }.glassRow()
        }.litPage().navigationTitle("History and retention").onAppear { years = store.prefs.years }
        .confirmationDialog("Apply this expiry policy? Expired work can be permanently removed.",isPresented:$confirm,titleVisibility:.visible) {
            Button("Apply policy",role:.destructive) { store.change { $0.settings.years = years; try $0.reconcile(now:.now) } }
        }
    }
}
struct SettingsView: View {
    @Environment(Store.self) var store
    var body: some View {
        PanelPage(title:"Settings") {
            GroupTitle("Personalize")
            Portal("Appearance","paintpalette.fill",.indigo,"Colors, text size and motion") { Appearance() }
            Portal("App icon","app.dashed",.blue) { IconGallery() }
            Portal("Dashboard","rectangle.grid.2x2.fill",.teal) { DashboardSettings() }
            GroupTitle("Stay on track")
            Portal("Notifications and alarms","bell.badge.fill",.orange) { NotificationSettings() }
            Portal("Widgets and Live Activities","rectangle.2.swap",.purple) { WidgetSettings() }
            Portal("Planner and render","calendar",.blue,"Hours, narration and estimates") { DefaultsSettings() }
            Portal("Assistant and AR","waveform",.teal,"Voice, language and camera quality") { IntelligenceSettings() }
            GroupTitle("Privacy and storage")
            if store.protected {
                Portal("App lock","lock.fill",.indigo,"Manage password and Face ID") { SecuritySettings() }
            } else {
                Portal("Set up password","lock.open.fill",.indigo,"4 or 6 digits · optional Face ID") { PINSetup(removing:false) }
            }
            Portal("Privacy and permissions","hand.raised.fill",.mint) { PrivacySettings() }
            Portal("History and retention","clock.arrow.circlepath",.orange) { HistorySettings() }
            Portal("Backup and restore","externaldrive.fill",.blue) { BackupSettings() }
            Portal("Storage and reset","internaldrive.fill",.gray) { StorageSettings() }
        }
    }
}
struct WidgetSettings: View {
    @Environment(Store.self) var store
    var body: some View {
        PanelPage(title:"Widgets") {
            Toggle("Show widget details",isOn:Binding(get:{ !store.prefs.privateWidgets },set:{ value in store.change { $0.settings.privateWidgets = !value } }))
                .disabled(store.protected).padding(18).crystal()
            Toggle("Live Activities",isOn:Binding(get:{ store.prefs.showLive ?? false },set:{ value in store.change { $0.settings.showLive = value } }))
                .disabled(store.protected).padding(18).crystal()
            Text(store.protected ? "App lock hides titles and turns off Live Activities." : "Share titles and progress with iOS. Live Activities appear for running focus sessions and render estimates within eight hours.")
            if !ActivityAuthorizationInfo().areActivitiesEnabled { Text("Live Activities are unavailable or disabled on this device.").foregroundStyle(.secondary) }
            Button("Refresh widgets",systemImage:"arrow.clockwise") { store.publish() }.buttonStyle(.glass)
            Text(store.diagnostic).font(.subheadline)
            GroupTitle("Widget gallery")
            Text("On the Home Screen, hold an empty area and choose Edit → Add Widget → PrePro. On the Lock Screen choose a circle or a line. For one Home Screen icon, add New PrePro task from Shortcuts.")
            ForEach(Tile.allCases,id:\.self) { t in
                Label(t.rawValue,systemImage:t.symbol).font(.headline).padding(16).frame(maxWidth:.infinity,alignment:.leading).crystal(t.tint)
            }
        }
    }
}
struct PrivacySettings: View {
    @Environment(Store.self) var store
    @State private var history = false
    @Environment(\.openURL) var open
    var body: some View {
        PanelPage(title:"Privacy") {
            Toggle("Hide notification text",isOn:store.binding(\.privateNotices)).padding(18).crystal()
            Toggle("Index in Spotlight",isOn:store.binding(\.spotlight)).disabled(store.protected).padding(18).crystal()
            Text("App lock keeps shared details private and disables search indexing. iOS controls preview refresh.").foregroundStyle(.secondary)
            Toggle("Remember recent pages",isOn:store.binding(\.history)).padding(18).crystal()
            Portal("Browser history","safari",.blue,"Up to 100 pages") {
                List {
                    ForEach(Array(store.db.visits.enumerated()),id:\.offset) { _,url in NavigationLink(url) { Browser(address:url) }.glassRow() }
                    Button("Clear history",role:.destructive) { history = true }.disabled(store.db.visits.isEmpty)
                }.litPage().navigationTitle("History").confirmationDialog("Clear browser history?",isPresented:$history) {
                    Button("Clear",role:.destructive) { store.change { $0.visits.removeAll() } }
                }
            }
            Button("System permissions",systemImage:"gear") { if let url = URL(string:UIApplication.openSettingsURLString) { open(url) } }.buttonStyle(.glass)
        }
    }
}
struct StorageSettings: View {
    @Environment(Store.self) var store
    @State private var erase = false
    @State private var reset = false
    var body: some View {
        PanelPage(title:"Storage and reset") {
            LabeledContent("Library size",value:ByteCountFormatter.string(fromByteCount:Int64((try? JSONEncoder().encode(store.db).count) ?? 0),countStyle:.file)).padding(18).crystal()
            LabeledContent("Records",value:"\(store.db.items.count)").padding(18).crystal()
            Text(store.diagnostic).font(.subheadline)
            Button("Refresh reminders and widgets") { store.publish() }.buttonStyle(.glass)
            Button("Reset preferences",role:.destructive) { reset = true }.buttonStyle(.glass)
            Button("Erase local work",role:.destructive) { erase = true }.buttonStyle(.glass)
        }
        .confirmationDialog("Reset settings and turn off reminders? Work and lock remain.",isPresented:$reset,titleVisibility:.visible) {
            Button("Reset preferences",role:.destructive) { store.change { $0.settings = Preferences() } }
        }.confirmationDialog("Erase all local work, history and room data permanently? Your lock remains.",isPresented:$erase,titleVisibility:.visible) {
            Button("Erase local work",role:.destructive) {
                if store.change({ $0 = Library() }) {
                    PagePreviews.cache.removeAllObjects(); RoomMap.remove()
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
            Section("Workday") {
            Stepper("Start · \(store.prefs.workStart) h",value:store.binding(\.workStart),in:0...(store.prefs.workEnd-1))
            Stepper("End · \(store.prefs.workEnd) h",value:store.binding(\.workEnd),in:(store.prefs.workStart+1)...24)
            Stepper("Repeat every \(store.prefs.recurrence) units",value:store.binding(\.recurrence),in:1...365)
            }.glassRow()
            Section("Production") {
            Stepper("Narration · \(store.prefs.wpm) wpm",value:store.binding(\.wpm),in:40...400,step:5)
            Stepper("Default FPS · \(store.prefs.fps.formatted())",value:store.binding(\.fps),in:1...240)
            Stepper("Seconds/frame · \(store.prefs.seconds.formatted())",value:store.binding(\.seconds),in:0.25...3600,step:0.25)
            Stepper("Buffer · \(store.prefs.buffer.formatted())%",value:store.binding(\.buffer),in:0...500,step:5)
            }.glassRow()
        }.litPage().navigationTitle("Defaults")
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
            }.glassRow()
            Section("Hand control") {
                Toggle("Vector gestures",isOn:Binding(get:{ store.prefs.vectorGestures ?? false },set:{ value in
                    store.change { $0.settings.vectorGestures = value }
                })).accessibilityIdentifier("vector")
                Text("Aim the dot with your index finger. Pinch thumb and finger to select. Hold and move to drag. Pinch twice to zoom in or out. Locked panels stay put. Touch controls remain available.")
                Toggle("People and hand layering",isOn:Binding(get:{ store.prefs.usesLayering },set:{ value in
                    store.change { $0.settings.peopleLayering = value }
                }))
                Text("Uses on-device hand detection and ARKit people depth when supported. A close hand may be estimated. Performance depends on lighting and camera visibility.")
            }.glassRow(.teal)
            Section("Room memory") {
                Toggle("Remember room on this iPhone",isOn:Binding(get:{ store.prefs.rememberRoom ?? true },set:{ value in
                    if store.change({ $0.settings.rememberRoom = value }) && !value { RoomMap.remove() }
                }))
                Text("Automatically detects surfaces. A local map helps restore positions in the same room. Turning this off deletes the map. In a different space PrePro arranges the panels in front of you.")
            }.glassRow(.blue)
            Section("Spatial workspace") {
                Picker("Camera priority",selection:Binding(get:{ store.prefs.cameraPreference ?? 0 },set:{ x in store.change { $0.settings.cameraPreference = x } })) {
                    Text("Highest resolution · prefer 4K").tag(0)
                    Text("Smooth motion · prefer 60 fps").tag(1)
                    Text("Automatic").tag(2)
                }
                Text("PrePro selects 4K at 60 fps when ARKit offers it. Otherwise it follows your priority and shows the selected format in AR.")
                Picker("Window refresh",selection:store.binding(\.quality)) { Text("Economy").tag(0); Text("Smooth").tag(1) }
                Toggle("Mute page media initially",isOn:store.binding(\.mute))
                Stepper("Panel limit · \(store.prefs.panelLimit)",value:store.binding(\.panelLimit),in:max(1,store.db.workspace.panels.count)...15)
                Text("Up to three browser windows stay loaded. Other pages reopen when selected. Some sites control their own media.")
            }.glassRow()
        }.litPage().navigationTitle("Assistant and AR")
    }
}
