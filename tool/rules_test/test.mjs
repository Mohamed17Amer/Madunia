import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { readFileSync } from 'node:fs';
import { doc, setDoc, updateDoc, deleteDoc, Timestamp } from 'firebase/firestore';

const env = await initializeTestEnvironment({
  projectId: 'demo-madunia',
  firestore: { rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8'), host: '127.0.0.1', port: 8085 },
});
const day = 864e5, now = Date.now();
const ts = (ms) => Timestamp.fromMillis(ms);
await env.withSecurityRulesDisabled(async (c) => {
  const db = c.firestore();
  await setDoc(doc(db, 'users/owner'), { role: 'platformOwner' });
  await setDoc(doc(db, 'users/r1'), { role: 'resident', apartmentId: 'open' });
  await setDoc(doc(db, 'users/m1'), { role: 'manager', apartmentId: 'open' });
  await setDoc(doc(db, 'apartments/open'), { name: 'o', ledgerYears: { '2026': { closed: true } } });
  await setDoc(doc(db, 'apartments/paid'), { sub: { required: true, endsAt: ts(now + 10 * day) } });
  await setDoc(doc(db, 'apartments/grace'), { sub: { required: true, endsAt: ts(now - 3 * day), graceDays: 7 } });
  await setDoc(doc(db, 'apartments/dead'), { sub: { required: true, endsAt: ts(now - 30 * day), trialEndsAt: ts(now - 60 * day) } });
  await setDoc(doc(db, 'apartments/trial'), { sub: { required: true, trialEndsAt: ts(now + 5 * day) } });
  await setDoc(doc(db, 'apartments/open/ledger/old'), { date: ts(Date.UTC(2026, 5, 1)), amount: 1 });
  await setDoc(doc(db, 'apartments/open/ledger/carry'), { date: ts(Date.UTC(2026, 11, 31, 22)), amount: 1 }); // 1/1/2027 Cairo
});
const r1 = env.authenticatedContext('r1').firestore();
const anon = env.authenticatedContext('anonXYZ').firestore();
const owner = env.authenticatedContext('owner').firestore();
const ok = [], bad = [];
const t = async (name, p, expectOk) => { try { await (expectOk ? assertSucceeds(p) : assertFails(p)); ok.push(name); } catch (e) { bad.push(name + ' -> ' + e.message); } };

await t('resident cannot become platformOwner', updateDoc(doc(r1, 'users/r1'), { role: 'platformOwner' }), false);
await t('anon cannot create owner', setDoc(doc(anon, 'users/x'), { role: 'platformOwner' }), false);
await t('manager can change resident role', updateDoc(doc(anon, 'users/r1'), { role: 'manager' }), true);
await t('cannot demote owner', updateDoc(doc(anon, 'users/owner'), { role: 'resident' }), false);
await t('profile edit ok', updateDoc(doc(r1, 'users/r1'), { name: 'x' }), true);
await t('new user ok', setDoc(doc(anon, 'users/n1'), { role: 'resident' }), true);

for (const [a, exp] of [['paid', true], ['grace', true], ['trial', true], ['dead', false], ['open', true]]) {
  await t(`apt ${a} subcollection write`, setDoc(doc(anon, `apartments/${a}/maintenance/m`), { x: 1 }), exp);
  await t(`bill line for ${a}`, setDoc(doc(anon, `users/r1/monthlyDebits/b_${a}`), { apartmentId: a, recordMoneyValue: 5 }), exp);
}
await t('owner writes in dead apt', setDoc(doc(owner, 'apartments/dead/maintenance/m'), { x: 1 }), true);
await t('bill line without apt', setDoc(doc(anon, 'users/r1/monthlyDebits/z'), { recordMoneyValue: 5 }), true);
await t('delete bill in dead apt', deleteDoc(doc(anon, 'users/r1/monthlyDebits/b_paid')), true);

await t('add to closed 2026', setDoc(doc(anon, 'apartments/open/ledger/n1'), { date: ts(Date.UTC(2026, 3, 1)), amount: 1 }), false);
await t('edit closed 2026 entry', updateDoc(doc(anon, 'apartments/open/ledger/old'), { amount: 2 }), false);
await t('delete closed 2026 entry', deleteDoc(doc(anon, 'apartments/open/ledger/old')), false);
await t('move entry into 2026', updateDoc(doc(anon, 'apartments/open/ledger/carry'), { date: ts(Date.UTC(2026, 3, 1)) }), false);
await t('edit 1/1/2027 Cairo carry entry', updateDoc(doc(anon, 'apartments/open/ledger/carry'), { amount: 3 }), true);
await t('add 2027 entry', setDoc(doc(anon, 'apartments/open/ledger/n2'), { date: ts(Date.UTC(2027, 0, 5)), amount: 1 }), true);
await t('add entry without date (now) in open year', setDoc(doc(anon, 'apartments/paid/ledger/n3'), { amount: 1 }), true);
await t('ledger in dead apt', setDoc(doc(anon, 'apartments/dead/ledger/n'), { date: ts(now), amount: 1 }), false);
await t('apartment doc sub untouched still updatable', updateDoc(doc(anon, 'apartments/open'), { name: 'z' }), true);

console.log('PASS', ok.length); bad.forEach((b) => console.log('FAIL', b));
await env.cleanup();
process.exit(bad.length ? 1 : 0);
