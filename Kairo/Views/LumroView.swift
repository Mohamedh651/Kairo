import SwiftUI
import SwiftData
import StoreKit

/// The Lumro tab: your spirit, its level, coins, and the shop.
struct LumroView: View {
    @Environment(AppModel.self) private var model
    @Environment(Store.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \Block.start) private var blocks: [Block]
    @Query private var plans: [DayPlan]
    @Query private var coins: [CoinEntry]
    @Query private var owned: [OwnedItem]
    @Query private var frozen: [FrozenDay]
    @State private var appearance = Appearance.shared
    @State private var category: ShopCategory = .head
    @State private var showCoins = false
    @State private var showPro = false
    @State private var error: String?

    private var streak: StreakSummary {
        Streaks.summary(plans: plans, blocks: blocks, frozen: Set(frozen.map(\.day)), now: model.now)
    }
    private var level: SpiritLevel { SpiritLevel(streak: streak.current) }
    private var balance: Int { Wallet.balance(coins) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader(eyebrow: "Your spirit", title: "Lumro", subtitle: levelLine) {
                        Button { showCoins = true } label: { CoinPill(amount: balance) }
                            .buttonStyle(.plain)
                    }
                    SpiritStage(level: level, mood: Mood.current(blocks: blocks, streak: streak, now: model.now), interactive: true)
                    Text("Tap Lumro to say hi. Drag it, or hold for a spin.")
                        .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    levelBar
                    if !store.isPro { proBanner }
                    shop
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
            .roomBackground()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showCoins) { CoinStoreView() }
            .sheet(isPresented: $showPro) { ProView() }
            .alert("Can't buy that", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
        }
    }

    private var levelLine: String {
        if let next = level.nextAt {
            let left = next - streak.current
            return "\(level.name) · \(left) \(left == 1 ? "day" : "days") to \(SpiritLevel(streak: next).name)"
        }
        return "\(level.name) · fully grown"
    }

    private var levelBar: some View {
        let start = [0, 3, 7, 21][level.rawValue]
        let end = level.nextAt ?? start
        let progress = end > start ? Double(streak.current - start) / Double(end - start) : 1
        return HStack(spacing: 6) {
            ForEach(SpiritLevel.allCases, id: \.self) { l in
                VStack(spacing: 4) {
                    Capsule()
                        .fill(Color(.tertiarySystemFill))
                        .overlay(alignment: .leading) {
                            GeometryReader { g in
                                Capsule().fill(Color(.label))
                                    .frame(width: l.rawValue < level.rawValue ? g.size.width
                                           : l == level ? g.size.width * progress : 0)
                            }
                        }
                        .frame(height: 5)
                    Text(l.name).font(.caption2.weight(l == level ? .bold : .regular))
                        .foregroundStyle(l == level ? .primary : .secondary)
                }
            }
        }
    }

    private var proBanner: some View {
        Button { showPro = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lumro Pro").font(.headline)
                    Text("No pop-up ads, 1.5x coins, Pro-only looks, your own alarm sound").font(.footnote).opacity(0.75)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color(.label)))
            .foregroundStyle(Color(.systemBackground))
        }
        .buttonStyle(.plain)
    }

    private var shop: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Shop").font(.title3.bold()).padding(.top, 6)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ShopCategory.allCases) { c in
                        Button {
                            withAnimation(.snappy) { category = c }
                        } label: {
                            Label(c.title, systemImage: c.icon)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Capsule().fill(category == c ? Color(.label) : Theme.card))
                                .foregroundStyle(category == c ? Color(.systemBackground) : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.horizontal, -20)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(Catalog.items(in: category)) { item in
                    ShopCard(item: item,
                             owned: Wallet.owns(item.id, owned: owned, pro: store.isPro),
                             equipped: appearance.isEquipped(item),
                             freezeHeld: Wallet.freezesHeld(in: context) > 0,
                             action: { tap(item) })
                }
            }
            Text("Coins come from showing up: +\(Rewards.perBlock) for each block, +\(Rewards.onTime) when you start within 2 minutes, +\(Rewards.fullDay) for a full day, +\(Rewards.weekStreak) every 7-day streak.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func tap(_ item: ShopItem) {
        let has = Wallet.owns(item.id, owned: owned, pro: store.isPro)
        if item.category == .extras {
            if item.id == Catalog.customSoundID && has { return }
            buy(item)
        } else if has {
            appearance.equip(item)
            UISelectionFeedbackGenerator().selectionChanged()
        } else if item.proOnly {
            showPro = true
        } else {
            buy(item)
        }
    }

    private func buy(_ item: ShopItem) {
        do {
            try Wallet.buy(item, pro: store.isPro, in: context)
            appearance.equip(item)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch Wallet.BuyError.notEnough(let n) {
            error = Wallet.BuyError.notEnough(n).localizedDescription
        } catch {
            self.error = error.localizedDescription
        }
    }
}

