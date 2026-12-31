// Madunia callable functions: sign-in with device binding + server-side PIN.
// Every account signs in with a custom token whose uid is the user id, so
// Firestore rules can trust request.auth.uid. Private data lives in
// userAuth/, authState/, devices/, deviceCodes/ (no client access, see rules).
'use strict';
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { setGlobalOptions } = require('firebase-functions/v2');
const admin = require('firebase-admin');
const L = require('./lib');

admin.initializeApp();
const db = admin.firestore();
const FV = admin.firestore.FieldValue;
// Runs as its own service account (made once, see docs/CHANGES-13.md): it reads/writes
// Firestore and signs the login tokens (Service Account Token Creator on itself).
setGlobalOptions({
  region: 'europe-west1',
  maxInstances: 20,
  memory: '256MiB',
  serviceAccount: 'madunia-functions@mdunia-4de29.iam.gserviceaccount.com',
});

const CODES = {
  err_user_not_found: 'not-found', err_user_disabled: 'permission-denied', err_pin_locked: 'resource-exhausted',
  need_pin: 'failed-precondition', legacy_pin: 'failed-precondition', need_device_code: 'failed-precondition',
  err_pin_format: 'invalid-argument', err_pin_wrong: 'permission-denied', err_device_code_wrong: 'permission-denied',
  err_device_code_expired: 'deadline-exceeded', err_device: 'permission-denied', err_no_access: 'permission-denied',
  err_signin_needed: 'unauthenticated',
};
function fail(key, extra = {}) {
  throw new HttpsError(CODES[key] || 'failed-precondition', key, { key, ...extra });
}

async function findUser({ userId, username }) {
  if (userId) {
    if (typeof userId !== 'string' || userId.includes('/')) return null;
    const d = await db.doc(`users/${userId}`).get();
    return d.exists ? { id: d.id, ...d.data() } : null;
  }
  const name = String(username || '').trim();
  if (!name) return null;
  let q = await db.collection('users').where('uniqueName', '==', name).limit(1).get();
  if (q.empty) q = await db.collection('users').where('uniqueNameLower', '==', name.toLowerCase()).limit(1).get();
  if (q.empty) return null;
  return { id: q.docs[0].id, ...q.docs[0].data() };
}

async function checkDevice(deviceId, deviceKey) {
  if (!L.DEVICE_ID_RE.test(String(deviceId || '')) || String(deviceKey || '').length < 32) fail('err_device');
  const ref = db.doc(`devices/${deviceId}`);
  const snap = await ref.get();
  const keyHash = L.sha(deviceKey);
  if (snap.exists && snap.data().keyHash !== keyHash) fail('err_device');
  return { ref, exists: snap.exists, keyHash };
}

async function caller(req) {
  if (!req.auth) fail('err_signin_needed');
  const u = await findUser({ userId: req.auth.uid });
  if (!u || u.active === false) fail('err_signin_needed');
  return u;
}

async function managed(me, targetId) {
  const target = await findUser({ userId: targetId });
  if (!target) fail('err_user_not_found');
  let apt = null;
  let building = null;
  if (target.apartmentId) {
    const a = await db.doc(`apartments/${target.apartmentId}`).get();
    apt = a.exists ? a.data() : null;
    if (apt && apt.buildingId) {
      const b = await db.doc(`buildings/${apt.buildingId}`).get();
      building = b.exists ? b.data() : null;
    }
  }
  if (!L.canManage(me, target, apt, building)) fail('err_no_access');
  return target;
}

// ---------------------------------------------------------------- sign in
exports.madLogin = onCall(async (req) => {
  const d = req.data || {};
  const dev = await checkDevice(d.deviceId, d.deviceKey);
  const user = await findUser({ userId: d.userId, username: d.username });
  if (!user) fail('err_user_not_found');
  const authRef = db.doc(`userAuth/${user.id}`);
  const stateRef = db.doc(`authState/${user.id}`);
  const codeRef = db.doc(`deviceCodes/${user.id}`);
  const [a, s, c] = await Promise.all([authRef.get(), stateRef.get(), codeRef.get()]);
  const state = s.data() || {};
  const r = L.decide({
    user, auth: a.data() || {}, state, codeDoc: c.exists ? c.data() : null,
    input: { pin: d.pin, code: d.code, deviceId: d.deviceId, legacyUid: req.auth ? req.auth.uid : null },
  });
  if (!r.ok) {
    if (r.wrong) await stateRef.set(L.afterWrong(state), { merge: true });
    fail(r.key, { userId: user.id, pinVersion: user.pinVersion || 0 });
  }
  const b = db.batch();
  b.set(authRef, {
    devices: FV.arrayUnion(d.deviceId),
    ...(r.savePin ? L.newPinRecord(d.pin) : {}),
    updatedAt: FV.serverTimestamp(),
  }, { merge: true });
  b.set(dev.ref, {
    keyHash: dev.keyHash,
    users: FV.arrayUnion(user.id),
    platform: String(d.platform || '').slice(0, 20),
    lastSeen: FV.serverTimestamp(),
    ...(dev.exists ? {} : { createdAt: FV.serverTimestamp() }),
  }, { merge: true });
  b.set(stateRef, { fails: 0, lockedUntil: 0 }, { merge: true });
  if (r.how === 'code') b.delete(codeRef);
  b.set(db.doc(`users/${user.id}`), { authUid: user.id, lastLoginAt: FV.serverTimestamp() }, { merge: true });
  await b.commit();
  const token = await admin.auth().createCustomToken(user.id, { mdv: 1 });
  return { token, userId: user.id, how: r.how };
});

