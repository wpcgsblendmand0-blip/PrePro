import SwiftUI
import Charts

struct TimerInfo: View {
    var r: Record
    var body: some View {
        TimelineView(.periodic(from:.now,by:1)) { tick in
            let now = tick.date
            VStack(alignment:.leading,spacing:5) {
                HStack {
                    Text(r.status == .running && r.left(now) <= 0 ? "Awaiting confirmation" : r.status.rawValue)
                    Spacer()
                    Text(clockText(r.left(now)) + " left").monospacedDigit()
                }
                ProgressView(value:r.fraction(now)).accessibilityLabel("Estimated progress")
                Text("Active \(clockText(r.watch.elapsed(now)))" + (r.eta.map { "  ·  ETA \($0.formatted())" } ?? ""))
                if r.kind == .render, let result = try? r.render.estimate() {
                    Text("\(r.render.completed) reported / \(result.total) frames  ·  \(r.render.seconds.formatted()) s/frame")
                }
            }.font(.caption).foregroundStyle(.secondary)
        }
    }
}
struct RecordRow: View {
    @Environment(Store.self) var store
    var r: Record
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                Image(systemName:r.symbol).foregroundStyle(r.color == 0 ? Color.accentColor : Theme.all[r.color].accent)
                Text(r.title).font(.headline).lineLimit(2)
                if r.pinned { Image(systemName:"pin.fill").accessibilityLabel("Pinned") }
                if r.favorite { Image(systemName:"star.fill").accessibilityLabel("Favorite") }
                Spacer()
                if r.priority > 1 { Image(systemName:"exclamationmark.circle").foregroundStyle(.orange).accessibilityLabel("High priority") }
            }
            if r.kind.timer { TimerInfo(r:r) }
            else {
                Text([r.kind.rawValue,r.status.rawValue,r.due?.formatted()].compactMap{$0}.joined(separator:"  ·  "))
                    .font(.caption).foregroundStyle(r.overdue(.now) ? Color.red : .secondary)
            }
            if r.kind == .project {
                if let value = store.db.progress(r.id) { ProgressView(value:value).accessibilityLabel("Required work") }
                else { Text("No required tasks").font(.caption).foregroundStyle(.secondary) }
                ForEach(store.db.active.filter { $0.project == r.id && $0.kind == .render && !$0.status.closed }) { job in
                    Label(job.title,systemImage:"cube").font(.subheadline)
                    TimerInfo(r:job)
                }
            }
        }.padding(.vertical,5).accessibilityElement(children:.combine)
    }
}
struct RecordLink: View {
    @Environment(Store.self) var store
    let r: Record
    var body: some View {
        NavigationLink { Detail(id:r.id) } label: { RecordRow(r:r) }
            .accessibilityIdentifier("item." + r.kind.rawValue)
            .contextMenu {
                if r.deleted == nil && r.kind != .version {
                    Button(r.pinned ? "Unpin" : "Pin",systemImage:"pin") { var copy = r; copy.pinned.toggle(); _ = store.save(copy) }
                    Button(r.favorite ? "Remove favorite" : "Favorite",systemImage:"star") { var copy = r; copy.favorite.toggle(); _ = store.save(copy) }
                    Button("Duplicate",systemImage:"plus.square.on.square") { store.change { try $0.duplicate(r,tasks:false) } }
                    Button("Move to Deleted",systemImage:"trash",role:.destructive) { store.change { $0.trash(r.id) } }
                } else if r.deleted != nil {
                    Button("Restore") { store.change { $0.restore(r.id) } }
                }
            }
            .swipeActions(edge:.leading) {
                if r.kind.taskLike && r.deleted == nil {
                    Button(r.status == .done ? "Reopen" : "Complete") {
                        var copy = r; copy.status = r.status == .done ? .pending : .done; _ = store.save(copy)
                    }.tint(.green)
                }
            }
    }
}

struct EventList: View {
    @Environment(Store.self) var store
    var id: UUID?
    var body: some View {
        let events = store.db.events.reversed().filter { id == nil || $0.record == id || $0.project == id }
        List(events) { e in
            VStack(alignment:.leading) {
                Text(store.db.get(e.record)?.title ?? "Removed item").font(.headline)
                Text(e.description)
                if let plan = e.plan, let estimate = try? plan.estimate() {
                    Text("\(plan.completed)/\(estimate.total) · \(plan.seconds.formatted()) s/frame · \(clockText(estimate.duration))")
                }
                Text(e.date.formatted()).font(.caption).foregroundStyle(.secondary)
            }
        }.overlay { if events.isEmpty { ContentUnavailableView("No activity",systemImage:"clock") } }.navigationTitle("Activity")
    }
}

