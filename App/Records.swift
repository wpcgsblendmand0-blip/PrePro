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
            }.font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
struct RecordRow: View {
    @Environment(Store.self) var store
    var r: Record
    var showJobs = true
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Mark(name:r.symbol,color:r.color == 0 ? r.kind.hue : Theme.all[r.color].accent)
                Text(r.title).font(.title3.bold()).lineLimit(2)
                if r.pinned { Image(systemName:"pin.fill").accessibilityLabel("Pinned") }
                if r.favorite { Image(systemName:"star.fill").accessibilityLabel("Favorite") }
                Spacer()
                if r.priority > 1 { Image(systemName:"exclamationmark.circle").foregroundStyle(.orange).accessibilityLabel("High priority") }
            }
            if r.kind.timer { TimerInfo(r:r) }
            else {
                Text([r.kind.rawValue,r.status.rawValue,r.due?.formatted()].compactMap{$0}.joined(separator:"  ·  "))
                    .font(.subheadline).foregroundStyle(r.overdue(.now) ? Color.red : .secondary)
            }
            if r.kind == .project {
                if let value = store.db.progress(r.id) { WorkMeter(project:r.id,value:value) }
                else { Text("No required tasks").font(.subheadline).foregroundStyle(.secondary) }
                ForEach(store.db.active.filter { showJobs && $0.project == r.id && $0.kind == .render && !$0.status.closed }) { job in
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
        NavigationLink { Detail(id:r.id) } label: { RecordRow(r:r).allowsHitTesting(false).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle()) }
            .accessibilityIdentifier("item." + r.kind.rawValue)
            .glassRow(r.kind.hue)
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
                Text(e.date.formatted()).font(.subheadline).foregroundStyle(.secondary)
            }
        }.litPage().overlay { if events.isEmpty { ContentUnavailableView("No activity",systemImage:"clock") } }.navigationTitle("Activity")
    }
}

