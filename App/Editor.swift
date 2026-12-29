import SwiftUI

struct NumberField<T: LosslessStringConvertible & Equatable>: View {
    let label: String
    @Binding var value: T
    @State private var input = ""
    init(_ label: String, _ value: Binding<T>) { self.label = label; _value = value }
    var body: some View {
        LabeledContent(label) {
            TextField(label,text:$input).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .foregroundStyle(T(input) == nil ? Color.red : .primary)
                .onAppear { input = String(value) }
                .onChange(of:input) { _,text in
                    if let v = T(text.replacingOccurrences(of:",",with:".")) { value = v }
                    else if let zero = T("0") { value = zero }
                }
        }
    }
}
struct OptionalDate: View {
    let label: String
    @Binding var value: Date?
    let suggested: Date?
    init(_ label: String,_ value: Binding<Date?>,suggested: Date? = nil) { self.label = label; _value = value; self.suggested = suggested }
    var body: some View {
        Toggle(label,isOn:Binding(get:{value != nil},set:{value = $0 ? (suggested ?? .now) : nil}))
        if value != nil {
            DatePicker(label,selection:Binding(get:{ value ?? .now },set:{ value = $0 }))
                .labelsHidden().accessibilityLabel(label)
        }
    }
}
struct RenderFields: View {
    @Binding var plan: RenderPlan
    @Binding var fps: Double
    var body: some View {
        Section("Frames · inclusive") {
            NumberField("First",$plan.first)
            NumberField("Last",$plan.last)
            NumberField("Step",$plan.step)
            NumberField("Already rendered",$plan.completed)
            NumberField("Seconds per frame",$plan.seconds)
            Toggle("Ideal parallel scaling",isOn:$plan.parallel)
            if plan.parallel { Stepper("Workers · \(plan.workers)",value:$plan.workers,in:1...10000) }
        }.glassRow()
        Section("Allowance") {
            Toggle("Percentage buffer",isOn:$plan.percentage)
            NumberField(plan.percentage ? "Buffer %" : "Buffer minutes",$plan.buffer)
            NumberField("Extension in seconds",$plan.extra)
            if let result = try? plan.estimate() {
                LabeledContent("Total frames",value:"\(result.total)")
                LabeledContent("Estimated work",value:clockText(result.duration)).monospacedDigit()
            } else { Text("Check range, step, progress and rate.").foregroundStyle(.red) }
            Text("Updating actual frames starts a new estimate from that count. Estimates cannot detect when rendering finishes.")
        }.glassRow()
        Section("Output") {
            TextField("Resolution",text:$plan.resolution)
            TextField("Engine",text:$plan.engine)
            NumberField("FPS",$fps)
        }.glassRow()
    }
}