struct Detail: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    let id: UUID
    @State private var editor: Record?
    @State private var destructive = ""
    @State private var duplicate = false
    var body: some View {
        Group {
            if let r = store.db.get(id) {
                List {
                    Section("Overview") { RecordRow(r:r) }
                    if r.deleted != nil {
                        Button("Restore") { store.change { $0.restore(id) } }
                        Button("Permanently delete",role:.destructive) { destructive = "Delete forever" }
                    } else {
                        if !r.body.isEmpty { Text(r.body).textSelection(.enabled) }
                        if !r.notes.isEmpty { Text(r.notes).foregroundStyle(.secondary).textSelection(.enabled) }
                        if !r.tags.isEmpty { Text(r.tags).font(.caption) }
                        if r.kind == .link { NavigationLink("Open browser") { Browser(address:r.url) } }
                        if r.kind == .project { project(r) }
                        if r.kind.timer { timer(r) }
                        if !r.kind.timer && r.kind != .version && r.kind != .project { actions(r) }
                        if r.kind.writing { versions(r) }
                        if r.kind == .version {
                            Button("Restore text and preserve current version") {
                                if store.change({ db in
                                    guard var latest = db.get(r.parent) else { throw Issue("Missing draft.") }
                                    db.snapshot(latest); latest.body = r.body; latest.notes = r.notes; try db.save(latest,action:"Restored version")
                                }) { dismiss() }
                            }
                        }
                        Section {
                            NavigationLink("Activity and history") { EventList(id:id) }
                            if r.kind != .version {
                                Button(r.kind == .project ? "Project settings" : "Edit") { editor = r }
                                Button("Duplicate") {
                                    if r.kind == .project { duplicate = true }
                                    else { store.change { try $0.duplicate(r,tasks:false) } }
                                }
                            }
                            Button("Move to Deleted",role:.destructive) {
                                if store.change({ $0.trash(id) }) { dismiss() }
                            }
                        }
                    }
                }.navigationTitle(r.title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if r.kind == .project && r.deleted == nil {
                        ToolbarItem { Button("New render",systemImage:"cube") { editor = store.draft(.render,project:id) }.accessibilityIdentifier("render") }
                    }
                    if r.kind != .version && r.deleted == nil {
                        ToolbarItem { Button("Edit",systemImage:"pencil") { editor = r } }
                    }
                }
                .confirmationDialog("Duplicate project",isPresented:$duplicate) {
                    Button("Include tasks") { store.change { try $0.duplicate(r,tasks:true) } }
                    Button("Project only") { store.change { try $0.duplicate(r,tasks:false) } }
                }
                .confirmationDialog(destructive + "?",isPresented:Binding(get:{ !destructive.isEmpty },set:{ if !$0 { destructive = "" } }),titleVisibility:.visible) {
                    let action = destructive
                    Button(action,role:.destructive) {
                        if action == "Delete forever" { if store.change({ $0.purge(id) }) { dismiss() } }
                        else {
                            var copy = r
                            if action == "Restart" {
                                copy.watch = Stopwatch(); copy.start = .now; copy.render.completed = 0; copy.status = .running
                            } else { copy.status = .cancelled }
                            _ = store.save(copy)
                        }
                    }
                } message: { Text(destructive == "Delete forever" ? "All related work will be permanently removed." : "This changes the current session.") }
            } else { ContentUnavailableView("Item unavailable",systemImage:"folder.badge.questionmark") }
        }.sheet(item:$editor) { Editor(r:$0) }
    }
    @ViewBuilder func project(_ r: Record) -> some View {
        let jobs = store.db.active.filter { $0.project == id && $0.kind == .render }
        if !jobs.isEmpty {
            Section("Render history and estimates") {
                ForEach(jobs.sorted(by:{ $0.updated > $1.updated })) { RecordLink(r:$0) }
            }
        }
        Section("Production") {
            ForEach(Kind.allCases.filter { ![.project,.version,.template].contains($0) }) { kind in
                NavigationLink { Records(kind:kind,project:id) } label: {
                    LabeledContent(kind == .render ? "Render manager" : kind.rawValue,
                                   value:String(store.db.active.filter { $0.project == id && $0.kind == kind }.count))
                }
            }
            NavigationLink("Analytics") { Analytics(project:id) }
            Button("Archive") { var copy = r; copy.status = .archived; _ = store.save(copy) }.disabled(r.status == .archived)
        }
    }
    @ViewBuilder func actions(_ r: Record) -> some View {
        Section {
            Button(r.status == .done ? "Reopen" : "Complete") { var copy = r; copy.status = r.status == .done ? .pending : .done; _ = store.save(copy) }
            if r.kind == .task {
                Button("Add subtask") { var item = store.draft(.child,project:r.project); item.parent = id; editor = item }
                ForEach(store.db.active.filter { $0.parent == id }) { RecordLink(r:$0) }
            }
            if !r.status.closed && r.kind.taskLike {
                Button("Not yet") { var copy = r; copy.status = .confirm; _ = store.save(copy) }
                Button("Reschedule") { editor = r }
                Button("Snooze 30 minutes") { var copy = r; copy.reminder = Date()+1800; _ = store.save(copy) }
                if r.rule.unit != .none { Button("Skip occurrence") { var copy = r; copy.status = .cancelled; _ = store.save(copy) } }
            }
        }
    }
    @ViewBuilder func versions(_ r: Record) -> some View {
        Section("Version history") {
            Button("Snapshot") { store.change { $0.snapshot(r) } }
            ForEach(store.db.active.filter { $0.parent == id && $0.kind == .version }.reversed()) { v in
                NavigationLink(v.created.formatted()) { Detail(id:v.id) }
            }
        }
    }
    @ViewBuilder func timer(_ r: Record) -> some View {
        Section(r.kind == .render ? "Estimate only" : "Session") {
            if !r.status.closed {
                if r.status == .running { Button("Pause") { changeStatus(r,.paused) } }
                else if r.status != .confirm { Button(r.status == .pending ? "Start" : "Resume") { changeStatus(r,.running) } }
                if r.kind == .render {
                    Button("Still rendering · update estimate") {
                        var copy = r; copy.status = .running
                        if copy.left(.now) <= 0 { copy.render.extra += max(1800,copy.watch.elapsed(.now)-copy.watch.baseline-copy.target+1800) }
                        editor = copy
                    }
                    Button("Mark failed") { changeStatus(r,.failed) }
                }
                Button("Confirm complete") { changeStatus(r,.done) }
                Button("Stop",role:.destructive) { destructive = "Stop" }
            }
            Button("Restart",role:.destructive) { destructive = "Restart" }
        }
    }
    func changeStatus(_ r: Record,_ status: Status) { var copy = r; copy.status = status; _ = store.save(copy) }
}

