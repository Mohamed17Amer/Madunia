// Pure helpers (no Firebase) so they can be unit-tested with `node --test`.
'use strict';
const crypto = require('crypto');

const PIN_RE = /^[0-9]{4,8}$/;
const CODE_RE = /^[0-9]{6}$/;
const DEVICE_ID_RE = /^[A-Za-z0-9_-]{16,64}$/;
const MAX_FAILS = 5;
const LOCK_MS = 5 * 60 * 1000;
const CODE_MS = 30 * 60 * 1000;

const sha = (s) => crypto.createHash('sha256').update(String(s)).digest('hex');

function hashPin(pin, salt) {
  return crypto.scryptSync(String(pin), String(salt), 32).toString('hex');
}

function newPinRecord(pin) {
  const pinSalt = crypto.randomBytes(16).toString('hex');
  return { pinSalt, pinHash: hashPin(pin, pinSalt) };
}

function sameHex(a, b) {
  const x = Buffer.from(String(a), 'hex');
  const y = Buffer.from(String(b), 'hex');
  return x.length > 0 && x.length === y.length && crypto.timingSafeEqual(x, y);
}

function pinMatches(rec, pin) {
  if (!rec || !rec.pinHash || !rec.pinSalt || !PIN_RE.test(String(pin || ''))) return false;
  return sameHex(hashPin(pin, rec.pinSalt), rec.pinHash);
}

function newCode() {
  return String(crypto.randomInt(0, 1000000)).padStart(6, '0');
}

const codeHash = (userId, code) => sha(`${userId}:${code}`);

/**
 * Decides how a sign-in may go on. No I/O: the caller loads the records.
 * user: users/{id} data; auth: userAuth/{id}; state: authState/{id};
 * input: { pin, code, deviceId, legacyUid (request.auth.uid or null) }; codeDoc: deviceCodes/{id}.
 * Returns { ok: true, how } or { ok: false, key, wrong?: 'pin'|'code' }.
 */
function decide({ user, auth = {}, state = {}, codeDoc = null, input, now = Date.now() }) {
  if (!user) return { ok: false, key: 'err_user_not_found' };
  if (user.active === false) return { ok: false, key: 'err_user_disabled' };
  if ((state.lockedUntil || 0) > now) return { ok: false, key: 'err_pin_locked' };
  const devices = Array.isArray(auth.devices) ? auth.devices : [];
  const { pin, code, deviceId, legacyUid } = input;

  if (user.hasPin === true) {
    if (!pin) return { ok: false, key: 'need_pin' };
    if (!PIN_RE.test(String(pin))) return { ok: false, key: 'err_pin_format' };
    if (auth.pinHash) {
      return pinMatches(auth, pin) ? { ok: true, how: 'pin' } : { ok: false, key: 'err_pin_wrong', wrong: 'pin' };
    }
    // PIN made by an older app version (a Firebase email account): the app proves
    // the PIN by signing in to that account first, then calls again.
    if (legacyUid && user.authUid && legacyUid === user.authUid) return { ok: true, how: 'legacy', savePin: true };
    return { ok: false, key: 'legacy_pin' };
  }
  if (devices.includes(deviceId)) return { ok: true, how: 'device' };
  if (devices.length === 0) return { ok: true, how: 'first' };
  if (code) {
    if (!CODE_RE.test(String(code))) return { ok: false, key: 'err_device_code_wrong', wrong: 'code' };
    if (!codeDoc || (codeDoc.expiresAt || 0) < now) return { ok: false, key: 'err_device_code_expired' };
    if (codeDoc.hash !== codeHash(user.id, code)) return { ok: false, key: 'err_device_code_wrong', wrong: 'code' };
    return { ok: true, how: 'code' };
  }
  return { ok: false, key: 'need_device_code' };
}

/** Next authState after a wrong PIN / code. */
function afterWrong(state = {}, now = Date.now()) {
  const fails = (state.fails || 0) + 1;
  return fails >= MAX_FAILS ? { fails: 0, lockedUntil: now + LOCK_MS } : { fails, lockedUntil: state.lockedUntil || 0 };
}

/** May `caller` manage `target` (codes, PIN reset, devices)? apt/building are the target's. */
function canManage(caller, target, apt, building) {
  if (!caller || !target) return false;
  if (caller.id === target.id) return true;
  if (caller.active === false) return false;
  const role = caller.role || 'resident';
  if (role === 'platformOwner') return true;
  if ((role === 'manager' || role === 'buildingOwner') && caller.apartmentId && caller.apartmentId === target.apartmentId) return true;
  if (building && building.ownerId && building.ownerId === caller.id) return true;
  return false;
}

module.exports = {
  PIN_RE, CODE_RE, DEVICE_ID_RE, CODE_MS, LOCK_MS, MAX_FAILS,
  sha, hashPin, newPinRecord, pinMatches, newCode, codeHash, decide, afterWrong, canManage,
};
