import SwiftUI

struct OnboardingView: View {
    let onDone: () -> Void
    @Environment(AppModel.self) private var model
    @State private var page = 0
    @State private var asking = false

    private let pages: [(icon: String, title: String, text: String)] = [
        ("moon.stars", "Plan tonight.\nShow up tomorrow.",
         "Every evening you plan only the next day. In the morning there's nothing left to decide."),
        ("alarm", "Every block rings",
         "When a block starts, Lumro rings like an alarm, even on silent, and keeps ringing until you prove you've started."),
        ("camera", "Prove you started",
         "Snap a photo of what you're doing. Lumro checks it on your phone. Writing how you're starting is the backup."),
        ("flame", "Keep the streak",
         "A day counts when every block is proven. Your spirit, Lumro, grows brighter with every day you show up."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { i in
                    VStack(spacing: 22) {
                        Spacer()
                        Image(systemName: pages[i].icon)
                            .font(.system(size: 54, weight: .medium))
                            .frame(width: 110, height: 110)
                            .background(Circle().fill(Color(.secondarySystemBackground)))
                        Text(pages[i].title)
                            .font(.largeTitle.bold())
                            .multilineTextAlignment(.center)
                        Text(pages[i].text)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                        Spacer()
                        Spacer()
                    }
                    .padding(.horizontal, 28)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            VStack(spacing: 10) {
                if page < pages.count - 1 {
                    PrimaryButton(title: "Next") { withAnimation { page += 1 } }
                } else {
                    PrimaryButton(title: asking ? "Setting up…" : "Allow alarms and start", icon: "bell.badge", disabled: asking) {
                        Task {
                            asking = true
                            await AlarmScheduler.requestPermissions()
                            asking = false
                            onDone()
                        }
                    }
                    Text("Lumro needs alarms and notifications to ring when your blocks start.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }
}
