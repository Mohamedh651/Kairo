import Foundation
import SwiftUI
import SwiftData
import UserNotifications

/// Runs the clock: rings when a block starts, ends locks, tracks misses.
@MainActor
@Observable
final class AppModel {
    var now = Date()
    var ringingBlockID: UUID?
    var proofBlockID: UUID?
    var reward: Reward?

    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var reportedMisses: Set<UUID> = []
    @ObservationIgnored private var lastStreak = 0
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var scheduling: Task<Void, Never>?

    @ObservationIgnored @AppStorage("loudMode") var loudMode = true

    func attach(_ context: ModelContext) {
        guard self.context == nil else { return }
        self.context = context
        AlarmRouter.shared.provenCheck = { [weak self] id in
            guard let ctx = self?.context else { return false }
            return PlanStore.block(id: id, in: ctx)?.isDone ?? false
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { self.tick() }
        }
        RunLoop.main.add(timer!, forMode: .common)
        lastStreak = streak().current
        tick()
        Task { await refreshSchedule() }
    }

    /// Runs one reschedule at a time so alarms never double up.
    func refreshSchedule() async {
        let previous = scheduling
        let task = Task { @MainActor in
            await previous?.value
            guard let context = self.context else { return }
            self.applyFreeze()
            await self.syncGroupBlocks()
            await AlarmScheduler.rescheduleAll(in: context)
            self.syncCalendar()
            self.updateArmState()
        }
        scheduling = task
        await task.value
    }

    func streak() -> StreakSummary {
        guard let context else { return StreakSummary() }
        return Streaks.summary(plans: PlanStore.allPlans(in: context), blocks: PlanStore.allBlocks(in: context),
                               frozen: frozenDays(), now: now)
    }

    // MARK: clock

    func tick() {
        now = Date()
        guard let context else { return }

        if let id = AlarmRouter.shared.requestedBlockID {
            AlarmRouter.shared.requestedBlockID = nil
            // only open proof for a live block, or one starting within 15 min
            if let b = PlanStore.block(id: id, in: context), !b.isDone,
               b.status(at: now) == .active || (b.status(at: now) == .upcoming && b.start.timeIntervalSince(now) <= 15 * 60) {
                proofBlockID = id
            }
        }

        let today = PlanStore.blocks(on: now, in: context)
        let locked = PlanStore.plan(for: now, in: context)?.isLocked ?? false

        // ring for the active, unproven block
        if locked, let active = today.first(where: { $0.status(at: now) == .active }) {
            if ringingBlockID != active.id {
                ringingBlockID = active.id
                proofBlockID = active.id
                AlarmSound.shared.ring()
            }
        } else if ringingBlockID != nil {
            stopRinging()
        }

        // release app locks when a proven block ends
        for b in today where b.shieldActive && now >= b.end {
            b.shieldActive = false
            AppLock.shared.unlockAll()
        }

        // missed blocks
        for b in today where b.status(at: now) == .missed && !reportedMisses.contains(b.id) {
            reportedMisses.insert(b.id)
            if b.isGroup { Task { await Social.shared.backend?.reportMissed(block: b) } }
        }

        // streak broken
        ticks += 1
        if ticks % 30 == 0 {
            let s = streak()
            if s.current == 0 && lastStreak > 0 {
                let prev = lastStreak
                Task { await Social.shared.backend?.reportStreakBroken(previous: prev) }
            }
            lastStreak = s.current
            updateArmState()
        }
    }

    /// Mirrors locked blocks for today and tomorrow into the Kairo calendar.
    func syncCalendar() {
        guard let context else { return }
        let days = [Calendar.current.startOfDay(for: .now), Calendar.current.tomorrow()]
        let blocks = days.flatMap { day -> [Block] in
            guard PlanStore.plan(for: day, in: context)?.isLocked == true else { return [] }
            return PlanStore.blocks(on: day, in: context)
        }
        CalendarSync.shared.syncOut(blocks)
    }

    func frozenDays() -> Set<Date> {
        guard let context else { return [] }
        return Set(((try? context.fetch(FetchDescriptor<FrozenDay>())) ?? []).map(\.day))
    }

    /// Uses a held streak freeze if yesterday broke the streak.
    func applyFreeze() {
        guard let context else { return }
        Wallet.applyFreezeIfNeeded(plans: PlanStore.allPlans(in: context), blocks: PlanStore.allBlocks(in: context),
                                   frozen: frozenDays(), in: context)
    }

    func stopRinging() {
        ringingBlockID = nil
        AlarmSound.shared.stopRinging()
        updateArmState()
    }

    /// Keeps the in-app alarm alive while a block is coming up today.
    func updateArmState() {
        guard let context else { return }
        let upcoming = PlanStore.alarmableBlocks(in: context, now: now)
            .contains { $0.start.timeIntervalSince(now) < 18 * 3600 }
        if loudMode && upcoming { AlarmSound.shared.arm() } else { AlarmSound.shared.disarm() }
    }

    // MARK: proof

    func complete(_ block: Block, kind: ProofKind, text: String?, image: Data?, share: Bool) {
        block.completedAt = .now
        block.proofKindRaw = kind.rawValue
        block.proofText = text
        block.proofImage = image
        block.sharedProof = share
        try? context?.save()

        AlarmScheduler.cancel(blockID: block.id)
        if ringingBlockID == block.id { stopRinging() }
        proofBlockID = nil
        AppLock.shared.lock(for: block)
        scheduleEndNotice(block)
        syncCalendar()

        // coins
        if let context {
            let day = PlanStore.blocks(on: block.day, in: context)
            let plan = PlanStore.plan(for: block.day, in: context)
            let full = plan?.lockedInTime == true && day.allSatisfy(\.isDone)
            let r = Wallet.reward(for: block, streak: streak().current, dayComplete: full,
                                  pro: Store.shared.isPro, in: context)
            // wait for the proof screen to close before celebrating
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                self.reward = r
            }
        }
        if block.isGroup || share || !Social.shared.friends.isEmpty {
            Task { try? await Social.shared.backend?.postCheckIn(block: block, kind: kind, share: share) }
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func scheduleEndNotice(_ b: Block) {
        guard b.shieldActive, b.end > .now else { return }
        let c = UNMutableNotificationContent()
        c.title = "\(b.title) is done"
        c.body = "Nice work. Your apps are unlocked."
        c.sound = .default
        let t = UNTimeIntervalNotificationTrigger(timeInterval: b.end.timeIntervalSinceNow, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "kairo.end.\(b.id)", content: c, trigger: t))
    }

    // MARK: groups

    /// Pulls shared group blocks into the local plan.
    func syncGroupBlocks() async {
        guard let context, let backend = Social.shared.backend else { return }
        for day in [Calendar.current.startOfDay(for: .now), Calendar.current.tomorrow()] {
            let remote = await backend.groupBlocks(for: day)
            let local = PlanStore.blocks(on: day, in: context)
            for r in remote where !local.contains(where: { $0.remoteID == r.key }) {
                // ignore malformed blocks: wrong day, backwards, or over 12 hours
                guard Calendar.current.isDate(r.start, inSameDayAs: day), r.end > r.start,
                      r.end.timeIntervalSince(r.start) <= 12 * 3600 else { continue }
                let b = Block(title: r.title, start: r.start, end: r.end)
                b.groupID = r.groupID
                b.groupName = r.groupName
                b.remoteID = r.key
                context.insert(b)
                _ = PlanStore.plan(for: day, in: context, create: true)
            }
        }
        try? context.save()
    }
}
