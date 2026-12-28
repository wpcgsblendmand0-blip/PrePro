import SwiftUI
import AlarmKit
import UserNotifications
import ActivityKit
import CoreSpotlight
import UniformTypeIdentifiers

struct RingInfo: AlarmMetadata { var record: UUID }

final class Responses: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Responses()
    func register() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        func category(_ id: String,_ actions: [String]) -> UNNotificationCategory {
            UNNotificationCategory(identifier:id,actions:actions.map {
                UNNotificationAction(identifier:$0,title:$0,options:[.foreground,.authenticationRequired])
            },intentIdentifiers:[])
        }
        center.setNotificationCategories([
            category("task",["Completed","Not yet","Skip","Reschedule"]),
            category("render",["Completed","Still rendering","Failed","Remind later"]),
            category("open",["Open","Remind later"])
        ])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter,didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let id = info["id"] as? String ?? ""
        let revision = info["date"] as? Double ?? 0
        let snooze = info["snooze"] as? Int ?? 30
        let action = response.actionIdentifier
        await MainActor.run { Store.shared.receive(id:id,action:action,revision:revision,snooze:snooze) }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter,willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner,.sound]
    }
}
extension Store {
    func receive(id: String, action: String, revision: Double, snooze: Int) {
        if locked || !loaded {
            delayed = { [weak self] in self?.receive(id:id,action:action,revision:revision,snooze:snooze) }
            return
        }
        guard let uuid = UUID(uuidString:id), var r = db.get(uuid), r.deleted == nil else { page = .home; return }
        guard !r.status.closed && (abs(revision-r.updated.timeIntervalSince1970) < 0.001 || r.status == .confirm && r.kind.timer) else {
            opened = uuid; return
        }
        switch action {
        case "Completed": r.status = .done
        case "Not yet": r.status = .confirm
        case "Skip": r.status = .cancelled
        case "Failed": r.status = .failed
        case "Remind later": r.reminder = Date()+Double(snooze)*60
        case "Reschedule": editing = r; return
        case "Still rendering":
            r.status = .running
            r.render.extra += max(1800,r.watch.elapsed(.now)-r.watch.baseline-r.target+1800)
            editing = r; return
        default: opened = uuid; return
        }
        _ = save(r)
    }
}
@MainActor enum Services {
    static func sync(_ db: Library, privateMode: Bool, active: Bool) async throws {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let plans = db.reminders(at:.now)
        let valid = Set(plans.map(\.key))
        let pending = await center.pendingNotificationRequests()
        try Task.checkCancellation()
        center.removePendingNotificationRequests(withIdentifiers:pending.map(\.identifier).filter { !valid.contains($0) })
        if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
            for p in plans {
                try Task.checkCancellation()
                let rule = db.settings.rule(p.type)
                let content = UNMutableNotificationContent()
                content.title = "PrePro"
                content.body = db.settings.privateNotices || privateMode ? "Open to review your work." : p.type.rawValue.capitalized + " · " + p.title
                let kind = db.get(p.item)?.kind
                content.categoryIdentifier = kind == .render ? "render" : kind?.taskLike == true ? "task" : "open"
                if p.item == nil || p.type == .retention { content.categoryIdentifier = "" }
                if rule.sound { content.sound = .default }
                content.interruptionLevel = rule.important ? .active : .passive
                content.userInfo = ["id":p.item?.uuidString ?? "","date":p.revision?.timeIntervalSince1970 ?? 0,"snooze":rule.snooze]
                let parts = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second],from:p.time)
                try await center.add(UNNotificationRequest(identifier:p.key,content:content,trigger:UNCalendarNotificationTrigger(dateMatching:parts,repeats:false)))
            }
        }
        try Task.checkCancellation()
        let liveError: Error?
        do {
            try await live(db,privateMode:privateMode || !(db.settings.showLive ?? !db.settings.privateWidgets),active:active)
            liveError = nil
        } catch { liveError = error }
        try Task.checkCancellation()
        await index(db,privateMode:privateMode)
        try Task.checkCancellation()
        try await alarms(db,privateMode:privateMode)
        if let liveError { throw liveError }
    }
    static func alarms(_ db: Library,privateMode: Bool) async throws {
        let manager = AlarmManager.shared
        let wanted = db.active.filter { $0.alarm && !$0.status.closed && ($0.reminder ?? .distantPast) > .now }
        if !wanted.isEmpty && manager.authorizationState == .notDetermined { _ = try await manager.requestAuthorization() }
        guard manager.authorizationState == .authorized else {
            if !wanted.isEmpty { throw Issue("Alarm access unavailable. Enable Alarms in iPhone Settings.") }
            return
        }
        let installed = try manager.alarms
        for alarm in installed where !wanted.contains(where:{ $0.id == alarm.id }) {
            try manager.cancel(id:alarm.id)
        }
        for r in wanted {
            try Task.checkCancellation()
            guard let date = r.reminder else { continue }
            if installed.contains(where:{ $0.id == r.id && $0.schedule == .fixed(date) }) { continue }
            let button = AlarmButton(text:"Stop",textColor:.white,systemImageName:"stop.fill")
            let alert = AlarmPresentation.Alert(title:"PrePro reminder",stopButton:button)
            let attrs = AlarmAttributes(presentation:AlarmPresentation(alert:alert),metadata:RingInfo(record:r.id),tintColor:.blue)
            let config = AlarmManager.AlarmConfiguration<RingInfo>.alarm(schedule:.fixed(date),attributes:attrs)
            _ = try await manager.schedule(id:r.id,configuration:config)
        }
    }
    static func live(_ db: Library, privateMode: Bool, active: Bool) async throws {
        let rows = db.active.filter { r in
            !privateMode && r.kind.timer && r.status == .running && r.left(.now) <= 8*3600 && (r.watch.since ?? .distantFuture) <= .now
        }.prefix(3)
        let running = Activity<SessionAttributes>.activities
        for activity in running where !rows.contains(where:{ $0.id == activity.attributes.id }) {
            await activity.end(nil,dismissalPolicy:.immediate)
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for r in rows {
            guard let eta = r.eta else { continue }
            let content = ActivityContent(state:SessionAttributes.ContentState(end:eta,status:r.kind == .render ? "Estimate" : "Focus"),staleDate:eta)
            if let a = running.first(where:{ $0.attributes.id == r.id }) { await a.update(content) }
            else if active {
                _ = try Activity.request(attributes:SessionAttributes(id:r.id,title:r.title,symbol:r.symbol),content:content,pushType:nil)
            }
        }
    }
    static func index(_ db: Library,privateMode: Bool) async {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let index = CSSearchableIndex.default()
        try? await index.deleteAllSearchableItems()
        guard db.settings.spotlight && !privateMode && !Task.isCancelled else { return }
        let records = db.active.prefix(1000).map { r in
            let fields = CSSearchableItemAttributeSet(contentType:.text)
            fields.title = r.title; fields.contentDescription = String(r.body.prefix(250))
            return CSSearchableItem(uniqueIdentifier:r.id.uuidString,domainIdentifier:"PrePro",attributeSet:fields)
        }
        try? await index.indexSearchableItems(Array(records))
    }
}
struct NotificationSettings: View {
    @Environment(Store.self) var store
    @State private var permission = "Checking"
    @State private var lockScreen = ""
    @State private var queued = 0
    @Environment(\.scenePhase) var phase
    @Environment(\.openURL) var open
    var body: some View {
        Form {
            Section("Permissions") {
                LabeledContent("Notifications",value:permission)
                LabeledContent("Lock Screen",value:lockScreen)
                LabeledContent("Scheduled",value:String(queued))
                Text("When you first enable alerts, PrePro turns on tasks, deadlines, milestones, renders and focus. Customize each below.").font(.subheadline)
                Button("Enable notifications") {
                    Task {
                        do {
                            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound,.badge])
                            if allowed && store.prefs.notices.isEmpty {
                                store.change { db in
                                    for n in [Notice.task,.recurring,.deadline,.render,.confirmation,.focus,.milestone] {
                                        db.settings.notices[n.rawValue] = NoticeRule(enabled:true)
                                    }
                                }
                            }
                            await check(); store.publish()
                        }
                        catch { store.error = error.localizedDescription }
                    }
                }
                LabeledContent("Alarms",value:String(describing:AlarmManager.shared.authorizationState))
                Button("Open iPhone Settings") { if let url = URL(string:UIApplication.openSettingsURLString) { open(url) } }
                Text("Alarms are requested only for marked reminders. Up to 48 notifications are queued over the next 30 days. Open PrePro to refresh. Delivery is controlled by iOS.")
            }.glassRow()
            ForEach(Notice.allCases,id:\.self) { kind in
                let rule = Binding(get:{ store.prefs.rule(kind) },set:{ new in store.change { $0.settings.notices[kind.rawValue] = new } })
                Section {
                    Toggle(kind.rawValue.capitalized,isOn:rule.enabled)
                    if rule.wrappedValue.enabled {
                        DisclosureGroup("Delivery options") {
                    Toggle("Sound",isOn:rule.sound)
                    Toggle("Active priority",isOn:rule.important)
                    if [.weekly,.morning,.evening,.overdue].contains(kind) {
                        Stepper("Hour · \(rule.wrappedValue.hour)",value:rule.hour,in:0...23)
                    }
                    Stepper("Snooze · \(rule.wrappedValue.snooze) min",value:rule.snooze,in:5...1440,step:5)
                    if kind != .render {
                        Stepper("Repeat · \(rule.wrappedValue.repeatMinutes) min · 0 off",value:rule.repeatMinutes,in:0...1440,step:15)
                    }
                        }
                    }
                }.glassRow()
            }
        }.litPage().navigationTitle("Reminders").task(id:phase) { await check() }
        .task(id:store.signal) {
            do { try await Task.sleep(for:.seconds(1)) } catch { return }
            await check()
        }
    }
    func check() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        queued = await center.pendingNotificationRequests().count
        lockScreen = settings.lockScreenSetting == .enabled ? "Enabled" : "Check iPhone Settings"
        switch settings.authorizationStatus {
        case .authorized,.provisional,.ephemeral: permission = "Allowed"
        case .denied: permission = "Denied"
        default: permission = "Not requested"
        }
    }
}