enum Mood {
    static func current(blocks: [Block], streak: StreakSummary, now: Date) -> SpiritMood {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-happy") { return .happy }
        #endif
        let today = blocks.filter { Calendar.current.isDate($0.day, inSameDayAs: now) }
        if streak.brokenToday || today.contains(where: { $0.status(at: now) == .missed }) { return .sleepy }
        if streak.todayComplete || today.contains(where: { ($0.completedAt ?? .distantPast) > now.addingTimeInterval(-2 * 3600) }) {
            return .happy
        }
        return .calm
    }
}

struct CoinPill: View {
    let amount: Int
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "circle.hexagongrid.fill").foregroundStyle(.yellow)
            Text("\(amount)").monospacedDigit().contentTransition(.numericText())
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Capsule().fill(Theme.card))
        .accessibilityLabel("\(amount) coins")
    }
}

struct ShopCard: View {
    let item: ShopItem
    let owned: Bool
    let equipped: Bool
    let freezeHeld: Bool
    let action: () -> Void
    @State private var appearance = Appearance.shared

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                preview
                    .frame(maxWidth: .infinity)
                    .frame(height: 104)
                    .clipped()
                    .background(RoundedRectangle(cornerRadius: 14).fill(previewBackground))
                Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                status
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(equipped ? Color(.label) : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var preview: some View {
        switch item.category {
        case .head, .face, .outfit, .hands, .feet:
            // try it on over what Lumro already wears
            SpiritView(level: .blaze, mood: .calm, color: Appearance.spiritColor(appearance.color),
                       outfit: appearance.outfit.with(item), size: 96, animated: false)
        case .colors:
            SpiritView(level: .blaze, mood: .happy, color: Appearance.spiritColor(item.id),
                       outfit: appearance.outfit, size: 96, animated: false)
        case .rooms:
            EmptyView()
        case .extras:
            Image(systemName: item.symbol).font(.system(size: 30)).foregroundStyle(.white)
        }
    }

    private var previewBackground: AnyShapeStyle {
        let id = item.category == .rooms ? item.id : appearance.room
        let (top, bottom) = Appearance.roomColors(id == "room.system" && item.category != .rooms ? "room.night" : id)
        return AnyShapeStyle(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
    }

    @ViewBuilder private var status: some View {
        if item.id == Catalog.freezeID {
            Text(freezeHeld ? "You have 1" : "\(item.price) coins")
                .font(.caption.weight(.semibold)).foregroundStyle(freezeHeld ? .green : .secondary)
        } else if equipped {
            Label(item.category == .rooms ? "Using" : "Wearing", systemImage: "checkmark").font(.caption.weight(.semibold))
        } else if owned {
            Text(item.category == .extras ? "Unlocked" : "Owned · tap to use").font(.caption).foregroundStyle(.secondary)
        } else if item.proOnly {
            Label("Pro", systemImage: "sparkles").font(.caption.weight(.semibold))
        } else {
            HStack(spacing: 4) {
                Image(systemName: "circle.hexagongrid.fill").foregroundStyle(.yellow)
                Text("\(item.price)")
            }
            .font(.caption.weight(.semibold))
        }
    }
}

// MARK: buying coins and Pro

struct CoinStoreView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var ads = Ads.shared
    @State private var watching = false
    @State private var earned: Int?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: "play.rectangle.fill").foregroundStyle(.yellow).font(.title2)
                        VStack(alignment: .leading) {
                            Text("Watch an ad").font(.headline)
                            Text(ads.rewardedLeftToday > 0
                                 ? "\(ads.rewardedLeftToday) left today"
                                 : "Come back tomorrow for more")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            watching = true
                            Task {
                                let n = await ads.showRewarded(pro: store.isPro, context: context)
                                earned = n > 0 ? n : nil
                                watching = false
                            }
                        } label: {
                            if watching || (ads.rewardedLoading && !ads.rewardedReady) {
                                ProgressView().tint(.black)
                            } else {
                                Text("+\(ads.rewardCoins(pro: store.isPro))").fontWeight(.semibold).foregroundStyle(.black)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.yellow)
                        .disabled(!ads.rewardedReady || ads.rewardedLeftToday == 0 || watching)
                    }
                } footer: {
                    if let earned { Text("+\(earned) coins added.") }
                }
                Section {
                    if store.coinPacks.isEmpty {
                        Text(store.loading ? "Loading…" : "Coin packs aren't available right now.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.coinPacks) { p in
                        HStack {
                            Image(systemName: "circle.hexagongrid.fill").foregroundStyle(.yellow).font(.title2)
                            VStack(alignment: .leading) {
                                Text("\(Store.coinAmounts[p.id] ?? 0) coins").font(.headline)
                                Text(p.description).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(p.displayPrice) { Task { await store.buy(p) } }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                } footer: {
                    Text("The best way to earn coins is free: show up to your blocks.")
                }
                if let m = store.message { Section { Text(m) } }
            }
            .navigationTitle("Get coins")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ProView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var choice: Plan = .yearly
    @State private var trial = false
    @State private var buying = false

    enum Plan { case yearly, monthly, lifetime }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SpiritStage(level: .star, mood: .happy, height: 180)
                    Text("Lumro Pro").font(.largeTitle.bold())
                    VStack(alignment: .leading, spacing: 12) {
                        perk("circle.hexagongrid.fill", "1.5x coins every time you show up")
                        perk("sparkles", "Pro-only looks: Star clip, Aurora color, Gold hour room")
                        perk("music.note", "Use your own alarm sound")
                        perk("chart.bar.xaxis", "30-day stats")
                        perk("nosign", "No pop-up ads")
                        perk("play.rectangle.fill", "Double coins from coin ads")
                    }
                    if store.isPro {
                        Label("You're Pro. Thank you.", systemImage: "checkmark.seal.fill").font(.headline)
                    } else if let yearly = store.proYearly {
                        VStack(spacing: 10) {
                            planRow(.yearly, title: "Yearly", price: "\(yearly.displayPrice) / year",
                                    detail: perMonth(yearly).map { "\($0) / month, billed yearly" },
                                    badge: savings.map { "Save \($0)%" } ?? "Best value")
                            if let m = store.proMonthly {
                                planRow(.monthly, title: "Monthly", price: "\(m.displayPrice) / month", detail: nil, badge: nil)
                            }
                            if let l = store.proLifetime {
                                planRow(.lifetime, title: "Lifetime", price: l.displayPrice, detail: "Pay once, Pro forever", badge: nil)
                            }
                        }
                        Button { Task { await buy() } } label: {
                            Text(buttonTitle)
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(16)
                                .background(RoundedRectangle(cornerRadius: 16).fill(Color(.label)))
                                .foregroundStyle(Color(.systemBackground))
                        }
                        .buttonStyle(.plain)
                        .disabled(buying)
                        Text(fineLine).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    } else {
                        Text(store.loading ? "Loading…" : "Pro isn't available right now.").foregroundStyle(.secondary)
                    }
                    if let m = store.message { Text(m).font(.footnote) }
                    Button("Restore purchases") { Task { await store.restore() } }.font(.subheadline)
                    Text("Yearly and Monthly renew automatically until you cancel. Cancel anytime in Settings → Apple Account → Subscriptions, at least 24 hours before the period ends. If you start a free trial, cancel at least 24 hours before it ends to avoid being charged. Payment is charged to your Apple Account. Lifetime is a one-time purchase.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 16) {
                        Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                        Link("Privacy Policy", destination: Legal.privacyURL)
                    }
                    .font(.caption)
                }
                .padding(20)
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { trial = await store.trialAvailable() }
        }
    }

    private func planRow(_ plan: Plan, title: String, price: String, detail: String?, badge: String?) -> some View {
        let on = choice == plan
        return Button { choice = plan } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title).font(.headline)
                        if let badge {
                            Text(badge).font(.caption2.weight(.bold))
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Capsule().fill(Color(.label)))
                                .foregroundStyle(Color(.systemBackground))
                        }
                    }
                    if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
                    if plan == .yearly && trial { Text("7 days free, then \(price)").font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer()
                Text(price).font(.subheadline.weight(.semibold))
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Color(.label) : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    private var selected: Product? {
        switch choice {
        case .yearly: store.proYearly
        case .monthly: store.proMonthly
        case .lifetime: store.proLifetime
        }
    }

    private var buttonTitle: String {
        switch choice {
        case .yearly: trial ? "Start 7-day free trial" : "Get Pro yearly"
        case .monthly: "Get Pro monthly"
        case .lifetime: "Buy Pro forever"
        }
    }

    private var fineLine: String {
        switch choice {
        case .yearly:
            let p = store.proYearly?.displayPrice ?? ""
            return trial ? "Free for 7 days, then \(p) a year. Cancel anytime." : "\(p) a year. Cancel anytime."
        case .monthly: return "\(store.proMonthly?.displayPrice ?? "") a month. Cancel anytime."
        case .lifetime: return "One payment. No subscription."
        }
    }

    /// How much cheaper yearly is than 12 months of monthly, as a whole percent.
    private var savings: Int? {
        guard let y = store.proYearly?.price, let m = store.proMonthly?.price, m > 0 else { return nil }
        let pct = (1 - NSDecimalNumber(decimal: y).doubleValue / (NSDecimalNumber(decimal: m).doubleValue * 12)) * 100
        return pct >= 1 ? Int(pct.rounded()) : nil
    }

    private func perMonth(_ p: Product) -> String? {
        (p.price / 12).formatted(p.priceFormatStyle)
    }

    private func buy() async {
        guard let p = selected else { return }
        buying = true
        await store.buy(p)
        buying = false
    }

    private func perk(_ icon: String, _ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: icon).frame(width: 24) }
    }
}

enum Legal {
    static let privacyURL = URL(string: "https://github.com/Mohamedh651/Kairo/blob/main/PRIVACY.md")!
}

// MARK: reward celebration

struct CelebrationView: View {
    let reward: Reward
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Query private var blocks: [Block]
    @Query private var plans: [DayPlan]
    @Query private var frozen: [FrozenDay]
    @State private var shown = false

    var body: some View {
        let streak = Streaks.summary(plans: plans, blocks: blocks, frozen: Set(frozen.map(\.day)), now: model.now)
        VStack(spacing: 16) {
            SpiritStage(level: SpiritLevel(streak: streak.current), mood: .happy, height: 230, interactive: true)
            Text("+\(reward.coins) coins")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .scaleEffect(shown ? 1 : 0.6)
                .opacity(shown ? 1 : 0)
            VStack(spacing: 4) {
                ForEach(reward.lines, id: \.self) { Text($0).font(.subheadline).foregroundStyle(.secondary) }
            }
            PrimaryButton(title: "Keep going") { dismiss(); showPopupSoon(model) }
        }
        .padding(20)
        .presentationDetents([.medium, .large])
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6).delay(0.15)) { shown = true }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}
