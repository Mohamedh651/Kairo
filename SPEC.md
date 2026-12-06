# Kairo: one-page spec

Plan tonight. Show up tomorrow.

Kairo is an iPhone app that makes you start what you planned. You plan tomorrow's blocks the night before. Each block starts with an alarm that only stops when you prove you've started. Friends hold you accountable, alone or in groups.

---

## 1. Screens

| # | Screen | What it does |
|---|---|---|
| 1 | Today | Timeline of today's blocks. Shows the current or next block, your streak, and each block's status (done, missed, upcoming). Read-only: today can't be edited. |
| 2 | Plan Tomorrow | The only place you add or edit blocks, and only for tomorrow. Opens every evening, for example at 8 PM. "Lock plan" finalizes it. |
| 3 | Block editor | Title, start and end time, proof type (photo or text), apps to allow or lock, solo or group. |
| 4 | Alarm / Proof | Full-screen alarm. Take a photo or write "how I'm starting." The alarm stops only after you submit. |
| 5 | Streaks | Personal streak, longest streak, a weekly chart of completed vs. planned blocks. |
| 6 | Groups | Your groups, each group's streak, and a feed of who has started and who hasn't. Includes a Nudge button. |
| 7 | Friends and Settings | Add friends by code or link. Alarm sound, planning reminder time, permissions. |

---

## 2. How each feature works

Plan tomorrow only
- Blocks can only be created for the next day. Today is locked once it starts.
- An evening reminder says "Plan tomorrow." If you go to bed without a plan, tomorrow counts as missed for your streak.

The alarm you can't skip (Alarmy-style)
- Layer 1 is an in-app alarm. The app keeps an audio session alive in the background and plays the alarm on a loop at full volume. If the volume is lowered, the app turns it back up.
- Layer 2 is an AlarmKit system alarm (iOS 26). It rings even on silent or in Focus mode. Its button opens Kairo. If dismissed without proof, it rings again in 1 minute.
- Layer 3 is a backup notification chain: notifications every few seconds, in case the app was force-quit.
- Everything stops only when proof is submitted.
- Limits: a phone that's powered off can't ring. If a block ends with no proof, it's marked missed, the streak breaks, and friends are notified.

Proof
- Photo: take a picture of what you're doing. On-device MobileCLIP (the model from FrameSeek) compares the photo with the block title. For example, a "Study DSA" block with a photo of a bed fails. If it fails, retake the photo or switch to text.
- Text: at least 2 sentences on how you're starting. This forces a little prep.
- Proof is saved to the block and can be shared with friends.

App locking per block
- Each block has a list of allowed apps, such as Notes and Safari for a study block. Everything else is blocked from start to end.
- This uses Apple's Screen Time APIs (FamilyControls, ManagedSettings, DeviceActivity).
- It needs the paid Apple Developer account ($99/year) because Apple must approve the entitlement. It's built last.

Streaks
- Personal streak: the number of days in a row where every block was completed with proof.
- Group streak: continues only if every member completes the shared block.

Friends and groups
- Add friends with a code or link.
- Group blocks: one person creates a block, and it appears in everyone's Plan Tomorrow. Everyone's alarm rings at the same time.
- The group feed shows each member's status (started with photo, started with text, or not started) and the time.
- Notifications:
  - "Sara missed DSA study. Group streak reset."
  - "Ali started Gym."
  - Nudges from friends.
- You can optionally send your proof photo or paragraph to friends.

---

## Design

- Look: clean, calm, and minimal. Black primary buttons and the "Up next" card in black (white in dark mode). No purple.
- Colors carry status only: green ✓ means done, red ✗ means missed, and a gray clock means upcoming.
- Today screen layout, in black and white:
  - Date above the "Today" title, with the streak badge on the right.
  - A black "Up next" card with the countdown, block title, time, and group. A progress bar underneath reads "2 of 4 done".
  - A list of blocks, each with a ✓, ✗, or clock and the time plus proof type ("6:00 – 7:00 AM · photo"). Missed blocks have their title struck through and say "missed".
- Streak badge at the top. Tabs: Today, Plan, Groups, Stats.
- Group feed rows: ✓ plus the time plus the proof type, for example "7:01 · photo" or "7:04 · text". Never "checked in," since the ✓ already means that. If the proof was shared, a small photo or text icon can be tapped to view it.

---

## 3. Data

| Object | Fields |
|---|---|
| User | id, name, friend code, personal streak, longest streak |
| Block | id, owner or group id, title, date, start, end, proof type, allowed apps, status (upcoming, active, done, missed) |
| Proof | block id, user id, photo URL or text, CLIP score, timestamp |
| Group | id, name, member ids, group streak |
| Friendship | user A, user B |

Storage:
- Solo data is stored on the device with SwiftData.
- Accounts, friends, groups, proof sharing, and push notifications use Firebase (Auth, Firestore, Storage, and Cloud Messaging).

---

## 4. Build order

| Step | Feature | Notes |
|---|---|---|
| 1 | Plan Tomorrow and Today screens, block editor | Local only, no backend |
| 2 | Alarmy-style alarm (3 layers) | The hardest part. Test it on a real phone. |
| 3 | Photo and text proof with the CLIP check | Reuses FrameSeek's model |
| 4 | Personal streaks and the stats screen | |
| 5 | Accounts and friends (Firebase) | |
| 6 | Groups: shared blocks, feed, group streak, nudges | |
| 7 | Per-block app locking | Needs the paid developer account |

Steps 1 to 4 make a complete solo app you can use yourself. Steps 5 and 6 make it social. Step 7 is the premium lock.

---

## 5. Decisions

1. Editing today: you get 1 emergency edit per day.
2. Missed evening plan: if no plan is locked before midnight, the streak breaks.
3. Photo check: after 3 failed CLIP attempts, you can switch to text proof.
4. Privacy: friends always see that you checked in for a block. They see the photo or text only when you choose to send it.
5. Developer account: you'll pay the $99/year, so app locking (step 7) and the App Store are in scope.
