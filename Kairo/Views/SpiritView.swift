import SwiftUI

enum SpiritLevel: Int, CaseIterable {
    case spark, flame, blaze, star

    init(streak: Int) {
        switch streak {
        case ..<3: self = .spark
        case 3..<7: self = .flame
        case 7..<21: self = .blaze
        default: self = .star
        }
    }

    var name: String {
        switch self {
        case .spark: "Spark"
        case .flame: "Flame"
        case .blaze: "Blaze"
        case .star: "Star"
        }
    }

    /// Streak needed to reach the next level.
    var nextAt: Int? {
        switch self {
        case .spark: 3
        case .flame: 7
        case .blaze: 21
        case .star: nil
        }
    }

    var scale: CGFloat { [0.82, 0.9, 1.0, 1.06][rawValue] }
    var glow: Double { [0.35, 0.55, 0.75, 1.0][rawValue] }
}

enum SpiritMood {
    case happy, calm, sleepy
}

enum Palette {
    static let ink = Color(red: 0.16, green: 0.10, blue: 0.06)
    static let gold = Color(red: 1.0, green: 0.80, blue: 0.22)
    static let goldDark = Color(red: 0.82, green: 0.56, blue: 0.08)
    static let navy = Color(red: 0.13, green: 0.17, blue: 0.32)
    static let red = Color(red: 0.92, green: 0.26, blue: 0.27)
    static let cream = Color(red: 0.99, green: 0.96, blue: 0.90)
    static let purple = Color(red: 0.48, green: 0.30, blue: 0.85)
    static let brown = Color(red: 0.50, green: 0.32, blue: 0.20)
    static let pink = Color(red: 1.0, green: 0.68, blue: 0.80)
    static let teal = Color(red: 0.20, green: 0.70, blue: 0.68)
    static let steel = Color(red: 0.55, green: 0.58, blue: 0.64)
}

/// Lumro: a small glowing spirit with arms and legs that reacts to your day,
/// and to taps, drags, and long presses when `interactive` is on.
struct SpiritView: View {
    var level: SpiritLevel
    var mood: SpiritMood
    var color: Color
    var outfit: Outfit = .none
    var size: CGFloat = 160
    var animated = true
    var interactive = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tapAt: Date = .distantPast
    @State private var spinAt: Date = .distantPast
    @State private var drag: CGSize = .zero
    @State private var bubble: String?
    @State private var bubbleTask: Task<Void, Never>?

