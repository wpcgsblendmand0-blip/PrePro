import Foundation

struct Library: Codable, Equatable {
    var version = 1
    var items = [Record]()
    var events = [ActivityEvent]()
    var workspace = Workspace()
    var settings = Preferences()
    var active: [Record] { items.filter { $0.deleted == nil } }
    func get(_ id: UUID?) -> Record? { items.first { $0.id == id } }
    func scoped(_ project: UUID?) -> [Record] { active.filter { project == nil || $0.id == project || $0.project == project } }
    func progress(_ id: UUID) -> Double? {
        let tasks = scoped(id).filter { $0.kind.taskLike && $0.required && $0.status != .cancelled }
        return tasks.isEmpty ? nil : Double(tasks.filter { $0.status == .done }.count) / Double(tasks.count)
    }
    func conflicts(_ rows: [Record]) -> [Record] {
        let slots = rows.filter { !$0.status.closed && $0.start != nil && $0.end != nil }.sorted { $0.start! < $1.start! }
        var ids = Set<UUID>(), previous: Record?
        for slot in slots {
            if let p = previous, p.end! > slot.start! { ids.insert(p.id); ids.insert(slot.id) }
            if previous == nil || slot.end! > previous!.end! { previous = slot }
        }
        return slots.filter { ids.contains($0.id) }
    }
    func validate() throws {
        let ids = Set(items.map(\.id))
        let panels = workspace.panels
        guard version == 1, items.count == ids.count, events.count == Set(events.map(\.id)).count,
              settings.cards.count == Set(settings.cards).count, (0...14).contains(settings.theme),
              (1...5).contains(settings.years), (1...15).contains(settings.panelLimit),
              (40...400).contains(settings.wpm), panels.count <= settings.panelLimit,
              Set(panels.map(\.id)).count == panels.count else { throw Issue("Unsupported version, duplicate IDs or invalid preferences.") }
        guard (0...3).contains(settings.textScale ?? 1), (0...2).contains(settings.fontStyle ?? 0),
              (0...2).contains(settings.cameraPreference ?? 0), (0...23).contains(settings.workStart), (1...24).contains(settings.workEnd),
              settings.workStart < settings.workEnd, (1...60).contains(settings.timeout),
              (1...365).contains(settings.recurrence), (0...1).contains(settings.quality),
              (1...240).contains(settings.fps), (0.25...3600).contains(settings.seconds), (0...500).contains(settings.buffer),
              settings.notices.values.allSatisfy({ (0...23).contains($0.hour) && (5...1440).contains($0.snooze) && (0...1440).contains($0.repeatMinutes) }) else {
            throw Issue("Invalid schedule, rates or alert settings.")
        }
        let lookup = Dictionary(uniqueKeysWithValues:items.map { ($0.id,$0) })
        if let id = settings.filter, lookup[id]?.kind != .project { throw Issue("Unknown dashboard filter.") }
        for event in events {
            guard lookup[event.record] != nil else { throw Issue("Orphan activity entry.") }
            if let plan = event.plan { _ = try plan.estimate() }
        }
        let saved = workspace.saved
        let known = Set(saved.map(\.id))
        guard known.count == saved.count,
              saved.allSatisfy({ safeURL($0.url) != nil && $0.id.uuidString != "00000000-0000-0000-0000-000000000000" }) else {
            throw Issue("Invalid saved tab.")
        }
        let profiles = panels.compactMap(\.savedProfile)
        guard Set(profiles).count == profiles.count else { throw Issue("Duplicate browser profile.") }
        for p in panels {
            if let id = p.savedProfile {
                guard p.browser, known.contains(id) else { throw Issue("Invalid browser profile.") }
            }
            guard (p.transform.isEmpty || p.transform.count == 16), p.transform.allSatisfy({ $0.isFinite && abs($0) < 10000 }),
                  (0.35...3.0).contains(p.scale), (0.35...3.0).contains(p.normalScale ?? 1), p.angle.isFinite, p.project == nil || lookup[p.project!]?.kind == .project,
                  p.url.isEmpty || safeURL(p.url) != nil else { throw Issue("Invalid spatial panel.") }
        }
        for r in items {
            guard !r.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
                throw Issue("Enter a title for this \(r.kind.rawValue.lowercased()).")
            }
            guard r.kind.states.contains(r.status) else { throw Issue("Choose a valid status for \(r.title).") }
            if r.kind == .link && safeURL(r.url) == nil {
                throw Issue("Enter an HTTPS address for the research link “\(r.title)”.")
            }
            guard (1...525600).contains(r.minutes) else { throw Issue("Enter minutes between 1 and 525600 for \(r.title).") }
            guard r.fps > 0, r.fps <= 10000 else { throw Issue("FPS must be greater than 0 and at most 10000.") }
            guard (0...1e12).contains(r.duration) else { throw Issue("Check the duration of \(r.title).") }
            guard r.rule.unit == .none || (r.due != nil && (1...365).contains(r.rule.interval)) else {
                throw Issue("Set a due date and repeat interval for \(r.title).")
            }
            guard (0...3).contains(r.priority), (0...14).contains(r.color),
                  (0...1440).contains(r.followUp), (1...10000).contains(r.order), (0...100000).contains(r.rule.index),
                  (r.deleted == nil) == (r.deletedBy == nil),
                  r.deletedBy == nil || lookup[r.deletedBy!]?.deleted != nil,
                  r.status.closed == (r.closedAt != nil),
                  (r.status == .running) == (r.watch.since != nil),
                  r.watch.bank >= 0, r.watch.baseline >= 0,
                  r.kind != .project || r.project == nil else { throw Issue("Check the record details for \(r.title).") }
            let dates = [r.created,r.updated,r.start,r.due,r.end,r.closedAt,r.deleted,r.reminder,r.rule.anchor,r.rule.until,r.watch.since].compactMap { $0 }
            guard dates.allSatisfy({ $0 >= .distantPast && $0 <= .distantFuture }) else { throw Issue("Date out of range.") }
            if let start = r.start {
                if let end = r.end, end < start { throw Issue("Choose an end on or after the start of \(r.title).") }
                if let due = r.due, due < start { throw Issue("Choose a due date on or after the start of \(r.title).") }
            }
            if let project = r.project {
                guard let parent = lookup[project], parent.kind == .project, parent.deleted == nil || r.deleted != nil else { throw Issue("Select an available project.") }
            }
            if let id = r.parent {
                guard let parent = lookup[id], parent.project == r.project,
                      (r.kind == .child && parent.kind == .task) || (r.kind == .version && parent.kind.writing),
                      parent.deleted == nil || r.deleted != nil else { throw Issue("Choose a parent in this project.") }
            } else if r.kind == .child || r.kind == .version { throw Issue("A parent is required.") }
            if r.kind == .render { _ = try r.render.estimate() }
            guard r.dependencies.allSatisfy({ lookup[$0]?.kind.taskLike == true && lookup[$0]?.project == r.project }) else { throw Issue("Invalid dependency.") }
        }
        var remaining = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.dependencies.count) })
        var reverse = [UUID:[UUID]]()
        for r in items { for d in r.dependencies { reverse[d,default:[]].append(r.id) } }
        var queue = Array(remaining.keys.filter { remaining[$0] == 0 }), count = 0
        while let id = queue.popLast() {
            count += 1
            for next in reverse[id] ?? [] {
                remaining[next,default:0] -= 1
                if remaining[next] == 0 { queue.append(next) }
            }
        }
        guard count == items.count else { throw Issue("Dependencies would create a cycle.") }
    }
    mutating func save(_ record: Record, now: Date = .now, action: String? = nil) throws {
        var r = record
        let old = get(r.id)
        if old?.deleted != nil { throw Issue("Restore the item before editing.") }
        r.title = r.title.trimmingCharacters(in:.whitespacesAndNewlines)
        r.updated = now
        r.closedAt = r.status.closed ? (old?.closedAt ?? now) : nil
        if r.status == .done && old?.status != .done && r.dependencies.contains(where:{ get($0)?.status != .done && get($0)?.deleted == nil }) {
            throw Issue("Complete the prerequisites first.")
        }
        if r.kind.timer {
            if r.status == .running && r.watch.since == nil { r.watch.since = max(now,r.start ?? now) }
            if r.status != .running { r.watch.pause(now) }
            if let old, old.render.completed != r.render.completed { r.watch.baseline = r.watch.elapsed(now) }
            if r.status == .running && r.left(now) == 0 { r.watch.pause(now); r.status = .confirm }
        }
        if let i = items.firstIndex(where:{ $0.id == r.id }) { items[i] = r } else { items.append(r) }
        events.append(ActivityEvent(record:r.id,project:r.project,date:now,
             description:action ?? (old == nil ? "Created" : old?.status == r.status ? "Edited" : r.status.rawValue),
             plan:r.kind == .render ? r.render : nil))
        if r.status.closed && old?.status.closed != true, let date = r.due, let next = r.rule.next(after:date),
           !items.contains(where:{ $0.rule.series == r.rule.series && $0.rule.index > r.rule.index }) {
            var occurrence = r.copy(at:now)
            occurrence.rule = r.rule; occurrence.rule.anchor = r.rule.anchor ?? date; occurrence.rule.index += 1
            let shift = next.timeIntervalSince(date)
            occurrence.due = next; occurrence.start = r.start?.addingTimeInterval(shift)
            occurrence.end = r.end?.addingTimeInterval(shift); occurrence.reminder = r.reminder?.addingTimeInterval(shift)
            items.append(occurrence)
        }
    }
    mutating func reportFrames(_ count:Int, for id:UUID, now:Date = .now) throws {
        guard var job = get(id), job.kind == .render, job.deleted == nil, !job.status.closed else {
            throw Issue("Choose an open render.")
        }
        let total = try job.render.estimate().total
        guard (0...total).contains(count) else { throw Issue("Enter a count from 0 through \(total).") }
        guard count != job.render.completed else { return }
        job.render.completed = count
        if count == total { job.status = .confirm }
        else if job.status == .confirm { job.status = .running }
        try save(job,now:now,action:"Reported \(count) of \(total) frames")
    }

    mutating func snapshot(_ r: Record, now: Date = .now) {
        var v = Record(.version,r.title,project:r.project)
        v.created = now; v.parent = r.id; v.body = r.body; v.notes = r.notes
        items.append(v)
    }
    func family(_ id: UUID) -> Set<UUID> {
        let first = Set(items.filter { $0.id == id || $0.project == id || $0.parent == id }.map(\.id))
        return first.union(items.filter { $0.parent.map(first.contains) == true }.map(\.id))
    }
    mutating func trash(_ id: UUID, now: Date = .now) {
        let ids = family(id)
        for i in items.indices where ids.contains(items[i].id) && items[i].deleted == nil {
            items[i].deleted = now; items[i].deletedBy = id
            if items[i].status == .running { items[i].watch.pause(now); items[i].status = .paused }
        }
        if settings.filter == id { settings.filter = nil }
        if get(id) != nil { events.append(.init(record:id,project:get(id)?.project,date:now,description:"Deleted")) }
    }
    mutating func restore(_ id: UUID) {
        guard let root = get(id)?.deletedBy else { return }
        for i in items.indices where items[i].deletedBy == root { items[i].deleted = nil; items[i].deletedBy = nil }
        events.append(.init(record:root,project:get(root)?.project,date:.now,description:"Restored"))
    }
    mutating func purge(_ id: UUID) {
        let ids = family(id)
        items.removeAll { ids.contains($0.id) }
        events.removeAll { ids.contains($0.record) }
        for i in items.indices { items[i].dependencies.subtract(ids) }
        for i in workspace.panels.indices where workspace.panels[i].project == id { workspace.panels[i].project = nil }
        if settings.filter == id { settings.filter = nil }
    }
    mutating func duplicate(_ r: Record, tasks: Bool, now: Date = .now) throws {
        var copy = r.copy(at:now)
        copy.title += " copy"
        try save(copy,now:now)
        if tasks && r.kind == .project {
            let rows = active.filter { $0.project == r.id && $0.kind.taskLike }
            let map = Dictionary(uniqueKeysWithValues:rows.map { ($0.id,UUID()) })
            for row in rows {
                var fresh = row.copy(at:now)
                fresh.id = map[row.id]!; fresh.project = copy.id; fresh.parent = row.parent.flatMap { map[$0] }
                fresh.dependencies = Set(row.dependencies.compactMap { map[$0] })
                try save(fresh,now:now)
            }
        }
    }
    mutating func reconcile(now: Date) throws {
        for var r in active where r.kind.timer && r.status == .running && r.left(now) == 0 {
            r.status = .confirm
            try save(r,now:now)
        }
        let expired = items.filter { ($0.expiry(years:settings.years) ?? .distantFuture) <= now }
        for r in expired.prefix(50) {
            // Keep a historical container while it still owns unexpired work.
            if !items.contains(where:{ ($0.project == r.id || $0.parent == r.id) && ($0.expiry(years:settings.years) ?? .distantFuture) > now }) {
                purge(r.id)
            }
        }
    }
    static func decode(_ data: Data) throws -> Library {
        guard data.count <= 64*1024*1024 else { throw Issue("Backup exceeds 64 MB.") }
        let library = try JSONDecoder().decode(Self.self,from:data)
        try library.validate()
        return library
    }
}