// ------------------------------------------------- codes for a new device
exports.madIssueDeviceCode = onCall(async (req) => {
  const me = await caller(req);
  const target = await managed(me, (req.data || {}).userId || me.id);
  const code = L.newCode();
  await db.doc(`deviceCodes/${target.id}`).set({
    hash: L.codeHash(target.id, code), expiresAt: Date.now() + L.CODE_MS, by: me.id, createdAt: FV.serverTimestamp(),
  });
  return { code, minutes: L.CODE_MS / 60000, userId: target.id };
});

/** Forget the devices of an account (keepDeviceId stays, e.g. the phone in your hand). */
exports.madResetDevices = onCall(async (req) => {
  const me = await caller(req);
  const d = req.data || {};
  const target = await managed(me, d.userId || me.id);
  const keep = target.id === me.id && L.DEVICE_ID_RE.test(String(d.keepDeviceId || '')) ? [d.keepDeviceId] : [];
  await db.doc(`userAuth/${target.id}`).set({ devices: keep, updatedAt: FV.serverTimestamp() }, { merge: true });
  return { ok: true, kept: keep.length };
});

// ------------------------------------------------------------------ PIN
exports.madCheckPin = onCall(async (req) => {
  const me = await caller(req);
  const a = (await db.doc(`userAuth/${me.id}`).get()).data() || {};
  if (!L.pinMatches(a, (req.data || {}).pin)) fail('err_pin_wrong');
  return { ok: true };
});

exports.madSetPin = onCall(async (req) => {
  const me = await caller(req);
  const { pin, oldPin } = req.data || {};
  if (!L.PIN_RE.test(String(pin || ''))) fail('err_pin_format');
  const a = (await db.doc(`userAuth/${me.id}`).get()).data() || {};
  if (a.pinHash && !L.pinMatches(a, oldPin)) fail('err_pin_wrong');
  const b = db.batch();
  b.set(db.doc(`userAuth/${me.id}`), { ...L.newPinRecord(pin), updatedAt: FV.serverTimestamp() }, { merge: true });
  b.set(db.doc(`users/${me.id}`), { hasPin: true, authUid: me.id, pinSetAt: FV.serverTimestamp() }, { merge: true });
  await b.commit();
  return { ok: true };
});

exports.madRemovePin = onCall(async (req) => {
  const me = await caller(req);
  const a = (await db.doc(`userAuth/${me.id}`).get()).data() || {};
  if (!L.pinMatches(a, (req.data || {}).pin)) fail('err_pin_wrong');
  const b = db.batch();
  b.set(db.doc(`userAuth/${me.id}`), { pinHash: FV.delete(), pinSalt: FV.delete() }, { merge: true });
  b.set(db.doc(`users/${me.id}`), { hasPin: false, pinVersion: (me.pinVersion || 0) + 1 }, { merge: true });
  await b.commit();
  return { ok: true };
});

/** A manager / owner clears a forgotten PIN. */
exports.madResetPin = onCall(async (req) => {
  const me = await caller(req);
  const target = await managed(me, (req.data || {}).userId);
  const b = db.batch();
  b.set(db.doc(`userAuth/${target.id}`), { pinHash: FV.delete(), pinSalt: FV.delete() }, { merge: true });
  b.set(db.doc(`users/${target.id}`), { hasPin: false, pinVersion: (target.pinVersion || 0) + 1 }, { merge: true });
  b.set(db.doc(`authState/${target.id}`), { fails: 0, lockedUntil: 0 }, { merge: true });
  await b.commit();
  return { ok: true };
});
