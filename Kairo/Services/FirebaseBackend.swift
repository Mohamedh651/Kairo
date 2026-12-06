import Foundation

#if canImport(FirebaseFirestore)
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage
import FirebaseMessaging
import FirebaseFunctions
#if canImport(FirebaseAppCheck)
import FirebaseAppCheck

/// Proves requests come from the real Kairo app (App Attest), so the Firebase
/// project can't be used by scripts that copied its config.
final class KairoAppCheckFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
        #if targetEnvironment(simulator) || DEBUG
        return AppCheckDebugProvider(app: app)
        #else
        return AppAttestProvider(app: app)
        #endif
    }
}
#endif

/// Friends, groups, check-ins, and nudges on Firebase.
///
/// Firestore layout:
///   users/{uid}                      name, code, friends[]   (only you and friends can read)
///   users/{uid}/private/push         fcmToken                (only you)
///   users/{uid}/inbox/{id}           text, time, from        (Cloud Function pushes these)
///   groups/{gid}                     name, code, members[], memberNames{}, streak
///   groups/{gid}/blocks/{key}        title, start, end, day, createdBy, assignee?
///   groups/{gid}/checkins/{key_uid}  blockKey, title, start, uid, name, time, kind, missed, text?, photoURL?
@MainActor
final class FirebaseBackend: SocialBackend {
    var onChange: (() -> Void)?
    private(set) var me: Member?
    private(set) var friends: [Member] = []
    private(set) var groups: [KGroup] = []
    private(set) var inbox: [String] = []
    private(set) var blocked: Set<String> = []
    private var feeds: [String: [CheckIn]] = [:]
    private var listeners: [ListenerRegistration] = []
    private var feedListeners: [String: ListenerRegistration] = [:]
    private var groupBlocksByID: [String: [RemoteBlock]] = [:]
    private var blockListeners: [String: ListenerRegistration] = [:]

    private lazy var db = Firestore.firestore()
    private lazy var functions = Functions.functions()

    static func makeIfConfigured() -> SocialBackend? {
        guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else { return nil }
        if FirebaseApp.app() == nil {
            // App Check in release builds only, so testing isn't slowed by debug-token checks
            #if canImport(FirebaseAppCheck) && !DEBUG
            AppCheck.setAppCheckProviderFactory(KairoAppCheckFactory())
            #endif
            FirebaseApp.configure()
        }
        return FirebaseBackend()
    }

    // MARK: lifecycle

    func start() async {
        // wait for Firebase to restore the saved login
        let uid: String? = await withCheckedContinuation { cont in
            var done = false
            var handle: AuthStateDidChangeListenerHandle?
            handle = Auth.auth().addStateDidChangeListener { _, user in
                guard !done else { return }
                done = true
                if let handle { Auth.auth().removeStateDidChangeListener(handle) }
                cont.resume(returning: user?.uid)
            }
        }
        print("Lumro: restored login: \(uid != nil)")
        guard let uid else { return }
        await loadMe(uid: uid)
        listen(uid: uid)
        if let token = Messaging.messaging().fcmToken {
            try? await db.collection("users").document(uid).collection("private").document("push")
                .setData(["fcmToken": token], merge: true)
        }
    }

    func signIn(name: String) async throws {
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !clean.isEmpty else { throw SocialError.invalid }
        let uid = try await Auth.auth().signInAnonymously().user.uid
        let ref = db.collection("users").document(uid)
        if (try? await ref.getDocument())?.exists == true {
            try await ref.updateData(["name": clean])
        } else {
            try await ref.setData([
                "name": clean, "code": Self.makeCode(), "friends": [], "createdAt": FieldValue.serverTimestamp(),
            ])
        }
        await start()
    }

    private func loadMe(uid: String) async {
        let doc: DocumentSnapshot
        do { doc = try await db.collection("users").document(uid).getDocument() } catch {
            print("Lumro: profile load failed: \(error.localizedDescription)")
            return
        }
        guard let d = doc.data() else { print("Lumro: no profile yet"); return }
        me = Member(id: uid, name: d["name"] as? String ?? "You", code: d["code"] as? String ?? "")
        changed()
    }

