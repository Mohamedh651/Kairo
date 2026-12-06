#if DEBUG
import Foundation
import SwiftData
import EventKit

/// Simulator-only demo data, turned on with launch arguments. Not in release builds.
@MainActor
enum DebugSeed {
    static var args: [String] { ProcessInfo.processInfo.arguments }
    static func has(_ flag: String) -> Bool { args.contains(flag) }
    static func value(_ flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static func run(_ context: ModelContext) {
        guard has("-seedDemo") else { return }
        for b in PlanStore.allBlocks(in: context) { context.delete(b) }
        for p in PlanStore.allPlans(in: context) { context.delete(p) }

        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)

        // 12 finished days before today
        for i in 1...12 {
            let d = cal.date(byAdding: .day, value: -i, to: today)!
            let p = DayPlan(day: d)
            p.lockedAt = d.addingTimeInterval(-3 * 3600)
            context.insert(p)
            for (h, t) in [(7, "Gym"), (14, "Lin Alg HW"), (19, "Study DSA")] {
                let s = cal.date(bySettingHour: h, minute: 0, second: 0, of: d)!
                let b = Block(title: t, start: s, end: s.addingTimeInterval(3600))
                b.completedAt = s.addingTimeInterval(60)
                b.proofKindRaw = (h == 14 ? ProofKind.text : .photo).rawValue
                context.insert(b)
            }
        }

        // today: done, done, missed, active or upcoming
        let tp = DayPlan(day: today)
        tp.lockedAt = today.addingTimeInterval(-2 * 3600)
        context.insert(tp)
        func add(_ title: String, _ startOffset: TimeInterval, _ len: TimeInterval, done: ProofKind? = nil, group: String? = nil) {
            let s = now.addingTimeInterval(startOffset)
            let b = Block(title: title, start: s, end: s.addingTimeInterval(len))
            if let done { b.completedAt = s.addingTimeInterval(60); b.proofKindRaw = done.rawValue }
            if let group { b.groupID = "demo"; b.groupName = group; b.remoteID = "demo-\(title)" }
            context.insert(b)
        }
        add("Gym", -6 * 3600, 3600, done: .photo)
        add("Lin Alg HW", -4 * 3600, 5400, done: .text)
        add("Read 20 pages", -2 * 3600, 1800)
        if has("-activeNow") {
            add("Study DSA", -60, 7200, group: "DSA squad")
        } else {
            add("Study DSA", 14 * 60, 7200, group: "DSA squad")
        }

        for e in (try? context.fetch(FetchDescriptor<CoinEntry>())) ?? [] { context.delete(e) }
        context.insert(CoinEntry(key: "demo:coins", amount: 620, note: "Demo coins"))

        // tomorrow, not locked yet
        let tm = cal.tomorrow(from: now)
        _ = PlanStore.plan(for: tm, in: context, create: true)
        for (h, m, t) in [(7, 0, "Gym"), (10, 30, "Deep work"), (19, 0, "Study DSA")] {
            let s = cal.date(bySettingHour: h, minute: m, second: 0, of: tm)!
            context.insert(Block(title: t, start: s, end: s.addingTimeInterval(t == "Deep work" ? 5400 : 3600)))
        }
        try? context.save()
    }

    /// Adds two events to the simulator's calendar for tomorrow.
    static func seedCalendar() async {
        guard has("-seedCalendar") else { return }
        let store = EKEventStore()
        guard (try? await store.requestFullAccessToEvents()) == true, let cal = store.defaultCalendarForNewEvents else { return }
        let tm = Calendar.current.tomorrow()
        for (h, m, len, t) in [(9, 0, 75, "CSC341 lecture"), (13, 0, 60, "Lunch with Ali")] {
            let e = EKEvent(eventStore: store)
            e.calendar = cal
            e.title = t
            e.startDate = Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: tm)!
            e.endDate = e.startDate.addingTimeInterval(Double(len) * 60)
            try? store.save(e, span: .thisEvent, commit: true)
        }
        CalendarSync.shared.showEvents = true
        CalendarSync.shared.writeBlocks = true
        await CalendarSync.shared.requestAccess()
    }
}
#endif
