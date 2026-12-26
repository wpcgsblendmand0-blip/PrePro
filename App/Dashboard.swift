import SwiftUI
import Charts

struct Home: View {
    @Environment(Store.self) var store
    @State private var editor: Record?
    var body: some View {
        ScrollView {
            LazyVStack(spacing:14) {
                HStack {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).month().day())).font(.subheadline.weight(.medium))
                    Spacer()
                    ProjectPicker(value:store.binding(\.filter))
                }
                if store.prefs.cards.isEmpty { NavigationLink("Choose dashboard cards") { DashboardSettings() } }
                ForEach(store.prefs.cards,id:\.self) { card in
                    let rows = store.db.rows(for:card,project:store.prefs.filter)
                    VStack(alignment:.leading,spacing:10) {
                        if card == .quick {
                            Text(card.rawValue).font(.headline)
                            HStack {
                                ForEach([Kind.project,.task,.note,.idea]) { k in
                                    Button { editor = store.draft(k,project:store.prefs.filter) } label: {
                                        VStack { Image(systemName:k.symbol); Text(k.rawValue).font(.caption) }.frame(maxWidth:.infinity)
                                    }.buttonStyle(.glass)
                                }
                            }
                        } else {
                            NavigationLink {
                                if card == .activity { EventList(id:store.prefs.filter) }
                                else if card == .week || card == .year { Analytics(project:store.prefs.filter,annual:card == .year) }
                                else { Records(project:store.prefs.filter,card:card) }
                            } label: {
                                VStack(alignment:.leading,spacing:8) {
                                    HStack {
                                        Text(card.rawValue).font(.headline)
                                        Spacer()
                                        Text("\(rows.count)").font(.title3.bold()).foregroundStyle(Color.accentColor)
                                        Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if card == .brief {
                                        Text("\(store.db.conflicts(store.db.scoped(store.prefs.filter)).count) conflicting blocks · \(store.db.rows(for:.overdue,project:store.prefs.filter).count) overdue tasks")
                                    }
                                    if rows.isEmpty { Text("Nothing here yet").font(.subheadline).foregroundStyle(.secondary) }
                                    else if card == .week || card == .year { Trend(rows:rows,annual:card == .year) }
                                    else { ForEach(rows.prefix(2)) { RecordRow(r:$0) } }
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
                        .background(Color(uiColor:.secondarySystemGroupedBackground),in:.rect(cornerRadius:22))
                }
            }.padding(.horizontal).padding(.bottom,16)
        }.background(Color(uiColor:.systemGroupedBackground)).navigationTitle("PrePro")
        .toolbar {
            ToolbarItem { NavigationLink { Records() } label: { Label("Search",systemImage:"magnifyingglass") } }
            ToolbarItem { NavigationLink { AssistantView() } label: { Label("Assistant",systemImage:"mic") } }
            ToolbarItem { NavigationLink { DashboardSettings() } label: { Label("Dashboard",systemImage:"slider.horizontal.3") } }
        }.sheet(item:$editor) { Editor(r:$0) }
    }
}
struct ProjectPicker: View {
    @Environment(Store.self) var store
    @Binding var value: UUID?
    var body: some View {
        Picker("Project",selection:$value) {
            Text("All projects").tag(nil as UUID?)
            ForEach(store.db.active.filter { $0.kind == .project }) { Text($0.title).tag(Optional($0.id)) }
        }
    }
}
struct DashboardSettings: View {
    @Environment(Store.self) var store
    var body: some View {
        List {
            Section("Visible · drag to reorder") {
                ForEach(store.prefs.cards,id:\.self) { card in Text(card.rawValue) }
                    .onMove { from,to in store.change { $0.settings.cards.move(fromOffsets:from,toOffset:to) } }
                    .onDelete { offsets in store.change { $0.settings.cards.remove(atOffsets:offsets) } }
            }
            Section("Hidden") {
                ForEach(Card.allCases.filter { !store.prefs.cards.contains($0) },id:\.self) { card in
                    Button(card.rawValue,systemImage:"plus") { store.change { $0.settings.cards.append(card) } }
                }
            }
            Button("Reset layout") { store.change { $0.settings.cards = Card.allCases } }
        }.environment(\.editMode,.constant(.active)).navigationTitle("Dashboard")
    }
}
struct Trend: View {
    var rows: [Record]
    var annual: Bool
    var body: some View {
        Chart(rows) { r in
            BarMark(x:.value("Updated",r.updated,unit:annual ? .month : .day),y:.value("Records",1))
        }.frame(height:120).accessibilityLabel("\(rows.count) records updated this \(annual ? "year" : "week")")
    }
}
struct Analytics: View {
    @Environment(Store.self) var store
    var project: UUID?
    var annual = false
    var body: some View {
        let rows = store.db.rows(for:annual ? .year : .week,project:project)
        List {
            Section("Updates") { Trend(rows:rows,annual:annual) }
            Section("Time distribution · active intervals") {
                ForEach([Kind.render,.focus]) { k in
                    let seconds = rows.filter { $0.kind == k }.reduce(0.0){ $0+$1.watch.elapsed(.now) }
                    LabeledContent(k.rawValue,value:clockText(seconds))
                }
            }
            Section("Required tasks") {
                ForEach(store.db.scoped(project).filter { $0.kind == .project }) { r in
                    if let p = store.db.progress(r.id) {
                        HStack {
                            ZStack {
                                Circle().stroke(.secondary.opacity(0.2),lineWidth:5)
                                Circle().trim(from:0,to:p).stroke(Color.accentColor,lineWidth:5).rotationEffect(.degrees(-90))
                            }.frame(width:38,height:38)
                            LabeledContent(r.title,value:p.formatted(.percent.precision(.fractionLength(0))))
                        }
                    } else { Text(r.title + " · No required tasks") }
                }
            }
            ForEach(rows) { RecordLink(r:$0) }
        }.navigationTitle(annual ? "Annual overview" : "This week")
    }
}
struct Planner: View {
    @Environment(Store.self) var store
    @State private var date = Date()
    @State private var span = 0
    @State private var editor: Record?
    let spans = ["Day","Week","Month","Year","Agenda"]
    var body: some View {
        let slots = store.db.active.filter { r in
            guard let d = r.start ?? r.due ?? r.reminder, !r.status.closed else { return false }
            return span == 4 || Calendar.current.isDate(d,equalTo:date,toGranularity:[Calendar.Component.day,.weekOfYear,.month,.year][span])
        }.sorted { ($0.start ?? $0.due ?? .distantFuture) < ($1.start ?? $1.due ?? .distantFuture) }
        List {
            Picker("Period",selection:$span) { ForEach(spans.indices,id:\.self) { i in Text(spans[i]).tag(i) } }.pickerStyle(.segmented)
            if span != 4 { DatePicker("Show",selection:$date,displayedComponents:.date) }
            let workload = slots.filter { $0.kind.taskLike || $0.kind == .block }.reduce(0) { $0 + $1.minutes }
            LabeledContent("Scheduled effort",value:"\(workload) min")
            if span == 0 && workload > (store.prefs.workEnd-store.prefs.workStart)*60 { Text("Work exceeds configured hours").foregroundStyle(.orange) }
            let conflicts = store.db.conflicts(slots)
            if !conflicts.isEmpty { Section("Overlapping blocks") { ForEach(conflicts) { RecordLink(r:$0) } } }
            Section {
                NavigationLink("Overdue recovery") { Records(card:.overdue) }
                NavigationLink("Pending confirmations") { Records(card:.pending) }
                NavigationLink("All tasks") { Records(kind:.task) }
                NavigationLink("Focus sessions") { Records(kind:.focus) }
                ForEach(store.db.rows(for:.focus,project:nil)) { RecordLink(r:$0) }
            }
            Section("Agenda") {
                if slots.isEmpty { Text("No scheduled work").foregroundStyle(.secondary) }
                ForEach(slots) { r in
                    Text((r.start ?? r.due ?? r.reminder ?? date).formatted()).font(.caption)
                    RecordLink(r:r)
                }
            }
        }.navigationTitle("Planner")
        .toolbar { ToolbarItem { Menu("Add",systemImage:"plus") {
            ForEach([Kind.task,.block,.milestone,.focus]) { kind in
                Button(kind.rawValue,systemImage:kind.symbol) {
                    var r = store.draft(kind)
                    if kind == .block { r.start = date; r.end = date+3600 }
                    else if kind != .focus { r.due = date }
                    editor = r
                }
            }
        } } }.sheet(item:$editor) { Editor(r:$0) }
    }
}
struct Studio: View {
    var body: some View {
        List {
            Section("Writing and production") {
                ForEach([Kind.story,.script,.scene,.character,.location,.shot,.voice,.note,.idea,.link,.task,.version,.template]) { kind in
                    NavigationLink { Records(kind:kind) } label: {
                        Label(kind == .task ? "Production checklist" : kind.rawValue,systemImage:kind.symbol)
                    }
                }
            }
            Section("Tools") {
                NavigationLink("Frame calculator and production estimator") { Calculator() }
                NavigationLink("Render manager") { Records(kind:.render) }
                NavigationLink("Browser") { Browser(address:"") }
                NavigationLink("Assistant") { AssistantView() }
            }
        }.navigationTitle("Studio")
    }
}
struct Calculator: View {
    @Environment(Store.self) var store
    @State var seconds = 60.0
    @State var fps = 24.0
    @State var rate = 15.0
    var body: some View {
        Form {
            NumberField("Seconds",$seconds)
            NumberField("Frames per second",$fps)
            NumberField("Render seconds per frame",$rate)
            if let count = try? frames(seconds,fps), rate > 0, Double(count)*rate < 1e11 {
                LabeledContent("Frames · rounded up",value:count.formatted())
                LabeledContent("Single worker",value:clockText(Double(count)*rate))
            } else { Text("Check positive duration and rates.").foregroundStyle(.red) }
        }.navigationTitle("Production estimate").onAppear { fps = store.prefs.fps; rate = store.prefs.seconds }
    }
}
