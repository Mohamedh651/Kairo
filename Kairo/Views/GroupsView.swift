import SwiftUI

struct GroupsView: View {
    @Environment(Social.self) private var social
    @State private var name = ""
    @State private var sheet: SheetKind?
    @State private var error: String?
    @State private var busy = false
    @State private var reporting: ReportTarget?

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
                VStack(alignment: .leading, spacing: 6) {
                    if let error { Text(error).foregroundStyle(.red) }
                    Text("By continuing, you agree to Lumro's [Community Rules](\(Support.rulesURL.absoluteString)). There's zero tolerance for abusive or inappropriate photos, text, or names. You can report or block anyone.")
                }
            }
            Section {
                Button(busy ? "Setting up…" : "Continue") {
                    Task {
                        busy = true
                        let n = name.trimmingCharacters(in: .whitespaces)
                        if !ContentFilter.isClean(n) { error = ContentFilter.message; busy = false; return }
                        do { try await social.backend?.signIn(name: n) }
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
                                Text("\(g.memberIDs.count) \(g.memberIDs.count == 1 ? "member" : "members")").font(.footnote).foregroundStyle(.secondary)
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
                        .swipeActions {
                            Button("Block", role: .destructive) { Task { try? await social.backend?.block(userID: f.id) } }
                        }
                        .contextMenu {
                            Button("Report \(f.name)", systemImage: "flag") { reporting = ReportTarget(userID: f.id, name: f.name, groupID: nil, checkInID: nil) }
                            Button("Block \(f.name)", systemImage: "hand.raised", role: .destructive) { Task { try? await social.backend?.block(userID: f.id) } }
                        }
                }
                Button("Add friend", systemImage: "person.badge.plus") { sheet = .addFriend }
            } header: {
                Text("Friends")
            } footer: {
                Text("Friends are told if your streak breaks, and they see your check-ins. Swipe a friend to block them.")
            }

            Section {
                NavigationLink { SettingsView() } label: {
                    Label("Account settings", systemImage: "person.crop.circle")
                }
            } footer: {
                Text("Blocked people, community rules, support, and deleting your account are in Settings.")
            }
        }
        .sheet(item: $reporting) { ReportSheet(target: $0) }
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
            case .createGroup:
                guard ContentFilter.isClean(v) else { error = ContentFilter.message; return }
                try await social.backend?.createGroup(name: v)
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
                let rows = blockRows(g, feed: feed)
                if rows.isEmpty {
                    Section {
                        Text("No group blocks yet. Add one from Plan and pick this group under \"Do it with\".")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                ForEach(rows, id: \.key) { row in
                    let items = feed.filter { $0.blockKey == row.key }
                    Section {
                        ForEach(row.people(g).filter { !social.blocked.contains($0) }, id: \.self) { uid in
                            memberRow(uid: uid, name: g.memberNames[uid] ?? "Friend",
                                      checkIn: items.first { $0.userID == uid }, title: row.title, start: row.start)
                        }
                    } header: {
                        HStack {
                            Text("\(row.title) · \(Format.day(row.start)) \(Format.time.string(from: row.start))")
                            Spacer()
                            if let a = row.assignee {
                                Label(a == social.me?.id ? "You" : g.memberNames[a] ?? "One person", systemImage: "person.fill")
                                    .textCase(nil)
                            }
                        }
                    }
                }
            }
        }
        .sheet(item: $reporting) { ReportSheet(target: $0) }
        .navigationTitle(group?.name ?? "Group")
        .roomBackground()
        .sheet(item: $viewing) { c in SharedProofView(checkIn: c) }
    }

    @State private var reporting: ReportTarget?

    @ViewBuilder
    private func memberRow(uid: String, name: String, checkIn: CheckIn?, title: String, start: Date) -> some View {
        let started = start <= model.now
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
            } else if checkIn == nil, started, uid != social.me?.id {
                Button(nudged.contains(uid) ? "Nudged" : "Nudge") {
                    nudged.insert(uid)
                    Task { try? await social.backend?.nudge(userID: uid, groupID: groupID, blockTitle: title) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(nudged.contains(uid))
            }
        }
        .contextMenu {
            if uid != social.me?.id {
                Button("Report \(name)", systemImage: "flag") {
                    reporting = ReportTarget(userID: uid, name: name, groupID: groupID, checkInID: checkIn?.id)
                }
                Button("Block \(name)", systemImage: "hand.raised", role: .destructive) {
                    Task { try? await social.backend?.block(userID: uid) }
                }
            }
        }

    }

    /// Group blocks, plus older ones only known from check-ins. Newest first.
    private func blockRows(_ g: KGroup, feed: [CheckIn]) -> [GroupBlockRow] {
        var rows = social.blocks(for: g.id).map {
            GroupBlockRow(key: $0.key, title: $0.title, start: $0.start, assignee: $0.assignee)
        }
        for c in feed where !rows.contains(where: { $0.key == c.blockKey }) {
            rows.append(GroupBlockRow(key: c.blockKey, title: c.blockTitle, start: c.blockStart, assignee: nil))
        }
        return rows.sorted { $0.start > $1.start }
    }

    private func detail(_ c: CheckIn?, started: Bool) -> String {
        guard let c else { return started ? "Not started" : "Upcoming" }
        if c.missed { return "missed" }
        return "\(Format.time.string(from: c.time)) · \(c.kind?.label ?? "")"
    }
}

