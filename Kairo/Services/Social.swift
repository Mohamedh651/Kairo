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
    var me: Member? { backend?.me }
    var friends: [Member] { backend?.friends ?? [] }
    var groups: [KGroup] { backend?.groups ?? [] }
    var inbox: [String] { backend?.inbox ?? [] }

    private init() {
        backend = Features.groups ? FirebaseBackend.makeIfConfigured() : nil
        backend?.onChange = { [weak self] in self?.revision += 1 }
    }

    func start() async { await backend?.start() }
    func feed(for groupID: String) -> [CheckIn] {
        _ = revision
        return backend?.feed(for: groupID) ?? []
    }

    func group(_ id: String?) -> KGroup? { groups.first { $0.id == id } }
}

/// Features that are built but not shipped yet.
enum Features {
    /// Friends and groups come in a later version. They need account deletion
    /// and Report/Block tools before Apple will approve them.
    static let groups = false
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