struct Editor: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    @Environment(\.undoManager) var undo
    @State var r: Record
    @State private var message = ""
    @State private var confirm = false
    @State private var startNow = true
    @State private var future = true
    @State private var savedBody: String?
    @Environment(\.scenePhase) private var phase
    @State private var autosave: Task<Void,Never>?
    private var existing: Record? { store.db.get(r.id) }
    private var projects: [Record] { store.db.active.filter { $0.kind == .project } }
    private var related: [Record] { store.db.active.filter { $0.project == r.project && $0.id != r.id } }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title (required)",text:$r.title).font(.title3.bold()).accessibilityIdentifier("title")
                    if r.kind != .project {
                        Picker("Project",selection:$r.project) {
                            Text("Standalone").tag(nil as UUID?)
                            ForEach(projects) { Text($0.title).tag(Optional($0.id)) }
                        }.onChange(of:r.project) { _,_ in r.dependencies = []; r.parent = nil }
                    }
                    if r.kind == .child {
                        Picker("Parent task",selection:$r.parent) {
                            Text("Choose task").tag(nil as UUID?)
                            ForEach(related.filter { $0.kind == .task }) { Text($0.title).tag(Optional($0.id)) }
                        }
                    }
                    if !r.kind.timer {
                        Picker("Status",selection:$r.status) {
                            ForEach(r.kind.states,id:\.self) { Text($0.rawValue).tag($0) }
                        }
                        Picker("Priority",selection:$r.priority) {
                            ForEach(0..<4,id:\.self) { Text(["Low","Normal","High","Urgent"][$0]).tag($0) }
                        }
                    } else if existing == nil { Toggle("Start when saved or at start time",isOn:$startNow) }
                    if r.kind == .link { TextField("https://",text:$r.url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled() }
                    TextField("Tags",text:$r.tags)
                }.glassRow()
                if r.kind == .project {
                    DisclosureGroup("Color, category and icon") {
                        TextField("Category",text:$r.category)
                        Picker("Symbol",selection:$r.icon) {
                            Text("Default").tag("")
                            ForEach(["film","camera","pencil","cube","music.note","briefcase"],id:\.self) { Image(systemName:$0).tag($0) }
                        }
                        Picker("Color",selection:$r.color) {
                            ForEach(Theme.all.indices,id:\.self) { i in Text(Theme.all[i].name).tag(i) }
                        }
                    }.glassRow(.blue)
                }
                if r.kind == .render { RenderFields(plan:$r.render,fps:$r.fps) }
                if r.kind.writing { writing }
                else { TextField("Description",text:$r.body,axis:.vertical).lineLimit(2...12).glassRow() }
                if r.kind == .project || r.kind.writing {
                    Menu("Insert template") {
                        Button("Production outline") { r.body += "\nBrief\n\nCrew\n\nSchedule\n\nDelivery\n" }
                        Button("Scene outline") { r.body += "\nINT. LOCATION – DAY\n\nAction\n\nSPEAKER\n" }
                        ForEach(store.db.active.filter { $0.kind == .template && $0.id != r.id }) { t in Button(t.title) { r.body += t.body } }
                    }.glassRow(.indigo)
                }
                if [.scene,.shot,.voice].contains(r.kind) {
                    Section("Production") {
                        Stepper("Order · \(r.order)",value:$r.order,in:1...10000)
                        TextField(r.kind == .voice ? "Speaker and takes" : "Cast and location",text:$r.category)
                        NumberField("Duration in seconds",$r.duration)
                        NumberField("FPS",$r.fps)
                        if let count = try? frames(r.duration,r.fps) { LabeledContent("Frames",value:String(count)) }
                    }.glassRow()
                }
                if r.kind.taskLike { dependencies }
                if !r.kind.writing && r.kind != .link { schedule }
                TextField("Notes",text:$r.notes,axis:.vertical).lineLimit(2...12).glassRow()
                if !message.isEmpty { Text(message).foregroundStyle(.red) }
            }
            .litPage().navigationTitle(r.kind.rawValue).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button(r.kind.writing && existing != nil ? "Close" : "Cancel") { if flushText() { dismiss() } }
                }
                ToolbarItem(placement:.confirmationAction) { Button("Save") {
                    if r.kind == .project && r.status == .done && (store.db.progress(r.id) ?? 1) < 1 { confirm = true }
                    else { commit() }
                }.accessibilityIdentifier("save") }
            }
            .confirmationDialog("Required tasks are unfinished. Complete only this project?",isPresented:$confirm,titleVisibility:.visible) {
                Button("Complete project") { commit() }
            }
            .alert("Couldn’t save",isPresented:Binding(get:{!message.isEmpty},set:{if !$0 { message = "" }})) { Button("OK") {} } message: { Text(message) }
        }
    }
    @discardableResult private func flushText() -> Bool {
        guard r.kind.writing, var current = existing, current.deleted == nil, current.body != r.body else { return true }
        let first = savedBody == nil
        if store.change({ db in
            if first && !current.body.isEmpty { db.snapshot(current) }
            current.body = r.body
            try db.save(current,action:"Autosaved")
        }) { savedBody = r.body; return true }
        message = store.error ?? "Draft was not saved."
        return false
    }
    @ViewBuilder var writing: some View {
        Section("Text") {
            TextEditor(text:$r.body).font(.body).scrollContentBackground(.hidden).frame(minHeight:260).accessibilityLabel("Draft")
                .onChange(of:r.body) { _,_ in
                    autosave?.cancel()
                    autosave = Task { @MainActor in
                        do { try await Task.sleep(for:.milliseconds(500)) } catch { return }
                        flushText()
                    }
                }
                .onChange(of:phase) { _,p in if p != .active { flushText() } }
                .onDisappear { autosave?.cancel(); flushText() }
            let words = r.body.split(whereSeparator:\.isWhitespace).count
            Text("\(words) words · \(clockText(Double(words)*60/Double(store.prefs.wpm))) narration")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Undo") { undo?.undo() }
                Button("Redo") { undo?.redo() }
                Spacer()
                Menu("Format") {
                    Button("Heading") { r.body += "\n# " }
                    Button("Dialogue") { r.body += "\nSPEAKER\n" }
                    Button("Checklist") { r.body += "\n☐ " }
                    Button("Scene") { r.body += "\nINT. — DAY\n" }
                }
            }.buttonStyle(.borderless)
            Text(existing == nil ? "Save to start autosaving text." : "Draft text autosaves. Other fields apply on Save.").font(.caption)
        }.glassRow()
    }
    @ViewBuilder var dependencies: some View {
        Section("Prerequisites") {
            Toggle("Required work",isOn:$r.required)
            ForEach(related.filter { $0.kind.taskLike }) { item in
                Toggle(item.title,isOn:Binding(get:{ r.dependencies.contains(item.id) },set:{ v in
                    if v { r.dependencies.insert(item.id) } else { r.dependencies.remove(item.id) }
                }))
            }
        }.glassRow()
    }
    @ViewBuilder var schedule: some View {
        Section("Schedule") {
            OptionalDate("Start",$r.start)
            if r.kind != .render {
                if r.kind != .project { NumberField("Minutes",$r.minutes) }
                OptionalDate("End",$r.end,suggested:r.start?.addingTimeInterval(Double(max(1,min(r.minutes,525600)))*60))
                OptionalDate("Due",$r.due,suggested:r.end ?? max(.now,r.start ?? .now))
            }
            OptionalDate("Reminder",$r.reminder,suggested:r.due.flatMap { $0 > .now ? $0 : nil } ?? Date().addingTimeInterval(3600))
            if r.reminder != nil {
                Label("System alarm · Default sound",systemImage:"alarm.fill").foregroundStyle(.tint)
                Text("Saving a future reminder schedules an iPhone alarm. Allow alarm access when prompted. Turn off Reminder to cancel it.").font(.subheadline)
                if let date = r.reminder, date <= .now {
                    Text("Choose a future time for the alarm to ring.").foregroundStyle(.orange)
                }
            }
            if r.kind == .render {
                Stepper("Follow up every \(r.followUp) min · 0 off",value:$r.followUp,in:0...1440,step:15)
            }
        }.glassRow()
        if r.kind == .task {
            Section("Repeat from due date") {
                Picker("Frequency",selection:$r.rule.unit) {
                    ForEach(RepeatUnit.allCases,id:\.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                if r.rule.unit != .none {
                    Stepper("Interval · \(r.rule.interval)",value:$r.rule.interval,in:1...365)
                    OptionalDate("Until",$r.rule.until)
                    if existing?.rule.unit != RepeatUnit.none && existing != nil { Toggle("Apply edits to future work",isOn:$future) }
                    Text("Complete or skip to advance one occurrence. Missed work stays pending.").font(.caption)
                }
            }.glassRow()
        }
    }
    func commit() {
        var value = r
        if r.kind == .link { value.url = r.url.trimmingCharacters(in:.whitespacesAndNewlines) }
        if value.kind.timer && existing == nil { value.status = startNow ? .running : .pending }
        if value.due != existing?.due && future { value.rule.anchor = value.due; value.rule.index = 0; value.rule.series = UUID() }
        let previous = existing
        if store.change({ db in
            if let previous, value.kind.writing && previous.body != value.body && !previous.body.isEmpty { db.snapshot(previous) }
            if let previous, !future, let date = previous.due, previous.rule.next(after:date) != nil && !previous.status.closed {
                var skip = previous; skip.status = .cancelled
                try db.save(skip,action:"Split series")
                value.rule = RecurrenceRule()
            }
            try db.save(value)
        }) { dismiss() } else { message = store.error ?? "Unable to save."; store.error = nil }
    }
}
