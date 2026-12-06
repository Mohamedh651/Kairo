// Kairo server: push notifications and group streaks.
const { onDocumentCreated, onDocumentWritten } = require("firebase-functions/v2/firestore");
const admin = require("firebase-admin");
admin.initializeApp();
const db = admin.firestore();

// Push every inbox item (nudges, check-ins, broken streaks) to the user's phone.
exports.pushInbox = onDocumentCreated("users/{uid}/inbox/{id}", async (event) => {
  const user = await db.doc(`users/${event.params.uid}`).get();
  const token = user.get("fcmToken");
  if (!token) return;
  await admin.messaging().send({
    token,
    notification: { title: "Kairo", body: event.data.get("text") },
    apns: { payload: { aps: { sound: "default", "interruption-level": "time-sensitive" } } },
  }).catch(() => {});
});

// Group streaks: a miss resets it; everyone proving a block grows it (once per block).
exports.groupStreak = onDocumentWritten("groups/{gid}/checkins/{key}", async (event) => {
  const after = event.data.after;
  if (!after.exists) return;
  const gid = event.params.gid;
  const groupRef = db.doc(`groups/${gid}`);
  const blockKey = after.get("blockKey");

  await db.runTransaction(async (tx) => {
    const group = await tx.get(groupRef);
    const members = group.get("members") || [];
    const counted = group.get("countedBlocks") || [];
    if (counted.includes(blockKey)) return;

    if (after.get("missed")) {
      tx.update(groupRef, { streak: 0, countedBlocks: [...counted, blockKey].slice(-200) });
      for (const uid of members) {
        if (uid === after.get("uid")) continue;
        tx.create(db.collection(`users/${uid}/inbox`).doc(), {
          text: `${after.get("name")} missed ${after.get("title")}. Group streak reset.`,
          time: admin.firestore.FieldValue.serverTimestamp(), from: "kairo",
        });
      }
      return;
    }

    const all = await tx.get(db.collection(`groups/${gid}/checkins`).where("blockKey", "==", blockKey));
    const done = new Set(all.docs.filter((d) => !d.get("missed")).map((d) => d.get("uid")));
    if (members.every((m) => done.has(m))) {
      tx.update(groupRef, {
        streak: (group.get("streak") || 0) + 1,
        countedBlocks: [...counted, blockKey].slice(-200),
      });
    }
  });
});
