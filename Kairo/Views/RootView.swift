import SwiftUI
import SwiftData

enum Tab: Hashable { case today, plan, lumro, groups, stats }

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @AppStorage("onboarded") private var onboarded = false
    @State private var tab: Tab = .today
    @State private var debugSound = false

    var body: some View {
        @Bindable var model = model
        Group {
            if onboarded {
                TabView(selection: $tab) {
                    TodayView(tab: $tab)
                        .tabItem { Label("Today", systemImage: "sun.max") }
                        .tag(Tab.today)
                    PlanView()
                        .tabItem { Label("Plan", systemImage: "calendar.badge.plus") }
                        .tag(Tab.plan)
                    LumroView()
                        .tabItem { Label("Lumro", systemImage: "flame") }
                        .tag(Tab.lumro)
                    if Features.groups {
                        GroupsView()
                            .tabItem { Label("Groups", systemImage: "person.2") }
                            .tag(Tab.groups)
                    }
                    StatsView()
                        .tabItem { Label("Stats", systemImage: "chart.bar") }
                        .tag(Tab.stats)
                }
                .fullScreenCover(item: proofBinding) { block in
                    ProofView(block: block)
                }
                .sheet(item: $model.reward) { CelebrationView(reward: $0) }
            } else {
                OnboardingView { onboarded = true }
            }
        }
        .preferredColorScheme(Theme.scheme(Theme.room))
        .task(id: onboarded) { if onboarded { await Ads.shared.start() } }
        .task {
            #if DEBUG
            DebugSeed.run(context)
            if DebugSeed.has("-skipOnboarding") { onboarded = true }
            switch DebugSeed.value("-tab") {
            case "plan": tab = .plan
            case "groups": tab = Features.groups ? .groups : .today
            case "stats": tab = .stats
            case "lumro": tab = .lumro
            default: break
            }
            #endif
            AlarmTones.shared.prepareBuiltIns()
            #if DEBUG
            if let path = DebugSeed.value("-importTone") {
                try? await AlarmTones.shared.importCustom(from: URL(fileURLWithPath: path))
            }
            debugSound = DebugSeed.has("-showSound")
            await DebugSeed.seedCalendar()
            for id in (DebugSeed.value("-wear") ?? "").split(separator: ",") {
                if let item = Catalog.item(String(id)) { Appearance.shared.equip(item) }
            }
            if let room = DebugSeed.value("-room") { Appearance.shared.room = room }
            if DebugSeed.has("-showReward") {
                model.reward = Reward(coins: 40, lines: ["Showed up · +10", "Right on time · +5", "Every block today · +25"])
            }
            #endif
            model.attach(context)
            await Store.shared.start(context)
            await Social.shared.start()
            await model.refreshSchedule()
        }
        .sheet(isPresented: $debugSound) { NavigationStack { AlarmSoundView() } }
        .onOpenURL { url in
            // lumro://block/<id> from the Calendar app
            if url.host == "block", let id = UUID(uuidString: url.lastPathComponent) {
                AlarmRouter.shared.open(blockID: id)
                tab = .today
            }
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await model.refreshSchedule() } }
        }
    }

    private var proofBinding: Binding<Block?> {
        Binding(
            get: { model.proofBlockID.flatMap { PlanStore.block(id: $0, in: context) }.flatMap { $0.isDone ? nil : $0 } },
            set: { if $0 == nil { model.proofBlockID = nil } }
        )
    }
}
