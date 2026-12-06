// Kairo server: friend codes, group joins, nudges, pushes, and group streaks.
// Anything that needs a secret code or touches other people's data runs here,
// so the codes are never readable from the app.
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { onDocumentCreated, onDocumentWritten } = require("firebase-functions/v2/firestore");
const admin = require("firebase-admin");
admin.initializeApp();
const db = admin.firestore();
const FieldValue = admin.firestore.FieldValue;

const CODE = /^[A-HJ-NP-Z2-9]{6}$/;
// Only the real app (verified by App Check) can call these.
const callable = { enforceAppCheck: true };

function requireUser(request) {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  return request.auth.uid;
}

function cleanCode(value) {
  const code = String(value || "").trim().toUpperCase();
  if (!CODE.test(code)) throw new HttpsError("invalid-argument", "That code doesn't look right.");
  return code;
}

// Simple per-user limit so codes can't be guessed by brute force.
async function rateLimit(uid, action, max, windowMs) {
  const ref = db.doc(`nudges/limit_${action}_${uid}`);
  await db.runTransaction(async (tx) => {
    const doc = await tx.get(ref);
    const now = Date.now();
    const hits = (doc.exists ? doc.get("hits") : []).filter((t) => now - t < windowMs);
    if (hits.length >= max) throw new HttpsError("resource-exhausted", "Too many tries. Wait a few minutes.");
    tx.set(ref, { hits: [...hits, now] });
  });
}

exports.addFriend = onCall(callable, async (request) => {
  const uid = requireUser(request);
  const code = cleanCode(request.data && request.data.code);
  await rateLimit(uid, "friend", 10, 10 * 60 * 1000);
  const found = await db.collection("users").where("code", "==", code).limit(1).get();
  if (found.empty || found.docs[0].id === uid) throw new HttpsError("not-found", "No one found with that code.");
  const other = found.docs[0].id;
  const batch = db.batch();
  batch.update(db.doc(`users/${uid}`), { friends: FieldValue.arrayUnion(other) });
  batch.update(db.doc(`users/${other}`), { friends: FieldValue.arrayUnion(uid) });
  await batch.commit();
  return { ok: true };
});

exports.joinGroup = onCall(callable, async (request) => {
  const uid = requireUser(request);
  const code = cleanCode(request.data && request.data.code);
  await rateLimit(uid, "join", 10, 10 * 60 * 1000);
  const found = await db.collection("groups").where("code", "==", code).limit(1).get();
  if (found.empty) throw new HttpsError("not-found", "No group found with that code.");
  const group = found.docs[0];
  if ((group.get("members") || []).length >= 25) throw new HttpsError("failed-precondition", "That group is full.");
  const me = await db.doc(`users/${uid}`).get();
  await group.ref.update({
    members: FieldValue.arrayUnion(uid),
    [`memberNames.${uid}`]: String(me.get("name") || "Friend").slice(0, 40),
  });
  return { ok: true };
});

// Nudge someone in a shared group. One nudge per person per block every 10 minutes.
exports.nudge = onCall(callable, async (request) => {
  const uid = requireUser(request);
  const { userID, groupID } = request.data || {};
  const title = String((request.data && request.data.blockTitle) || "Your block").slice(0, 80);
  if (typeof userID !== "string" || typeof groupID !== "string" || userID === uid) {
    throw new HttpsError("invalid-argument", "Can't nudge that person.");
  }
  const group = await db.doc(`groups/${groupID}`).get();
  const members = group.exists ? group.get("members") || [] : [];
  if (!members.includes(uid) || !members.includes(userID)) {
    throw new HttpsError("permission-denied", "You can only nudge people in your groups.");
  }
  const key = db.doc(`nudges/${uid}_${userID}`);
  await db.runTransaction(async (tx) => {
    // all reads before writes
    const last = await tx.get(key);
    const me = await tx.get(db.doc(`users/${uid}`));
    if (last.exists && Date.now() - last.get("at") < 10 * 60 * 1000) {
      throw new HttpsError("resource-exhausted", "You already nudged them. Give it a few minutes.");
    }
    tx.set(key, { at: Date.now() });
    tx.create(db.collection(`users/${userID}/inbox`).doc(), {
      text: `${String(me.get("name") || "A friend").slice(0, 40)} nudged you: ${title} has started.`,
      time: FieldValue.serverTimestamp(),
      from: "kairo",
    });
  });
  return { ok: true };
});

// Push every inbox item to the user's phone. The token lives in a private doc.
exports.pushInbox = onDocumentCreated("users/{uid}/inbox/{id}", async (event) => {
  const push = await db.doc(`users/${event.params.uid}/private/push`).get();
  const token = push.exists ? push.get("fcmToken") : null;
  if (!token) return;
  await admin.messaging().send({
    token,
    notification: { title: "Kairo", body: String(event.data.get("text") || "").slice(0, 200) },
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
    const all = after.get("missed")
      ? null
      : await tx.get(db.collection(`groups/${gid}/checkins`).where("blockKey", "==", blockKey));

    if (after.get("missed")) {
      tx.update(groupRef, { streak: 0, countedBlocks: [...counted, blockKey].slice(-200) });
      for (const uid of members) {
        if (uid === after.get("uid")) continue;
        tx.create(db.collection(`users/${uid}/inbox`).doc(), {
          text: `${after.get("name")} missed ${after.get("title")}. Group streak reset.`,
          time: FieldValue.serverTimestamp(),
          from: "kairo",
        });
      }
      return;
    }

    const done = new Set(all.docs.filter((d) => !d.get("missed")).map((d) => d.get("uid")));
    if (members.every((m) => done.has(m))) {
      tx.update(groupRef, {
        streak: (group.get("streak") || 0) + 1,
        countedBlocks: [...counted, blockKey].slice(-200),
      });
    }
  });
});
