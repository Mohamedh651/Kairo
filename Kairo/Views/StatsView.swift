import SwiftUI
import SwiftData
import Charts
import StoreKit

struct StatsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Block.start) private var blocks: [Block]
    @Query private var plans: [DayPlan]
    @Query private var frozen: [FrozenDay]

    private var streak: StreakSummary { Streaks.summary(plans: plans, blocks: blocks, frozen: Set(frozen.map(\.day)), now: model.now) }
    @Environment(Store.self) private var store
    @State private var range = 7
    private var week: [DayResult] { Streaks.lastDays(store.isPro ? range : 7, blocks: blocks, now: model.now) }
    private var finished: [Block] { blocks.filter { $0.status(at: model.now) != .upcoming && $0.status(at: model.now) != .active } }
    private var rate: Int {
        guard !finished.isEmpty else { return 0 }
        return Int((Double(finished.filter(\.isDone).count) / Double(finished.count) * 100).rounded())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ScreenHeader(eyebrow: "Your progress", title: "Stats", subtitle: "\(rate)% show-up rate") {
                        NavigationLink { SettingsView() } label: { HeaderIcon(systemName: "gearshape") }
                            .accessibilityLabel("Settings")
                    }
                    streakCard
                    HStack(spacing: 12) {
                        metric("Longest streak", "\(streak.longest)", "days")
                        metric("Show-up rate", "\(rate)%", "all time")
                    }
                    HStack(spacing: 12) {
                        metric("Blocks done", "\(blocks.filter(\.isDone).count)", "total")
                        metric("Hours locked in", hours, "total")
                    }
                    chart
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .roomBackground()
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var hours: String {
        let secs = blocks.filter(\.isDone).reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) }
        return String(format: secs >= 36000 ? "%.0f" : "%.1f", secs / 3600)
    }

    private var streakCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Current streak").font(.footnote.weight(.medium)).opacity(0.75)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(streak.current)").font(.system(size: 56, weight: .bold, design: .rounded))
                Text(streak.current == 1 ? "day" : "days").font(.title3.weight(.semibold))
                Spacer()
                SpiritView(level: SpiritLevel(streak: streak.current), mood: streak.brokenToday ? .sleepy : .happy,
                           color: Appearance.spiritColor(Appearance.shared.color), size: 70)
                    .frame(width: 56, height: 56)
            }
            Text(streak.todayComplete ? "Today counts. Keep it going tomorrow."
                 : streak.brokenToday ? "Today broke the streak. Plan tomorrow to restart."
                 : "Finish every block today to add a day.")
                .font(.subheadline).opacity(0.8)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(.label)))
        .foregroundStyle(Color(.systemBackground))
    }

    private func metric(_ label: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.footnote).foregroundStyle(.secondary)
            Text(value).font(.title.bold()).monospacedDigit()
            Text(sub).font(.caption).foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(store.isPro && range == 30 ? "Last 30 days" : "Last 7 days").font(.headline)
                Spacer()
                if store.isPro {
                    Picker("Range", selection: $range) { Text("7d").tag(7); Text("30d").tag(30) }
                        .pickerStyle(.segmented).frame(width: 110)
                }
            }
            Chart(week) { d in
                BarMark(x: .value("Day", d.day, unit: .day), y: .value("Planned", d.planned))
                    .foregroundStyle(Color.secondary.opacity(0.25))
                BarMark(x: .value("Day", d.day, unit: .day), y: .value("Done", d.done))
                    .foregroundStyle(Color.primary)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: week.count > 7 ? 5 : 1)) { _ in
                    AxisValueLabel(format: week.count > 7 ? .dateTime.day() : .dateTime.weekday(.narrow))
                }
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 170)
            HStack(spacing: 16) {
                Label("Done", systemImage: "square.fill").foregroundStyle(.primary)
                Label("Planned", systemImage: "square.fill").foregroundStyle(Color.secondary.opacity(0.4))
            }
            .font(.caption)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppLock.self) private var appLock
    @AppStorage("loudMode") private var loudMode = true
    @State private var testing = false

    var body: some View {
        Form {
            Section {
                Toggle("Loud mode", isOn: $loudMode)
                    .onChange(of: loudMode) { _, _ in model.updateArmState() }
            } footer: {
                Text("Keeps Lumro running in the background so the in-app alarm can ring loudly and turn the volume up. Don't swipe Lumro away from the app switcher. System alarms and notifications still work if you do.")
            }

            CalendarSettingsSection()

            Section("Permissions") {
                Button("Allow alarms and notifications", systemImage: "bell.badge") {
                    Task { await AlarmScheduler.requestPermissions(); await model.refreshSchedule() }
                }
                Button(appLock.isAuthorized ? "App locking is on" : "Turn on app locking", systemImage: "lock.shield") {
                    Task { await appLock.requestAuthorization() }
                }
                .disabled(appLock.isAuthorized)
                if let e = appLock.lastError { Text(e).font(.footnote).foregroundStyle(.secondary) }
            }

            Section {
                NavigationLink { AlarmSoundView() } label: {
                    LabeledContent {
                        Text(AlarmTones.shared.selected == .custom
                             ? (AlarmTones.shared.customName ?? "Your sound")
                             : AlarmTones.shared.selected.name)
                    } label: {
                        Label("Alarm sound", systemImage: "music.note")
                    }
                }
                Button(testing ? "Stop test" : "Test the alarm sound", systemImage: "speaker.wave.3") {
                    testing.toggle()
                    if testing { AlarmSound.shared.ring() } else { AlarmSound.shared.stopRinging(); model.updateArmState() }
                }
            } footer: {
                Text("Plays the in-app alarm at full volume.")
            }

            PurchasesSection()

            Section("About") {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                Text("Lumro is a little spirit that glows brighter every time you show up.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings")
        .roomBackground()
        .onDisappear { if testing { AlarmSound.shared.stopRinging(); model.updateArmState() } }
    }
}

struct CalendarSettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var cal = CalendarSync.shared

    var body: some View {
        Section {
            Toggle("Show my calendar while planning", isOn: binding(\.showEvents))
            Toggle("Add my blocks to Calendar", isOn: binding(\.writeBlocks))
            if cal.denied {
                Text("Calendar access is off. Turn it on in Settings → Privacy & Security → Calendars → Lumro.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Calendar")
        } footer: {
            Text("Locked blocks show up in a \"Lumro\" calendar in the Calendar app, with a ✓ once you've proven them.")
        }
    }

    private func binding(_ key: ReferenceWritableKeyPath<CalendarSync, Bool>) -> Binding<Bool> {
        Binding(
            get: { cal.hasAccess && cal[keyPath: key] },
            set: { on in
                Task {
                    if on && !cal.hasAccess {
                        guard await cal.requestAccess() else { return }
                    }
                    cal[keyPath: key] = on
                    if key == \.writeBlocks {
                        if on { model.syncCalendar() } else { cal.removeKairoCalendar() }
                    }
                }
            }
        )
    }
}

struct PurchasesSection: View {
    @Environment(Store.self) private var store
    @State private var manage = false

    var body: some View {
        Section {
            if store.isPro {
                Label("Lumro Pro is active", systemImage: "sparkles")
                Button("Manage subscription", systemImage: "creditcard") { manage = true }
            }
            Button("Restore purchases", systemImage: "arrow.clockwise") { Task { await store.restore() } }
            if let m = store.message { Text(m).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("Purchases")
        }
        .manageSubscriptionsSheet(isPresented: $manage)
    }
}