    private var motion: Bool { animated && !reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !motion && !interactive)) { ctx in
            let now = ctx.date
            let pose = Pose(t: motion ? now.timeIntervalSinceReferenceDate : 0,
                            sinceTap: now.timeIntervalSince(tapAt),
                            sinceSpin: now.timeIntervalSince(spinAt),
                            sleepy: mood == .sleepy, still: !motion, size: size)
            figure(pose)
                .rotationEffect(.degrees(pose.spin + Double(drag.width / size) * 18))
                .offset(x: drag.width * 0.25, y: pose.bob + pose.jump + drag.height * 0.15)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .top) { speech }
        .contentShape(Rectangle())
        .gesture(interactive ? gestures : nil)
        .accessibilityElement()
        .accessibilityLabel("Lumro, \(level.name), \(moodLabel)")
        .accessibilityHint(interactive ? "Tap to play" : "")
        .accessibilityAddTraits(interactive ? .isButton : [])
        .accessibilityAction { if interactive { poke() } }
    }

    // MARK: figure

    private func figure(_ p: Pose) -> some View {
        let s = size
        let happy = mood == .happy || p.excited
        let dim = mood == .sleepy ? 0.45 : 1.0
        return ZStack {
            Circle().fill(color.opacity(0.5 * level.glow * dim)).frame(width: s * 0.95).blur(radius: s * 0.2)
            Circle().fill(color.opacity(0.3 * level.glow * dim)).frame(width: s * 0.55).blur(radius: s * 0.07)
            if (level.rawValue >= SpiritLevel.blaze.rawValue && mood != .sleepy && motion) || p.excited {
                particles(t: p.t, burst: p.excited)
            }

            if outfit.outfit == "outfit.cape" { cape(p) }

            leg(left: true, p).offset(x: -s * 0.085, y: s * 0.27)
            leg(left: false, p).offset(x: s * 0.085, y: s * 0.27)

            arm(left: true, p).offset(x: -s * 0.19, y: s * 0.06)
            arm(left: false, p).offset(x: s * 0.19, y: s * 0.06)

            SpiritShape()
                .fill(color.opacity(mood == .sleepy ? 0.8 : 1))
                .overlay(
                    SpiritShape().fill(.white.opacity(0.42))
                        .scaleEffect(0.5, anchor: .bottom).offset(y: -s * 0.05).blur(radius: s * 0.03)
                )
                .frame(width: s * 0.46, height: s * 0.56)
                .scaleEffect(x: 1, y: p.flicker, anchor: .bottom)
                .offset(y: -s * 0.02)

            outfitFront.offset(y: s * 0.17)
            face(happy: happy, blink: p.blink).offset(y: s * 0.06)
            faceItem.offset(y: s * 0.035)
            headItem
        }
        .scaleEffect(level.scale)
    }

    private func leg(left: Bool, _ p: Pose) -> some View {
        let s = size
        let kick = left ? p.legSwing : -p.legSwing
        return VStack(spacing: -s * 0.012) {
            Capsule().fill(color).frame(width: s * 0.065, height: s * 0.1)
            shoe(left: left)
        }
        .rotationEffect(.degrees(kick), anchor: .top)
    }

    @ViewBuilder private func shoe(left: Bool) -> some View {
        let s = size
        let w = s * 0.12, h = s * 0.055
        let dx = left ? -s * 0.015 : s * 0.015
        switch outfit.feet {
        case "feet.sneakers":
            Capsule().fill(.white)
                .overlay(Capsule().fill(Palette.red).frame(height: h * 0.28).offset(y: -h * 0.05))
                .overlay(alignment: .bottom) { Capsule().fill(Palette.navy).frame(height: h * 0.22) }
                .frame(width: w, height: h)
                .offset(x: dx)
        case "feet.boots":
            VStack(spacing: 0) {
                Rectangle().fill(Palette.brown).frame(width: s * 0.07, height: s * 0.04)
                Capsule().fill(Palette.brown.opacity(0.9)).frame(width: w, height: h)
            }
            .offset(x: dx, y: -s * 0.02)
        case "feet.slippers":
            Capsule().fill(Palette.pink).frame(width: w * 1.1, height: h * 1.15)
                .overlay(Circle().fill(.white.opacity(0.9)).frame(width: h * 0.7).offset(x: left ? -w * 0.25 : w * 0.25))
                .offset(x: dx)
        case "feet.gold":
            Capsule().fill(LinearGradient(colors: [Palette.gold, Palette.goldDark], startPoint: .top, endPoint: .bottom))
                .frame(width: w, height: h)
                .offset(x: dx)
        default:
            Capsule().fill(color).frame(width: w * 0.85, height: h).offset(x: dx * 0.7)
        }
    }

    private func arm(left: Bool, _ p: Pose) -> some View {
        let s = size
        let angle = left ? p.leftArm : p.rightArm
        return VStack(spacing: -s * 0.02) {
            Capsule().fill(color).frame(width: s * 0.06, height: s * 0.14)
            Circle().fill(color).frame(width: s * 0.075)
                .overlay { if !left { handItem } }
        }
        .rotationEffect(.degrees(angle), anchor: .top)
    }

    // MARK: face

    private func face(happy: Bool, blink: Bool) -> some View {
        let e = size * 0.05
        return VStack(spacing: size * 0.022) {
            HStack(spacing: size * 0.085) {
                ForEach(0..<2, id: \.self) { _ in
                    if (mood == .sleepy && !happy) || blink {
                        ArcShape(up: false).stroke(Palette.ink, style: StrokeStyle(lineWidth: e * 0.38, lineCap: .round))
                            .frame(width: e * 1.1, height: e * 0.45)
                    } else if happy {
                        ArcShape(up: true).stroke(Palette.ink, style: StrokeStyle(lineWidth: e * 0.42, lineCap: .round))
                            .frame(width: e * 1.2, height: e * 0.65)
                    } else {
                        Capsule().fill(Palette.ink).frame(width: e * 0.62, height: e * 0.92)
                            .overlay(Circle().fill(.white).frame(width: e * 0.22).offset(x: e * 0.1, y: -e * 0.18))
                    }
                }
            }
            if mood == .sleepy && !happy {
                Capsule().fill(Palette.ink.opacity(0.7)).frame(width: e * 0.5, height: e * 0.18)
            } else {
                ArcShape(up: false).stroke(Palette.ink, style: StrokeStyle(lineWidth: e * 0.34, lineCap: .round))
                    .frame(width: e * (happy ? 1.4 : 0.85), height: e * (happy ? 0.6 : 0.4))
            }
        }
        .overlay {
            if outfit.face == "face.blush" || happy {
                HStack(spacing: size * 0.2) {
                    ForEach(0..<2, id: \.self) { _ in
                        Ellipse().fill(Palette.pink.opacity(outfit.face == "face.blush" ? 0.85 : 0.45))
                            .frame(width: e * 0.9, height: e * 0.5)
                    }
                }
                .offset(y: e * 0.4)
            }
        }
        .overlay(alignment: .topTrailing) {
            if mood == .sleepy && !happy {
                Text("z").font(.system(size: e * 1.4, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75)).offset(x: size * 0.14, y: -size * 0.12)
            }
        }
    }

    // MARK: outfit pieces

    @ViewBuilder private var headItem: some View {
        let s = size
        switch outfit.head {
        case "look.crown":
            CrownShape()
                .fill(LinearGradient(colors: [Palette.gold, Palette.goldDark], startPoint: .top, endPoint: .bottom))
                .frame(width: s * 0.2, height: s * 0.12)
                .overlay(HStack(spacing: s * 0.022) {
                    Circle().fill(Palette.red).frame(width: s * 0.025)
                    Circle().fill(Palette.teal).frame(width: s * 0.03)
                    Circle().fill(Palette.red).frame(width: s * 0.025)
                }.offset(y: s * 0.025))
                .offset(y: -s * 0.3)
        case "look.gradcap":
            ZStack {
                Rectangle().fill(Palette.navy.opacity(0.85)).frame(width: s * 0.16, height: s * 0.06).offset(y: s * 0.035)
                Rhombus().fill(Palette.navy).frame(width: s * 0.32, height: s * 0.1)
                Path { p in
                    p.move(to: CGPoint(x: s * 0.16, y: s * 0.05))
                    p.addLine(to: CGPoint(x: s * 0.29, y: s * 0.07))
                    p.addLine(to: CGPoint(x: s * 0.29, y: s * 0.15))
                }
                .stroke(Palette.gold, lineWidth: s * 0.012)
                .frame(width: s * 0.32, height: s * 0.16, alignment: .topLeading)
                .offset(y: s * 0.03)
            }
            .offset(y: -s * 0.3)
        case "look.headphones":
            ZStack {
                ArcShape(up: true).stroke(Palette.navy, style: StrokeStyle(lineWidth: s * 0.03, lineCap: .round))
                    .frame(width: s * 0.42, height: s * 0.2).offset(y: -s * 0.1)
                HStack(spacing: s * 0.36) {
                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: s * 0.03).fill(Palette.red)
                            .frame(width: s * 0.07, height: s * 0.12)
                            .overlay(RoundedRectangle(cornerRadius: s * 0.02).fill(Palette.cream).frame(width: s * 0.025, height: s * 0.07))
                    }
                }
                .offset(y: s * 0.02)
            }
        case "head.beanie":
            ZStack {
                HalfDome().fill(Palette.teal).frame(width: s * 0.3, height: s * 0.15)
                Capsule().fill(Palette.teal.opacity(0.8)).frame(width: s * 0.33, height: s * 0.05).offset(y: s * 0.07)
                Circle().fill(Palette.cream).frame(width: s * 0.065).offset(y: -s * 0.1)
            }
            .offset(y: -s * 0.2)
        case "look.halo":
            Ellipse().stroke(Palette.gold, lineWidth: s * 0.022)
                .frame(width: s * 0.26, height: s * 0.07)
                .shadow(color: Palette.gold, radius: s * 0.04)
                .offset(y: -s * 0.38)
        case "look.star":
            Image(systemName: "star.fill").font(.system(size: s * 0.1))
                .foregroundStyle(Palette.gold).shadow(color: Palette.gold.opacity(0.8), radius: s * 0.03)
                .rotationEffect(.degrees(-15))
                .offset(x: s * 0.12, y: -s * 0.12)
        default: EmptyView()
        }
    }

    @ViewBuilder private var faceItem: some View {
        let s = size
        switch outfit.face {
        case "look.glasses":
            HStack(spacing: s * 0.012) {
                Circle().stroke(Palette.navy, lineWidth: s * 0.014).frame(width: s * 0.085)
                Capsule().fill(Palette.navy).frame(width: s * 0.03, height: s * 0.01)
                Circle().stroke(Palette.navy, lineWidth: s * 0.014).frame(width: s * 0.085)
            }
        case "face.shades":
            HStack(spacing: s * 0.01) {
                lens
                Capsule().fill(Palette.ink).frame(width: s * 0.025, height: s * 0.012)
                lens
            }
        default: EmptyView()
        }
    }

    private var lens: some View {
        let s = size
        return RoundedRectangle(cornerRadius: s * 0.025).fill(Palette.ink)
            .frame(width: s * 0.1, height: s * 0.065)
            .overlay(Capsule().fill(.white.opacity(0.45)).frame(width: s * 0.03, height: s * 0.01).offset(x: -s * 0.015, y: -s * 0.015))
    }

    @ViewBuilder private var outfitFront: some View {
        let s = size
        switch outfit.outfit {
        case "outfit.scarf":
            ZStack(alignment: .topTrailing) {
                Capsule().fill(Palette.red).frame(width: s * 0.36, height: s * 0.06)
                    .overlay(HStack(spacing: s * 0.05) {
                        ForEach(0..<4, id: \.self) { _ in Rectangle().fill(Palette.cream).frame(width: s * 0.012) }
                    })
                    .clipShape(Capsule())
                RoundedRectangle(cornerRadius: s * 0.015).fill(Palette.red)
                    .frame(width: s * 0.055, height: s * 0.12).offset(x: -s * 0.05, y: s * 0.04)
            }
        case "outfit.bowtie":
            HStack(spacing: 0) {
                Triangle().fill(Palette.red).frame(width: s * 0.06, height: s * 0.06).rotationEffect(.degrees(90))
                Circle().fill(Palette.red.opacity(0.85)).frame(width: s * 0.03)
                Triangle().fill(Palette.red).frame(width: s * 0.06, height: s * 0.06).rotationEffect(.degrees(-90))
            }
            .offset(y: -s * 0.01)
        case "outfit.medal":
            VStack(spacing: -s * 0.01) {
                Triangle().fill(Palette.navy).frame(width: s * 0.06, height: s * 0.06).rotationEffect(.degrees(180))
                Circle().fill(LinearGradient(colors: [Palette.gold, Palette.goldDark], startPoint: .top, endPoint: .bottom))
                    .frame(width: s * 0.065)
                    .overlay(Image(systemName: "star.fill").font(.system(size: s * 0.03)).foregroundStyle(Palette.cream))
            }
            .offset(y: s * 0.02)
        default: EmptyView()
        }
    }

    private func cape(_ p: Pose) -> some View {
        CapeShape()
            .fill(LinearGradient(colors: [Palette.purple, Palette.purple.opacity(0.75)], startPoint: .top, endPoint: .bottom))
            .frame(width: size * 0.56, height: size * 0.5)
            .rotationEffect(.degrees(sin(p.t * 2.2) * 3), anchor: .top)
            .offset(y: size * 0.12)
    }

    @ViewBuilder private var handItem: some View {
        let s = size
        if let (symbol, tint) = Self.handSymbol(outfit.hands) {
            Image(systemName: symbol)
                .font(.system(size: s * 0.11, weight: .semibold))
                .foregroundStyle(tint)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                .offset(x: s * 0.03, y: s * 0.03)
        }
    }

    static func handSymbol(_ id: String) -> (String, Color)? {
        switch id {
        case "hands.book": ("book.closed.fill", Palette.navy)
        case "hands.coffee": ("cup.and.saucer.fill", Palette.brown)
        case "hands.pencil": ("pencil", Palette.goldDark)
        case "hands.dumbbell": ("dumbbell.fill", Palette.steel)
        case "hands.laptop": ("laptopcomputer", Palette.steel)
        default: nil
        }
    }

    // MARK: effects

    private func particles(t: TimeInterval, burst: Bool) -> some View {
        ZStack {
            ForEach(0..<(burst ? 12 : level == .star ? 9 : 5), id: \.self) { i in
                let p = (t * (burst ? 0.9 : 0.25) + Double(i) / 7).truncatingRemainder(dividingBy: 1)
                let x = sin(Double(i) * 2.4 + t * 0.7) * Double(size) * (burst ? 0.42 : 0.28)
                Circle()
                    .fill(burst && i % 3 == 0 ? Palette.gold : color)
                    .frame(width: size * 0.03, height: size * 0.03)
                    .offset(x: x, y: size * 0.2 - p * size * 0.65)
                    .opacity(1 - p)
            }
        }
    }

    @ViewBuilder private var speech: some View {
        if let bubble {
            Text(bubble)
                .font(.system(size: max(12, size * 0.075), weight: .semibold, design: .rounded))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(.white))
                .foregroundStyle(Palette.ink)
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                .fixedSize()
                .offset(y: -size * 0.04)
                .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

    // MARK: interaction

    private var gestures: some Gesture {
        let tap = TapGesture().onEnded { poke() }
        let hold = LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            spinAt = .now
            say(["Wheee!", "Spinning into focus", "Again!"].randomElement()!)
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        }
        let pull = DragGesture(minimumDistance: 6)
            .onChanged { v in
                drag = CGSize(width: v.translation.width.clamped(size * 0.6), height: v.translation.height.clamped(size * 0.4))
            }
            .onEnded { _ in
                withAnimation(.spring(response: 0.45, dampingFraction: 0.45)) { drag = .zero }
                say("Boing!")
            }
        return pull.exclusively(before: hold.exclusively(before: tap))
    }

    private func poke() {
        tapAt = .now
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        let lines = mood == .sleepy
            ? ["Five more minutes…", "We'll get the next one", "Plan tomorrow with me?"]
            : ["Let's lock in!", "You showed up!", "One block at a time", "I'm glowing!", "Hi!"]
        say(lines.randomElement()!)
    }

    private func say(_ line: String) {
        bubbleTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { bubble = line }
        bubbleTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { bubble = nil }
        }
    }

    private var moodLabel: String {
        switch mood {
        case .happy: "glowing"
        case .calm: "calm"
        case .sleepy: "sleepy"
        }
    }
}

