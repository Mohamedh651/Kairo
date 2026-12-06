import Foundation
import SwiftData

/// Reads and writes plans and blocks.
@MainActor
enum PlanStore {
    static func plan(for day: Date, in context: ModelContext, create: Bool = false) -> DayPlan? {
        let start = Calendar.current.startOfDay(for: day)
        let fd = FetchDescriptor<DayPlan>(predicate: #Predicate { $0.day == start })
        if let found = try? context.fetch(fd).first { return found }
        guard create else { return nil }
        let p = DayPlan(day: start)
        context.insert(p)
        return p
    }

    static func blocks(on day: Date, in context: ModelContext) -> [Block] {
        let start = Calendar.current.startOfDay(for: day)
        let fd = FetchDescriptor<Block>(
            predicate: #Predicate { $0.day == start },
            sortBy: [SortDescriptor(\.start)]
        )
        return (try? context.fetch(fd)) ?? []
    }

    static func allBlocks(in context: ModelContext) -> [Block] {
        (try? context.fetch(FetchDescriptor<Block>(sortBy: [SortDescriptor(\.start)]))) ?? []
    }

    static func allPlans(in context: ModelContext) -> [DayPlan] {
        (try? context.fetch(FetchDescriptor<DayPlan>(sortBy: [SortDescriptor(\.day)]))) ?? []
    }

    static func block(id: UUID, in context: ModelContext) -> Block? {
        let fd = FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(fd).first
    }

    /// Blocks that still need an alarm: locked days, not done, not over.
    static func alarmableBlocks(in context: ModelContext, now: Date = .now) -> [Block] {
        let today = Calendar.current.startOfDay(for: now)
        let days = [today, Calendar.current.tomorrow(from: now)]
        return days.flatMap { day -> [Block] in
            guard let plan = plan(for: day, in: context), plan.isLocked else { return [] }
            return blocks(on: day, in: context).filter { !$0.isDone && $0.end > now }
        }
    }

    /// Checks for overlap with other blocks on the same day.
    static func overlaps(_ start: Date, _ end: Date, excluding id: UUID?, on day: Date, in context: ModelContext) -> Block? {
        blocks(on: day, in: context).first { b in
            b.id != id && start < b.end && b.start < end
        }
    }
}
