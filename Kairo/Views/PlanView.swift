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
                    DayEditor(day: tomorrow, emergency: false, header: AnyView(header))
                        .safeAreaInset(edge: .bottom) { lockBar }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        ScreenHeader(eyebrow: DateText.eyebrow(tomorrow), title: "Tomorrow", subtitle: summary) {
            HStack(spacing: 5) {
                Image(systemName: locked ? "lock.fill" : "clock")
                Text(locked ? "Locked" : "Locks in \(timeLeft)")
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(Capsule().fill(locked ? Color.green.opacity(0.15) : Color(.tertiarySystemFill)))
            .foregroundStyle(locked ? Color.green : Color.primary)
        }
    }

    private var summary: String {
        guard !blocks.isEmpty else { return "Nothing planned yet" }
        let secs = blocks.reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) }
        return "\(blocks.count) \(blocks.count == 1 ? "block" : "blocks") · \(DateText.hours(secs)) planned"
    }

    private var timeLeft: String {
        let s = max(0, Int(tomorrow.timeIntervalSince(model.now)))
        let h = s / 3600, m = (s % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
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
                header
                Label("Alarms are set. Get some sleep.", systemImage: "moon.zzz")
                    .font(.subheadline.weight(.medium))
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                ForEach(blocks) { BlockRow(block: $0, now: model.now) }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .roomBackground()
    }

    private func lock() {
        let p = plan ?? PlanStore.plan(for: tomorrow, in: context, create: true)!
        p.lockedAt = .now
        try? context.save()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Task { await model.refreshSchedule() }
        showPopupSoon(model)
    }
}

/// Lets a sheet or animation finish, then maybe shows a pop-up ad.
@MainActor
func showPopupSoon(_ model: AppModel, after seconds: Double = 0.8) {
    Task { @MainActor in
        try? await Task.sleep(for: .seconds(seconds))
        Ads.shared.maybeShowPopup(pro: Store.shared.isPro, busy: model.adBlocked)
    }
}

/// Add, edit, and delete blocks for one day.
struct DayEditor: View {
    let day: Date
    let emergency: Bool
    var header: AnyView?
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Block.start) private var allBlocks: [Block]
    @State private var editing: Block?
    @State private var adding = false
    @State private var importing: CalendarEvent?
    @State private var cal = CalendarSync.shared

    private var blocks: [Block] { allBlocks.filter { $0.day == day } }
    private var yesterdayBlocks: [Block] {
        let y = Calendar.current.date(byAdding: .day, value: -1, to: day)!
        return allBlocks.filter { $0.day == y && $0.groupID == nil }
    }

    var body: some View {
        List {
            if let header {
                Section {
                    header
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                }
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
            calendarSection
        }
        .listSectionSpacing(.compact)
        .roomBackground()
        .contentMargins(.top, header == nil ? 16 : 0, for: .scrollContent)
        .toolbar {
            if emergency {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheet(isPresented: $adding) {
            NavigationStack { BlockEditorView(day: day, block: nil, requireFuture: emergency) }
        }
        .sheet(item: $importing) { e in
            NavigationStack { BlockEditorView(day: day, block: nil, requireFuture: emergency, prefill: e) }
        }
        .sheet(item: $editing) { b in
            NavigationStack { BlockEditorView(day: day, block: b, requireFuture: emergency) }
        }
    }

    @ViewBuilder private var calendarSection: some View {
        if cal.hasAccess && cal.showEvents {
            let events = cal.events(on: day)
            Section {
                if events.isEmpty {
                    Text("Nothing on your calendar.").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(events) { e in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 2).fill(e.color).frame(width: 4, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.title).font(.subheadline.weight(.medium)).lineLimit(1)
                            Text(e.allDay ? "All day · \(e.calendarName)" : "\(Format.range(e.start, e.end)) · \(e.calendarName)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if !e.allDay && !alreadyPlanned(e) && (!emergency || e.start > model.now) {
                            Button { importing = e } label: {
                                Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(.primary)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Add \(e.title) as a block")
                        }
                    }
                }
            } header: {
                Text("Your calendar")
            } footer: {
                Text("Plan around these, or tap + to turn one into a block.")
            }
        } else if !emergency {
            Section {
                Button("Show my calendar here", systemImage: "calendar") {
                    Task {
                        if await cal.requestAccess() { cal.showEvents = true }
                    }
                }
                if cal.denied {
                    Text("Calendar access is off. Turn it on in Settings → Privacy & Security → Calendars → Lumro.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("See classes and plans from the Calendar app while you plan, so blocks don't clash.")
            }
        }
    }

    private func alreadyPlanned(_ e: CalendarEvent) -> Bool {
        blocks.contains { $0.start < e.end && e.start < $0.end }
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
