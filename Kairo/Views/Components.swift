import SwiftUI
import UIKit

/// ✓ done, ✗ missed, clock upcoming, filled dot active.
struct StatusMark: View {
    let status: BlockStatus
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            switch status {
            case .done:
                Circle().fill(Color.green.opacity(0.15))
                Image(systemName: "checkmark").font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(.green)
            case .missed:
                Circle().fill(Color.red.opacity(0.13))
                Image(systemName: "xmark").font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.red)
            case .active:
                Circle().fill(Color(.label))
                Image(systemName: "bell.fill").font(.system(size: size * 0.42)).foregroundStyle(Color(.systemBackground))
            case .upcoming:
                Circle().strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1.5)
                Image(systemName: "clock").font(.system(size: size * 0.45)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(label)
    }

    private var label: String {
        switch status {
        case .done: "Done"
        case .missed: "Missed"
        case .active: "Happening now"
        case .upcoming: "Upcoming"
        }
    }
}

struct BlockRow: View {
    let block: Block
    let now: Date

    var body: some View {
        let status = block.status(at: now)
        HStack(spacing: 14) {
            StatusMark(status: status)
            VStack(alignment: .leading, spacing: 3) {
                Text(block.title)
                    .font(.body.weight(.semibold))
                    .strikethrough(status == .missed)
                    .foregroundStyle(status == .missed ? .secondary : .primary)
                Text(subtitle(status))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if block.isGroup {
                Image(systemName: "person.2.fill").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }

    private func subtitle(_ s: BlockStatus) -> String {
        var parts = [block.timeRange]
        switch s {
        case .done: parts.append(block.proofKind?.label ?? "done")
        case .missed: parts.append("missed")
        case .active: parts.append("now")
        case .upcoming: if let g = block.groupName { parts.append(g) }
        }
        return parts.joined(separator: " · ")
    }
}

struct StreakBadge: View {
    let days: Int
    var body: some View {
        HStack(spacing: 5) {
            SpiritView(level: .flame, mood: days > 0 ? .happy : .sleepy,
                       color: Appearance.spiritColor(Appearance.shared.color), size: 26, animated: false)
                .frame(width: 18, height: 20)
            Text("\(days) \(days == 1 ? "day" : "days")")
        }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Theme.card))
            .foregroundStyle(days > 0 ? Color.primary : Color.secondary)
            .accessibilityLabel("\(days) day streak")
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String?
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 16).fill(disabled ? Color(.systemGray3) : Color(.label)))
            .foregroundStyle(Color(.systemBackground))
        }
        .disabled(disabled)
    }
}

struct EmptyCard: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.title).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [5])))
    }
}

/// Camera on a phone; photo library in the Simulator (it has no camera).
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// Screen header: small date eyebrow, big title, live subtitle, trailing controls.
struct ScreenHeader<Trailing: View>: View {
    let eyebrow: String
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) { trailing() }
                .padding(.bottom, subtitle == nil ? 6 : 24)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(eyebrow: String, title: String, subtitle: String? = nil) {
        self.init(eyebrow: eyebrow, title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Round icon button used in headers.
struct HeaderIcon: View {
    let systemName: String
    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 34, height: 34)
            .background(Circle().fill(Theme.card))
    }
}

enum DateText {
    /// "Sunday, Dec 6"
    static func eyebrow(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    static func hours(_ seconds: TimeInterval) -> String {
        let h = seconds / 3600
        if h < 1 { return "\(Int(seconds / 60)) min" }
        return h == h.rounded() ? "\(Int(h)) hr" : String(format: "%.1f hr", h)
    }
}
