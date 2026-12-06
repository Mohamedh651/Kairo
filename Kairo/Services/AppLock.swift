import Foundation
import SwiftUI
import FamilyControls
import ManagedSettings

/// Per-block app locking with Apple's Screen Time APIs.
/// Needs the Family Controls entitlement (paid developer account). Without it,
/// authorization fails and Kairo hides the app picker.
@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()

    private let store = ManagedSettingsStore(named: .init("kairo.block"))
    private(set) var isAuthorized = false
    var lastError: String?

    private init() {
        isAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
    }

    func requestAuthorization() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            lastError = nil
        } catch {
            lastError = "App locking needs Screen Time permission. On builds without the Family Controls entitlement it isn't available yet."
        }
        isAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
    }

    /// Blocks everything except the block's allowed apps.
    func lock(for block: Block) {
        guard isAuthorized, let data = block.allowedAppsData,
              let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else { return }
        store.shield.applicationCategories = .all(except: selection.applicationTokens)
        store.shield.webDomainCategories = .all(except: selection.webDomainTokens)
        block.shieldActive = true
    }

    func unlockAll() {
        store.clearAllSettings()
    }

    static func encode(_ selection: FamilyActivitySelection) -> Data? {
        try? JSONEncoder().encode(selection)
    }

    static func decode(_ data: Data?) -> FamilyActivitySelection {
        guard let data, let s = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else {
            return FamilyActivitySelection()
        }
        return s
    }

    static func summary(_ data: Data?) -> String? {
        guard data != nil else { return nil }
        let s = decode(data)
        let n = s.applicationTokens.count + s.categoryTokens.count + s.webDomainTokens.count
        return n == 0 ? "All apps locked" : "\(n) allowed"
    }
}
