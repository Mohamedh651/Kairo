import SwiftUI
import SwiftData
import UserNotifications

@main
struct KairoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    let container: ModelContainer = {
        do {
            return try ModelContainer(for: Block.self, DayPlan.self, CoinEntry.self, OwnedItem.self, FrozenDay.self)
        } catch {
            fatalError("Lumro couldn't open its database: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(Social.shared)
                .environment(AppLock.shared)
                .environment(Store.shared)
                .tint(.primary)
        }
        .modelContainer(container)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        _ = Social.shared // sets up Firebase before anything uses it
        return true
    }

    // show alarm notifications even while Kairo is open
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.content.userInfo["blockID"] as? String
        await MainActor.run { AlarmRouter.shared.open(blockID: id.flatMap(UUID.init)) }
    }
}
