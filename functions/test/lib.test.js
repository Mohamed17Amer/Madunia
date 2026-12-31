'use strict';
const test = require('node:test');
const assert = require('node:assert');
const L = require('../lib');

const dev = 'devAAAAAAAAAAAAAAAAA1';
const user = { id: 'u1', active: true };

test('first device binds, next device needs a code', () => {
  assert.deepStrictEqual(L.decide({ user, auth: {}, input: { deviceId: dev } }), { ok: true, how: 'first' });
  assert.deepStrictEqual(L.decide({ user, auth: { devices: [dev] }, input: { deviceId: dev } }), { ok: true, how: 'device' });
  assert.strictEqual(L.decide({ user, auth: { devices: ['other'] }, input: { deviceId: dev } }).key, 'need_device_code');
});

test('device code: right, wrong, expired', () => {
  const now = 1000;
  const codeDoc = { hash: L.codeHash('u1', '123456'), expiresAt: now + 10 };
  const base = { user, auth: { devices: ['other'] }, codeDoc, now };
  assert.strictEqual(L.decide({ ...base, input: { deviceId: dev, code: '123456' } }).how, 'code');
  assert.strictEqual(L.decide({ ...base, input: { deviceId: dev, code: '000000' } }).key, 'err_device_code_wrong');
  assert.strictEqual(L.decide({ ...base, now: now + 20, input: { deviceId: dev, code: '123456' } }).key, 'err_device_code_expired');
});

test('PIN: server hash, wrong pin, legacy account', () => {
  const rec = L.newPinRecord('1234');
  const pu = { ...user, hasPin: true, authUid: 'legacyUid' };
  assert.strictEqual(L.decide({ user: pu, auth: rec, input: { deviceId: dev } }).key, 'need_pin');
  assert.strictEqual(L.decide({ user: pu, auth: rec, input: { deviceId: dev, pin: '1234' } }).how, 'pin');
  assert.strictEqual(L.decide({ user: pu, auth: rec, input: { deviceId: dev, pin: '9999' } }).key, 'err_pin_wrong');
  assert.strictEqual(L.decide({ user: pu, auth: {}, input: { deviceId: dev, pin: '1234' } }).key, 'legacy_pin');
  assert.strictEqual(L.decide({ user: pu, auth: {}, input: { deviceId: dev, pin: '1234', legacyUid: 'legacyUid' } }).how, 'legacy');
});

test('lock after 5 wrong tries, disabled and missing users', () => {
  let s = {};
  for (let i = 0; i < 4; i++) s = L.afterWrong(s, 0);
  assert.strictEqual(s.fails, 4);
  s = L.afterWrong(s, 0);
  assert.strictEqual(s.lockedUntil, L.LOCK_MS);
  assert.strictEqual(L.decide({ user, state: s, now: 1, input: { deviceId: dev } }).key, 'err_pin_locked');
  assert.strictEqual(L.decide({ user: { ...user, active: false }, input: { deviceId: dev } }).key, 'err_user_disabled');
  assert.strictEqual(L.decide({ user: null, input: {} }).key, 'err_user_not_found');
});

test('who may manage whom', () => {
  const r = { id: 'r', role: 'resident', apartmentId: 'a1' };
  assert.ok(L.canManage(r, r));
  assert.ok(L.canManage({ id: 'm', role: 'manager', apartmentId: 'a1' }, r));
  assert.ok(!L.canManage({ id: 'm2', role: 'manager', apartmentId: 'a2' }, r));
  assert.ok(L.canManage({ id: 'o', role: 'buildingOwner' }, r, {}, { ownerId: 'o' }));
  assert.ok(L.canManage({ id: 'p', role: 'platformOwner' }, r));
  assert.ok(!L.canManage({ id: 'x', role: 'resident', apartmentId: 'a1' }, r));
});
