# Setting up Kairo

## 1. Run the app (solo features)

1. Download the AI models (about 190 MB):
   ```bash
   ./Scripts/download_models.sh
   ```
2. Open `Kairo.xcodeproj` in Xcode 27 or later.
3. Pick your iPhone or a simulator and press Run.

Planning, the alarm, photo and text proof, streaks, and stats all work at this point.

Test the alarm on a real iPhone. The simulator can't fully reproduce AlarmKit, background audio, or the camera. In the simulator, the proof screen opens the photo library instead of the camera.

## 2. Friends and groups (Firebase)

The Firebase code is in `Kairo/Services/FirebaseBackend.swift`. It turns on automatically once the Firebase package is linked and a config file is in the app. Until then, the Groups tab shows a "coming soon" card.

1. At https://console.firebase.google.com, create a project and add an iOS app with bundle ID `com.mohamedhassan.Kairo`.
2. Download `GoogleService-Info.plist` and drag it into the `Kairo/` folder in Xcode. It's in `.gitignore`, so it won't be committed.
3. In the Firebase console:
   - Authentication: enable **Anonymous** sign-in.
   - Create a **Firestore** database.
   - Create **Storage**.
4. In Xcode, choose File → Add Package Dependencies… and add `https://github.com/firebase/firebase-ios-sdk`. Add these products to the Kairo target: **FirebaseAuth, FirebaseFirestore, FirebaseStorage, FirebaseMessaging, FirebaseFunctions, FirebaseAppCheck**.
5. Deploy the rules and Cloud Functions. Cloud Functions need the Blaze (pay-as-you-go) plan, which has a free tier.
   ```bash
   cd firebase && (cd functions && npm install) && firebase deploy
   ```
6. Turn on App Check, so only the real Kairo app can use your Firebase project:
   - In Xcode, add the **App Attest** capability to the Kairo target.
   - In the Firebase console → App Check, register the iOS app with **App Attest**, then turn on enforcement for Firestore, Storage, and Cloud Functions.
   - Debug builds and the simulator use App Check's debug provider. The first run prints a debug token in the Xcode console; add it under App Check → Manage debug tokens.
7. In Google Cloud console → APIs & Services → Credentials, restrict the iOS API key from `GoogleService-Info.plist` to the bundle ID `com.mohamedhassan.Kairo`.
8. For push notifications (nudges, misses, broken streaks), add the **Push Notifications** capability in Xcode and upload an APNs key in Firebase. Both need the paid Apple Developer Program.

## 3. Per-block app locking

Locking apps uses Apple's Screen Time APIs. They need the **Family Controls** entitlement, which requires the paid Apple Developer Program ($99/year) and Apple's approval to ship on the App Store.

1. In Xcode, select the Kairo target → Signing & Capabilities → + Capability → **Family Controls**.
2. Request distribution approval at https://developer.apple.com/contact/request/family-controls-distribution.

Until then, the block editor shows "Turn on app locking" instead of the app picker.

How it works: when you prove you've started a block, Kairo blocks every app except the ones you allowed. When the block ends, Kairo unlocks them. A planned improvement is a DeviceActivity monitor extension, so apps unlock exactly on time even if Kairo has been closed.

## Debug launch arguments (simulator only)

Debug builds accept these arguments:

| Argument | Effect |
|---|---|
| `-seedDemo` | Fills in 12 days of history, today's plan, and tomorrow's plan |
| `-activeNow` | With `-seedDemo`, makes a block active right now |
| `-skipOnboarding` | Skips the intro |
| `-tab plan` / `groups` / `stats` | Opens on that tab |
| `-silent` | Doesn't play the alarm sound |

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
