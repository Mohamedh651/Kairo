import Foundation
import SwiftData
import SwiftUI

/// One coin change. `key` makes each reward or purchase count only once.
@Model
final class CoinEntry {
    @Attribute(.unique) var key: String = ""
    var amount: Int = 0
    var note: String = ""
    var date: Date = Date()

    init(key: String, amount: Int, note: String) {
        self.key = key
        self.amount = amount
        self.note = note
    }
}

/// A shop item the user owns.
@Model
final class OwnedItem {
    @Attribute(.unique) var itemID: String = ""
    var acquiredAt: Date = Date()
    init(itemID: String) { self.itemID = itemID }
}

/// A day protected by a streak freeze.
@Model
final class FrozenDay {
    @Attribute(.unique) var day: Date = Date()
    init(day: Date) { self.day = Calendar.current.startOfDay(for: day) }
}

// MARK: catalog

enum ShopCategory: String, CaseIterable, Identifiable {
    case head, face, outfit, hands, feet, colors, rooms, extras
    var id: String { rawValue }
    var title: String {
        switch self {
        case .head: "Head"
        case .face: "Face"
        case .outfit: "Outfit"
        case .hands: "Hands"
        case .feet: "Feet"
        case .colors: "Colors"
        case .rooms: "Rooms"
        case .extras: "Extras"
        }
    }
    var icon: String {
        switch self {
        case .head: "crown"
        case .face: "eyeglasses"
        case .outfit: "tshirt"
        case .hands: "hand.raised"
        case .feet: "shoeprints.fill"
        case .colors: "paintpalette"
        case .rooms: "photo"
        case .extras: "sparkles"
        }
    }
    /// Slots worn by Lumro.
    static let wearable: [ShopCategory] = [.head, .face, .outfit, .hands, .feet]
}

struct ShopItem: Identifiable, Hashable {
    let id: String
    let name: String
    let category: ShopCategory
    let price: Int
    var proOnly = false
    /// SF Symbol for extras.
    var symbol: String = ""
    var detail: String = ""
}

enum Catalog {
    static let customSoundID = "extra.customSound"
    static let freezeID = "extra.freeze"

    static let items: [ShopItem] = [
        // head
        ShopItem(id: "head.none", name: "Nothing", category: .head, price: 0),
        ShopItem(id: "look.headphones", name: "Headphones", category: .head, price: 250),
        ShopItem(id: "head.beanie", name: "Beanie", category: .head, price: 200),
        ShopItem(id: "look.gradcap", name: "Grad cap", category: .head, price: 400),
        ShopItem(id: "look.halo", name: "Halo", category: .head, price: 600),
        ShopItem(id: "look.crown", name: "Crown", category: .head, price: 900),
        ShopItem(id: "look.star", name: "Star clip", category: .head, price: 0, proOnly: true),

        // face
        ShopItem(id: "face.none", name: "Nothing", category: .face, price: 0),
        ShopItem(id: "look.glasses", name: "Study glasses", category: .face, price: 250),
        ShopItem(id: "face.shades", name: "Shades", category: .face, price: 350),
        ShopItem(id: "face.blush", name: "Rosy cheeks", category: .face, price: 150),

        // outfit
        ShopItem(id: "outfit.none", name: "Nothing", category: .outfit, price: 0),
        ShopItem(id: "outfit.scarf", name: "Cozy scarf", category: .outfit, price: 250),
        ShopItem(id: "outfit.bowtie", name: "Bow tie", category: .outfit, price: 200),
        ShopItem(id: "outfit.cape", name: "Hero cape", category: .outfit, price: 700),
        ShopItem(id: "outfit.medal", name: "Gold medal", category: .outfit, price: 0, proOnly: true),

        // hands
        ShopItem(id: "hands.none", name: "Nothing", category: .hands, price: 0),
        ShopItem(id: "hands.book", name: "Book", category: .hands, price: 150),
        ShopItem(id: "hands.coffee", name: "Coffee", category: .hands, price: 150),
        ShopItem(id: "hands.pencil", name: "Pencil", category: .hands, price: 100),
        ShopItem(id: "hands.dumbbell", name: "Dumbbell", category: .hands, price: 300),
        ShopItem(id: "hands.laptop", name: "Laptop", category: .hands, price: 450),

        // feet
        ShopItem(id: "feet.none", name: "Bare feet", category: .feet, price: 0),
        ShopItem(id: "feet.sneakers", name: "Sneakers", category: .feet, price: 300),
        ShopItem(id: "feet.boots", name: "Boots", category: .feet, price: 350),
        ShopItem(id: "feet.slippers", name: "Fuzzy slippers", category: .feet, price: 200),
        ShopItem(id: "feet.gold", name: "Gold kicks", category: .feet, price: 0, proOnly: true),

        // spirit colors
        ShopItem(id: "color.ember", name: "Ember", category: .colors, price: 0),
        ShopItem(id: "color.frost", name: "Frost", category: .colors, price: 400),
        ShopItem(id: "color.bloom", name: "Bloom", category: .colors, price: 400),
        ShopItem(id: "color.moss", name: "Moss", category: .colors, price: 400),
        ShopItem(id: "color.aurora", name: "Aurora", category: .colors, price: 0, proOnly: true),

        // rooms (theme the whole app)
        ShopItem(id: "room.system", name: "Classic", category: .rooms, price: 0),
        ShopItem(id: "room.night", name: "Night", category: .rooms, price: 0),
        ShopItem(id: "room.dawn", name: "Dawn", category: .rooms, price: 200),
        ShopItem(id: "room.forest", name: "Forest", category: .rooms, price: 300),
        ShopItem(id: "room.ocean", name: "Ocean", category: .rooms, price: 300),
        ShopItem(id: "room.space", name: "Deep space", category: .rooms, price: 700),
        ShopItem(id: "room.gold", name: "Gold hour", category: .rooms, price: 0, proOnly: true),

        // extras
        ShopItem(id: customSoundID, name: "Your own alarm sound", category: .extras, price: 400,
                 symbol: "music.note", detail: "Use any song or sound from Files as your alarm."),
        ShopItem(id: freezeID, name: "Streak freeze", category: .extras, price: 150,
                 symbol: "snowflake", detail: "Protects your streak for one missed day. Hold 1 at a time, 1 per week."),
    ]

