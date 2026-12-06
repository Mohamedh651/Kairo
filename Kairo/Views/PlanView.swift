import SwiftUI
import SwiftData

struct PlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \Block.start) private var allBlocks: [Block]
    @Query private var plans: [DayPlan]
    @State private var confirmLock = false

    private var tomorrow: Date { Calendar.current.tomorrow(from: model.now) }
    private var blocks: [Block] { allBlocks.filter { $0.day == tomorrow } }
    private var plan: DayPlan? { plans.first { $0.day == tomorrow } }
    private var locked: Bool { plan?.isLocked == true }

    var body: some View {
        NavigationStack {
            Group {
                if locked {
                    lockedView
                } else {
                    DayEditor(day: tomorrow, emergency: false)
                        .safeAreaInset(edge: .bottom) { lockBar }
                }
            }
            .navigationTitle("Plan tomorrow")
        }
    }

    private var lockBar: some View {
        VStack(spacing: 6) {
            PrimaryButton(title: "Lock tomorrow's plan", icon: "lock.fill", disabled: blocks.isEmpty) { confirmLock = true }
            Text(blocks.isEmpty ? "Add at least one block." : "Lock before midnight. After that, only one emergency edit.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
        .confirmationDialog("Lock tomorrow's plan?", isPresented: $confirmLock, titleVisibility: .visible) {
            Button("Lock plan") { lock() }
        } message: {
            Text("\(blocks.count) \(blocks.count == 1 ? "block" : "blocks"). Each one rings when it starts and keeps ringing until you prove you've started.")
        }
    }

    private var lockedView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "lock.fill").font(.title3)
                    VStack(alignment: .leading) {
                        Text("Locked for \(Format.dayTitle(tomorrow))").font(.headline)
                        Text("Alarms are set. Get some sleep.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemBackground)))
                ForEach(blocks) { BlockRow(block: $0, now: model.now) }
            }
            .padding(20)
        }
    }

    private func lock() {
        let p = plan ?? PlanStore.plan(for: tomorrow, in: context, create: true)!
        p.lockedAt = .now
        try? context.save()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Task { await model.refreshSchedule() }
    }
}

/// Add, edit, and delete blocks for one day.
struct DayEditor: View {
    let day: Date
    let emergency: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Block.start) private var allBlocks: [Block]
    @State private var editing: Block?
    @State private var adding = false

    private var blocks: [Block] { allBlocks.filter { $0.day == day } }
    private var yesterdayBlocks: [Block] {
        let y = Calendar.current.date(byAdding: .day, value: -1, to: day)!
        return allBlocks.filter { $0.day == y && $0.groupID == nil }
    }

    var body: some View {
        List {
            Section {
                Text(Format.dayTitle(day)).font(.subheadline).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
            }
            Section {
                ForEach(blocks) { b in
                    Button { if editable(b) { editing = b } } label: { row(b) }
                        .buttonStyle(.plain)
                        .deleteDisabled(!editable(b) || (emergency && blocks.count == 1))
                }
                .onDelete(perform: delete)
                Button { adding = true } label: {
                    Label("Add block", systemImage: "plus").font(.body.weight(.semibold))
                }
            } footer: {
                if emergency {
                    Text("Only blocks that haven't started can change.")
                } else if blocks.isEmpty {
                    Text("Plan the things you'd normally put off. Short, specific blocks work best.")
                }
            }
            if !emergency && blocks.isEmpty && !yesterdayBlocks.isEmpty {
                Section {
                    Button("Copy today's blocks", systemImage: "doc.on.doc") { copyToday() }
                }
            }
        }
        .toolbar {
            if emergency {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheet(isPresented: $adding) {
            NavigationStack { BlockEditorView(day: day, block: nil, requireFuture: emergency) }
        }
        .sheet(item: $editing) { b in
            NavigationStack { BlockEditorView(day: day, block: b, requireFuture: emergency) }
        }
    }

    private func row(_ b: Block) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(b.title).font(.body.weight(.semibold))
                HStack(spacing: 6) {
                    Text(b.timeRange)
                    Text("·")
                    Image(systemName: b.preferredProof.icon)
                    if let g = b.groupName { Text("· \(g)") }
                    if let apps = AppLock.summary(b.allowedAppsData) { Text("· \(apps)") }
                }
                .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if editable(b) { Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary) }
        }
        .contentShape(Rectangle())
    }

    private func editable(_ b: Block) -> Bool {
        if b.isGroup && b.remoteID != nil && b.groupID != nil && b.remoteID != b.id.uuidString { return false }
        return !emergency || b.start > model.now
    }

    private func delete(_ offsets: IndexSet) {
        for i in offsets where editable(blocks[i]) { context.delete(blocks[i]) }
        try? context.save()
    }

    private func copyToday() {
        for old in yesterdayBlocks {
            let b = Block(title: old.title,
                          start: Calendar.current.moving(old.start, to: day),
                          end: Calendar.current.moving(old.end, to: day),
                          preferredProof: old.preferredProof)
            b.allowedAppsData = old.allowedAppsData
            context.insert(b)
        }
        _ = PlanStore.plan(for: day, in: context, create: true)
        try? context.save()
    }
}
