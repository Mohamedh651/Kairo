import Foundation

/// Streak math. A day counts when its plan was locked before the day began
/// and every block on it was proven.
struct StreakSummary: Equatable {
    var current = 0
    var longest = 0
    var todayComplete = false
    var brokenToday = false
}

struct DayResult: Identifiable, Equatable {
    var id: Date { day }
    let day: Date
    let planned: Int
    let done: Int
}

enum Streaks {
    enum DayState { case counts, pending, broken }

    static func state(of day: Date, plans: [Date: DayPlan], blocks: [Date: [Block]], now: Date) -> DayState {
        let today = Calendar.current.startOfDay(for: now)
        if day > today { return .pending }
        guard let plan = plans[day], plan.lockedInTime else { return .broken }
        let list = blocks[day] ?? []
        if list.isEmpty { return .broken }
        if list.contains(where: { $0.status(at: now) == .missed }) { return .broken }
        if list.allSatisfy(\.isDone) { return .counts }
        return .pending
    }

    static func summary(plans: [DayPlan], blocks: [Block], frozen: Set<Date> = [], now: Date = .now) -> StreakSummary {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let planMap = Dictionary(plans.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        let blockMap = Dictionary(grouping: blocks, by: \.day)

        // streaks start the first day that had a locked plan
        guard let first = plans.filter(\.lockedInTime).map(\.day).min(), first <= today else {
            return StreakSummary()
        }
        // frozen days neither count nor break
        func st(_ d: Date) -> DayState {
            if frozen.contains(d) && d < today { return .pending }
            return state(of: d, plans: planMap, blocks: blockMap, now: now)
        }

        var s = StreakSummary()
        let todayState = st(today)
        s.todayComplete = todayState == .counts
        s.brokenToday = todayState == .broken

        if todayState != .broken {
            var d = todayState == .counts ? today : cal.date(byAdding: .day, value: -1, to: today)!
            while d >= first {
                let x = st(d)
                if x == .counts { s.current += 1 } else if !frozen.contains(d) { break }
                d = cal.date(byAdding: .day, value: -1, to: d)!
            }
        }

        var run = 0
        var d = first
        while d <= today {
            switch st(d) {
            case .counts: run += 1; s.longest = max(s.longest, run)
            case .pending: break
            case .broken: run = 0
            }
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        s.longest = max(s.longest, s.current)
        return s
    }

    static func lastDays(_ n: Int, blocks: [Block], now: Date = .now) -> [DayResult] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let map = Dictionary(grouping: blocks, by: \.day)
        return (0..<n).reversed().map { i in
            let d = cal.date(byAdding: .day, value: -i, to: today)!
            let list = map[d] ?? []
            return DayResult(day: d, planned: list.count, done: list.filter(\.isDone).count)
        }
    }
}