    static func item(_ id: String) -> ShopItem? { items.first { $0.id == id } }
    static func items(in c: ShopCategory) -> [ShopItem] { items.filter { $0.category == c } }
    static let freeIDs: Set<String> = ["head.none", "face.none", "outfit.none", "hands.none", "feet.none",
                                       "color.ember", "room.system", "room.night"]
}

// MARK: rewards

enum Rewards {
    static let perBlock = 10
    static let onTime = 5
    static let onTimeWindow: TimeInterval = 120
    static let fullDay = 25
    static let weekStreak = 100
    static let proMultiplier = 1.5
}

struct Reward: Identifiable, Equatable {
    let id = UUID()
    let coins: Int
    let lines: [String]
}

// MARK: wallet

/// Coin balance, rewards, and the shop.
@MainActor
enum Wallet {
    static func balance(_ entries: [CoinEntry]) -> Int { entries.reduce(0) { $0 + $1.amount } }

    static func balance(in context: ModelContext) -> Int {
        balance((try? context.fetch(FetchDescriptor<CoinEntry>())) ?? [])
    }

    /// Adds coins once per key. Returns the amount added (0 if already given).
    @discardableResult
    static func credit(_ key: String, _ amount: Int, _ note: String, in context: ModelContext) -> Int {
        let fd = FetchDescriptor<CoinEntry>(predicate: #Predicate { $0.key == key })
        guard ((try? context.fetchCount(fd)) ?? 0) == 0, amount != 0 else { return 0 }
        context.insert(CoinEntry(key: key, amount: amount, note: note))
        return amount
    }

    /// Coins for proving a block. Pro earns 1.5x.
    static func reward(for block: Block, streak: Int, dayComplete: Bool, pro: Bool, in context: ModelContext) -> Reward? {
        func boost(_ n: Int) -> Int { pro ? Int((Double(n) * Rewards.proMultiplier).rounded()) : n }
        var total = 0
        var lines: [String] = []
        let id = block.id.uuidString

        let base = credit("block:\(id)", boost(Rewards.perBlock), "Showed up: \(block.title)", in: context)
        if base > 0 { total += base; lines.append("Showed up · +\(base)") }

        if let done = block.completedAt, done.timeIntervalSince(block.start) <= Rewards.onTimeWindow {
            let n = credit("ontime:\(id)", boost(Rewards.onTime), "On time: \(block.title)", in: context)
            if n > 0 { total += n; lines.append("Right on time · +\(n)") }
        }
        if dayComplete {
            let n = credit("day:\(dayKey(block.day))", boost(Rewards.fullDay), "Every block done", in: context)
            if n > 0 { total += n; lines.append("Every block today · +\(n)") }
        }
        if dayComplete && streak > 0 && streak % 7 == 0 {
            let n = credit("streak:\(dayKey(block.day))", boost(Rewards.weekStreak), "\(streak)-day streak", in: context)
            if n > 0 { total += n; lines.append("\(streak)-day streak · +\(n)") }
        }
        if pro && total > 0 { lines.append("Pro bonus included") }
        try? context.save()
        return total > 0 ? Reward(coins: total, lines: lines) : nil
    }

    // MARK: shop

    static func owns(_ id: String, owned: [OwnedItem], pro: Bool) -> Bool {
        if Catalog.freeIDs.contains(id) { return true }
        if let item = Catalog.item(id), item.proOnly { return pro }
        return owned.contains { $0.itemID == id }
    }

    enum BuyError: LocalizedError {
        case notEnough(Int), proOnly, freezeLimit
        var errorDescription: String? {
            switch self {
            case .notEnough(let n): "You need \(n) more coins. Show up for a few blocks or get coins."
            case .proOnly: "This one comes with Pro."
            case .freezeLimit: "You can hold 1 streak freeze, and buy 1 per week."
            }
        }
    }

    static func buy(_ item: ShopItem, pro: Bool, in context: ModelContext) throws {
        if item.proOnly { throw BuyError.proOnly }
        let bal = balance(in: context)
        guard bal >= item.price else { throw BuyError.notEnough(item.price - bal) }
        if item.id == Catalog.freezeID {
            guard freezesHeld(in: context) == 0, canBuyFreeze(in: context) else { throw BuyError.freezeLimit }
            credit("spend:freeze:\(UUID().uuidString)", -item.price, "Streak freeze", in: context)
            UserDefaults.standard.set(Date(), forKey: "freeze.lastBought")
            UserDefaults.standard.set(1, forKey: "freeze.held")
        } else {
            credit("spend:\(item.id)", -item.price, item.name, in: context)
            context.insert(OwnedItem(itemID: item.id))
        }
        try? context.save()
    }

    // MARK: streak freeze

    static func freezesHeld(in context: ModelContext) -> Int { UserDefaults.standard.integer(forKey: "freeze.held") }

    static func canBuyFreeze(in context: ModelContext) -> Bool {
        guard let last = UserDefaults.standard.object(forKey: "freeze.lastBought") as? Date else { return true }
        return Date().timeIntervalSince(last) >= 7 * 86400
    }

    /// Uses a held freeze on yesterday if yesterday broke the streak. Returns true if used.
    @discardableResult
    static func applyFreezeIfNeeded(plans: [DayPlan], blocks: [Block], frozen: Set<Date>, in context: ModelContext) -> Bool {
        guard freezesHeld(in: context) > 0 else { return false }
        let cal = Calendar.current
        let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: .now))!
        guard !frozen.contains(yesterday), plans.contains(where: { $0.lockedInTime && $0.day < yesterday }) else { return false }
        let planMap = Dictionary(plans.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        let blockMap = Dictionary(grouping: blocks, by: \.day)
        guard Streaks.state(of: yesterday, plans: planMap, blocks: blockMap, now: .now) == .broken else { return false }
        context.insert(FrozenDay(day: yesterday))
        UserDefaults.standard.set(0, forKey: "freeze.held")
        try? context.save()
        return true
    }

