import Foundation
import EventKit
import SwiftUI

/// An event from the user's own calendars.
struct CalendarEvent: Identifiable, Hashable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let calendarName: String
    let color: Color
    let allDay: Bool
}

/// Reads the Calendar app while planning, and writes locked blocks to a "Kairo" calendar.
@MainActor
@Observable
final class CalendarSync {
    static let shared = CalendarSync()

    private let store = EKEventStore()
    private(set) var hasAccess = false
    private(set) var revision = 0

    var showEvents: Bool {
        didSet { UserDefaults.standard.set(showEvents, forKey: "cal.show") }
    }
    var writeBlocks: Bool {
        didSet { UserDefaults.standard.set(writeBlocks, forKey: "cal.write") }
    }

    private let calendarIDKey = "cal.kairoID"
    private let marker = "kairo-block:"

    private init() {
        showEvents = UserDefaults.standard.bool(forKey: "cal.show")
        writeBlocks = UserDefaults.standard.bool(forKey: "cal.write")
        hasAccess = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { CalendarSync.shared.revision += 1 }
        }
    }

    /// Asks for access. Returns true if granted.
    @discardableResult
    func requestAccess() async -> Bool {
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        hasAccess = granted
        revision += 1
        return granted
    }

    var denied: Bool {
        EKEventStore.authorizationStatus(for: .event) == .denied
    }

    // MARK: read

    /// Events on a day from the user's calendars (not Kairo's own).
    func events(on day: Date) -> [CalendarEvent] {
        _ = revision
        guard hasAccess, showEvents else { return [] }
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let kairoID = UserDefaults.standard.string(forKey: calendarIDKey)
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: pred)
            .filter { $0.calendar.calendarIdentifier != kairoID && !($0.notes ?? "").hasPrefix(marker) }
            .sorted { $0.startDate < $1.startDate }
            .map { e in
                CalendarEvent(id: e.eventIdentifier ?? UUID().uuidString,
                              title: e.title ?? "Busy",
                              start: e.startDate, end: e.endDate,
                              calendarName: e.calendar.title,
                              color: Color(cgColor: e.calendar.cgColor),
                              allDay: e.isAllDay)
            }
    }

    /// A timed calendar event that overlaps the range, if any.
    func conflict(start: Date, end: Date) -> CalendarEvent? {
        events(on: start).first { !$0.allDay && start < $0.end && $0.start < end }
    }

    // MARK: write

    /// Mirrors locked blocks for today and tomorrow into the Kairo calendar.
    func syncOut(_ blocks: [Block]) {
        guard hasAccess, writeBlocks, let cal = kairoCalendar(create: true) else { return }
        let today = Calendar.current.startOfDay(for: .now)
        let end = Calendar.current.date(byAdding: .day, value: 2, to: today)!
        let existing = store.events(matching: store.predicateForEvents(withStart: today, end: end, calendars: [cal]))
        for e in existing { try? store.remove(e, span: .thisEvent, commit: false) }

        for b in blocks {
            let e = EKEvent(eventStore: store)
            e.calendar = cal
            e.title = b.isDone ? "✓ \(b.title)" : b.title
            e.startDate = b.start
            e.endDate = b.end
            e.notes = "\(marker)\(b.id.uuidString)\nPlanned in Kairo. Prove you've started when the alarm rings."
            e.url = URL(string: "kairo://block/\(b.id.uuidString)")
            try? store.save(e, span: .thisEvent, commit: false)
        }
        try? store.commit()
    }

    /// Removes Kairo's calendar when writing is turned off.
    func removeKairoCalendar() {
        guard hasAccess, let cal = kairoCalendar(create: false) else { return }
        try? store.removeCalendar(cal, commit: true)
        UserDefaults.standard.removeObject(forKey: calendarIDKey)
    }

    private func kairoCalendar(create: Bool) -> EKCalendar? {
        if let id = UserDefaults.standard.string(forKey: calendarIDKey), let cal = store.calendar(withIdentifier: id) {
            return cal
        }
        guard create else { return nil }
        let cal = EKCalendar(for: .event, eventStore: store)
        cal.title = "Kairo"
        cal.cgColor = UIColor.label.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).cgColor
        cal.source = store.defaultCalendarForNewEvents?.source
            ?? store.sources.first { $0.sourceType == .local }
            ?? store.sources.first
        do {
            try store.saveCalendar(cal, commit: true)
            UserDefaults.standard.set(cal.calendarIdentifier, forKey: calendarIDKey)
            return cal
        } catch {
            print("Kairo: couldn't create calendar: \(error)")
            return nil
        }
    }
}
