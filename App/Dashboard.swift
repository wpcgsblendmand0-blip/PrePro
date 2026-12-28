import SwiftUI
import Charts

struct WorkMeter: View {
    @Environment(Store.self) var store
    var project: UUID
    var value: Double
    var body: some View {
        let tasks = store.db.scoped(project).filter { $0.kind.taskLike && $0.required && $0.status != .cancelled }
        let done = tasks.filter { $0.status == .done }.count
        let started = tasks.filter { $0.status == .working }.count
        let late = tasks.filter { $0.status != .working && $0.overdue(.now) }.count
        let counts = [done,started,late,max(0,tasks.count-done-started-late)]
        VStack(spacing:8) {
            HStack {
                Text("\(done) of \(tasks.count) tasks").foregroundStyle(.secondary)
                Spacer()
                Text(value.formatted(.percent.precision(.fractionLength(0)))).bold()
            }.font(.subheadline)
            GeometryReader { geo in
                HStack(spacing:0) {
                    ForEach(0..<4,id:\.self) { i in
                        let colors: [Color] = [.teal,.indigo,.orange,.secondary.opacity(0.22)]
                        Rectangle().fill(colors[i].gradient)
                            .frame(width:geo.size.width*CGFloat(counts[i])/CGFloat(max(1,tasks.count)))
                    }
                }.clipShape(Capsule())
            }.frame(height:11)
            if started+late > 0 {
                HStack {
                    if started > 0 { Label("\(started) started",systemImage:"circle.fill").foregroundStyle(.indigo) }
                    if late > 0 { Label("\(late) overdue",systemImage:"circle.fill").foregroundStyle(.orange) }
                    Spacer()
                }.font(.subheadline)
            }
        }.accessibilityElement(children:.combine)
    }
}
struct Home: View {
    @Environment(Store.self) var store
    @Environment(\.studioInk) var ink
    @Environment(\.dynamicTypeSize) var size
    @State private var assistant = false
    var body: some View {
        let filter = store.prefs.filter
        PanelPage(title:"Home") {
            HStack {
                Text(Date.now.formatted(.dateTime.weekday(.wide).month().day())).font(.headline).foregroundStyle(.secondary)
                Spacer()
                if store.db.active.contains(where:{ $0.kind == .project }) { ProjectPicker(value:store.binding(\.filter)) }
            }.padding(.horizontal,4)
            if store.db.active.isEmpty {
                VStack(alignment:.leading,spacing:18) {
                    HStack {
                        Image("Preview0").resizable().frame(width:64,height:64).clipShape(.rect(cornerRadius:17))
                        Spacer()
                        Text("PrePro").font(.headline).foregroundStyle(.secondary)
                    }
                    Text("Plan your next\nproduction.").font(.largeTitle.bold()).fixedSize(horizontal:false,vertical:true)
                    Button("New project",systemImage:"folder.badge.plus") { store.editing = store.draft(.project) }
                        .buttonStyle(.glassProminent).controlSize(.large)
                }.padding(23).frame(maxWidth:.infinity,alignment:.leading).crystal(ink)
            }
            if store.prefs.cards.isEmpty { Portal("Choose dashboard cards","slider.horizontal.3",ink) { DashboardSettings() } }
            ForEach(store.prefs.cards,id:\.self) { card in
                if card == .quick {
                    GroupTitle("Quick actions")
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:size.isAccessibilitySize ? 1 : 2),spacing:12) {
                        ForEach([Kind.project,.task,.note,.idea]) { k in
                            Button { store.editing = store.draft(k,project:filter) } label: {
                                HStack(spacing:10) {
                                    Mark(name:k.symbol,color:k.hue)
                                    Text(k.rawValue).font(.headline).minimumScaleFactor(0.84)
                                    Spacer(minLength:0)
                                }.padding(13).crystal(k.hue,press:true,radius:22)
                            }.buttonStyle(.plain).accessibilityLabel("New "+k.rawValue)
                        }
                    }
                } else {
                    let rows = store.db.rows(for:card,project:filter)
                    if !rows.isEmpty { DashboardCard(card:card,project:filter,rows:rows) }
                }
            }
        }
        .toolbar {
            ToolbarItem { NavigationLink { Records() } label: { Label("Search",systemImage:"magnifyingglass") } }
            ToolbarItem { Button("Speak to PrePro",systemImage:"waveform") { assistant = true } }
            ToolbarItem { NavigationLink { DashboardSettings() } label: { Label("Dashboard",systemImage:"slider.horizontal.3") } }
        }
        .navigationDestination(isPresented:$assistant) { AssistantView(listenOnOpen:true) }
        .onChange(of:store.voiceRequest,initial:true) { _,v in if v != nil { assistant = true } }
    }
}
private struct DashboardCard: View {
    let card: Card
    let project: UUID?
    let rows: [Record]
    @Environment(Store.self) var store
    @Environment(\.studioInk) var ink
    var shade: Color {
        switch card {
        case .completed,.health,.week: return .teal
        case .overdue,.pending: return .red
        case .renders,.stories: return .purple
        case .soon,.deadlines,.milestones: return .orange
        default: return ink
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            NavigationLink {
                if card == .activity { EventList(id:project) }
                else if card == .week || card == .year { Analytics(project:project,annual:card == .year) }
                else { Records(project:project,card:card) }
            } label: {
                HStack {
                    Text(card.rawValue).font(.title3.bold())
                    Spacer()
                    Text("\(rows.count)").font(.title3.bold()).foregroundStyle(shade)
                    Image(systemName:"chevron.right").font(.subheadline.bold()).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if card == .week || card == .year { Trend(rows:rows,annual:card == .year) }
            else {
                ForEach(rows.prefix(2)) { r in
                    NavigationLink { Detail(id:r.id) } label: {
                        RecordRow(r:r).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }.padding(19).frame(maxWidth:.infinity,alignment:.leading).crystal(shade)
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
            }.glassRow()
            Section("Hidden") {
                ForEach(Card.allCases.filter { !store.prefs.cards.contains($0) },id:\.self) { card in
                    Button(card.rawValue,systemImage:"plus") { store.change { $0.settings.cards.append(card) } }
                }
            }.glassRow()
            Button("Reset layout") { store.change { $0.settings.cards = Card.initial } }
        }.litPage().environment(\.editMode,.constant(.active)).navigationTitle("Dashboard")
    }
}
struct Trend: View {
    var rows: [Record]
    var annual: Bool
    var body: some View {
        Chart(rows) { r in
            BarMark(x:.value("Updated",r.updated,unit:annual ? .month : .day),y:.value("Records",1))
                .foregroundStyle(r.kind.hue.gradient).cornerRadius(4)
        }.frame(height:160).accessibilityLabel("\(rows.count) records updated this \(annual ? "year" : "week")")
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
            }.glassRow()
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
            }.glassRow()
            ForEach(rows) { RecordLink(r:$0) }
        }.litPage().navigationTitle(annual ? "Annual overview" : "This week")
    }
}
struct Planner: View {
    @Environment(Store.self) var store
    @State private var date = Date()
    @State private var span = 0
    @State private var editor: Record?
    @State private var proposal: Record?
    @State private var confirm = false
    let spans = ["Day","Week","Month","Year","Agenda"]
    let periods: [Calendar.Component] = [.day,.weekOfYear,.month,.year]
    private var cal: Calendar { Calendar.current }
    var slots: [Record] {
        store.db.active.filter { r in
            guard let d = r.start ?? r.due ?? r.reminder,!r.status.closed,!r.kind.timer else { return false }
            return span == 4 || cal.isDate(d,equalTo:date,toGranularity:periods[span])
        }.sorted { ($0.start ?? $0.due ?? .distantFuture) < ($1.start ?? $1.due ?? .distantFuture) }
    }
    var body: some View {
        let rows = slots
        let conflicts = Set(store.db.conflicts(rows).map(\.id))
        let minutes = rows.filter { $0.kind.taskLike || $0.kind == .block }.reduce(0){ $0+$1.minutes }
        PanelPage(title:"Planner") {
            GlassChoices(names:spans,index:$span)
            if span != 4 {
                VStack(spacing:15) {
                    HStack {
                        Button("Previous",systemImage:"chevron.left") { step(-1) }
                        Spacer()
                        DatePicker("Date",selection:$date,displayedComponents:.date).labelsHidden()
                        Spacer()
                        Button("Next",systemImage:"chevron.right") { step(1) }
                    }.labelStyle(.iconOnly).buttonStyle(.glass)
                    if span < 2 { days }
                    if minutes > 0 {
                        Text("\(minutes) min planned").font(.headline)
                        if span == 0 {
                            let capacity = max(1,(store.prefs.workEnd-store.prefs.workStart)*60)
                            ProgressView(value:min(Double(minutes)/Double(capacity),1)).tint(minutes > capacity ? .orange : .teal)
                            if minutes > capacity { Text("Over working hours").foregroundStyle(.orange) }
                        }
                    }
                }.padding(16).crystal(.teal).contentShape(Rectangle())
                .simultaneousGesture(DragGesture(minimumDistance:28).onEnded { drag in
                    if abs(drag.translation.width) > abs(drag.translation.height)*1.4 { step(drag.translation.width < 0 ? 1 : -1) }
                })
            }
            if span < 2 && rows.contains(where:{ $0.kind.taskLike || $0.kind == .block }) {
                Text("Drag the handle onto a day, or tap it to pick a date.").foregroundStyle(.secondary).font(.subheadline)
            }
            if !rows.isEmpty { GroupTitle("Agenda") }
            ForEach(rows) { r in
                VStack(alignment:.leading,spacing:6) {
                    if conflicts.contains(r.id) { Label("Schedule overlap",systemImage:"exclamationmark.triangle").foregroundStyle(.orange) }
                    if let d = r.start { Text(d.formatted()).font(.subheadline.bold()) }
                    if r.kind.taskLike || r.kind == .block {
                        HStack(spacing:10) {
                            RecordLink(r:r).buttonStyle(.plain)
                            if span < 2 {
                                Button {
                                    editor = r
                                } label: {
                                    Image(systemName:"arrow.up.and.down.and.arrow.left.and.right")
                                        .frame(width:38,height:43)
                                }.buttonStyle(.glass).buttonBorderShape(.capsule)
                                    .accessibilityLabel("Move "+r.title)
                                    .accessibilityIdentifier("moveHandle")
                                    .draggable(r.id.uuidString) {
                                        Label(r.title,systemImage:"calendar").padding().crystal(.teal)
                                    }
                            }
                        }
                    } else { RecordLink(r:r).buttonStyle(.plain) }
                }.padding(17).crystal(r.kind.hue)
            }
            if rows.isEmpty { Button("Schedule a task",systemImage:"plus") { start(.task) }.buttonStyle(.glassProminent).controlSize(.large) }
            GroupTitle("Workspace")
            Portal("Tasks","checkmark.circle.fill",.teal) { Records(kind:.task) }
            Portal("Focus","timer",.pink) { Records(kind:.focus) }
            Portal("Overdue","calendar.badge.exclamationmark",.orange) { Records(card:.overdue) }
            Portal("Confirmations","checkmark.seal",.indigo) { Records(card:.pending) }
        }.toolbar {
            ToolbarItem { Menu("Add",systemImage:"plus") {
                ForEach([Kind.task,.block,.milestone,.focus]) { k in Button(k.rawValue,systemImage:k.symbol) { start(k) } }
            } }
        }
        .sheet(item:$editor) { Editor(r:$0) }
        .confirmationDialog("Move \(proposal?.title ?? "work") to \((proposal?.start ?? proposal?.due ?? date).formatted())?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Move work") { if let r = proposal,store.save(r) { date = r.start ?? r.due ?? date } }
            Button("Cancel",role:.cancel) { proposal = nil }
        }
    }
    var days: some View {
        HStack(spacing:2) {
            ForEach(0..<7,id:\.self) { offset in
                let day = cal.date(byAdding:.day,value:offset-3,to:date) ?? date
                let selected = cal.isDate(day,inSameDayAs:date)
                Button { date = day; span = 0 } label: {
                    VStack(spacing:7) {
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(.footnote.bold())
                        Text(day.formatted(.dateTime.day())).font(.headline).minimumScaleFactor(0.7)
                    }.frame(maxWidth:.infinity).padding(.vertical,9)
                        .foregroundStyle(selected ? Color.white : .primary)
                        .background(selected ? Color.teal : Color.clear,in:Capsule())
                }.buttonStyle(.plain).contentShape(Rectangle())
                    .accessibilityLabel(day.formatted(date:.complete,time:.omitted))
                    .accessibilityIdentifier("dayTarget"+String(offset))
                .dropDestination(for:String.self) { values,_ in
                    guard let raw = values.first,let id = UUID(uuidString:raw),let item = store.db.get(id),
                          let moved = item.moving(to:day,calendar:cal) else { return false }
                    proposal = moved; confirm = true; return true
                }
            }
        }
    }
    func step(_ value:Int) { if span < 4 { date = cal.date(byAdding:periods[span],value:value,to:date) ?? date } }
    func start(_ kind:Kind) {
        var r = store.draft(kind)
        if kind == .block { r.start = date; r.end = date+3600; r.minutes = 60 }
        else if kind != .focus { r.due = date }
        editor = r
    }
}
struct Studio: View {
    var body: some View {
        PanelPage(title:"Creative tools") {
            GroupTitle("Write")
            destinations([.story,.script,.scene,.character,.location])
            GroupTitle("Produce")
            destinations([.shot,.voice,.task,.render])
            GroupTitle("Develop")
            destinations([.note,.idea,.link,.version,.template])
            GroupTitle("Tools")
            Portal("Frame calculator","function",.indigo,"Duration and production estimates") { Calculator() }
            Portal("Browser","globe",.blue,"Google search and web pages") { Browser(address:"") }
            Portal("Assistant","waveform",.pink) { AssistantView() }
        }
    }
    func destinations(_ kinds:[Kind]) -> some View {
        ForEach(kinds) { kind in
            Portal(kind.collection,kind.symbol,kind.hue) { Records(kind:kind) }
        }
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
        }.litPage().navigationTitle("Production estimate").onAppear { fps = store.prefs.fps; rate = store.prefs.seconds }
    }
}
