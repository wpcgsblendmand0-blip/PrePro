import SwiftUI
import AppIntents
import WidgetKit
import ActivityKit

struct Entry: TimelineEntry {
    var date = Date()
    var snapshot: Snapshot?
    var project: UUID?
}
struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry() }
    func snapshot(for configuration: WidgetFilter,in context: Context) async -> Entry {
        Entry(snapshot:try? Snapshot.read(),project:configuration.project.flatMap { UUID(uuidString:String($0.suffix(36))) })
    }
    func timeline(for configuration: WidgetFilter,in context: Context) async -> Timeline<Entry> {
        let current = await snapshot(for:configuration,in:context)
        let now = Date()
        let dates = current.snapshot?.records.compactMap(\.eta).filter { $0 > now && $0 < now+1800 } ?? []
        let changes = Set(dates).sorted().prefix(8).map { Entry(date:$0,snapshot:current.snapshot,project:current.project) }
        return Timeline(entries:[current]+changes,policy:.after(now+1800))
    }
}
struct TileView: View {
    @Environment(\.widgetFamily) var family
    var tile: Tile
    var entry: Entry
    var library: Library { Library(items:entry.snapshot?.records ?? []) }
    var rows: [Record] {
        let data = library.scoped(entry.project)
        if tile == .scene { return data.filter { $0.kind == .scene }.sorted { $0.order < $1.order } }
        if tile == .calendar {
            return data.filter { !$0.status.closed && ($0.start ?? $0.due) != nil }
                .sorted { ($0.start ?? $0.due ?? .distantFuture) < ($1.start ?? $1.due ?? .distantFuture) }
        }
        let list = library.rows(for:tile.card,project:entry.project,now:entry.date)
        return tile == .next ? Array(list.filter { $0.kind.taskLike }.prefix(1)) : list
    }
    var body: some View {
        let data = rows
        let small = family == .accessoryRectangular
        let count = small ? 1 : family == .systemLarge ? 5 : family == .systemMedium ? 2 : 1
        VStack(alignment:.leading,spacing:4) {
            Text(tile.rawValue).font(.caption.bold()).foregroundStyle(.secondary)
            if tile == .quick { Label("New task",systemImage:"plus.circle").font(.headline) }
            else if entry.snapshot == nil { Text("Open PrePro to sync").font(.caption) }
            else if entry.snapshot?.hidden == true { Label("Private",systemImage:"lock").font(.caption) }
            else if data.isEmpty { Text("No matching work").font(.caption) }
            else {
                if tile == .week { Text("\(data.count) updated").font(.headline) }
                ForEach(data.prefix(count)) { r in
                    HStack {
                        VStack(alignment:.leading) {
                            Text(r.title).lineLimit(1).font(.subheadline.weight(.medium))
                            if tile == .progress, let value = library.progress(r.id) { ProgressView(value:value).accessibilityLabel("Task completion") }
                            else if let end = r.eta ?? r.due, tile == .render || tile == .focus || tile == .deadline {
                                if end > entry.date { Text(timerInterval:entry.date...end,countsDown:true).monospacedDigit().font(.caption) }
                                else { Text(r.kind.timer ? "Awaiting confirmation" : "Due").font(.caption) }
                            } else if tile == .calendar, let d = r.start ?? r.due { Text(d,style:.date).font(.caption) }
                            else { Text(r.status.rawValue).font(.caption).lineLimit(1) }
                        }
                        Spacer()
                        if r.kind.taskLike && !r.status.closed && !small {
                            Button(intent:UpdateWork(r,.done)) { Image(systemName:"checkmark") }.accessibilityLabel("Complete \(r.title)")
                        } else if r.kind == .focus && [.running,.paused].contains(r.status) && !small {
                            Button(intent:UpdateWork(r,r.status == .running ? .paused : .running)) {
                                Image(systemName:r.status == .running ? "pause" : "play")
                            }.accessibilityLabel(r.status == .running ? "Pause focus" : "Resume focus")
                        }
                    }
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).privacySensitive()
        .containerBackground(.fill.tertiary,for:.widget)
        .widgetURL(URL(string:tile == .quick ? "prepro://capture" : data.first.map { "prepro://item/"+$0.id.uuidString } ?? "prepro://home"))
    }
}
protocol TileWidget: Widget { var type: Tile { get } }
struct DashboardTile: TileWidget { let type = Tile.dashboard }
struct ChecklistTile: TileWidget { let type = Tile.checklist }
struct NextTile: TileWidget { let type = Tile.next }
struct ProjectTile: TileWidget { let type = Tile.project }
struct ProgressTile: TileWidget { let type = Tile.progress }
struct SoonTile: TileWidget { let type = Tile.soon }
struct DeadlineTile: TileWidget { let type = Tile.deadline }
struct CalendarTile: TileWidget { let type = Tile.calendar }
struct StoryTile: TileWidget { let type = Tile.story }
struct SceneTile: TileWidget { let type = Tile.scene }
struct RenderTile: TileWidget { let type = Tile.render }
struct PendingTile: TileWidget { let type = Tile.pending }
struct FocusTile: TileWidget { let type = Tile.focus }
struct QuickTile: TileWidget { let type = Tile.quick }
struct WeekTile: TileWidget { let type = Tile.week }
extension TileWidget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind:"PrePro."+type.rawValue.replacingOccurrences(of:" ",with:""),intent:WidgetFilter.self,provider:Provider()) { entry in
            TileView(tile:type,entry:entry)
        }.configurationDisplayName(Text(type.rawValue)).description("From your local PrePro workspace.")
        .supportedFamilies([.systemSmall,.systemMedium,.systemLarge,.accessoryRectangular])
    }
}
struct SessionWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for:SessionAttributes.self) { context in
            HStack {
                Label(context.attributes.title,systemImage:context.attributes.symbol)
                Spacer()
                if context.isStale { Text("Check session") } else { Text(context.state.end,style:.timer).monospacedDigit() }
            }.padding().widgetURL(URL(string:"prepro://item/"+context.attributes.id.uuidString))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName:context.attributes.symbol) }
                DynamicIslandExpandedRegion(.center) { Text(context.attributes.title) }
                DynamicIslandExpandedRegion(.bottom) { Text(context.isStale ? "Confirm in PrePro" : context.state.status) }
            } compactLeading: { Image(systemName:context.attributes.symbol) } compactTrailing: { Text(context.state.end,style:.timer).frame(width:54).monospacedDigit() } minimal: { Image(systemName:context.attributes.symbol) }
              .widgetURL(URL(string:"prepro://item/"+context.attributes.id.uuidString))
        }
    }
}
@main struct PreProBundle: WidgetBundle {
    @WidgetBundleBuilder var body: some Widget {
        DashboardTile()
        ChecklistTile()
        NextTile()
        ProjectTile()
        ProgressTile()
        MoreTiles().body
    }
}
struct MoreTiles: WidgetBundle {
    @WidgetBundleBuilder var body: some Widget {
        SoonTile()
        DeadlineTile()
        CalendarTile()
        StoryTile()
        SceneTile()
        LastTiles().body
    }
}
struct LastTiles: WidgetBundle {
    @WidgetBundleBuilder var body: some Widget {
        RenderTile()
        PendingTile()
        FocusTile()
        QuickTile()
        WeekTile()
        SessionWidget()
    }
}
