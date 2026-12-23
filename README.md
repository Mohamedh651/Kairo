# Lumro (Kairo)

**Plan tonight. Show up tomorrow.** An iPhone app for people who procrastinate, built with SwiftUI and a Firebase backend. The project started as Kairo, so the repo and Xcode project keep that name.

<p align="center"><img src="docs/screenshots.png" alt="Three Lumro screens: planning tomorrow's blocks, today's progress, and the Lumro spirit with its shop" width="820"></p>
<p align="center"><sub>Screens show demo data.</sub></p>

## Engineering highlights

- **Backend API:** 7 callable Cloud Functions (Node.js) for friends, groups, nudges, blocking, reports, and account deletion. Each one checks that the user is signed in, and the friend, group-join, and report endpoints are rate-limited with Firestore transactions. See [`firebase/functions/index.js`](firebase/functions/index.js).
- **Real-time groups:** Firestore listeners keep friends' check-ins in sync, and database triggers send push notifications and update group streaks.
- **On-device photo check:** Apple's Vision framework classifies each proof photo on the phone. See [`ProofVerifier.swift`](Kairo/Services/ProofVerifier.swift).
- **Layered alarms:** AlarmKit, an in-app alarm, and a notification chain cover for each other. See [`AlarmScheduler.swift`](Kairo/Services/AlarmScheduler.swift).
- **System integrations:** StoreKit in-app purchases, Screen Time app locking, and calendar sync.

Lumro is an iPhone app for people who procrastinate. Each evening you plan only the next day. Every block you plan starts with an alarm that keeps ringing until you prove you've started, and your friends can see whether you showed up.

Lumro is also your companion: a small glowing spirit that grows brighter every time you show up.

## How it works

1. **Plan tomorrow, tonight.** You can only add blocks for the next day, and you lock the plan before midnight. In the morning there's nothing left to decide. Once a day starts, you get a single emergency edit.
2. **Every block rings.** When a block starts, Lumro rings like an alarm, even on silent, and keeps ringing until you prove you've started.
3. **Prove it.** Take a photo of what you're doing. Apple's on-device Vision checks it, so a dark photo or a picture of your bed won't pass for "Study." If three photos fail, you can write a couple of sentences about how you're starting.
4. **Lock other apps.** Each block can keep a few apps open, like Notes and Safari for studying, and block the rest until the block ends.
5. **Keep the streak.** A day counts only when every block was proven.
6. **Do it together.** Groups share blocks, see each other's check-ins (✓ or ✗), keep a group streak, and nudge friends. Photos and text are shared only if you choose. You can report or block anyone, and delete your account in the app. See the [Community Rules](COMMUNITY.md).

## Lumro, coins, and the shop

- **Your spirit grows with your streak:** Spark → Flame (3 days) → Blaze (7) → Star (21). It glows when you show up and gets sleepy when you miss a block.
- **Earn coins by showing up:** +10 per proven block, +5 for starting within 2 minutes, +25 for a full day, +100 every 7-day streak.
- **Spend them** on looks (headphones, glasses, grad cap, crown, halo), spirit colors, rooms, your own alarm sound, and a once-a-week streak freeze.
- **In-app purchases:** coin packs, and Lumro Pro (1.5x coins, Pro-only looks, your own alarm sound, 30-day stats). Money only buys looks and extras, never a way out of showing up.

## The alarm you can't snooze

iOS always lets you dismiss an alarm, so Lumro uses three layers that only stop once proof is submitted:

| Layer | What it does |
|---|---|
| System alarm (AlarmKit) | Rings even on silent and in Focus. "Prove it" opens Lumro. "Stop" without proof re-arms the alarm for a minute later. |
| In-app alarm | Rings with your chosen sound whenever Lumro is open during an active block, and the proof screen can't be closed. |
| Notification chain | A dozen time-sensitive notifications that keep coming until you prove it. |

If a block ends with no proof, it's marked missed, the streak breaks, and friends find out.

## Tech

- SwiftUI and SwiftData, iOS 26.5+
- AlarmKit for system alarms, plus AVAudioEngine for the in-app alarm
- Vision (image classification) for the on-device photo check
- FamilyControls and ManagedSettings for per-block app locking
- Firebase (Auth, Firestore, Storage, Cloud Messaging, Cloud Functions) for friends and groups
- Swift Charts for stats

```
Kairo/
  Model/       Block, DayPlan, proof rules
  Services/    alarms, sounds, photo check, streaks, calendar, store, app lock, social
  Views/       Today, Plan, block editor, proof screen, groups, stats, onboarding
firebase/      Firestore and Storage rules, Cloud Functions (API endpoints, pushes, group streaks)
```

## Running it

See [SETUP.md](SETUP.md). In short: open `Kairo.xcodeproj` (the project folder keeps its original name) and press Run. App locking needs Apple's Family Controls entitlement.
