import Foundation
import SwiftData

enum ProofKind: String, Codable, CaseIterable {
    case photo, text

    var label: String { self == .photo ? "photo" : "text" }
    var icon: String { self == .photo ? "camera" : "text.alignleft" }
}

enum BlockStatus {
    case upcoming, active, done, missed
}

/// One planned block of focused time.
@Model
final class Block {
    var id: UUID = UUID()
    var title: String = ""
    var day: Date = Date()
    var start: Date = Date()
    var end: Date = Date()
    var preferredProofRaw: String = ProofKind.photo.rawValue
    var allowedAppsData: Data?

    // group blocks
    var groupID: String?
    var groupName: String?
    var remoteID: String?

    // proof
    var completedAt: Date?
    var proofKindRaw: String?
    var proofText: String?
    @Attribute(.externalStorage) var proofImage: Data?
    var photoAttempts: Int = 0
    var sharedProof: Bool = false

    // app lock
    var shieldActive: Bool = false

    var createdAt: Date = Date()

    init(title: String, start: Date, end: Date, preferredProof: ProofKind = .photo) {
        self.title = title
        self.start = start
        self.end = end
        self.day = Calendar.current.startOfDay(for: start)
        self.preferredProofRaw = preferredProof.rawValue
    }

    var preferredProof: ProofKind {
        get { ProofKind(rawValue: preferredProofRaw) ?? .photo }
        set { preferredProofRaw = newValue.rawValue }
    }

    var proofKind: ProofKind? { proofKindRaw.flatMap(ProofKind.init) }
    var isDone: Bool { completedAt != nil }
    var isGroup: Bool { groupID != nil }
    var textUnlocked: Bool { photoAttempts >= ProofRules.photoTriesBeforeText }

    func status(at now: Date = .now) -> BlockStatus {
        if completedAt != nil { return .done }
        if now >= end { return .missed }
        if now >= start { return .active }
        return .upcoming
    }

    var timeRange: String { Format.range(start, end) }
}

/// The plan for one day.
@Model
final class DayPlan {
    @Attribute(.unique) var day: Date = Date()
    var lockedAt: Date?
    var emergencyEditUsed: Bool = false

    init(day: Date) {
        self.day = Calendar.current.startOfDay(for: day)
    }

    var isLocked: Bool { lockedAt != nil }

    /// Locked before the day began.
    var lockedInTime: Bool {
        guard let lockedAt else { return false }
        return lockedAt < day
    }
}

enum ProofRules {
    static let photoTriesBeforeText = 3
    static let minTextLength = 40
    static let minSentences = 2

    static func textIsValid(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= minTextLength else { return false }
        let sentences = trimmed
            .split(whereSeparator: { ".!?\n".contains($0) })
            .filter { $0.trimmingCharacters(in: .whitespaces).count >= 3 }
        return sentences.count >= minSentences
    }
}

enum Format {
    static let time: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    static func range(_ a: Date, _ b: Date) -> String {
        "\(time.string(from: a)) – \(time.string(from: b))"
    }

    static func dayTitle(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    /// "Today", "Tomorrow", "Yesterday", or a short weekday.
    static func day(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInTomorrow(d) { return "Tomorrow" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.abbreviated))
    }

    static func countdown(to date: Date, from now: Date = .now) -> String {
        let s = max(0, Int(date.timeIntervalSince(now)))
        let h = s / 3600, m = (s % 3600) / 60
        if h > 0 { return "in \(h) hr \(m) min" }
        if m > 0 { return "in \(m) min" }
        return "now"
    }
}

extension Calendar {
    func tomorrow(from now: Date = .now) -> Date {
        date(byAdding: .day, value: 1, to: startOfDay(for: now))!
    }

    /// Same clock time on another day.
    func moving(_ time: Date, to day: Date) -> Date {
        let c = dateComponents([.hour, .minute], from: time)
        return date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: day)!
    }
}
