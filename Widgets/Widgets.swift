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
        let compact = family == .accessoryRectangular
        let limit = compact ? 1 : family == .systemLarge ? 4 : family == .systemMedium ? 2 : 1
        let first = data.first
        let hidden = entry.snapshot?.hidden == true
        let target = tile == .quick ? "prepro://capture" : first.map { "prepro://item/"+$0.id.uuidString } ?? "prepro://home"
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    if let r = first,let fraction = ratio(r) {
                        Gauge(value:fraction) { Image(systemName:tile.symbol) }.gaugeStyle(.accessoryCircularCapacity)
                    } else {
                        Image(systemName:hidden && tile != .quick ? "lock.fill" : tile.symbol).font(.title2)
                    }
                }.widgetAccentable().accessibilityLabel(tile.rawValue)
            } else if family == .accessoryInline {
                Label(hidden || first == nil ? tile.rawValue : first!.title,systemImage:tile.symbol)
            } else if compact {
                VStack(alignment:.leading,spacing:1) {
                    Label(tile.rawValue,systemImage:tile.symbol).font(.caption.bold()).widgetAccentable()
                    Text(hidden ? "Private" : first?.title ?? (tile == .quick ? "New task" : "Open PrePro")).font(.headline).lineLimit(1)
                    if let r = first,!hidden { timing(r) }
                }.frame(maxWidth:.infinity,alignment:.leading)
            } else {
                VStack(alignment:.leading,spacing:7) {
                    HStack {
                        Image(systemName:tile.symbol).foregroundStyle(.white).font(.headline)
                            .frame(width:32,height:32).background(tile.tint.gradient,in:Circle()).widgetAccentable()
                        Text(tile.rawValue).font(.subheadline.bold()).lineLimit(2).minimumScaleFactor(0.78)
                        Spacer(minLength:0)
                    }
                    if tile == .quick {
                        Spacer()
                        Label("New task",systemImage:"plus").font(.title3.bold())
                    } else if entry.snapshot == nil { Text("Open PrePro to sync").font(.subheadline) }
                    else if hidden { Label("Private",systemImage:"lock.fill").font(.subheadline) }
                    else if data.isEmpty { Text("Nothing scheduled").font(.subheadline).foregroundStyle(.secondary) }
                    else {
                        if (tile == .week || tile == .dashboard) && family != .systemSmall {
                            Text("\(data.count) "+(tile == .week ? "updates" : "to review")).font(.title2.bold())
                        }
                        ForEach(data.prefix(limit)) { r in
                            HStack(spacing:6) {
                                VStack(alignment:.leading,spacing:5) {
                                    Text(r.title).lineLimit(1).font(.headline)
                                    if let p = ratio(r) { ProgressView(value:p).tint(tile.tint).accessibilityLabel("Progress") }
                                    timing(r)
                                }
                                Spacer(minLength:0)
                                if r.kind.taskLike && !r.status.closed {
                                    Button(intent:UpdateWork(r,.done)) { Image(systemName:"checkmark") }.tint(tile.tint).accessibilityLabel("Complete \(r.title)")
                                } else if r.kind == .focus && [.running,.paused].contains(r.status) {
                                    Button(intent:UpdateWork(r,r.status == .running ? .paused : .running)) {
                                        Image(systemName:r.status == .running ? "pause.fill" : "play.fill")
                                    }.tint(tile.tint).accessibilityLabel(r.status == .running ? "Pause focus" : "Resume focus")
                                }
                            }
                        }
                    }
                    Spacer(minLength:0)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }.privacySensitive().widgetURL(URL(string:target))
        .containerBackground(for:.widget) {
            ZStack(alignment:.bottomTrailing) {
                LinearGradient(colors:[tile.tint.opacity(0.31),tile.tint.opacity(0.05)],startPoint:.topLeading,endPoint:.bottomTrailing)
                Image(systemName:tile.symbol).font(.system(size:80,weight:.bold)).foregroundStyle(tile.tint.opacity(0.09)).offset(x:15,y:12)
            }
        }
    }
    func ratio(_ r:Record) -> Double? {
        if r.kind == .project { return library.progress(r.id) }
        if r.kind.timer { return r.fraction(entry.date) }
        return nil
    }
    @ViewBuilder func timing(_ r:Record) -> some View {
        if let end = r.eta ?? r.due, tile == .render || tile == .focus || tile == .deadline {
            if end > entry.date { Text(timerInterval:entry.date...end,countsDown:true).font(.caption).monospacedDigit() }
            else { Text(r.kind.timer ? "Check session" : "Due").font(.caption) }
        } else if let d = r.start ?? r.due,tile == .calendar || tile == .soon || tile == .next {
            Text(d,style:.date).font(.caption)
        } else { Text(r.status.rawValue).font(.caption).lineLimit(1) }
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
        .supportedFamilies([.systemSmall,.systemMedium,.systemLarge,.accessoryRectangular,.accessoryCircular,.accessoryInline])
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
