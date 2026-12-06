import SwiftUI

/// The alarm screen. Stays up until the block is proven.
struct ProofView: View {
    let block: Block
    @Environment(AppModel.self) private var model
    @Environment(Social.self) private var social
    @Environment(\.dismiss) private var dismiss

    @State private var showCamera = false
    @State private var checking = false
    @State private var message: String?
    @State private var writing = false
    @State private var text = ""
    @State private var pendingImage: Data?
    @State private var pendingText: String?
    @State private var share = false
    @FocusState private var textFocused: Bool

    private var status: BlockStatus { block.status(at: model.now) }
    private var ringing: Bool { model.ringingBlockID == block.id }
    private var canWrite: Bool { block.preferredProof == .text || block.textUnlocked }
    private var canShare: Bool { social.isAvailable && (block.isGroup || !social.friends.isEmpty) }
    private var readyToSubmit: Bool { pendingImage != nil || pendingText != nil }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                topPill.padding(.top, 24)
                Text(Format.time.string(from: block.start))
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(block.title).font(.title.bold()).multilineTextAlignment(.center)
                Text(block.timeRange + (block.groupName.map { " · with \($0)" } ?? ""))
                    .font(.subheadline).foregroundStyle(.secondary)

                if readyToSubmit {
                    confirmSection
                } else if writing {
                    writeSection
                } else {
                    photoSection
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .interactiveDismissDisabled(status == .active)
        .overlay(alignment: .topTrailing) {
            if status != .active {
                Button { model.proofBlockID = nil } label: {
                    Image(systemName: "xmark").font(.headline).padding(12)
                        .background(Circle().fill(Color(.secondarySystemBackground)))
                }
                .padding()
                .accessibilityLabel("Close")
            }
        }
        #if DEBUG
        // testing only: never in App Store builds
        .overlay(alignment: .topLeading) {
            Button("Skip (testing)") {
                model.stopRinging()
                AlarmScheduler.cancel(blockID: block.id)
                block.end = .now
                model.proofBlockID = nil
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
            .padding()
        }
        #endif
        .sheet(isPresented: $showCamera) {
            CameraPicker { img in Task { await verify(img) } }.ignoresSafeArea()
        }
        .onAppear {
            if block.preferredProof == .text { writing = true }
            Task { await ProofVerifier.shared.preload() }
        }
        .onChange(of: status) { _, s in
            if s == .missed { model.proofBlockID = nil }
        }
    }

    // MARK: sections

    private var topPill: some View {
        let label: String
        let icon: String
        switch status {
        case .upcoming: (label, icon) = ("Starting early", "bolt.fill")
        case .active: (label, icon) = (ringing ? "Ringing" : "Started", ringing ? "alarm.fill" : "clock")
        default: (label, icon) = ("Block over", "clock")
        }
        return Label(label, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Capsule().fill(ringing ? Color.red.opacity(0.14) : Color(.secondarySystemBackground)))
            .foregroundStyle(ringing ? .red : .primary)
            .symbolEffect(.pulse, isActive: ringing)
    }

    private var photoSection: some View {
        VStack(spacing: 14) {
            Text("Show that you've started to turn this off.")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { showCamera = true } label: {
                VStack(spacing: 10) {
                    if checking {
                        ProgressView().controlSize(.large)
                        Text("Checking your photo…").font(.subheadline)
                    } else {
                        Image(systemName: "camera.fill").font(.system(size: 30))
                        Text("Photo of what you're doing").font(.subheadline.weight(.medium))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 200)
                .background(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6])))
            }
            .buttonStyle(.plain)
            .disabled(checking)

            if let message {
                Text(message).font(.subheadline).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            PrimaryButton(title: "Take photo", icon: "camera", disabled: checking) { showCamera = true }

            if canWrite {
                Button("Write how I'm starting instead") { writing = true; textFocused = true }
                    .font(.subheadline.weight(.semibold))
            } else {
                Label("Writing unlocks after \(ProofRules.photoTriesBeforeText) tries · \(block.photoAttempts) used",
                      systemImage: "lock")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var writeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How are you starting? What's the first thing you'll do?")
                .font(.body).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .focused($textFocused)
                .frame(minHeight: 150)
                .padding(10)
                .scrollContentBackground(.hidden)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemBackground)))
            Text("At least \(ProofRules.minSentences) sentences.")
                .font(.footnote).foregroundStyle(ProofRules.textIsValid(text) ? .green : .secondary)
            PrimaryButton(title: "Submit", icon: "checkmark", disabled: !ProofRules.textIsValid(text)) {
                pendingText = text.trimmingCharacters(in: .whitespacesAndNewlines)
                textFocused = false
                if !canShare { submit() }
            }
            if block.preferredProof == .photo {
                Button("Back to photo") { writing = false }.font(.subheadline).frame(maxWidth: .infinity)
            }
        }
    }

    private var confirmSection: some View {
        VStack(spacing: 14) {
            if let data = pendingImage, let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(height: 220).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 22))
            }
            Label("Looks like you've started", systemImage: "checkmark.circle.fill")
                .font(.headline).foregroundStyle(.green)
            if canShare {
                Toggle(isOn: $share) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Send proof to friends")
                        Text("They always see that you checked in.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
            }
            PrimaryButton(title: "I'm locked in", icon: "lock.fill") { submit() }
        }
    }

    // MARK: actions

    private func verify(_ img: UIImage) async {
        checking = true
        message = nil
        let result = await ProofVerifier.shared.check(img, against: block.title)
        checking = false
        if result.passed {
            pendingImage = img.proofJPEG()
            if !canShare { submit() }
        } else {
            block.photoAttempts += 1
            let left = ProofRules.photoTriesBeforeText - block.photoAttempts
            let why = result.problem == .tooDark
                ? "That photo is too dark to tell."
                : "That looks more like resting than \(block.title.lowercased())."
            message = left > 0
                ? "\(why) Try again — \(left) more before you can write instead."
                : "\(why) You can try again or write how you're starting."
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    private func submit() {
        let kind: ProofKind = pendingImage != nil ? .photo : .text
        model.complete(block, kind: kind, text: pendingText, image: pendingImage, share: share && canShare)
    }
}