/// One block on the group screen.
struct GroupBlockRow {
    let key: String
    let title: String
    let start: Date
    let assignee: String?

    /// Who has to prove it: the one person, or everyone in the group.
    func people(_ g: KGroup) -> [String] {
        if let a = assignee, g.memberIDs.contains(a) { return [a] }
        return g.memberIDs
    }
}

struct SharedProofView: View {
    let checkIn: CheckIn
    @Environment(\.dismiss) private var dismiss
    @Environment(Social.self) private var social
    @State private var reporting: ReportTarget?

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
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("Report", systemImage: "flag") {
                            reporting = ReportTarget(userID: checkIn.userID, name: checkIn.name, groupID: nil, checkInID: checkIn.id)
                        }
                        Button("Block \(checkIn.name)", systemImage: "hand.raised", role: .destructive) {
                            Task { try? await social.backend?.block(userID: checkIn.userID); dismiss() }
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Report or block")
                }
            }
            .sheet(item: $reporting) { ReportSheet(target: $0) }
        }
    }
}


// MARK: safety

struct ReportTarget: Identifiable {
    var id: String { userID + (checkInID ?? "") }
    let userID: String
    let name: String
    let groupID: String?
    let checkInID: String?
}

/// Report someone. Reports go to the developer for review within 24 hours.
struct ReportSheet: View {
    let target: ReportTarget
    @Environment(Social.self) private var social
    @Environment(\.dismiss) private var dismiss
    @State private var reason: ContentReport.Reason = .inappropriate
    @State private var note = ""
    @State private var alsoBlock = true
    @State private var sent = false
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                if sent {
                    Section {
                        Label("Thanks. We review every report within 24 hours and remove content that breaks the rules.", systemImage: "checkmark.shield")
                    }
                } else {
                    Section("What's wrong?") {
                        Picker("Reason", selection: $reason) {
                            ForEach(ContentReport.Reason.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    Section("Anything else? (optional)") {
                        TextField("What happened", text: $note, axis: .vertical).lineLimit(3...6)
                    }
                    Section {
                        Toggle("Also block \(target.name)", isOn: $alsoBlock)
                    } footer: {
                        Text("Blocking hides their check-ins and photos, removes them from your friends, and stops their nudges.")
                    }
                    if let error { Section { Text(error).foregroundStyle(.red) } }
                }
            }
            .navigationTitle("Report \(target.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(sent ? "Done" : "Cancel") { dismiss() } }
                if !sent {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(busy ? "…" : "Send") { Task { await send() } }.disabled(busy)
                    }
                }
            }
        }
    }

    private func send() async {
        busy = true
        defer { busy = false }
        do {
            try await social.backend?.report(ContentReport(userID: target.userID, groupID: target.groupID,
                                                          checkInID: target.checkInID, reason: reason,
                                                          note: String(note.prefix(500))))
            if alsoBlock { try await social.backend?.block(userID: target.userID) }
            sent = true
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Blocked people, rules, support, and deleting your account.
struct AccountSection: View {
    @Environment(Social.self) private var social
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var error: String?

    var body: some View {
        Section {
            NavigationLink { BlockedListView() } label: {
                LabeledContent("Blocked people", value: "\(social.blocked.count)")
            }
            Link(destination: Support.rulesURL) { Label("Community rules", systemImage: "list.bullet.rectangle") }
            Link(destination: Support.url) { Label("Contact support", systemImage: "envelope") }
            Button(deleting ? "Deleting…" : "Delete account", systemImage: "trash", role: .destructive) { confirmDelete = true }
                .disabled(deleting)
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
        } header: {
            Text("Account")
        } footer: {
            Text("Deleting your account removes your name, friend code, friends, group memberships, check-ins, and shared photos from Lumro's servers. Your plans and streak on this phone stay.")
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) {
                Task {
                    deleting = true
                    do { try await social.backend?.deleteAccount() } catch { self.error = error.localizedDescription }
                    deleting = false
                }
            }
        } message: {
            Text("This permanently deletes your friends and groups data. It can't be undone.")
        }
    }
}

struct BlockedListView: View {
    @Environment(Social.self) private var social

    var body: some View {
        List {
            if social.blocked.isEmpty {
                Text("You haven't blocked anyone.").foregroundStyle(.secondary)
            }
            ForEach(Array(social.blocked).sorted(), id: \.self) { uid in
                HStack {
                    Label(social.blockedNames[uid] ?? "Blocked person", systemImage: "hand.raised")
                    Spacer()
                    Button("Unblock") { Task { try? await social.backend?.unblock(userID: uid) } }
                        .buttonStyle(.bordered)
                }
            }
        }
        .navigationTitle("Blocked")
        .roomBackground()
    }
}