/// Limb angles and offsets for one animation frame.
private struct Pose {
    let t: TimeInterval
    var bob: CGFloat = 0
    var jump: CGFloat = 0
    var flicker: CGFloat = 1
    var leftArm: Double = 22
    var rightArm: Double = -22
    var legSwing: Double = 0
    var spin: Double = 0
    var blink = false
    var excited = false

    init(t: TimeInterval, sinceTap: TimeInterval, sinceSpin: TimeInterval, sleepy: Bool, still: Bool, size: CGFloat) {
        self.t = t
        let sway = still ? 0 : sin(t * 1.6) * (sleepy ? 3 : 7)
        leftArm = (sleepy ? 8 : 24) + sway
        rightArm = -(sleepy ? 8 : 24) - sway
        if !still {
            bob = CGFloat(sin(t * 1.6)) * size * (sleepy ? 0.012 : 0.025)
            flicker = 1 + CGFloat(sin(t * 5.3) * 0.015 + sin(t * 8.1) * 0.01)
            legSwing = sin(t * 1.6) * (sleepy ? 0 : 3)
            blink = !sleepy && t.truncatingRemainder(dividingBy: 4.2) < 0.13
        }

        // tap: jump and wave
        if sinceTap >= 0 && sinceTap < 1.4 {
            excited = true
            if sinceTap < 0.55 {
                jump = -CGFloat(sin(.pi * sinceTap / 0.55)) * size * 0.14
                legSwing = sin(sinceTap * 30) * 12
            }
            rightArm = -150 + sin(sinceTap * 18) * 25
            leftArm = 40
        }
        // long press: full spin
        if sinceSpin >= 0 && sinceSpin < 0.8 {
            excited = true
            let p = sinceSpin / 0.8
            spin = 360 * (1 - pow(1 - p, 3))
            leftArm = 120
            rightArm = -120
        }
    }
}

