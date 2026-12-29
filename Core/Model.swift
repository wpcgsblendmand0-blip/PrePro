import Foundation

struct Issue: LocalizedError {
    let message: String
    init(_ text: String) { message = text }
    var errorDescription: String? { message }
}

enum Kind: String, CaseIterable, Codable, Identifiable {
    case project = "Project", task = "Task", child = "Subtask", story = "Story", script = "Script"
    case scene = "Scene", character = "Character", location = "Location", shot = "Shot"
    case voice = "Voiceover", note = "Note", idea = "Idea", link = "Research link", milestone = "Milestone"
    case block = "Time block", focus = "Focus", render = "Render", template = "Template", version = "Version"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .project: return "folder"
        case .task,.child: return "checkmark.circle"
        case .story,.script,.version: return "book"
        case .scene,.shot: return "film"
        case .character: return "person"
        case .location: return "mappin"
        case .voice: return "waveform"
        case .note,.template: return "note.text"
        case .idea: return "lightbulb"
        case .link: return "link"
        case .milestone: return "flag"
        case .block: return "calendar"
        case .focus: return "timer"
        case .render: return "cube"
        }
    }
    var timer: Bool { self == .render || self == .focus }
    var taskLike: Bool { self == .task || self == .child }
    var writing: Bool { [.story,.script,.voice,.note,.idea,.scene,.shot,.character,.location,.template].contains(self) }
    var states: [Status] {
        if self == .project { return [.idea,.planned,.soon,.active,.hold,.ready,.production,.done,.cancelled,.archived] }
        if timer { return [.pending,.running,.paused,.confirm,.failed,.done,.cancelled] }
        return [.soon,.pending,.working,.hold,.confirm,.done,.cancelled]
    }
}

