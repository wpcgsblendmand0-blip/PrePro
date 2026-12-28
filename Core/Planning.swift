import Foundation

extension Library {
    func rows(for card: Card, project: UUID?, now: Date = .now, calendar: Calendar = .current) -> [Record] {
        let data = scoped(project)
        let today: (Date?) -> Bool = { d in d.map { calendar.isDate($0,inSameDayAs:now) } ?? false }
        let unfinished = data.filter { !$0.status.closed }
        let tasks = unfinished.filter { $0.kind.taskLike }
        switch card {
        case .brief: return tasks.filter { today($0.due ?? $0.start) || $0.overdue(now) }.sorted { $0.priority > $1.priority }
        case .health: return unfinished.filter { $0.kind == .project && ($0.overdue(now) || progress($0.id) != nil) }
        case .projects: return unfinished.filter { $0.kind == .project && [.active,.production,.ready].contains($0.status) }
        case .soon: return unfinished.filter { $0.status == .soon || ($0.start ?? .distantPast) > now }.sorted { ($0.start ?? now) < ($1.start ?? now) }
        case .renders: return unfinished.filter { $0.kind == .render }
        case .today: return tasks.filter { today($0.due) || today($0.start) }
        case .completed: return data.filter { $0.status == .done && today($0.closedAt) }
        case .overdue: return tasks.filter { $0.overdue(now) }
        case .deadlines: return unfinished.filter { $0.due != nil }.sorted { $0.due! < $1.due! }
        case .milestones: return unfinished.filter { $0.kind == .milestone }
        case .stories: return data.filter { $0.kind == .story || $0.kind == .script }
        case .week,.year:
            return data.filter { calendar.isDate($0.updated,equalTo:now,toGranularity:card == .week ? .weekOfYear : .year) }
        case .activity: return data.sorted { $0.updated > $1.updated }
        case .suggestions:
            let overlaps = Set(conflicts(unfinished).map(\.id))
            return unfinished.filter { overlaps.contains($0.id) || $0.overdue(now) || $0.status == .hold || ($0.kind == .project && $0.updated < now-604800) }
        case .quick: return []
        case .focus: return unfinished.filter { $0.kind == .focus }
        case .pending: return unfinished.filter { $0.status == .confirm || ($0.kind.taskLike && $0.overdue(now)) || ($0.eta ?? .distantFuture) <= now }
        }
    }
}

struct AlertPlan: Equatable {
    let key: String
    let type: Notice
    let item: UUID?
    let time: Date
    let title: String
    let revision: Date?
}
extension Library {
    func reminders(at now: Date, calendar cal: Calendar = .current) -> [AlertPlan] {
        var plans = [AlertPlan]()
        let horizon = cal.date(byAdding:.day,value:30,to:now)!
        func add(_ kind: Notice, _ item: Record?, _ when: Date?, _ label: String = "") {
            let rule = settings.rule(kind)
            guard rule.enabled, let when, when <= horizon else { return }
            let interval = kind == .confirmation && (item?.followUp ?? 0) > 0 ? item!.followUp : (kind == .render ? 0 : rule.repeatMinutes)
            for n in 0...(interval > 0 ? 3 : 0) {
                let date = when.addingTimeInterval(Double(n) * Double(interval)*60)
                guard date > now, date <= horizon else { continue }
                let key = kind.rawValue + "." + (item?.id.uuidString ?? "summary") + "." + String(Int(date.timeIntervalSince1970))
                plans.append(.init(key:key,type:kind,item:item?.id,time:date,title:item?.title ?? label,revision:item?.updated))
            }
        }
        func scheduled(_ kind: Notice, _ day: Date) -> Date? {
            cal.date(bySettingHour:settings.rule(kind).hour,minute:0,second:0,of:day)
        }
        let overlaps = Set(conflicts(active).map(\.id))
        for i in 0..<7 {
            let day = cal.date(byAdding:.day,value:i,to:now)!
            add(.morning,nil,scheduled(.morning,day),"Plan your day")
            add(.evening,nil,scheduled(.evening,day),"Review today’s work")
            if cal.component(.weekday,from:day) == 1 { add(.weekly,nil,scheduled(.weekly,day),"Weekly review") }
        }
        for r in items {
            if let expiry = r.expiry(years:settings.years) {
                for n in [90,30,7,1] { add(.retention,r,cal.date(byAdding:.day,value:-n,to:expiry)) }
            }
            guard !r.status.closed && r.deleted == nil else { continue }
            if r.kind.timer {
                let type: Notice = r.kind == .focus ? .focus : .render
                add(type,r,r.eta)
                if r.kind == .render, r.followUp > 0, let eta = r.eta { add(.confirmation,r,eta+Double(r.followUp)*60) }
                if r.status == .confirm { add(.confirmation,r,r.reminder ?? (r.updated + Double(max(1,r.followUp))*60)) }
                else if r.reminder != nil { add(.confirmation,r,r.reminder) }
            } else if r.kind == .project {
                add(.deadline,r,r.reminder ?? r.due); add(.upcoming,r,r.start)
                add(.inactive,r,cal.date(byAdding:.day,value:7,to:r.updated))
            } else {
                let type: Notice = r.kind == .milestone ? .milestone : r.rule.unit == .none ? .task : .recurring
                add(type,r,r.reminder ?? r.due)
                if let date = r.due { add(.overdue,r,scheduled(.overdue,cal.date(byAdding:.day,value:1,to:date)!)) }
            }
            if overlaps.contains(r.id) { add(.conflict,r,r.start?.addingTimeInterval(-900)) }
        }
        var seen = Set<String>()
        return Array(plans.sorted { $0.time < $1.time }.filter { seen.insert($0.key).inserted }.prefix(48))
    }
}

extension Record {
    func moving(to day: Date, calendar: Calendar) -> Record? {
        guard (kind.taskLike || kind == .block),deleted == nil,!status.closed,
              let point = start ?? due ?? reminder,
              let delta = calendar.dateComponents([.day],from:calendar.startOfDay(for:point),to:calendar.startOfDay(for:day)).day else { return nil }
        func shifted(_ date:Date?) -> Date? { date.flatMap { calendar.date(byAdding:.day,value:delta,to:$0) } }
        var copy = self
        copy.start = shifted(start); copy.end = shifted(end); copy.due = shifted(due); copy.reminder = shifted(reminder)
        if rule.unit != .none { copy.rule.anchor = copy.due; copy.rule.index = 0; copy.rule.series = UUID() }
        return copy
    }
}