private extension CGFloat {
    func clamped(_ limit: CGFloat) -> CGFloat { Swift.max(-limit, Swift.min(limit, self)) }
}

// MARK: shapes

/// Rounded flame: pointed top, round bottom.
struct SpiritShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + h * 0.66),
                   control1: CGPoint(x: r.midX + w * 0.18, y: r.minY + h * 0.2),
                   control2: CGPoint(x: r.maxX, y: r.minY + h * 0.38))
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY),
                   control1: CGPoint(x: r.maxX, y: r.minY + h * 0.88),
                   control2: CGPoint(x: r.midX + w * 0.28, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.minX, y: r.minY + h * 0.66),
                   control1: CGPoint(x: r.midX - w * 0.28, y: r.maxY),
                   control2: CGPoint(x: r.minX, y: r.minY + h * 0.88))
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY),
                   control1: CGPoint(x: r.minX, y: r.minY + h * 0.38),
                   control2: CGPoint(x: r.midX - w * 0.18, y: r.minY + h * 0.2))
        return p
    }
}

/// A smile (up: false) or a happy closed eye / headband (up: true).
struct ArcShape: Shape {
    var up: Bool
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: up ? r.maxY : r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: up ? r.maxY : r.minY),
                       control: CGPoint(x: r.midX, y: up ? r.minY - r.height : r.maxY + r.height))
        return p
    }
}

