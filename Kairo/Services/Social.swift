import Foundation
import SwiftUI

struct Member: Identifiable, Hashable, Codable {
    let id: String
    var name: String
    var code: String
}

struct KGroup: Identifiable, Hashable {
    let id: String
    var name: String
    var code: String
    var memberIDs: [String]
    var memberNames: [String: String]
    var streak: Int
}

struct CheckIn: Identifiable, Hashable {
    let id: String
    let blockKey: String
    let blockTitle: String
    let blockStart: Date
    let userID: String
    let name: String
    let time: Date
    let kind: ProofKind?
    let missed: Bool
    let sharedText: String?
    let sharedPhotoURL: URL?
}

struct RemoteBlock: Hashable {
    let key: String
    let groupID: String
    let groupName: String
    let title: String
    let start: Date
    let end: Date
    /// The one member doing it, or nil for everyone.
    var assignee: String? = nil
}

/// What the social features need from a backend.
@MainActor
protocol SocialBackend: AnyObject {
    var onChange: (() -> Void)? { get set }
    var me: Member? { get }
    var friends: [Member] { get }
    var groups: [KGroup] { get }
    var inbox: [String] { get }
    func feed(for groupID: String) -> [CheckIn]
    /// Recent blocks in a group, for the group screen.
    func blocks(for groupID: String) -> [RemoteBlock]
    func start() async
    func signIn(name: String) async throws
    func addFriend(code: String) async throws
    func createGroup(name: String) async throws
    func joinGroup(code: String) async throws
    func leaveGroup(_ id: String) async throws
    func publishGroupBlock(_ b: RemoteBlock) async throws
    func groupBlocks(for day: Date) async -> [RemoteBlock]
    func postCheckIn(block: Block, kind: ProofKind, share: Bool) async throws
    func reportMissed(block: Block) async
    func reportStreakBroken(previous: Int) async
    func nudge(userID: String, groupID: String, blockTitle: String) async throws

    // safety
    var blocked: Set<String> { get }
    func block(userID: String) async throws
    func unblock(userID: String) async throws
    func report(_ report: ContentReport) async throws
    func deleteAccount() async throws
}

/// What a user reports, and why.
struct ContentReport {
    enum Reason: String, CaseIterable, Identifiable {
        case inappropriate, harassment, spam, other
        var id: String { rawValue }
        var label: String {
            switch self {
            case .inappropriate: "Inappropriate photo or text"
            case .harassment: "Harassment or bullying"
            case .spam: "Spam"
            case .other: "Something else"
            }
        }
    }
    let userID: String
    let groupID: String?
    let checkInID: String?
    let reason: Reason
    let note: String
}

enum SocialError: LocalizedError {
    case notSignedIn, notFound, invalid
    var errorDescription: String? {
        switch self {
        case .notSignedIn: "Sign in first."
        case .notFound: "No one found with that code."
        case .invalid: "That doesn't look right. Check it and try again."
        }
    }
}

/// App-facing social state. Uses Firebase when it's set up; otherwise reports unavailable.
@MainActor
@Observable
final class Social {
    static let shared = Social()

    private(set) var backend: SocialBackend?
    private(set) var revision = 0

    var isAvailable: Bool { backend != nil }
    // reading `revision` makes views redraw when the backend changes
    var me: Member? { _ = revision; return backend?.me }
    var friends: [Member] { _ = revision; return backend?.friends ?? [] }
    var groups: [KGroup] { _ = revision; return backend?.groups ?? [] }
    var inbox: [String] { _ = revision; return backend?.inbox ?? [] }
    var blocked: Set<String> { _ = revision; return backend?.blocked ?? [] }
    /// Names remembered for people you blocked, for the Blocked list.
    var blockedNames: [String: String] {
        var out: [String: String] = [:]
        for g in groups { for (k, v) in g.memberNames where blocked.contains(k) { out[k] = v } }
        return out
    }

    private init() {
        backend = Features.groups ? FirebaseBackend.makeIfConfigured() : nil
        backend?.onChange = { [weak self] in self?.revision += 1 }
    }

    func start() async { await backend?.start() }
    /// Group check-ins, without anyone you've blocked.
    func feed(for groupID: String) -> [CheckIn] {
        _ = revision
        let hidden = blocked
        return (backend?.feed(for: groupID) ?? []).filter { !hidden.contains($0.userID) }
    }

    /// Recent group blocks, newest first.
    func blocks(for groupID: String) -> [RemoteBlock] {
        _ = revision
        return (backend?.blocks(for: groupID) ?? []).sorted { $0.start > $1.start }
    }

    func group(_ id: String?) -> KGroup? { groups.first { $0.id == id } }
}

/// Features that are built but not shipped yet.
enum Features {
    /// Friends and groups come in a later version. They need account deletion
    /// and Report/Block tools before Apple will approve them.
    static let groups = true
}

/// Invite link and text.
enum Invite {
    /// Set this to the number in your App Store link (apps.apple.com/app/id1234567890)
    /// once the app is approved. Until then, invites link to the GitHub page.
    static let appStoreID: String? = nil

    static var url: URL {
        if let id = appStoreID { return URL(string: "https://apps.apple.com/app/id\(id)")! }
        return URL(string: "https://github.com/Mohamedh651/Kairo")!
    }

    static func message(code: String?) -> String {
        var s = "Let's do blocks together on Lumro and keep each other accountable."
        if let code { s += " Add me with my code: \(code)" }
        return s
    }
}


/// A simple filter for names and shared text. The server can't read shared
/// text in real time, so this runs before anything is posted.
enum ContentFilter {
    private static let blockedWords: Set<String> = [
        "fuck", "fucking", "shit", "bitch", "cunt", "dick", "pussy", "cock", "whore", "slut",
        "fag", "faggot", "nigger", "nigga", "retard", "rape", "kys", "porn", "nude", "nudes",
    ]

    static func isClean(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        return !words.contains { blockedWords.contains($0) }
    }

    static let message = "That includes words that aren't allowed in Lumro. Try different wording."
}

enum Support {
    /// Where people report problems and reach the developer.
    static let url = URL(string: "https://github.com/Mohamedh651/Kairo/issues")!
    static let rulesURL = URL(string: "https://github.com/Mohamedh651/Kairo/blob/main/COMMUNITY.md")!
}
