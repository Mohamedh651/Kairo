# Kairo

Plan tonight. Show up tomorrow.

Kairo is an iPhone app for people who procrastinate. Each evening you plan only the next day. Every block you plan starts with an alarm that keeps ringing until you prove you've started, and your friends can see whether you showed up.

*Kairos* is the ancient Greek word for the right moment to act.

## How it works

1. **Plan tomorrow, tonight.** You can only add blocks for the next day, and you lock the plan before midnight. In the morning there's nothing left to decide. Once a day starts, you get a single emergency edit.
2. **Every block rings.** When a block starts, Kairo rings like an alarm, even on silent, and keeps ringing until you prove you've started.
3. **Prove it.** Take a photo of what you're doing. An on-device AI model ([MobileCLIP](https://github.com/apple/ml-mobileclip)) checks that the photo matches the block, so a picture of your bed won't pass for "Study." If three photos fail, you can write a couple of sentences about how you're starting.
4. **Lock other apps.** Each block can keep a few apps open, like Notes and Safari for studying, and block the rest until the block ends.
5. **Keep the streak.** A day counts only when every block was proven. Friends always see your check-in (✓ or ✗). They see your photo or text only if you share it.
6. **Do it together.** Groups share blocks. Everyone's alarm rings at the same time, everyone's check-in shows in the group, and the group streak grows only when everyone shows up. You can nudge a friend who hasn't started.

## The alarm you can't snooze

iOS always lets you dismiss an alarm, so Kairo uses three layers that only stop once proof is submitted:

| Layer | What it does |
|---|---|
| In-app alarm | Kairo keeps itself running in the background with an audio session, then rings at full volume and turns the volume back up if you lower it (the approach Alarmy uses). |
| System alarm (AlarmKit) | Rings even on silent and in Focus. "Prove it" opens Kairo. "Stop" without proof re-arms the alarm for a minute later. |
| Notification chain | A dozen time-sensitive notifications, in case Kairo was force-quit. |

If a block ends with no proof, it's marked missed, the streak breaks, and friends find out.

## Tech

- SwiftUI and SwiftData, iOS 26.5+
- AlarmKit for system alarms, plus AVAudioEngine for the in-app alarm
- Core ML with MobileCLIP-S2 for the on-device photo check
- FamilyControls and ManagedSettings for per-block app locking
- Firebase (Auth, Firestore, Storage, Cloud Messaging, Cloud Functions) for friends and groups
- Swift Charts for stats

```
Kairo/
  Model/       Block, DayPlan, proof rules
  Services/    alarms, in-app alarm sound, photo check, streaks, app lock, social, Firebase
  Views/       Today, Plan, block editor, proof screen, groups, stats, onboarding
  ML/          MobileCLIP encoders and tokenizer
firebase/      Firestore and Storage rules, Cloud Functions for pushes and group streaks
```

## Running it

See [SETUP.md](SETUP.md). In short: run `Scripts/download_models.sh`, open `Kairo.xcodeproj`, and run it. Friends and groups need a Firebase project, and app locking needs Apple's Family Controls entitlement.