    private func listen(uid: String) {
        listeners.forEach { $0.remove() }
        listeners = []

        listeners.append(db.collection("users").document(uid).addSnapshotListener { [weak self] snap, _ in
            let ids = snap?.data()?["friends"] as? [String] ?? []
            Task { @MainActor in await self?.loadFriends(ids) }
        })

        listeners.append(db.collection("groups").whereField("members", arrayContains: uid)
            .addSnapshotListener { [weak self] snap, _ in
                let docs = snap?.documents ?? []
                Task { @MainActor in self?.applyGroups(docs) }
            })

        listeners.append(db.collection("users").document(uid).collection("private").document("blocks")
            .addSnapshotListener { [weak self] snap, _ in
                let ids = snap?.data()?["ids"] as? [String] ?? []
                Task { @MainActor in self?.blocked = Set(ids); self?.changed() }
            })

        listeners.append(db.collection("users").document(uid).collection("inbox")
            .order(by: "time", descending: true).limit(to: 10)
            .addSnapshotListener { [weak self] snap, _ in
                let texts = snap?.documents.compactMap { $0.data()["text"] as? String } ?? []
                Task { @MainActor in self?.inbox = texts; self?.changed() }
            })
    }

    private func loadFriends(_ ids: [String]) async {
        var list: [Member] = []
        for id in ids {
            if let d = try? await db.collection("users").document(id).getDocument().data() {
                list.append(Member(id: id, name: d["name"] as? String ?? "Friend", code: d["code"] as? String ?? ""))
            }
        }
        friends = list.sorted { $0.name < $1.name }
        changed()
    }

