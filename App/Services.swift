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
        var ringing = Set<UUID>()
        var alarmError: Error?
        do { ringing = try await alarms(db,active:active) }
        catch { alarmError = error }
        try Task.checkCancellation()
        let plans = db.reminders(at:.now).filter { plan in
            guard let id = plan.item, ringing.contains(id), let date = db.get(id)?.reminder else { return true }
            return abs(date.timeIntervalSince(plan.time)) >= 1
        }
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
            try await live(db,privateMode:privateMode || !(db.settings.showLive ?? false),active:active)
            liveError = nil
        } catch { liveError = error }
        try Task.checkCancellation()
        await index(db,privateMode:privateMode)
        try Task.checkCancellation()
        if let alarmError { throw alarmError }
        if let liveError { throw liveError }
    }
    static func alarms(_ db: Library,active: Bool) async throws -> Set<UUID> {
        let manager = AlarmManager.shared
        let wanted = db.alarmRecords(at:.now)
        if active && !wanted.isEmpty && manager.authorizationState == .notDetermined { _ = try await manager.requestAuthorization() }
        try Task.checkCancellation()
        guard manager.authorizationState == .authorized else {
            if !wanted.isEmpty { throw Issue("Alarm access unavailable. Enable Alarms in iPhone Settings.") }
            return []
        }
        let installed = try manager.alarms
        for alarm in installed where !wanted.contains(where:{ $0.id == alarm.id }) {
            if alarm.state == .alerting, let record = db.get(alarm.id), record.deleted == nil, !record.status.closed, record.reminder != nil { continue }
            try manager.cancel(id:alarm.id)
        }
        for r in wanted {
            try Task.checkCancellation()
            guard let date = r.reminder else { continue }
            if let current = installed.first(where:{ $0.id == r.id }) {
                if current.schedule == .fixed(date) { continue }
                try manager.cancel(id:r.id)
            }
            let button = AlarmButton(text:"Stop",textColor:.white,systemImageName:"stop.fill")
            let alert = AlarmPresentation.Alert(title:"PrePro reminder",stopButton:button)
            let attrs = AlarmAttributes(presentation:AlarmPresentation(alert:alert),metadata:RingInfo(record:r.id),tintColor:.blue)
            let config = AlarmManager.AlarmConfiguration<RingInfo>.alarm(schedule:.fixed(date),attributes:attrs,sound:.default)
            _ = try await manager.schedule(id:r.id,configuration:config)
        }
        return Set(wanted.map(\.id))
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
    @State private var alarmStatus = "Checking"
    @State private var scheduled = Set<UUID>()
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
                LabeledContent("Alarms",value:alarmStatus)
                Button("Open iPhone Settings") { if let url = URL(string:UIApplication.openSettingsURLString) { open(url) } }
                Text("Every future reminder requests an alarm with the default iPhone alarm sound. Edit its date and time on the record. Notification categories below control separate alerts.")
            }.glassRow()
            Section("Upcoming reminder alarms") {
                let upcoming = store.db.alarmRecords(at:.now)
                if upcoming.isEmpty { Text("Choose Reminder when editing a project or task.").foregroundStyle(.secondary) }
                ForEach(upcoming) { item in
                    Button { store.editing = item } label: {
                        VStack(alignment:.leading) {
                            Text(item.title)
                            if let date = item.reminder { Text(date.formatted()).font(.subheadline) }
                            Text(scheduled.contains(item.id) ? "Scheduled" : "Not scheduled").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }.glassRow(.orange)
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
        scheduled.removeAll()
        switch AlarmManager.shared.authorizationState {
        case .authorized:
            do {
                let installed = try AlarmManager.shared.alarms
                for alarm in installed {
                    if let date = store.db.get(alarm.id)?.reminder, alarm.schedule == .fixed(date) {
                        scheduled.insert(alarm.id)
                    }
                }
                alarmStatus = "Allowed · " + String(scheduled.count) + " scheduled"
            } catch { alarmStatus = "Unable to check alarms" }
        case .denied: alarmStatus = "Denied · check iPhone Settings"
        default: alarmStatus = "Not requested"
        }
        lockScreen = settings.lockScreenSetting == .enabled ? "Enabled" : "Check iPhone Settings"
        switch settings.authorizationStatus {
        case .authorized,.provisional,.ephemeral: permission = "Allowed"
        case .denied: permission = "Denied"
        default: permission = "Not requested"
        }
    }
}