struct CrownShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.3))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.25, y: r.minY + r.height * 0.6))
        p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.25, y: r.minY + r.height * 0.6))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.3))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct Rhombus: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.closeSubpath()
        return p
    }
}

struct HalfDome: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.9))
        p.closeSubpath()
        return p
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct CapeShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.3, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.3, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.maxX - r.width * 0.05, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY), control: CGPoint(x: r.midX, y: r.maxY - r.height * 0.12))
        p.addQuadCurve(to: CGPoint(x: r.minX + r.width * 0.3, y: r.minY), control: CGPoint(x: r.minX + r.width * 0.05, y: r.midY))
        return p
    }
}

/// Lumro standing in its room.
struct SpiritStage: View {
    var level: SpiritLevel
    var mood: SpiritMood
    var height: CGFloat = 260
    var interactive = false
    var outfit: Outfit?
    @State private var appearance = Appearance.shared

    var body: some View {
        // Classic has no room color of its own, so the stage stays dark for the glow
        let (top, bottom) = Appearance.roomColors(appearance.room == "room.system" ? "room.night" : appearance.room)
        ZStack {
            LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
            Ellipse()
                .fill(Appearance.spiritColor(appearance.color).opacity(0.2))
                .frame(width: height * 0.5, height: height * 0.08)
                .blur(radius: 6)
                .offset(y: height * 0.36)
            SpiritView(level: level, mood: mood, color: Appearance.spiritColor(appearance.color),
                       outfit: outfit ?? appearance.outfit, size: height * 0.78, interactive: interactive)
                .offset(y: height * 0.04)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}