    static func dayKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

// MARK: looks

/// What Lumro is wearing in each slot.
struct Outfit: Equatable {
    var head = "head.none"
    var face = "face.none"
    var outfit = "outfit.none"
    var hands = "hands.none"
    var feet = "feet.none"

    static let none = Outfit()

    func with(_ item: ShopItem) -> Outfit {
        var o = self
        switch item.category {
        case .head: o.head = item.id
        case .face: o.face = item.id
        case .outfit: o.outfit = item.id
        case .hands: o.hands = item.id
        case .feet: o.feet = item.id
        default: break
        }
        return o
    }
}

/// What Lumro is wearing, saved per device.
@MainActor
@Observable
final class Appearance {
    static let shared = Appearance()
    var outfit: Outfit { didSet { save() } }
    var color: String { didSet { save() } }
    var room: String { didSet { save() } }

    private init() {
        let d = UserDefaults.standard
        outfit = Outfit(
            head: d.string(forKey: "appearance.head") ?? d.string(forKey: "appearance.look").flatMap {
                Catalog.item($0)?.category == .head ? $0 : nil } ?? "head.none",
            face: d.string(forKey: "appearance.face") ?? "face.none",
            outfit: d.string(forKey: "appearance.outfit") ?? "outfit.none",
            hands: d.string(forKey: "appearance.hands") ?? "hands.none",
            feet: d.string(forKey: "appearance.feet") ?? "feet.none")
        color = d.string(forKey: "appearance.color") ?? "color.ember"
        room = d.string(forKey: "appearance.room") ?? "room.system"
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(outfit.head, forKey: "appearance.head")
        d.set(outfit.face, forKey: "appearance.face")
        d.set(outfit.outfit, forKey: "appearance.outfit")
        d.set(outfit.hands, forKey: "appearance.hands")
        d.set(outfit.feet, forKey: "appearance.feet")
        d.set(color, forKey: "appearance.color")
        d.set(room, forKey: "appearance.room")
    }

