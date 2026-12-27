import Foundation
import SwiftUI
import AppIntents
import ActivityKit
import WidgetKit

struct Snapshot: Codable {
    var records: [Record]
    var hidden: Bool
    var date = Date()
    static var location: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey:"PreProGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group)?.appendingPathComponent("summary.json")
    }
    static func read() throws -> Self {
        guard let url = location else { throw Issue("App Group unavailable") }
        return try JSONDecoder().decode(Self.self,from:Data(contentsOf:url))
    }
    static func prepare(_ library: Library, hidden: Bool) -> Snapshot {
        let records: [Record] = hidden ? [] : library.active.filter { r in
            [.project,.task,.child,.focus,.render,.scene,.story,.script,.milestone,.block].contains(r.kind)
        }.map { r in
            var copy = r
            copy.body = ""; copy.notes = ""; copy.url = ""; copy.tags = ""; copy.category = ""
            copy.title = String(copy.title.prefix(96)); copy.dependencies = []
            return copy
        }
        return Snapshot(records:records,hidden:hidden)
    }
    static func write(_ library: Library, hidden: Bool) throws {
        guard let url = location else { throw Issue("Enable App Groups in both targets.") }
        let data = try JSONEncoder().encode(prepare(library,hidden:hidden))
        try data.write(to:url,options:[.atomic,.completeFileProtection])
    }
}
struct SessionAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable { var end: Date; var status: String }
    var id: UUID
    var title: String
    var symbol: String
}
struct ProjectOptions: DynamicOptionsProvider {
    func results() async throws -> [String] {
        let records = (try? Snapshot.read().records) ?? []
        return records.filter { $0.kind == .project }.map { $0.title + " · " + $0.id.uuidString }
    }
}
struct WidgetFilter: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose project"
    @Parameter(title:"Project",optionsProvider:ProjectOptions()) var project: String?
}
struct UpdateWork: LiveActivityIntent {
    static var title: LocalizedStringResource = "Update PrePro work"
    static var isDiscoverable = false
    @Parameter(title:"Item") var record: String
    @Parameter(title:"Transition") var transition: String
    @Parameter(title:"Revision") var revision: Double
    init() {}
    init(_ r: Record,_ next: Status) {
        record = r.id.uuidString; transition = next.rawValue; revision = r.updated.timeIntervalSince1970
    }
    @MainActor func perform() async throws -> some IntentResult {
        #if !PREPRO_WIDGET
        let store = Store.shared
        if !store.loaded { store.load() }
        guard !store.locked, !store.prefs.privateWidgets, let id = UUID(uuidString:record),
              var r = store.db.get(id), r.deleted == nil,
              abs(r.updated.timeIntervalSince1970-revision) < 0.0001, !r.status.closed else { return .result() }
        if r.kind.taskLike && transition == Status.done.rawValue { r.status = .done }
        else if r.kind == .focus && r.status == .running && transition == Status.paused.rawValue { r.status = .paused }
        else if r.kind == .focus && r.status == .paused && transition == Status.running.rawValue { r.status = .running }
        else { return .result() }
        guard store.save(r) else { throw Issue(store.error ?? "Check PrePro.") }
        #endif
        return .result()
    }
}
enum Tile: String, CaseIterable {
    case dashboard = "Today Dashboard", checklist = "Daily Checklist", next = "Next Task"
    case project = "Active Project", progress = "Project Progress", soon = "Coming Soon"
    case deadline = "Deadline Countdown", calendar = "Production Calendar", story = "Story Progress"
    case scene = "Scene Tracker", render = "Render Countdown", pending = "Pending Confirmations"
    case focus = "Focus Session", quick = "Quick Capture", week = "Weekly Overview"
    var card: Card {
        switch self {
        case .dashboard: return .brief
        case .checklist: return .today
        case .next,.deadline,.calendar: return .deadlines
        case .progress,.project: return .projects
        case .soon: return .soon
        case .story: return .stories
        case .render: return .renders
        case .pending: return .pending
        case .focus: return .focus
        default: return .week
        }
    }
}

extension Tile {
    var tint: Color {
        switch self {
        case .dashboard: return .blue
        case .checklist: return .teal
        case .next: return .indigo
        case .project: return Color(red:0.16,green:0.48,blue:0.87)
        case .progress: return .mint
        case .soon: return .orange
        case .deadline: return .red
        case .calendar: return .pink
        case .story: return .purple
        case .scene: return Color(red:0.32,green:0.36,blue:0.85)
        case .render: return Color(red:0.55,green:0.28,blue:0.84)
        case .pending: return Color(red:0.91,green:0.44,blue:0.17)
        case .focus: return .green
        case .quick: return .cyan
        case .week: return Color(red:0.15,green:0.52,blue:0.63)
        }
    }
    var symbol: String {
        switch self {
        case .dashboard: return "sun.max.fill"
        case .checklist: return "checklist"
        case .next: return "arrow.right.circle.fill"
        case .project: return "folder.fill"
        case .progress: return "chart.pie.fill"
        case .soon: return "calendar.badge.clock"
        case .deadline: return "hourglass"
        case .calendar: return "calendar"
        case .story: return "book.fill"
        case .scene: return "movieclapper.fill"
        case .render: return "cube.fill"
        case .pending: return "checkmark.seal.fill"
        case .focus: return "timer"
        case .quick: return "plus.circle.fill"
        case .week: return "chart.bar.fill"
        }
    }
}
