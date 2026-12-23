# Setting up Lumro

## 1. Run the app (solo features)

1. Open `Kairo.xcodeproj` in Xcode 27 or later.
2. Pick your iPhone or a simulator and press Run.

Planning, the alarm, photo and text proof, streaks, and stats all work at this point.

Test the alarm on a real iPhone. The simulator can't fully reproduce AlarmKit, background audio, or the camera. In the simulator, the proof screen opens the photo library instead of the camera.

## 2. Friends and groups (Firebase)

Groups include what Apple requires for accounts and shared content: in-app account deletion, Report and Block, a word filter, Community Rules users agree to, and a support link. Review reports in the Firebase console under Firestore → `reports` within 24 hours. You can turn Groups off with `Features.groups` in `Kairo/Services/Social.swift`.

The Firebase code is in `Lumro/Services/FirebaseBackend.swift`. It turns on automatically once the Firebase package is linked and a config file is in the app. Until then, the Groups tab shows a "coming soon" card.

1. At https://console.firebase.google.com, create a project and add an iOS app with bundle ID `com.mohamedhassan.Lumro`.
2. Download `GoogleService-Info.plist` and drag it into the `Lumro/` folder in Xcode. It's in `.gitignore`, so it won't be committed.
3. In the Firebase console:
   - Authentication: enable **Anonymous** sign-in.
   - Create a **Firestore** database.
   - Create **Storage**.
4. The Firebase SDK is already in the project with **FirebaseAuth, FirebaseFirestore, FirebaseStorage, FirebaseMessaging, FirebaseFunctions**. Add **FirebaseAppCheck** (File → Add Package Dependencies… → firebase-ios-sdk) once App Check is set up in step 6; release builds turn it on automatically.
5. Deploy the rules and Cloud Functions. Cloud Functions need the Blaze (pay-as-you-go) plan, which has a free tier.
   ```bash
   cd firebase && (cd functions && npm install) && firebase deploy
   ```
6. Turn on App Check, so only the real Lumro app can use your Firebase project:
   - In Xcode, add the **App Attest** capability to the Lumro target.
   - In the Firebase console → App Check, register the iOS app with **App Attest**, then turn on enforcement for Firestore, Storage, and Cloud Functions.
   - Debug builds and the simulator use App Check's debug provider. The first run prints a debug token in the Xcode console; add it under App Check → Manage debug tokens.
7. In Google Cloud console → APIs & Services → Credentials, restrict the iOS API key from `GoogleService-Info.plist` to the bundle ID `com.mohamedhassan.Lumro`.
8. For push notifications (nudges, misses, broken streaks), add the **Push Notifications** capability in Xcode and upload an APNs key in Firebase. Both need the paid Apple Developer Program.

## 3. Per-block app locking

Locking apps uses Apple's Screen Time APIs. They need the **Family Controls** entitlement, which requires the paid Apple Developer Program ($99/year) and Apple's approval to ship on the App Store.

1. In Xcode, select the Lumro target → Signing & Capabilities → + Capability → **Family Controls**.
2. Request distribution approval at https://developer.apple.com/contact/request/family-controls-distribution.

Until then, the block editor shows "Turn on app locking" instead of the app picker.

How it works: when you prove you've started a block, Lumro blocks every app except the ones you allowed. When the block ends, Lumro unlocks them. A planned improvement is a DeviceActivity monitor extension, so apps unlock exactly on time even if Lumro has been closed.

## 4. In-app purchases

To test in Xcode, the shared scheme uses `Lumro.storekit`, so coin packs and Pro work in the simulator with fake purchases.

For the real App Store:
1. In App Store Connect, sign the **Paid Apps** agreement and add your bank and tax info.
2. Create these products with exactly these IDs:

| Product ID | Type | Price |
|---|---|---|
| `com.mohamedhassan.lumro.coins.small` | Consumable (500 coins) | $0.99 |
| `com.mohamedhassan.lumro.coins.medium` | Consumable (3,000 coins) | $4.99 |
| `com.mohamedhassan.lumro.coins.large` | Consumable (7,000 coins) | $9.99 |
| `com.mohamedhassan.lumro.pro.monthly` | Auto-renewable, group "Lumro Pro" | $3.99/month |
| `com.mohamedhassan.lumro.pro.yearly` | Auto-renewable, group "Lumro Pro" | $24.99/year |
| `com.mohamedhassan.lumro.pro.lifetime` | Non-consumable | $49.99 |

   On the yearly plan, add an introductory offer: **Free trial, 1 week**, for new subscribers.

3. Add the privacy policy URL (`PRIVACY.md` on GitHub, or your own site) in App Store Connect.
4. Consider Apple's Small Business Program: Apple takes 15% instead of 30%.

## 5. Ads (Google AdMob)

The app uses Google's **test** ads until you set your own IDs. Test ads are safe to tap; real ads must never be clicked by you.

1. Make a free account at https://admob.google.com and add an iOS app named Lumro.
2. Create two ad units: **Rewarded** (coin ads) and **Interstitial** (pop-ups).
3. Put your **App ID** (`ca-app-pub-…~…`) in the `GAD_APP_ID` build setting (Kairo target → Build Settings).
4. Put the two **ad unit IDs** (`ca-app-pub-…/…`) in `Kairo/Services/Ads.swift` → `Ads.Unit`.
5. In AdMob → Privacy & messaging, set up the GDPR and US-states consent messages.
6. In App Store Connect's privacy section, declare: Device ID (used for third-party advertising, linked to tracking), Coarse Location and Product Interaction (third-party advertising).

Rules in the app: coin ads give 25 coins (50 for Pro), up to 5 a day. Pop-ups are capped at 1 every 10 minutes and 3 a day, none in the first 3 days, never during an alarm or proof, and never for Pro.

## Debug launch arguments (simulator only)

Debug builds accept these arguments:

| Argument | Effect |
|---|---|
| `-seedDemo` | Fills in 12 days of history, today's plan, and tomorrow's plan |
| `-activeNow` | With `-seedDemo`, makes a block active right now |
| `-skipOnboarding` | Skips the intro |
| `-tab plan` / `groups` / `stats` | Opens on that tab |
| `-silent` | Doesn't play the alarm sound |
| `-noAds` | Skips the tracking prompt and ads |
| `-tab lumro` | Opens the Lumro tab |
| `-showReward` | Shows the coin celebration |
| `-look look.crown` | Puts an outfit on the spirit |

## Security

What's protected, and how:

| Area | Protection |
|---|---|
| Secrets | No API keys or passwords are in the repo. `GoogleService-Info.plist` is in `.gitignore`. The Firebase iOS key isn't a secret by itself; App Check, the security rules, and the bundle-ID restriction are what protect the project. |
| Who sees your profile | Only you and your friends can read your name. Your friend code can't be read by strangers. |
| Friend and group codes | Never readable from the app. Adding a friend and joining a group go through Cloud Functions, which check the code and allow 10 tries per 10 minutes, so codes can't be guessed. |
| Groups | Only members can see a group, its blocks, and its check-ins. Members can rename the group or leave it, but can't remove anyone else or change the streak. Only the server changes streaks. Groups cap at 25 people. |
| Check-ins | You can only write your own. Text is limited to 1,000 characters, and photo links must point to Firebase Storage. |
| Proof photos | Private by default. Shared only when you turn on "Send proof to friends." Stored at an unguessable path, readable only through the link in your group's check-in. Uploads must be JPEG and under 3 MB. |
| Nudges and messages | Only friends can message you. Nudges are checked by the server: you must share a group, with one nudge per person every 10 minutes. |
| Push tokens | Stored in a private document only you and the server can read. |
| On the phone | Proof photos, text, and your plans stay on your phone unless you share them. Calendar events are only read on the device and never uploaded. Debug-only code (demo data, launch arguments) isn't in release builds. |