    func equip(_ item: ShopItem) {
        switch item.category {
        case .colors: color = item.id
        case .rooms: room = item.id
        case .extras: break
        default: outfit = outfit.with(item)
        }
    }

    func isEquipped(_ item: ShopItem) -> Bool {
        [outfit.head, outfit.face, outfit.outfit, outfit.hands, outfit.feet, color, room].contains(item.id)
    }

    static func spiritColor(_ id: String) -> Color {
        switch id {
        case "color.frost": Color(red: 0.45, green: 0.78, blue: 1.0)
        case "color.bloom": Color(red: 1.0, green: 0.55, blue: 0.75)
        case "color.moss": Color(red: 0.48, green: 0.88, blue: 0.55)
        case "color.aurora": Color(red: 0.70, green: 0.55, blue: 1.0)
        default: Color(red: 1.0, green: 0.72, blue: 0.30)
        }
    }

    static func roomColors(_ id: String) -> (Color, Color) {
        switch id {
        case "room.dawn": (Color(red: 0.98, green: 0.80, blue: 0.70), Color(red: 0.62, green: 0.55, blue: 0.85))
        case "room.forest": (Color(red: 0.10, green: 0.25, blue: 0.18), Color(red: 0.03, green: 0.10, blue: 0.07))
        case "room.ocean": (Color(red: 0.08, green: 0.28, blue: 0.42), Color(red: 0.02, green: 0.08, blue: 0.16))
        case "room.space": (Color(red: 0.12, green: 0.06, blue: 0.24), Color(red: 0.0, green: 0.0, blue: 0.03))
        case "room.gold": (Color(red: 0.55, green: 0.35, blue: 0.10), Color(red: 0.18, green: 0.10, blue: 0.03))
        case "room.system": (Color(.secondarySystemBackground), Color(.systemBackground))
        default: (Color(red: 0.13, green: 0.13, blue: 0.16), Color(red: 0.04, green: 0.04, blue: 0.05))
        }
    }
}

// MARK: app-wide room theme

/// Rooms change the whole app's background, not just Lumro's.
@MainActor
enum Theme {
    static var room: String { Appearance.shared.room }
    static var isThemed: Bool { room != "room.system" }

    /// Light text on dark rooms, dark text on Dawn, system default for Classic.
    static func scheme(_ room: String) -> ColorScheme? {
        switch room {
        case "room.system": nil
        case "room.dawn": .light
        default: .dark
        }
    }

    /// Fill for cards and rows that reads well on the current room.
    static var card: Color {
        switch room {
        case "room.system": Color(.secondarySystemBackground)
        case "room.dawn": Color.white.opacity(0.55)
        default: Color.white.opacity(0.09)
        }
    }
}

/// The current room as a full-screen background.
struct RoomBackground: View {
    var body: some View {
        let (top, bottom) = Appearance.roomColors(Theme.room)
        if Theme.isThemed {
            LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
        } else {
            Color(.systemBackground)
        }
    }
}

struct RoomBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        if Theme.isThemed {
            content
                .scrollContentBackground(.hidden)
                .background { RoomBackground().ignoresSafeArea() }
        } else {
            content
        }
    }
}

extension View {
    /// Paints the chosen room behind this screen.
    func roomBackground() -> some View { modifier(RoomBackgroundModifier()) }
}
