import SwiftUI

struct GroupsView: View {
    @Environment(Social.self) private var social
    @State private var name = ""
    @State private var sheet: SheetKind?
    @State private var error: String?
    @State private var busy = false

    enum SheetKind: String, Identifiable { case addFriend, createGroup, joinGroup; var id: String { rawValue } }

    var body: some View {
        NavigationStack {
            Group {
                if !social.isAvailable {
                    ScrollView {
                        VStack(spacing: 16) {
                            groupsHeader
                            inviteCard(code: nil)
                            explainer
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                    }
                } else if social.me == nil {
                    signIn
                } else {
                    content
                }
            }
            .roomBackground()
            .navigationTitle("Groups")
            .toolbar(social.me == nil && social.isAvailable ? .visible : .hidden, for: .navigationBar)
            .sheet(item: $sheet) { kind in
                NavigationStack { CodeEntrySheet(kind: kind) }.presentationDetents([.medium])
            }
        }
    }

    private var groupsHeader: some View {
        ScreenHeader(eyebrow: "Accountability", title: "Groups", subtitle: groupsSummary)
    }

    private var groupsSummary: String {
        guard social.isAvailable, social.me != nil else { return "Better together" }
        let g = social.groups.count, f = social.friends.count
        return "\(g) \(g == 1 ? "group" : "groups") · \(f) \(f == 1 ? "friend" : "friends")"
    }

    /// Invite friends; includes your code once you're signed in.
    private func inviteCard(code: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "person.2.fill").font(.title2)
            Text("Do blocks together").font(.title2.bold())
            Text("Keep each other accountable.").font(.body).opacity(0.75)
            ShareLink(item: Invite.url, message: Text(Invite.message(code: code))) {
                Label("Invite friends", systemImage: "square.and.arrow.up")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(.systemBackground)))
                    .foregroundStyle(Color(.label))
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(.label)))
        .foregroundStyle(Color(.systemBackground))
    }

    private var explainer: some View {
        VStack(alignment: .leading, spacing: 12) {
            row("person.2.fill", "Shared blocks", "One person adds a block and it lands in everyone's plan.")
            row("checkmark.circle", "See who showed up", "Everyone's ✓ or ✗ shows in the group. Photos only if they share them.")
            row("flame.fill", "Group streaks", "The streak only grows when everyone proves the block.")
            row("bell.badge", "Nudges", "Ping a friend who hasn't started yet.")
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
    }

    private func row(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var signIn: some View {
        Form {
            Section {
                TextField("Your first name", text: $name).textContentType(.givenName)
            } header: {
                Text("What should friends call you?")
            } footer: {
                if let error { Text(error).foregroundStyle(.red) }
            }
            Section {
                Button(busy ? "Setting up…" : "Continue") {
                    Task {
                        busy = true
                        do { try await social.backend?.signIn(name: name.trimmingCharacters(in: .whitespaces)) }
                        catch { self.error = error.localizedDescription }
                        busy = false
                    }
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || busy)
            }
        }
    }

    private var content: some View {
        List {
            Section {
                groupsHeader.padding(.horizontal, 4)
                inviteCard(code: social.me?.code)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            if let me = social.me {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your friend code").font(.footnote).foregroundStyle(.secondary)
                            Text(me.code).font(.title2.monospaced().bold())
                        }
                        Spacer()
                        ShareLink(item: "Add me on Lumro so we keep each other accountable. My code: \(me.code)") {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
            if !social.inbox.isEmpty {
                Section("Updates") {
                    ForEach(social.inbox, id: \.self) { Text($0).font(.subheadline) }
                }
            }
            Section {
                ForEach(social.groups) { g in
                    NavigationLink { GroupDetailView(groupID: g.id) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.name).font(.body.weight(.semibold))
                                Text("\(g.memberIDs.count) members").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            StreakBadge(days: g.streak)
                        }
                    }
                }
                Button("Create group", systemImage: "plus") { sheet = .createGroup }
                Button("Join with a code", systemImage: "number") { sheet = .joinGroup }
            } header: { Text("Groups") }

            Section {
                ForEach(social.friends) { f in
                    Label(f.name, systemImage: "person.crop.circle")
                }
                Button("Add friend", systemImage: "person.badge.plus") { sheet = .addFriend }
            } header: {
                Text("Friends")
            } footer: {
                Text("Friends are told if your streak breaks, and they see your check-ins.")
            }
        }
    }
}

struct CodeEntrySheet: View {
    let kind: GroupsView.SheetKind
    @Environment(Social.self) private var social
    @Environment(\.dismiss) private var dismiss
    @State private var value = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                TextField(placeholder, text: $value)
                    .textInputAutocapitalization(kind == .createGroup ? .words : .characters)
                    .autocorrectionDisabled()
            } footer: {
                if let error { Text(error).foregroundStyle(.red) }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(busy ? "…" : "Done") { Task { await go() } }
                    .disabled(value.trimmingCharacters(in: .whitespaces).isEmpty || busy)
            }
        }
    }

    private var title: String {
        switch kind {
        case .addFriend: "Add friend"
        case .createGroup: "New group"
        case .joinGroup: "Join group"
        }
    }

    private var placeholder: String {
        switch kind {
        case .addFriend: "Friend's code"
        case .createGroup: "Group name, like DSA squad"
        case .joinGroup: "Group code"
        }
    }

    private func go() async {
        busy = true
        defer { busy = false }
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch kind {
            case .addFriend: try await social.backend?.addFriend(code: v.uppercased())
            case .createGroup: try await social.backend?.createGroup(name: v)
            case .joinGroup: try await social.backend?.joinGroup(code: v.uppercased())
            }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct GroupDetailView: View {
    let groupID: String
    @Environment(Social.self) private var social
    @Environment(AppModel.self) private var model
    @State private var nudged: Set<String> = []
    @State private var viewing: CheckIn?

    private var group: KGroup? { social.group(groupID) }

    var body: some View {
        List {
            if let g = group {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Group code").font(.footnote).foregroundStyle(.secondary)
                            Text(g.code).font(.title3.monospaced().bold())
                        }
                        Spacer()
                        StreakBadge(days: g.streak)
                        ShareLink(item: "Join my Lumro group \"\(g.name)\" with code \(g.code)") {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
                let feed = social.feed(for: g.id)
                let blocks = Dictionary(grouping: feed, by: \.blockKey)
                    .sorted { ($0.value.first?.blockStart ?? .distantPast) > ($1.value.first?.blockStart ?? .distantPast) }
                if blocks.isEmpty {
                    Section {
                        Text("No group blocks yet. Add one from Plan and pick this group under \"Do it with\".")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                ForEach(blocks, id: \.key) { key, items in
                    Section {
                        ForEach(g.memberIDs, id: \.self) { uid in
                            memberRow(uid: uid, name: g.memberNames[uid] ?? "Friend", checkIn: items.first { $0.userID == uid }, block: items.first)
                        }
                    } header: {
                        if let first = items.first {
                            Text("\(first.blockTitle) · \(Format.time.string(from: first.blockStart))")
                        }
                    }
                }
            }
        }
        .navigationTitle(group?.name ?? "Group")
        .roomBackground()
        .sheet(item: $viewing) { c in SharedProofView(checkIn: c) }
    }

    @ViewBuilder
    private func memberRow(uid: String, name: String, checkIn: CheckIn?, block: CheckIn?) -> some View {
        let started = (block?.blockStart ?? .distantFuture) <= model.now
        HStack(spacing: 12) {
            if let c = checkIn {
                StatusMark(status: c.missed ? .missed : .done)
            } else {
                StatusMark(status: .upcoming)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(uid == social.me?.id ? "\(name) (you)" : name).font(.body.weight(.semibold))
                Text(detail(checkIn, started: started)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if let c = checkIn, c.sharedText != nil || c.sharedPhotoURL != nil {
                Button { viewing = c } label: {
                    Image(systemName: c.sharedPhotoURL != nil ? "photo" : "text.quote")
                }
                .buttonStyle(.borderless)
            } else if checkIn == nil, started, uid != social.me?.id, let b = block {
                Button(nudged.contains(uid) ? "Nudged" : "Nudge") {
                    nudged.insert(uid)
                    Task { try? await social.backend?.nudge(userID: uid, groupID: groupID, blockTitle: b.blockTitle) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(nudged.contains(uid))
            }
        }
    }

    private func detail(_ c: CheckIn?, started: Bool) -> String {
        guard let c else { return started ? "Not started" : "Upcoming" }
        if c.missed { return "missed" }
        return "\(Format.time.string(from: c.time)) · \(c.kind?.label ?? "")"
    }
}

struct SharedProofView: View {
    let checkIn: CheckIn
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("\(checkIn.name) · \(checkIn.blockTitle)").font(.headline)
                    if let url = checkIn.sharedPhotoURL {
                        AsyncImage(url: url) { img in img.resizable().scaledToFit() } placeholder: { ProgressView() }
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                    }
                    if let t = checkIn.sharedText {
                        Text(t).padding().frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }
                }
                .padding(20)
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