enum Status: String, Codable, CaseIterable {
    case idea = "Idea", planned = "Planned", soon = "Coming soon", active = "Active", hold = "On hold"
    case ready = "Ready for production", production = "In production", done = "Completed", cancelled = "Cancelled"
    case archived = "Archived", pending = "Pending", working = "In progress", confirm = "Awaiting confirmation"
    case running = "Running", paused = "Paused", failed = "Failed"
    var closed: Bool { [.archived,.cancelled,.done,.failed].contains(self) }
}
enum RepeatUnit: String, Codable, CaseIterable { case none, daily, weekly, monthly }
struct RecurrenceRule: Codable, Equatable {
    var unit = RepeatUnit.none
    var interval = 1
    var until: Date?
    var zone = TimeZone.current.identifier
    var series = UUID()
    var anchor: Date?
    var index = 0
    var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: zone) ?? .current
        return cal
    }
    func next(after date: Date) -> Date? {
        guard unit != .none, (1...365).contains(interval), (0..<100000).contains(index) else { return nil }
        let component: Calendar.Component = unit == .daily ? .day : unit == .weekly ? .weekOfYear : .month
        guard let value = calendar.date(byAdding: component, value: interval * (index+1), to: anchor ?? date),
              value > date, value <= until ?? .distantFuture else { return nil }
        return value
    }
}
struct RenderPlan: Codable, Equatable {
    var first = 1, last = 11500, step = 1, completed = 0, workers = 1
    var seconds = 15.0, buffer = 0.0, extra = 0.0
    var percentage = true, parallel = false
    var engine = "", resolution = ""
    func estimate() throws -> Estimate {
        guard (0...1_000_000_000).contains(first), (first...Int.max).contains(last),
              last <= 1_000_000_000, (1...1_000_000_000).contains(step),
              (1...10000).contains(workers), seconds.isFinite, seconds > 0, seconds <= 31_536_000,
              buffer.isFinite, buffer >= 0, extra.isFinite, extra >= 0 else { throw Issue("Check frame range, step, workers and times.") }
        let total = (last - first) / step + 1
        guard (0...total).contains(completed) else { throw Issue("Rendered frames must be between zero and \(total).") }
        let base = Double(total - completed) * seconds / Double(parallel ? workers : 1)
        let duration = (total == completed ? 0 : base + (percentage ? base * buffer / 100 : buffer * 60) + extra)
        guard duration.isFinite, duration <= 3_155_760_000 else { throw Issue("Estimate exceeds 100 years.") }
        return Estimate(total: total, duration: duration)
    }
}
struct Estimate { let total: Int; let duration: Double }
struct Stopwatch: Equatable, Codable {
    var since: Date?
    var bank = 0.0, baseline = 0.0
    func elapsed(_ now: Date) -> Double { bank + max(0, since.map { now.timeIntervalSince($0) } ?? 0) }
    mutating func pause(_ now: Date) { bank = elapsed(now); since = nil }
}
struct Record: Identifiable, Equatable, Codable {
    var id = UUID()
    var kind: Kind
    var title = "", body = "", notes = "", tags = "", category = "", url = ""
    var icon = "", color = 0, priority = 1, order = 1, minutes = 25
    var fps = 24.0, duration = 0.0
    var project: UUID?, parent: UUID?
    var dependencies = Set<UUID>()
    var status: Status = .pending
    var created = Date(), updated = Date()
    var start: Date?, due: Date?, end: Date?, closedAt: Date?, deleted: Date?, deletedBy: UUID?
    var reminder: Date?, followUp = 0
    var pinned = false, favorite = false, required = true
    var rule = RecurrenceRule()
    var render = RenderPlan()
    var watch = Stopwatch()
    init(_ kind: Kind, _ title: String = "", project: UUID? = nil) {
        self.kind = kind; self.title = title; self.project = project
        if kind == .project { status = .active }
    }
    var symbol: String { icon.isEmpty ? kind.symbol : icon }
    var searchable: String {
        [title, body, notes, tags, url, category, kind.rawValue, status.rawValue,
         (due ?? updated).formatted(date:.numeric, time:.omitted), created.formatted(date:.numeric,time:.omitted)].joined(separator:" ")
    }
    var target: Double { kind == .render ? (try? render.estimate().duration) ?? 0 : Double(minutes) * 60 }
    func left(_ now: Date) -> Double { max(0, target - max(0, watch.elapsed(now) - watch.baseline)) }
    var eta: Date? { watch.since.map { $0.addingTimeInterval(max(0,target - watch.bank + watch.baseline)) } }
    func fraction(_ now: Date) -> Double {
        if status == .done { return 1 }
        let base = kind == .render ? Double(render.completed) / Double((try? render.estimate().total) ?? 1) : 0
        return max(0, min(1, 1 - (1 - base) * left(now) / max(target, 0.000001)))
    }
    func overdue(_ now: Date) -> Bool { !status.closed && (due ?? .distantFuture) < now }
    func expiry(years: Int) -> Date? {
        guard let date = deleted ?? closedAt ?? (kind == .version ? created : nil) else { return nil }
        return Calendar(identifier:.gregorian).date(byAdding:.year, value:min(5,max(1,years)),to:date)
    }
    func copy(at date: Date) -> Record {
        var r = self
        r.id = UUID(); r.created = date; r.updated = date; r.deleted = nil; r.deletedBy = nil; r.closedAt = nil
        r.status = kind == .project ? .planned : .pending; r.watch = Stopwatch(); r.rule.series = UUID()
        r.rule.index = 0; r.rule.anchor = nil; r.reminder = nil
        return r
    }
}
struct ActivityEvent: Identifiable, Codable, Equatable {
    var id = UUID()
    var record: UUID
    var project: UUID?
    var date: Date
    var description: String
    var plan: RenderPlan?
}
enum PanelType: String, CaseIterable, Codable {
    case web = "Web browser", search = "Web search", projects = "Projects", detail = "Project details"
    case planner = "Planner", daily = "Daily tasks", stories = "Stories", notes = "Notes"
    case renders = "Render monitor", analytics = "Analytics", completed = "Completed work", pending = "Pending work"
    case milestones = "Milestones", focus = "Focus timer", custom = "Custom dashboard"
}
struct Panel: Codable, Identifiable, Equatable {
    var id = UUID()
    var type: PanelType
    var project: UUID?
    var url = ""
    var transform: [Float] = []
    var scale: Float = 1, angle: Float = 0
    var normalScale: Float?
    var centerOnPlacement: Bool?
    var savedProfile: UUID?
    var locked = false, hidden = false, muted = false
    var browser: Bool { type == .web || type == .search }
}
struct SavedTab: Codable, Equatable, Identifiable {
    let id: UUID
    var url: String
    var title: String
    var label: String { title.isEmpty ? URL(string:url)?.host ?? "Saved tab" : title }
}
struct Workspace: Codable, Equatable {
    var id = UUID()
    var panels = [Panel]()
    var selection: UUID?
    var savedTabs: [SavedTab]?
    var saved: [SavedTab] { savedTabs ?? [] }
    mutating func add(_ panel: Panel, limit: Int = 15) throws {
        guard panels.count < min(limit,15), !panels.contains(where: { $0.id == panel.id }) else { throw Issue("Panel limit reached or duplicate panel.") }
        if let id = panel.savedProfile, !saved.contains(where:{ $0.id == id }) {
            savedTabs = saved + [SavedTab(id:id,url:panel.url,title:"")]
        }
        panels.append(panel)
    }
    mutating func openSaved(_ id:UUID,limit:Int) throws {
        guard let tab = saved.first(where:{ $0.id == id }) else { throw Issue("Saved tab no longer exists.") }
        if let i = panels.firstIndex(where:{ $0.savedProfile == id }) {
            panels[i].hidden = false
            selection = panels[i].id
            return
        }
        var panel = Panel(type:.web)
        panel.savedProfile = id
        panel.url = tab.url
        try add(panel,limit:limit)
        selection = panel.id
    }
    mutating func deleteSaved(_ id:UUID) {
        savedTabs?.removeAll { $0.id == id }
        if panels.contains(where:{ $0.savedProfile == id && $0.id == selection }) { selection = nil }
        panels.removeAll { $0.savedProfile == id }
    }
}
enum Card: String, CaseIterable, Codable {
    case brief = "Daily briefing", projects = "Active projects", soon = "Coming soon", renders = "Render monitor"
    case today = "Today’s tasks", completed = "Completed today", overdue = "Overdue tasks", deadlines = "Deadlines"
    case milestones = "Milestones", stories = "Story progress", week = "Weekly analytics", health = "Project health"
    case activity = "Recent activity", suggestions = "Suggestions", quick = "Quick actions", focus = "Focus sessions"
    case pending = "Pending confirmations", year = "Annual overview"
    static var initial: [Self] { [.quick] + allCases.filter { $0 != .quick } }
}
enum Notice: String, CaseIterable, Codable {
    case morning, task, deadline, render, confirmation, overdue, upcoming, recurring, milestone, focus, evening, weekly, conflict, inactive, retention
}
struct NoticeRule: Codable, Equatable {
    var enabled = false, sound = true, important = false
    var hour = 9, snooze = 30, repeatMinutes = 0
}
struct Preferences: Codable, Equatable {
    // New preferences are optional so existing v1 libraries remain readable.
    var textScale: Int?
    var fontStyle: Int?
    var showLive: Bool?
    var cameraPreference: Int?
    var peopleLayering: Bool?
    var rememberRoom: Bool?
    var usesLayering: Bool { peopleLayering ?? true }
    var theme = 0, years = 5, wpm = 145, workStart = 9, workEnd = 18, panelLimit = 15
    var fps = 24.0, seconds = 15.0, buffer = 0.0
    var cards = Card.initial
    var filter: UUID?
    var notices = [String:NoticeRule]()
    var privateWidgets = true, privateNotices = true, spoken = false, intelligence = false
    var language = "en-US", quality = 1, timeout = 5, recurrence = 1
    var bold = false, reduceMotion = false, spotlight = false
    var startMuted: Bool?
    var mute: Bool {
        get { startMuted ?? false }
        set { startMuted = newValue }
    }
    func rule(_ n: Notice) -> NoticeRule { notices[n.rawValue] ?? NoticeRule(hour: n == .evening ? 18 : 9) }
}
func clockText(_ interval: Double) -> String {
    let s = Int(min(100_000_000_000,max(0,interval.rounded(.up))))
    return String(format:"%02d:%02d:%02d",s/3600,(s/60)%60,s%60)
}
func frames(_ seconds: Double, _ fps: Double) throws -> Int {
    guard seconds > 0, fps > 0, seconds * fps <= 1e12 else { throw Issue("Enter a positive duration and FPS within one trillion frames.") }
    return Int(ceil(seconds * fps))
}
func safeURL(_ text: String) -> URL? {
    guard let url = URL(string:text), url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
          url.user == nil, url.password == nil else { return nil }
    return url
}