enum Scope: String, CaseIterable { case all = "All", active = "Active", soon = "Upcoming", history = "History", deleted = "Deleted" }
struct Records: View {
    @Environment(Store.self) var store
    var kind: Kind?
    var project: UUID?
    var card: Card?
    var title: String?
    @State var scope = Scope.all
    @State private var search = ""
    @State private var category = ""
    @State private var order = "Recent"
    @State private var layout = "List"
    @State private var priority = -1
    @State private var status: Status?
    @State private var date: Date?
    @State private var selected = Set<UUID>()
    @State private var selecting = false
    @State private var bulk = false
    var rows: [Record] {
        let data = card.map { store.db.rows(for:$0,project:project) } ?? store.db.items
        let filtered = data.filter { r in
            guard (kind == nil || r.kind == kind), (project == nil || r.project == project || r.id == project),
                  (search.isEmpty || r.searchable.localizedCaseInsensitiveContains(search)),
                  (category.isEmpty || r.category.localizedCaseInsensitiveContains(category)),
                  (status == nil || r.status == status), (priority < 0 || r.priority == priority),
                  (date == nil || Calendar.current.isDate(r.closedAt ?? r.due ?? r.updated,inSameDayAs:date!)) else { return false }
            if scope == .deleted { return r.deleted != nil && (r.deletedBy == r.id || search != "") }
            if r.deleted != nil { return false }
            switch scope {
            case .active: return !r.status.closed && r.status != .soon && (r.start ?? .distantPast) <= .now
            case .soon: return !r.status.closed && (r.status == .soon || (r.start ?? .distantPast) > .now)
            case .history: return r.status.closed || r.overdue(.now) || r.status == .confirm
            default: return true
            }
        }
        return filtered.sorted { a,b in
            if a.pinned != b.pinned { return a.pinned }
            if layout == "Timeline" { return (a.start ?? a.due ?? .distantFuture) < (b.start ?? b.due ?? .distantFuture) }
            if order == "Scene order" { return a.order < b.order }
            return order == "Recent" ? a.updated > b.updated : order == "Oldest" ? a.created < b.created : a.created > b.created
        }
    }
    var body: some View {
        let results = rows
        List {
            if card == nil {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack {
                        ForEach(Scope.allCases,id:\.self) { s in
                            Button(s.rawValue) { scope = s; selected.removeAll() }.buttonStyle(.bordered)
                                .tint(s == scope ? Color.accentColor : .secondary)
                        }
                    }.padding(4).glassEffect()
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if selecting {
                Button("Select results") { selected = Set(results.map(\.id)) }
                Button("Actions · \(selected.count)") { bulk = true }.disabled(selected.isEmpty)
            }
            if results.isEmpty { ContentUnavailableView("No matching work",systemImage:kind?.symbol ?? "magnifyingglass") }
            if layout == "Board" && !selecting {
                ForEach(Status.allCases,id:\.self) { state in
                    let group = results.filter { $0.status == state }
                    if !group.isEmpty { Section(state.rawValue) { ForEach(group) { RecordLink(r:$0) } } }
                }
            } else {
                ForEach(results) { r in
                    if selecting {
                        Button { if !selected.insert(r.id).inserted { selected.remove(r.id) } } label: {
                            Label(r.title,systemImage:selected.contains(r.id) ? "checkmark.circle.fill" : "circle")
                        }
                    } else {
                        if layout == "Timeline" { Text((r.start ?? r.due ?? r.created).formatted()).font(.caption) }
                        RecordLink(r:r)
                    }
                }
            }
            if scope == .history { NavigationLink("Activity timeline") { EventList(id:project) } }
            DisclosureGroup("Filters") {
                TextField("Category",text:$category)
                OptionalDate("Date",$date)
                Picker("Status",selection:$status) {
                    Text("Any").tag(nil as Status?)
                    ForEach(Status.allCases,id:\.self) { Text($0.rawValue).tag(Optional($0)) }
                }
                Picker("Priority",selection:$priority) {
                    Text("Any").tag(-1)
                    ForEach(0..<4,id:\.self) { Text(["Low","Normal","High","Urgent"][$0]).tag($0) }
                }
            }
        }.navigationTitle(title ?? card?.rawValue ?? (kind == .project ? "Projects" : kind?.rawValue ?? "Search"))
        .searchable(text:$search)
        .toolbar {
            ToolbarItem { Menu("View options",systemImage:"slider.horizontal.3") {
                Picker("Sort",selection:$order) { ForEach(["Recent","Latest","Oldest","Scene order"],id:\.self) { Text($0) } }
                Picker("View",selection:$layout) { ForEach(["List","Board","Timeline"],id:\.self) { Text($0) } }
                Button(selecting ? "Finish selection" : "Select") { selecting.toggle(); selected = [] }
            } }
            if let kind, kind != .version && scope != .deleted {
                ToolbarItem { Button("New \(kind.rawValue)",systemImage:"plus") { store.editing = store.draft(kind,project:project) }.accessibilityIdentifier("newRecord") }
            }
        }
        .confirmationDialog("Apply to \(selected.count) items?",isPresented:$bulk,titleVisibility:.visible) {
            if scope == .deleted { Button("Restore") { perform("Restore") } }
            else {
                if kind == .project { Button("Archive") { perform("Archive") } }
                if kind?.taskLike == true { Button("Complete") { perform("Complete") } }
                Button("Move to Deleted",role:.destructive) { perform("Delete") }
            }
        }
    }
    func perform(_ action: String) {
        if store.change({ db in
            for id in selected {
                guard var r = db.get(id) else { continue }
                switch action {
                case "Delete": db.trash(id)
                case "Restore": db.restore(id)
                default: r.status = action == "Archive" ? .archived : .done; try db.save(r)
                }
            }
        }) { selected = []; selecting = false }
    }
}
