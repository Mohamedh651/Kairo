import Foundation
import StoreKit
import SwiftData

/// In-app purchases: coin packs (consumable) and Lumro Pro (subscription).
@MainActor
@Observable
final class Store {
    static let shared = Store()

    enum ID {
        static let coinsSmall = "com.mohamedhassan.lumro.coins.small"
        static let coinsMedium = "com.mohamedhassan.lumro.coins.medium"
        static let coinsLarge = "com.mohamedhassan.lumro.coins.large"
        static let proMonthly = "com.mohamedhassan.lumro.pro.monthly"
        static let proYearly = "com.mohamedhassan.lumro.pro.yearly"
        static let proLifetime = "com.mohamedhassan.lumro.pro.lifetime"
        static let all = [coinsSmall, coinsMedium, coinsLarge, proMonthly, proYearly, proLifetime]
    }

    /// Coins each pack gives.
    static let coinAmounts: [String: Int] = [ID.coinsSmall: 500, ID.coinsMedium: 3000, ID.coinsLarge: 7000]

    private(set) var products: [Product] = []
    private(set) var isPro = false
    private(set) var loading = false
    var message: String?

    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var updates: Task<Void, Never>?

    var coinPacks: [Product] { products.filter { Self.coinAmounts[$0.id] != nil }.sorted { $0.price < $1.price } }
    var proPlans: [Product] { products.filter { $0.type == .autoRenewable }.sorted { $0.price < $1.price } }
    var proMonthly: Product? { products.first { $0.id == ID.proMonthly } }
    var proYearly: Product? { products.first { $0.id == ID.proYearly } }
    var proLifetime: Product? { products.first { $0.id == ID.proLifetime } }

    /// Whether this Apple Account can still get the yearly plan's free trial.
    func trialAvailable() async -> Bool {
        guard let sub = proYearly?.subscription, sub.introductoryOffer?.paymentMode == .freeTrial else { return false }
        return await sub.isEligibleForIntroOffer
    }

    func start(_ context: ModelContext) async {
        guard self.context == nil else { return }
        self.context = context
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
        await loadProducts()
        await refreshEntitlements()
        // credit any coin packs that finished while the app was closed
        for await result in Transaction.unfinished { await handle(result) }
    }

    func loadProducts() async {
        loading = true
        defer { loading = false }
        do {
            products = try await Product.products(for: ID.all)
        } catch {
            message = "The store isn't available right now."
        }
    }

    func buy(_ product: Product) async {
        message = nil
        do {
            switch try await product.purchase() {
            case .success(let result): await handle(result)
            case .pending: message = "Waiting for approval."
            case .userCancelled: break
            @unknown default: break
            }
        } catch {
            message = "That purchase didn't go through. Try again."
        }
    }

    func restore() async {
        message = nil
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            message = isPro ? "Pro restored." : "Purchases restored. No active Pro subscription was found."
        } catch {
            message = "Couldn't reach the App Store. Try again."
        }
    }

    // MARK: private

    private func handle(_ result: VerificationResult<Transaction>) async {
        // only trust purchases Apple has signed
        guard case .verified(let tx) = result else { return }
        if let coins = Self.coinAmounts[tx.productID], tx.revocationDate == nil, let context {
            Wallet.credit("iap:\(tx.id)", coins, "Bought \(coins) coins", in: context)
            try? context.save()
        }
        await tx.finish()
        await refreshEntitlements()
    }

    private func refreshEntitlements() async {
        var pro = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, tx.revocationDate == nil,
               tx.productType == .autoRenewable || tx.productID == ID.proLifetime {
                pro = true
            }
        }
        isPro = pro
    }
}
