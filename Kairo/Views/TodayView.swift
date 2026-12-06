import SwiftUI
import SwiftData

struct TodayView: View {
    @Binding var tab: Tab
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \Block.start) private var allBlocks: [Block]
    @Query private var plans: [DayPlan]
    @Query private var frozen: [FrozenDay]
    @State private var emergencyOpen = false
    @State private var confirmEmergency = false
    @State private var viewing: Block?

    private var now: Date { model.now }
    private var today: Date { Calendar.current.startOfDay(for: now) }
    private var blocks: [Block] { allBlocks.filter { $0.day == today } }
    private var plan: DayPlan? { plans.first { $0.day == today } }
    private var streak: StreakSummary { Streaks.summary(plans: plans, blocks: allBlocks, frozen: Set(frozen.map(\.day)), now: now) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if plan?.isLocked == true && !blocks.isEmpty {
                        nextCard
                        ForEach(blocks) { b in
                            Button { tap(b) } label: { BlockRow(block: b, now: now) }
                                .buttonStyle(.plain)
                        }
                        if plan?.lockedInTime == false {
                            note("This plan was locked late, so today doesn't count toward your streak.")
                        }
                    } else {
                        notPlanned
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
            .roomBackground()
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("Use today's emergency edit?", isPresented: $confirmEmergency, titleVisibility: .visible) {
                Button("Edit today's plan") { emergencyOpen = true }
            } message: {
                Text("You get one per day. You can change blocks that haven't started yet.")
            }
            .sheet(isPresented: $emergencyOpen, onDismiss: finishEmergency) {
                NavigationStack { DayEditor(day: today, emergency: true).navigationTitle("Emergency edit") }
            }
            .sheet(item: $viewing) { ProofDetailView(block: $0) }
        }
    }

    // MARK: sections

    private var header: some View {
        ScreenHeader(eyebrow: DateText.eyebrow(now), title: "Today", subtitle: summary) {
            StreakBadge(days: streak.current)
            if plan?.isLocked == true {
                Menu {
                    Button("Emergency edit", systemImage: "exclamationmark.triangle") { confirmEmergency = true }
                        .disabled(plan?.emergencyEditUsed == true)
                } label: { HeaderIcon(systemName: "ellipsis") }
                .accessibilityLabel("More")
            }
        }
    }

    private var summary: String {
        guard plan?.isLocked == true, !blocks.isEmpty else { return "Nothing planned" }
        let left = blocks.filter { [.active, .upcoming].contains($0.status(at: now)) }.count
        let missed = blocks.filter { $0.status(at: now) == .missed }.count
        if left == 0 { return missed == 0 ? "Every block done" : "\(blocks.count - missed) of \(blocks.count) done" }
        let secs = blocks.reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) }
        return "\(left) left · \(DateText.hours(secs)) planned"
    }

    @ViewBuilder private var nextCard: some View {
        let done = blocks.filter(\.isDone).count
        let next = blocks.first { [.active, .upcoming].contains($0.status(at: now)) }
        VStack(alignment: .leading, spacing: 6) {
            if let next {
                let active = next.status(at: now) == .active
                Text(active ? "Happening now" : "Up next · \(Format.countdown(to: next.start, from: now))")
                    .font(.footnote.weight(.medium))
                    .opacity(0.75)
                Text(next.title).font(.title2.bold())
                Text([next.timeRange, next.groupName.map { "with \($0)" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).opacity(0.8)
                if active {
                    Button { model.proofBlockID = next.id } label: {
                        Text("Prove you've started").font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(Color(.systemBackground)))
                            .foregroundStyle(Color.primary)
                    }
                    .padding(.top, 6)
                } else if next.start.timeIntervalSince(now) <= 15 * 60 {
                    Button { model.proofBlockID = next.id } label: {
                        Text("Start early").font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().strokeBorder(Color(.systemBackground).opacity(0.6)))
                    }
                    .padding(.top, 6)
                }
            } else {
                Text("All blocks finished").font(.footnote.weight(.medium)).opacity(0.75)
                Text(done == blocks.count ? "You showed up today." : "Today's done.").font(.title2.bold())
            }
            progress(done: done, total: blocks.count).padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(.label)))
        .foregroundStyle(Color(.systemBackground))
    }

    private func progress(done: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                ForEach(0..<max(total, 1), id: \.self) { i in
                    Capsule().fill(Color(.systemBackground).opacity(i < done ? 1 : 0.3)).frame(height: 4)
                }
            }
            Text("\(done) of \(total) done").font(.caption).opacity(0.75)
        }
    }

    @ViewBuilder private var notPlanned: some View {
        let hasHistory = plans.contains(where: \.isLocked)
        EmptyCard(
            icon: hasHistory ? "moon.zzz" : "sunrise",
            title: hasHistory ? "Today wasn't planned" : "Start with tomorrow",
            message: hasHistory
                ? "No plan was locked before midnight, so your streak reset. Plan tomorrow tonight to start a new one."
                : "Lumro works one day ahead. Plan tomorrow tonight, and every block will ring when it starts."
        )
        PrimaryButton(title: "Plan tomorrow", icon: "calendar.badge.plus") { tab = .plan }
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
    }

    // MARK: actions

    private func tap(_ b: Block) {
        switch b.status(at: now) {
        case .active: model.proofBlockID = b.id
        case .done: viewing = b
        case .upcoming where b.start.timeIntervalSince(now) <= 15 * 60: model.proofBlockID = b.id
        default: break
        }
    }

    private func finishEmergency() {
        plan?.emergencyEditUsed = true
        try? context.save()
        Task { await model.refreshSchedule() }
    }
}

/// Shows a finished block's proof.
struct ProofDetailView: View {
    let block: Block
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        StatusMark(status: .done, size: 36)
                        VStack(alignment: .leading) {
                            Text(block.title).font(.title3.bold())
                            Text(block.timeRange).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if let at = block.completedAt {
                        Text("Started at \(Format.time.string(from: at)) · \(block.proofKind?.label ?? "")")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let data = block.proofImage, let img = UIImage(data: data) {
                        Image(uiImage: img).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 18))
                    }
                    if let t = block.proofText {
                        Text(t).padding().frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }
                    Label(block.sharedProof ? "Shared with friends" : "Only you can see this proof",
                          systemImage: block.sharedProof ? "person.2" : "lock")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(20)
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
