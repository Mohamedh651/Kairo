import Foundation
import SwiftData
import UIKit
import AppTrackingTransparency
import GoogleMobileAds

/// Google AdMob ads.
/// - Rewarded: the user chooses to watch one for coins. Up to 5 a day.
/// - Pop-up (interstitial): only at natural stopping points. At most 1 every
///   10 minutes and 3 a day, none in the first 3 days, never for Pro.
@MainActor
@Observable
final class Ads {
    static let shared = Ads()

    /// Google's test ad units. Swap in your own from AdMob before release.
    enum Unit {
        static let rewarded = "ca-app-pub-3940256099942544/1712485313"
        static let interstitial = "ca-app-pub-3940256099942544/4411468910"
    }

    enum Limits {
        static let rewardedPerDay = 5
        static let rewardCoins = 25
        static let popupsPerDay = 3
        static let popupGap: TimeInterval = 10 * 60
        static let freeDays = 3
    }

    private(set) var rewardedReady = false
    private(set) var rewardedLoading = false
    @ObservationIgnored private var rewarded: RewardedAd?
    @ObservationIgnored private var interstitial: InterstitialAd?
    @ObservationIgnored private var started = false
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        if defaults.object(forKey: "ads.firstOpen") == nil { defaults.set(Date(), forKey: "ads.firstOpen") }
    }

    /// Asks about tracking once, then starts the SDK and preloads ads.
    func start() async {
        guard !started else { return }
        started = true
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-noAds") { return }
        #endif
        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            // the prompt only shows while the app is active
            try? await Task.sleep(for: .seconds(1))
            _ = await ATTrackingManager.requestTrackingAuthorization()
        }
        let config = MobileAds.shared.requestConfiguration
        config.maxAdContentRating = .parentalGuidance
        config.tagForChildDirectedTreatment = false
        _ = await MobileAds.shared.start()
        await loadRewarded()
        await loadInterstitial()
    }

    // MARK: rewarded (coins)

    var rewardedLeftToday: Int { max(0, Limits.rewardedPerDay - count("ads.rewarded")) }

    func rewardCoins(pro: Bool) -> Int { pro ? Limits.rewardCoins * 2 : Limits.rewardCoins }

    /// Shows a rewarded ad. Returns the coins earned (0 if the ad was skipped or unavailable).
    func showRewarded(pro: Bool, context: ModelContext) async -> Int {
        guard rewardedLeftToday > 0, let ad = rewarded, let root = Self.topController() else { return 0 }
        rewarded = nil
        rewardedReady = false
        let earned = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            let delegate = AdDelegate()
            var got = false
            delegate.onDismiss = { done.resume(returning: got); _ = delegate }
            ad.fullScreenContentDelegate = delegate
            ad.present(from: root) { got = true }
        }
        Task { await loadRewarded() }
        guard earned else { return 0 }
        bump("ads.rewarded")
        let coins = rewardCoins(pro: pro)
        Wallet.credit("ad:\(UUID().uuidString)", coins, "Watched an ad", in: context)
        try? context.save()
        return coins
    }

    private func loadRewarded() async {
        guard !rewardedLoading, rewarded == nil else { return }
        rewardedLoading = true
        rewarded = try? await RewardedAd.load(with: Unit.rewarded, request: Request())
        rewardedReady = rewarded != nil
        rewardedLoading = false
    }

    // MARK: pop-ups

    /// Call at a natural stopping point. Shows a pop-up only if every rule allows it.
    func maybeShowPopup(pro: Bool, busy: Bool) {
        guard canShowPopup(pro: pro, busy: busy), let ad = interstitial, let root = Self.topController() else { return }
        interstitial = nil
        defaults.set(Date(), forKey: "ads.lastPopup")
        bump("ads.popups")
        let delegate = AdDelegate()
        delegate.onDismiss = { [weak self] in _ = delegate; Task { await self?.loadInterstitial() } }
        ad.fullScreenContentDelegate = delegate
        ad.present(from: root)
    }

    func canShowPopup(pro: Bool, busy: Bool) -> Bool {
        guard started, !pro, !busy else { return false }
        let first = defaults.object(forKey: "ads.firstOpen") as? Date ?? .now
        guard Date().timeIntervalSince(first) >= Double(Limits.freeDays) * 86_400 else { return false }
        if let last = defaults.object(forKey: "ads.lastPopup") as? Date,
           Date().timeIntervalSince(last) < Limits.popupGap { return false }
        return count("ads.popups") < Limits.popupsPerDay
    }

    private func loadInterstitial() async {
        guard interstitial == nil else { return }
        interstitial = try? await InterstitialAd.load(with: Unit.interstitial, request: Request())
    }

    // MARK: daily counters

    private func dayKey(_ base: String) -> String {
        "\(base).\(Calendar.current.startOfDay(for: .now).timeIntervalSince1970)"
    }
    private func count(_ base: String) -> Int { defaults.integer(forKey: dayKey(base)) }
    private func bump(_ base: String) { defaults.set(count(base) + 1, forKey: dayKey(base)) }

    private static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

/// Tells us when a full-screen ad closes.
private final class AdDelegate: NSObject, FullScreenContentDelegate {
    var onDismiss: (() -> Void)?
    func adDidDismissFullScreenContent(_ ad: any FullScreenPresentingAd) { finish() }
    func ad(_ ad: any FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: any Error) { finish() }
    private func finish() { let f = onDismiss; onDismiss = nil; f?() }
}
