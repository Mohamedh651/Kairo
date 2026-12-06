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

    var scale: CGFloat { [0.72, 0.86, 1.0, 1.1][rawValue] }
    var glow: Double { [0.35, 0.55, 0.75, 1.0][rawValue] }
}

enum SpiritMood {
    case happy, calm, sleepy
}

/// Lumro: a small glowing spirit that reacts to how you're doing.
struct SpiritView: View {
    var level: SpiritLevel
    var mood: SpiritMood
    var color: Color
    var look: String = "look.none"
    var size: CGFloat = 160
    var animated = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animated || reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let bob = animated && !reduceMotion ? sin(t * 1.6) * size * 0.03 : 0
            let flicker = animated && !reduceMotion ? 1 + sin(t * 5.3) * 0.015 + sin(t * 8.1) * 0.01 : 1
            let dim = mood == .sleepy ? 0.45 : 1.0

            ZStack {
                // glow
                Circle()
                    .fill(color.opacity(0.55 * level.glow * dim))
                    .frame(width: size * 0.95, height: size * 0.95)
                    .blur(radius: size * 0.22)
                Circle()
                    .fill(color.opacity(0.35 * level.glow * dim))
                    .frame(width: size * 0.6, height: size * 0.6)
                    .blur(radius: size * 0.08)

                if level.rawValue >= SpiritLevel.blaze.rawValue && mood != .sleepy {
                    particles(t: t)
                }

                // body
                SpiritShape()
                    .fill(color.opacity(mood == .sleepy ? 0.7 : 1))
                    .overlay(
                        SpiritShape()
                            .fill(.white.opacity(0.45))
                            .scaleEffect(0.5, anchor: .bottom)
                            .offset(y: -size * 0.06)
                            .blur(radius: size * 0.03)
                    )
                    .frame(width: size * 0.5, height: size * 0.62)
                    .scaleEffect(x: 1, y: flicker, anchor: .bottom)
                    .overlay(face.offset(y: size * 0.09))

                lookView.offset(y: size * lookPlacement.y)
            }
            .scaleEffect(level.scale)
            .offset(y: bob)
            .frame(width: size, height: size)
        }
        .accessibilityElement()
        .accessibilityLabel("Lumro, \(level.name), \(moodLabel)")
    }

    /// Where each look sits, as a fraction of the spirit's size.
    private var lookPlacement: (y: CGFloat, size: CGFloat) {
        switch look {
        case "look.glasses": (0.085, 0.2)
        case "look.headphones": (-0.04, 0.36)
        case "look.halo": (-0.3, 0.2)
        case "look.star": (-0.22, 0.12)
        default: (-0.25, 0.2)
        }
    }

    private var moodLabel: String {
        switch mood {
        case .happy: "glowing"
        case .calm: "calm"
        case .sleepy: "sleepy"
        }
    }

    @ViewBuilder private var face: some View {
        let ink = Color(red: 0.16, green: 0.10, blue: 0.06)
        let e = size * 0.05
        VStack(spacing: size * 0.025) {
            HStack(spacing: size * 0.09) {
                ForEach(0..<2, id: \.self) { _ in
                    switch mood {
                    case .happy:
                        ArcShape(up: true).stroke(ink, style: StrokeStyle(lineWidth: e * 0.45, lineCap: .round))
                            .frame(width: e * 1.3, height: e * 0.7)
                    case .calm:
                        Capsule().fill(ink).frame(width: e * 0.7, height: e)
                    case .sleepy:
                        ArcShape(up: false).stroke(ink, style: StrokeStyle(lineWidth: e * 0.4, lineCap: .round))
                            .frame(width: e * 1.2, height: e * 0.5)
                    }
                }
            }
            if mood != .sleepy {
                ArcShape(up: false).stroke(ink, style: StrokeStyle(lineWidth: e * 0.35, lineCap: .round))
                    .frame(width: e * (mood == .happy ? 1.4 : 0.9), height: e * 0.5)
            } else {
                Text("z").font(.system(size: e * 1.4, weight: .bold, design: .rounded))
                    .foregroundStyle(ink.opacity(0.6))
                    .offset(x: size * 0.12, y: -size * 0.18)
            }
        }
    }

    @ViewBuilder private var lookView: some View {
        if let item = Catalog.item(look), !item.symbol.isEmpty {
            Image(systemName: item.symbol)
                .font(.system(size: size * lookPlacement.size, weight: .semibold))
                .foregroundStyle(look == "look.halo" ? color : Color(red: 0.98, green: 0.96, blue: 0.92))
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        }
    }

    private func particles(t: TimeInterval) -> some View {
        ZStack {
            ForEach(0..<(level == .star ? 9 : 5), id: \.self) { i in
                let p = (t * 0.25 + Double(i) / 7).truncatingRemainder(dividingBy: 1)
                let x = sin(Double(i) * 2.4 + t * 0.7) * Double(size) * 0.28
                Circle()
                    .fill(color)
                    .frame(width: size * 0.03, height: size * 0.03)
                    .offset(x: x, y: size * 0.2 - p * size * 0.6)
                    .opacity(1 - p)
            }
        }
    }
}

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

/// A smile (up: false) or a happy closed eye (up: true).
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

/// The spirit standing in its room.
struct SpiritStage: View {
    var level: SpiritLevel
    var mood: SpiritMood
    var height: CGFloat = 260
    @State private var appearance = Appearance.shared

    var body: some View {
        // Classic has no room color of its own, so the stage stays dark for the glow
        let (top, bottom) = Appearance.roomColors(appearance.room == "room.system" ? "room.night" : appearance.room)
        ZStack {
            LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
            Ellipse()
                .fill(Appearance.spiritColor(appearance.color).opacity(0.18))
                .frame(width: height * 0.55, height: height * 0.09)
                .blur(radius: 6)
                .offset(y: height * 0.32)
            SpiritView(level: level, mood: mood, color: Appearance.spiritColor(appearance.color),
                       look: appearance.look, size: height * 0.72)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}