struct Detail: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    let id: UUID
    @State private var editor: Record?
    @State private var destructive = ""
    @State private var duplicate = false
    @State private var selectedJob: UUID?
    @State private var report: Record?
    var body: some View {
        Group {
            if let r = store.db.get(id) {
                List {
                    Section("Overview") { RecordRow(r:r,showJobs:false).glassRow(r.kind.hue) }
                    if r.deleted != nil {
                        Button("Restore") { store.change { $0.restore(id) } }
                        Button("Permanently delete",role:.destructive) { destructive = "Delete forever" }
                    } else {
                        if !r.body.isEmpty { Text(r.body).textSelection(.enabled) }
                        if !r.notes.isEmpty { Text(r.notes).foregroundStyle(.secondary).textSelection(.enabled) }
                        if !r.tags.isEmpty { Text(r.tags).font(.subheadline) }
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
                        }.glassRow()
                    }
                }.litPage().navigationTitle(r.title).navigationBarTitleDisplayMode(.inline)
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
        }.navigationDestination(item:$selectedJob) { jobID in Detail(id:jobID) }
        .sheet(item:$editor) { Editor(r:$0) }
        .sheet(item:$report) { FrameReport(job:$0) }
    }
    @ViewBuilder func project(_ r: Record) -> some View {
        let jobs = store.db.active.filter { $0.project == id && $0.kind == .render }
        if !jobs.isEmpty {
            Section("Render history and estimates") {
                ForEach(jobs.sorted(by:{ $0.updated > $1.updated })) { job in
                    Button {
                        selectedJob = job.id
                    } label: {
                        VStack(alignment:.leading,spacing:10) {
                            HStack {
                                Mark(name:"cube.fill",color:.purple)
                                Text(job.title).font(.title3.bold()).lineLimit(2)
                                Spacer()
                                Image(systemName:"chevron.forward").foregroundStyle(.secondary)
                            }
                            TimerInfo(r:job).allowsHitTesting(false)
                        }.padding(17).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                            .crystal(.purple,press:true)
                    }.buttonStyle(.plain).accessibilityIdentifier("item.Render")
                    .listRowInsets(EdgeInsets(top:5,leading:0,bottom:5,trailing:0)).listRowBackground(Color.clear)
                }
            }.glassRow()
        }
        Section("Production") {
            ForEach(Kind.allCases.filter { ![.project,.version,.template].contains($0) }) { kind in
                NavigationLink { Records(kind:kind,project:id) } label: {
                    LabeledContent(kind == .render ? "Render manager" : kind.collection,
                                   value:String(store.db.active.filter { $0.project == id && $0.kind == kind }.count))
                }.glassRow(kind.hue)
            }
            NavigationLink("Analytics") { Analytics(project:id) }
            Button("Archive") { var copy = r; copy.status = .archived; _ = store.save(copy) }.disabled(r.status == .archived)
        }.glassRow()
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
        }.glassRow()
    }
    @ViewBuilder func versions(_ r: Record) -> some View {
        Section("Version history") {
            Button("Snapshot") { store.change { $0.snapshot(r) } }
            ForEach(store.db.active.filter { $0.parent == id && $0.kind == .version }.reversed()) { v in
                NavigationLink(v.created.formatted()) { Detail(id:v.id) }
            }
        }.glassRow()
    }
    @ViewBuilder func timer(_ r: Record) -> some View {
        Section(r.kind == .render ? "Estimate only" : "Session") {
            if !r.status.closed {
                if r.status == .running { Button("Pause") { changeStatus(r,.paused) } }
                else if r.status != .confirm { Button(r.status == .pending ? "Start" : "Resume") { changeStatus(r,.running) } }
                if r.kind == .render {
                    Button("Report rendered frames",systemImage:"chart.bar.fill") { report = r }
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
        }.glassRow().buttonStyle(.borderless)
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
    var hub = false
    @State var scope = Scope.all
    @State private var showStudio = false
    @State private var filters = false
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
        ScrollView {
            LazyVStack(alignment:.leading,spacing:16) {
                if card == nil {
                    GlassChoices(names:Scope.allCases.map(\.rawValue),index:Binding(
                        get:{ Scope.allCases.firstIndex(of:scope) ?? 0 },
                        set:{ scope = Scope.allCases[$0]; selected.removeAll() }))
                }
                if selecting {
                    HStack {
                        Button("Select all") { selected = Set(results.map(\.id)) }
                        Spacer()
                        Button("Actions · \(selected.count)") { bulk = true }.disabled(selected.isEmpty)
                    }.buttonStyle(.glass)
                }
                if hub && scope != .deleted {
                    Portal("Creative tools","movieclapper.fill",.indigo,"Stories, scripts, shots and more") { Studio() }
                }
                if hub { GroupTitle(scope == .all ? "Projects" : scope.rawValue) }
                if results.isEmpty {
                    VStack(spacing:14) {
                        Image(systemName:kind?.symbol ?? "magnifyingglass").font(.largeTitle).foregroundStyle(.tint)
                        Text(hub && scope == .all && search.isEmpty ? "Your first project" : "No matching work").font(.title3.bold())
                        if hub && scope == .all && search.isEmpty {
                            Text("Plan a shoot, a story or a render.").foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Button("Create project",systemImage:"plus") { create(.project) }.buttonStyle(.glassProminent)
                        } else if card == nil {
                            Button("Clear filters") { clear(); scope = .all; search = "" }.buttonStyle(.glass)
                        }
                    }.padding(24).frame(maxWidth:.infinity).crystal()
                }
                if layout == "Board" && !selecting {
                    ForEach(Status.allCases,id:\.self) { state in
                        let group = results.filter { $0.status == state }
                        if !group.isEmpty {
                            GroupTitle(state.rawValue)
                            ForEach(group) { item($0) }
                        }
                    }
                } else {
                    ForEach(results) { r in
                        if selecting {
                            Button { if !selected.insert(r.id).inserted { selected.remove(r.id) } } label: {
                                Label(r.title,systemImage:selected.contains(r.id) ? "checkmark.circle.fill" : "circle")
                                    .frame(maxWidth:.infinity,alignment:.leading).padding(10)
                            }.buttonStyle(.glass)
                        } else {
                            if layout == "Timeline" { Text((r.start ?? r.due ?? r.created).formatted()).font(.subheadline.bold()) }
                            item(r)
                        }
                    }
                }
                if scope == .history { Portal("Activity timeline","clock.arrow.circlepath",.blue) { EventList(id:project) } }
            }.padding(.horizontal,18).padding(.vertical,8)
        }.background(CanvasLight()).navigationTitle(title ?? card?.rawValue ?? kind?.collection ?? "Search")
        .searchable(text:$search,prompt:"Search titles, notes or tags")
        .navigationDestination(isPresented:$showStudio) { Studio() }
        .toolbar {
            ToolbarItem { Button("Filters",systemImage:"slider.horizontal.3") { filters = true } }
            if hub {
                ToolbarItem {
                    Menu {
                        Button("Project",systemImage:"folder.badge.plus") { create(.project) }.accessibilityIdentifier("createProject")
                        Button("Studio",systemImage:"movieclapper") { showStudio = true }.accessibilityIdentifier("openStudio")
                    } label: { Label("Create",systemImage:"plus") }.accessibilityIdentifier("newRecord")
                }
            } else if let kind,kind != .version && scope != .deleted {
                ToolbarItem { Button("New \(kind.rawValue)",systemImage:"plus") { create(kind) }.accessibilityIdentifier("newRecord") }
            }
        }
        .sheet(isPresented:$filters) {
            NavigationStack {
                Form {
                    Section("Display") {
                        Picker("Sort",selection:$order) { ForEach(["Recent","Latest","Oldest","Scene order"],id:\.self) { Text($0) } }
                        Picker("View",selection:$layout) { ForEach(["List","Board","Timeline"],id:\.self) { Text($0) } }
                        Button(selecting ? "Finish selection" : "Select records") { selecting.toggle(); selected = []; filters = false }
                    }.glassRow()
                    Section("Filter") {
                        TextField("Category",text:$category)
                        OptionalDate("Date",$date)
                        Picker("Status",selection:$status) {
                            Text("Any").tag(nil as Status?)
                            ForEach(kind?.states ?? Status.allCases,id:\.self) { Text($0.rawValue).tag(Optional($0)) }
                        }
                        Picker("Priority",selection:$priority) {
                            Text("Any").tag(-1)
                            ForEach(0..<4,id:\.self) { Text(["Low","Normal","High","Urgent"][$0]).tag($0) }
                        }
                    }.glassRow()
                    Button("Reset filters") { clear() }
                }.litPage().navigationTitle("Filters").toolbar { ToolbarItem { Button("Done") { filters = false } } }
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
    func create(_ k:Kind) {
        clear(); search = ""; scope = .all; selecting = false
        store.editing = store.draft(k,project:project)
    }
    func clear() { priority = -1; category = ""; status = nil; date = nil; selected.removeAll() }
    func item(_ record:Record) -> some View {
        RecordLink(r:record).buttonStyle(.plain).padding(.horizontal,18).padding(.vertical,12)
            .frame(maxWidth:.infinity,alignment:.leading).crystal(record.kind.hue,press:true)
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

private struct FrameReport: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    var job: Record
    @State private var count = ""
    @State private var message = ""
    @FocusState private var editing: Bool
    var body: some View {
        let total = (try? job.render.estimate().total) ?? 0
        NavigationStack {
            PanelPage(title:"Render progress") {
                VStack(alignment:.leading,spacing:12) {
                    Text(job.title).font(.title2.bold())
                    Text("Last reported · \(job.render.completed) of \(total)")
                    TextField("Total frames rendered",text:$count).focused($editing)
                        .font(.title2.monospacedDigit()).keyboardType(.numberPad)
                        .padding().crystal(radius:16)
                    if let n = Int(count), (0...total).contains(n) {
                        ProgressView(value:Double(n)/Double(max(1,total))).tint(.purple)
                        Text("\(total-n) frames left").font(.headline)
                        if let remaining = remaining(n) { Text(clockText(remaining)+" estimated remaining").monospacedDigit() }
                    }
                    Text("Use the count from your renderer. Reporting all frames still requires confirmation.").font(.subheadline)
                    if !message.isEmpty { Text(message).foregroundStyle(.red) }
                }.padding(20).crystal(.purple)
            }.navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("Save") {
                        guard let n = Int(count) else { message = "Enter a whole number."; return }
                        if store.change({ try $0.reportFrames(n,for:job.id) }) { dismiss() }
                        else { message = store.error ?? "Check your progress."; store.error = nil }
                    }.disabled(count.isEmpty)
                }
            }
            .onAppear { editing = true }
        }
    }
    func remaining(_ n:Int) -> Double? {
        var plan = job.render
        plan.completed = n
        return try? plan.estimate().duration
    }
}
