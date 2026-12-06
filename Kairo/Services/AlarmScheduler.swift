import Foundation
import SwiftUI
import SwiftData
import AlarmKit
import AppIntents
@preconcurrency import UserNotifications

nonisolated struct KairoAlarmMetadata: AlarmMetadata {
    var blockID: String
}

/// Layers 2 and 3 of the alarm: AlarmKit system alarms and a backup notification chain.
@MainActor
enum AlarmScheduler {
    private static let mapKey = "kairo.alarmIDs"
    private static let notifPrefix = "kairo."
    /// Seconds after a block starts that backup notifications fire.
    static let chainOffsets: [TimeInterval] = [0, 20, 40, 60, 90, 120, 180, 240, 300, 420, 600, 900]
    private static let notificationBudget = 60

    // MARK: permissions

    static func requestPermissions() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        _ = try? await AlarmManager.shared.requestAuthorization()
    }

    static var alarmKitAuthorized: Bool {
        AlarmManager.shared.authorizationState == .authorized
    }

    // MARK: schedule everything

    static func rescheduleAll(in context: ModelContext, now: Date = .now) async {
        await cancelEverything()
        let blocks = PlanStore.alarmableBlocks(in: context, now: now).sorted { $0.start < $1.start }

        var budget = notificationBudget
        for b in blocks {
            if b.start > now {
                await scheduleSystemAlarm(blockID: b.id, title: b.title, at: b.start)
            }
            budget -= scheduleChain(for: b, now: now, budget: budget)
        }
    }

    /// Re-rings a block in 60 seconds when the alarm is stopped without proof.
    static func rearm(blockID: UUID, title: String) async {
        await scheduleSystemAlarm(blockID: blockID, title: title, at: .now.addingTimeInterval(60))
    }

    static func cancel(blockID: UUID) {
        var map = alarmMap
        for id in map[blockID.uuidString] ?? [] {
            try? AlarmManager.shared.cancel(id: id)
            try? AlarmManager.shared.stop(id: id)
        }
        map[blockID.uuidString] = nil
        alarmMap = map

        let center = UNUserNotificationCenter.current()
        let ids = chainOffsets.indices.map { "\(notifPrefix)\(blockID.uuidString).\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    // MARK: layer 2: AlarmKit

    private static func scheduleSystemAlarm(blockID: UUID, title: String, at date: Date) async {
        guard alarmKitAuthorized else { return }
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: title),
            secondaryButton: AlarmButton(text: "Prove it", textColor: .white, systemImageName: "camera.fill"),
            secondaryButtonBehavior: .custom
        )
        let attributes = AlarmAttributes<KairoAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: KairoAlarmMetadata(blockID: blockID.uuidString),
            tintColor: .black
        )
        let config = AlarmManager.AlarmConfiguration<KairoAlarmMetadata>(
            schedule: .fixed(date),
            attributes: attributes,
            stopIntent: AlarmStoppedIntent(blockID: blockID, title: title),
            secondaryIntent: ProveItIntent(blockID: blockID),
            sound: AlarmTones.shared.alertSound
        )
        let alarmID = UUID()
        do {
            _ = try await AlarmManager.shared.schedule(id: alarmID, configuration: config)
            var map = alarmMap
            map[blockID.uuidString, default: []].append(alarmID)
            alarmMap = map
        } catch {
            print("Lumro: alarm schedule failed: \(error)")
        }
    }

    // MARK: layer 3: notification chain

    @discardableResult
    private static func scheduleChain(for b: Block, now: Date, budget: Int) -> Int {
        guard budget > 0 else { return 0 }
        let center = UNUserNotificationCenter.current()
        var used = 0
        for (i, offset) in chainOffsets.enumerated() where used < budget {
            let fire = b.start.addingTimeInterval(offset)
            guard fire > now.addingTimeInterval(1), fire < b.end else { continue }
            let content = UNMutableNotificationContent()
            content.title = i == 0 ? "\(b.title) starts now" : "\(b.title) is waiting"
            content.body = i == 0
                ? "Open Lumro and show you've started."
                : "The alarm keeps going until you prove you've started."
            content.sound = AlarmTones.shared.notificationSound
            content.interruptionLevel = .timeSensitive
            content.userInfo = ["blockID": b.id.uuidString]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: fire.timeIntervalSince(now), repeats: false)
            center.add(UNNotificationRequest(identifier: "\(notifPrefix)\(b.id.uuidString).\(i)", content: content, trigger: trigger))
            used += 1
        }
        return used
    }

    // MARK: helpers

    private static func cancelEverything() async {
        for alarm in (try? AlarmManager.shared.alarms) ?? [] {
            try? AlarmManager.shared.cancel(id: alarm.id)
        }
        alarmMap = [:]
        // wait for removal so it can't delete the new chain
        let center = UNUserNotificationCenter.current()
        let prefix = notifPrefix
        let ids = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(prefix) && !$0.hasPrefix("kairo.end.") }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    private static var alarmMap: [String: [UUID]] {
        get {
            guard let data = UserDefaults.standard.data(forKey: mapKey),
                  let m = try? JSONDecoder().decode([String: [UUID]].self, from: data) else { return [:] }
            return m
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: mapKey)
        }
    }
}

// MARK: intents run from the system alarm

/// "Prove it" button: opens Kairo on the proof screen.
struct ProveItIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Prove you've started"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Block ID") var blockID: String

    init() { blockID = "" }
    init(blockID: UUID) { self.blockID = blockID.uuidString }

    func perform() async throws -> some IntentResult {
        await AlarmRouter.shared.open(blockID: UUID(uuidString: blockID))
        return .result()
    }
}

/// "Stop" button: stopping without proof re-arms the alarm and opens Kairo.
struct AlarmStoppedIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Alarm stopped"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Block ID") var blockID: String
    @Parameter(title: "Title") var blockTitle: String

    init() { blockID = ""; blockTitle = "" }
    init(blockID: UUID, title: String) {
        self.blockID = blockID.uuidString
        self.blockTitle = title
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: blockID), !(await AlarmRouter.shared.isProven(id)) {
            await AlarmScheduler.rearm(blockID: id, title: blockTitle)
        }
        await AlarmRouter.shared.open(blockID: UUID(uuidString: blockID))
        return .result()
    }
}

/// Hands a block from an alarm or notification to the UI.
@MainActor
@Observable
final class AlarmRouter {
    static let shared = AlarmRouter()
    var requestedBlockID: UUID?
    /// Set by the app so intents can check proof without their own database.
    var provenCheck: ((UUID) -> Bool)?

    func open(blockID: UUID?) {
        guard let blockID else { return }
        requestedBlockID = blockID
    }

    func isProven(_ id: UUID) -> Bool { provenCheck?(id) ?? false }
}
