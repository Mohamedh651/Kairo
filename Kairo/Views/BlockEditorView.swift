import SwiftUI
import SwiftData
import FamilyControls

struct BlockEditorView: View {
    let day: Date
    let block: Block?
    let requireFuture: Bool
    var prefill: CalendarEvent? = nil

    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppLock.self) private var appLock
    @Environment(Social.self) private var social

    @State private var title = ""
    @State private var start = Date()
    @State private var end = Date()
    @State private var proof: ProofKind = .photo
    @State private var selection = FamilyActivitySelection()
    @State private var lockApps = false
    @State private var pickingApps = false
    @State private var groupID: String?
    @State private var assignee: String?   // nil = everyone
    @State private var error: String?
    @State private var saving = false

    private let suggestions = ["Study", "Homework", "Gym", "Deep work", "Read", "Clean room", "Practice", "Write"]

    var body: some View {
        Form {
            Section {
                TextField("What will you do?", text: $title)
                    .font(.title3.weight(.semibold))
                    .submitLabel(.done)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(suggestions, id: \.self) { s in
                            Button(s) { title = s }
                                .font(.footnote.weight(.medium))
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(Capsule().fill(Color(.tertiarySystemFill)))
                                .buttonStyle(.plain)
                        }
                    }
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 10, trailing: 16))
            }

            Section("Time") {
                DatePicker("Starts", selection: $start, displayedComponents: .hourAndMinute)
                DatePicker("Ends", selection: $end, displayedComponents: .hourAndMinute)
                Text(durationText).font(.footnote).foregroundStyle(.secondary)
                if let clash = calendarClash {
                    Label("Overlaps \(clash.title) on your calendar (\(Format.range(clash.start, clash.end)))",
                          systemImage: "calendar.badge.exclamationmark")
                        .font(.footnote).foregroundStyle(.orange)
                }
            }

            Section {
                Picker("Proof", selection: $proof) {
                    Label("Photo", systemImage: "camera").tag(ProofKind.photo)
                    Label("Text", systemImage: "text.alignleft").tag(ProofKind.text)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("How you'll prove you started")
            } footer: {
                Text(proof == .photo
                     ? "Take a photo of what you're doing. After 3 photos that don't match, you can write instead."
                     : "Write two sentences about how you're starting. Good for blocks that are hard to photograph.")
            }

            Section {
                if appLock.isAuthorized {
                    Toggle("Lock other apps", isOn: $lockApps)
                    if lockApps {
                        Button { pickingApps = true } label: {
                            HStack {
                                Text("Allowed apps")
                                Spacer()
                                Text(allowedSummary).foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    Button("Turn on app locking", systemImage: "lock.shield") {
                        Task { await appLock.requestAuthorization() }
                    }
                    if let e = appLock.lastError { Text(e).font(.footnote).foregroundStyle(.secondary) }
                }
            } header: {
                Text("Apps")
            } footer: {
                if appLock.isAuthorized && lockApps {
                    Text("Once you prove you've started, everything except your allowed apps is locked until the block ends.")
                }
            }

            if social.isAvailable && !social.groups.isEmpty && (block == nil || block?.groupID == nil) {
                Section {
                    Picker("Do it with", selection: $groupID) {
                        Text("Just me").tag(String?.none)
                        ForEach(social.groups) { g in Text(g.name).tag(Optional(g.id)) }
                    }
                    if let g = social.group(groupID) {
                        Picker("Who's doing it", selection: $assignee) {
                            Text("Everyone").tag(String?.none)
                            ForEach(members(of: g), id: \.id) { m in Text(m.name).tag(Optional(m.id)) }
                        }
                    }
                } footer: {
                    if groupID != nil { Text(groupFooter) }
                }
                .onChange(of: groupID) { assignee = nil }
            }

            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }

            if let block {
                Section {
                    Button("Delete block", role: .destructive) {
                        context.delete(block)
                        try? context.save()
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(block == nil ? "New block" : "Edit block")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || saving)
            }
        }
        .familyActivityPicker(isPresented: $pickingApps, selection: $selection)
        .onAppear(perform: load)
    }

    private var durationText: String {
        let (s, e) = resolvedTimes
        let mins = Int(e.timeIntervalSince(s) / 60)
        guard mins > 0 else { return "Ends must be after starts." }
        return mins >= 60 ? "\(mins / 60) hr \(mins % 60 == 0 ? "" : "\(mins % 60) min")" : "\(mins) min"
    }

    private var calendarClash: CalendarEvent? {
        let (s, e) = resolvedTimes
        guard let c = CalendarSync.shared.conflict(start: s, end: e), c.id != prefill?.id else { return nil }
        return c
    }

    /// Group members, you first, without anyone you blocked.
    private func members(of g: KGroup) -> [(id: String, name: String)] {
        let me = social.me?.id
        return g.memberIDs.filter { !social.blocked.contains($0) }
            .map { (id: $0, name: $0 == me ? "Me" : g.memberNames[$0] ?? "Friend") }
            .sorted { ($0.id == me ? 0 : 1, $0.name) < ($1.id == me ? 0 : 1, $1.name) }
    }

    private var assignedToOther: Bool { assignee != nil && assignee != social.me?.id }

    private var groupFooter: String {
        guard let a = assignee else {
            return "This block is added to everyone's plan. The group streak continues only if everyone proves it."
        }
        if !assignedToOther {
            return "Only you get this block and its alarm. The group sees when you prove it."
        }
        let name = social.group(groupID)?.memberNames[a] ?? "They"
        return "Only \(name) gets this block and its alarm. It won't be in your plan; you'll see if it got done in the group."
    }

    private var allowedSummary: String {
        let n = selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count
        return n == 0 ? "None" : "\(n)"
    }

    private var resolvedTimes: (Date, Date) {
        let cal = Calendar.current
        return (cal.moving(start, to: day), cal.moving(end, to: day))
    }

    private func load() {
        if let b = block {
            title = b.title
            start = b.start
            end = b.end
            proof = b.preferredProof
            lockApps = b.allowedAppsData != nil
            selection = AppLock.decode(b.allowedAppsData)
            groupID = b.groupID
        } else if let prefill {
            title = prefill.title
            start = prefill.start
            end = prefill.end
        } else {
            // default: next round hour, 1 hour long
            let cal = Calendar.current
            let last = PlanStore.blocks(on: day, in: context).last?.end
            let base = last ?? cal.date(bySettingHour: 9, minute: 0, second: 0, of: day)!
            start = base
            end = base.addingTimeInterval(3600)
        }
    }

    private func save() {
        let (s, e) = resolvedTimes
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard e > s else { error = "The block has to end after it starts."; return }
        guard e.timeIntervalSince(s) >= 10 * 60 else { error = "Blocks need to be at least 10 minutes."; return }
        if requireFuture && s <= .now { error = "During an emergency edit, blocks have to start later than now."; return }
        if assignedToOther, let groupID, let g = social.group(groupID), block?.groupID == nil {
            // someone else's block: it lives in the group, not in your plan
            let remote = RemoteBlock(key: (block?.id ?? UUID()).uuidString, groupID: g.id, groupName: g.name,
                                     title: name, start: s, end: e, assignee: assignee)
            Task { try? await social.backend?.publishGroupBlock(remote) }
            if let block {
                context.delete(block)
                try? context.save()
                Task { await model.refreshSchedule() }
            }
            dismiss()
            return
        }
        if let clash = PlanStore.overlaps(s, e, excluding: block?.id, on: day, in: context) {
            error = "This overlaps with \(clash.title) (\(clash.timeRange))."
            return
        }

        let b: Block
        if let block {
            b = block
            b.title = name
            b.start = s
            b.end = e
            b.day = Calendar.current.startOfDay(for: s)
            b.preferredProof = proof
        } else {
            b = Block(title: name, start: s, end: e, preferredProof: proof)
            context.insert(b)
        }
        b.allowedAppsData = lockApps ? AppLock.encode(selection) : nil
        _ = PlanStore.plan(for: day, in: context, create: true)

        if let groupID, b.groupID == nil, let g = social.group(groupID) {
            let remote = RemoteBlock(key: b.id.uuidString, groupID: g.id, groupName: g.name, title: name, start: s, end: e,
                                     assignee: assignee)
            Task { try? await social.backend?.publishGroupBlock(remote) }
            b.groupID = g.id
            b.groupName = g.name
            b.remoteID = b.id.uuidString
        }
        try? context.save()
        if requireFuture { Task { await model.refreshSchedule() } }
        dismiss()
    }
}