    private func applyGroups(_ docs: [QueryDocumentSnapshot]) {
        groups = docs.map { doc in
            let d = doc.data()
            return KGroup(id: doc.documentID,
                          name: d["name"] as? String ?? "Group",
                          code: d["code"] as? String ?? "",
                          memberIDs: d["members"] as? [String] ?? [],
                          memberNames: d["memberNames"] as? [String: String] ?? [:],
                          streak: d["streak"] as? Int ?? 0)
        }.sorted { $0.name < $1.name }

        for g in groups where feedListeners[g.id] == nil {
            let since = Calendar.current.date(byAdding: .day, value: -2, to: .now)!
            feedListeners[g.id] = db.collection("groups").document(g.id).collection("checkins")
                .whereField("start", isGreaterThan: Timestamp(date: since))
                .addSnapshotListener { [weak self] snap, _ in
                    let docs = snap?.documents ?? []
                    Task { @MainActor in self?.applyFeed(groupID: g.id, docs) }
                }
        }
        for g in groups where blockListeners[g.id] == nil {
            let since = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: -2, to: .now)!)
            let name = g.name
            blockListeners[g.id] = db.collection("groups").document(g.id).collection("blocks")
                .whereField("day", isGreaterThanOrEqualTo: Timestamp(date: since))
                .addSnapshotListener { [weak self] snap, _ in
                    let docs = snap?.documents ?? []
                    Task { @MainActor in
                        self?.groupBlocksByID[g.id] = docs.compactMap { Self.remoteBlock($0, groupID: g.id, groupName: name) }
                        self?.changed()
                    }
                }
        }
        changed()
    }

    nonisolated private static func remoteBlock(_ doc: QueryDocumentSnapshot, groupID: String, groupName: String) -> RemoteBlock? {
        let d = doc.data()
        guard let s = (d["start"] as? Timestamp)?.dateValue(), let e = (d["end"] as? Timestamp)?.dateValue() else { return nil }
        return RemoteBlock(key: doc.documentID, groupID: groupID, groupName: groupName,
                           title: d["title"] as? String ?? "Group block", start: s, end: e,
                           assignee: d["assignee"] as? String)
    }

    func blocks(for groupID: String) -> [RemoteBlock] { groupBlocksByID[groupID] ?? [] }

    private func applyFeed(groupID: String, _ docs: [QueryDocumentSnapshot]) {
        feeds[groupID] = docs.map { doc in
            let d = doc.data()
            return CheckIn(id: doc.documentID,
                           blockKey: d["blockKey"] as? String ?? "",
                           blockTitle: d["title"] as? String ?? "",
                           blockStart: (d["start"] as? Timestamp)?.dateValue() ?? .distantPast,
                           userID: d["uid"] as? String ?? "",
                           name: d["name"] as? String ?? "",
                           time: (d["time"] as? Timestamp)?.dateValue() ?? .now,
                           kind: (d["kind"] as? String).flatMap(ProofKind.init),
                           missed: d["missed"] as? Bool ?? false,
                           sharedText: d["text"] as? String,
                           sharedPhotoURL: (d["photoURL"] as? String).flatMap(URL.init)
                               .flatMap { $0.scheme == "https" && $0.host == "firebasestorage.googleapis.com" ? $0 : nil })
        }
        changed()
    }

    func feed(for groupID: String) -> [CheckIn] { feeds[groupID] ?? [] }

    // MARK: friends and groups

    func addFriend(code: String) async throws {
        guard me != nil else { throw SocialError.notSignedIn }
        try await callServer("addFriend", ["code": code])
    }

    func createGroup(name: String) async throws {
        guard let me else { throw SocialError.notSignedIn }
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !clean.isEmpty else { throw SocialError.invalid }
        try await db.collection("groups").addDocument(data: [
            "name": clean, "code": Self.makeCode(), "members": [me.id],
            "memberNames": [me.id: me.name], "streak": 0, "createdAt": FieldValue.serverTimestamp(),
        ])
    }

    func joinGroup(code: String) async throws {
        guard me != nil else { throw SocialError.notSignedIn }
        try await callServer("joinGroup", ["code": code])
    }

    func leaveGroup(_ id: String) async throws {
        guard let me else { throw SocialError.notSignedIn }
        try await db.collection("groups").document(id).updateData(["members": FieldValue.arrayRemove([me.id])])
    }

    // MARK: blocks and check-ins

    func publishGroupBlock(_ b: RemoteBlock) async throws {
        guard let me else { throw SocialError.notSignedIn }
        var data: [String: Any] = [
            "title": b.title, "start": Timestamp(date: b.start), "end": Timestamp(date: b.end),
            "day": Timestamp(date: Calendar.current.startOfDay(for: b.start)), "createdBy": me.id,
        ]
        if let a = b.assignee { data["assignee"] = a }
        try await db.collection("groups").document(b.groupID).collection("blocks").document(b.key).setData(data)
    }

    func groupBlocks(for day: Date) async -> [RemoteBlock] {
        let start = Calendar.current.startOfDay(for: day)
        var out: [RemoteBlock] = []
        for g in groups {
            guard let snap = try? await db.collection("groups").document(g.id).collection("blocks")
                .whereField("day", isEqualTo: Timestamp(date: start)).getDocuments() else { continue }
            out += snap.documents.compactMap { Self.remoteBlock($0, groupID: g.id, groupName: g.name) }
        }
        return out
    }

    func postCheckIn(block: Block, kind: ProofKind, share: Bool) async throws {
        guard let me else { throw SocialError.notSignedIn }
        var data: [String: Any] = [
            "blockKey": block.remoteID ?? block.id.uuidString, "title": block.title,
            "start": Timestamp(date: block.start), "uid": me.id, "name": me.name,
            "time": Timestamp(date: block.completedAt ?? .now), "kind": kind.rawValue, "missed": false,
        ]
        if share {
            if let text = block.proofText, ContentFilter.isClean(text) { data["text"] = String(text.prefix(1000)) }
            if let img = block.proofImage {
                let ref = Storage.storage().reference().child("proofs/\(me.id)/\(block.id.uuidString).jpg")
                let meta = StorageMetadata()
                meta.contentType = "image/jpeg"
                _ = try await ref.putDataAsync(img, metadata: meta)
                data["photoURL"] = try await ref.downloadURL().absoluteString
            }
        }
        if let gid = block.groupID {
            let key = "\(block.remoteID ?? block.id.uuidString)_\(me.id)"
            try await db.collection("groups").document(gid).collection("checkins").document(key).setData(data)
        }
        // friends see that you checked in
        for f in friends {
            try? await sendInbox(to: f.id, "\(me.name) started \(block.title).")
        }
    }

    func reportMissed(block: Block) async {
        guard let me, let gid = block.groupID else { return }
        let key = "\(block.remoteID ?? block.id.uuidString)_\(me.id)"
        try? await db.collection("groups").document(gid).collection("checkins").document(key).setData([
            "blockKey": block.remoteID ?? block.id.uuidString, "title": block.title,
            "start": Timestamp(date: block.start), "uid": me.id, "name": me.name,
            "time": Timestamp(date: block.end), "missed": true,
        ])
    }

    func reportStreakBroken(previous: Int) async {
        guard let me else { return }
        for f in friends {
            try? await sendInbox(to: f.id, "\(me.name) broke a \(previous)-day streak.")
        }
    }

    func nudge(userID: String, groupID: String, blockTitle: String) async throws {
        guard me != nil else { throw SocialError.notSignedIn }
        try await callServer("nudge", ["userID": userID, "groupID": groupID, "blockTitle": String(blockTitle.prefix(80))])
    }

    // MARK: helpers

    private func sendInbox(to uid: String, _ text: String) async throws {
        try await db.collection("users").document(uid).collection("inbox").addDocument(data: [
            "text": String(text.prefix(200)), "time": FieldValue.serverTimestamp(), "from": me?.id ?? "",
        ])
    }

    // MARK: safety

    func block(userID: String) async throws {
        guard me != nil else { throw SocialError.notSignedIn }
        blocked.insert(userID)
        changed()
        try await callServer("blockUser", ["userID": userID])
    }

    func unblock(userID: String) async throws {
        guard me != nil else { throw SocialError.notSignedIn }
        blocked.remove(userID)
        changed()
        try await callServer("unblockUser", ["userID": userID])
    }

    func report(_ r: ContentReport) async throws {
        guard me != nil else { throw SocialError.notSignedIn }
        var data: [String: Any] = ["userID": r.userID, "reason": r.reason.rawValue, "note": r.note]
        if let g = r.groupID { data["groupID"] = g }
        if let c = r.checkInID { data["checkInID"] = c }
        try await callServer("report", data)
    }

    /// Deletes everything about you on the server, then signs out.
    func deleteAccount() async throws {
        guard me != nil else { throw SocialError.notSignedIn }
        try await callServer("deleteAccount", [:])
        listeners.forEach { $0.remove() }
        listeners = []
        feedListeners.values.forEach { $0.remove() }
        feedListeners = [:]
        blockListeners.values.forEach { $0.remove() }
        blockListeners = [:]
        groupBlocksByID = [:]
        try? Auth.auth().signOut()
        me = nil
        friends = []
        groups = []
        inbox = []
        blocked = []
        feeds = [:]
        changed()
    }

    /// Calls a Cloud Function; its error message is shown to the user.
    private func callServer(_ name: String, _ data: [String: Any]) async throws {
        do {
            _ = try await functions.httpsCallable(name).call(data)
        } catch let error as NSError where error.domain == FunctionsErrorDomain {
            throw ServerError(message: error.localizedDescription)
        }
    }

    private struct ServerError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private func changed() { onChange?() }

    /// 6 characters without look-alikes (no 0/O, 1/I).
    private static func makeCode() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<6).map { _ in chars.randomElement()! })
    }
}

#else
/// Firebase isn't linked in this build, so social features stay off.
@MainActor
enum FirebaseBackend {
    static func makeIfConfigured() -> SocialBackend? { nil }
}
#endif
