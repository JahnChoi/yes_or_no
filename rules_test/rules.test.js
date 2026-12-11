// Security-rule tests. Run from this folder: npm install && npm test
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { deleteDoc, doc, getDoc, serverTimestamp, setDoc, updateDoc } from 'firebase/firestore';

const ADMIN_EMAIL = 'admin@example.com';
let env;

const admin = () =>
  env
    .authenticatedContext('admin-uid', {
      email: ADMIN_EMAIL,
      email_verified: true,
      firebase: { sign_in_provider: 'google.com' },
    })
    .firestore();
const stranger = () =>
  env
    .authenticatedContext('stranger-uid', {
      email: 'someone@example.com',
      email_verified: true,
      firebase: { sign_in_provider: 'google.com' },
    })
    .firestore();
const player = (uid = 'p1') =>
  env.authenticatedContext(uid, { firebase: { sign_in_provider: 'anonymous' } }).firestore();

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-yes-or-no',
    firestore: { rules: readFileSync('../firestore.rules', 'utf8') },
  });
});
after(() => env.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'admins', ADMIN_EMAIL), { role: 'admin' });
    await setDoc(doc(db, 'games', 'g1'), { round: 2, status: 'active', results: { 1: 'yes' } });
    await setDoc(doc(db, 'games/g1/players', 'p1'), { name: 'Sam', answers: { 1: 'yes' } });
  });
});

test('admin allowlist: only the matching verified email can read its doc', async () => {
  await assertSucceeds(getDoc(doc(admin(), 'admins', ADMIN_EMAIL)));
  await assertFails(getDoc(doc(stranger(), 'admins', ADMIN_EMAIL)));
  await assertFails(setDoc(doc(stranger(), 'admins', 'someone@example.com'), {}));
});

test('only admins can start games or reveal answers', async () => {
  await assertSucceeds(updateDoc(doc(admin(), 'games', 'g1'), { 'results.2': 'no', round: 3 }));
  await assertFails(updateDoc(doc(stranger(), 'games', 'g1'), { round: 9 }));
  await assertFails(updateDoc(doc(player(), 'games', 'g1'), { round: 9 }));
  await assertSucceeds(setDoc(doc(admin(), 'meta', 'state'), { currentGameId: 'g1' }));
  await assertFails(setDoc(doc(player(), 'meta', 'state'), { currentGameId: 'x' }));
});

test('players save only their own name', async () => {
  await assertSucceeds(setDoc(doc(player(), 'users', 'p1'), { name: 'Sam' }));
  await assertFails(setDoc(doc(player(), 'users', 'p2'), { name: 'Sam' }));
  await assertFails(setDoc(doc(player(), 'users', 'p1'), { name: '' }));
  await assertFails(setDoc(doc(player(), 'users', 'p1'), { name: 'Sam', admin: true }));
});

test('joining: own doc, empty answers, active game only', async () => {
  const fresh = { name: 'Alex', answers: {}, joinedAt: serverTimestamp() };
  await assertFails(setDoc(doc(player('p2'), 'games/g1/players', 'p3'), fresh));
  await assertFails(
    setDoc(doc(player('p2'), 'games/g1/players', 'p2'), { ...fresh, answers: { 1: 'yes' } }),
  );
  await assertSucceeds(setDoc(doc(player('p2'), 'games/g1/players', 'p2'), fresh));

  await env.withSecurityRulesDisabled((ctx) =>
    updateDoc(doc(ctx.firestore(), 'games', 'g1'), { status: 'ended' }),
  );
  await assertFails(setDoc(doc(player('p4'), 'games/g1/players', 'p4'), fresh));
});

test('answers: only the current round, only yes/no, only own doc', async () => {
  const mine = doc(player(), 'games/g1/players', 'p1');
  await assertSucceeds(updateDoc(mine, { 'answers.2': 'no' }));
  await assertSucceeds(updateDoc(mine, { 'answers.2': 'yes' })); // may change pick
  await assertFails(updateDoc(mine, { 'answers.1': 'no' })); // rewrite a past round
  await assertFails(updateDoc(mine, { 'answers.3': 'no' })); // pre-answer a future round
  await assertFails(updateDoc(mine, { 'answers.2': 'maybe' }));
  await assertFails(updateDoc(mine, { score: 99 }));
  await assertFails(updateDoc(doc(player('p2'), 'games/g1/players', 'p1'), { 'answers.2': 'no' }));
});

test('leaving: players delete only their own records, in any game state', async () => {
  await env.withSecurityRulesDisabled((ctx) =>
    setDoc(doc(ctx.firestore(), 'users', 'p1'), { name: 'Sam' }),
  );
  await assertFails(deleteDoc(doc(player('p2'), 'games/g1/players', 'p1')));
  await assertFails(deleteDoc(doc(player('p2'), 'users', 'p1')));

  await env.withSecurityRulesDisabled((ctx) =>
    updateDoc(doc(ctx.firestore(), 'games', 'g1'), { status: 'ended' }),
  );
  await assertSucceeds(deleteDoc(doc(player(), 'games/g1/players', 'p1')));
  await assertSucceeds(deleteDoc(doc(player(), 'users', 'p1')));
});

test('admin removal: admins delete any player and name; others cannot', async () => {
  await env.withSecurityRulesDisabled((ctx) =>
    setDoc(doc(ctx.firestore(), 'users', 'p1'), { name: 'Sam' }),
  );
  await assertFails(deleteDoc(doc(stranger(), 'games/g1/players', 'p1')));
  await assertFails(deleteDoc(doc(stranger(), 'users', 'p1')));
  await assertSucceeds(deleteDoc(doc(admin(), 'games/g1/players', 'p1')));
  await assertSucceeds(deleteDoc(doc(admin(), 'users', 'p1')));
});

test('answers lock once the admin reveals the round', async () => {
  await assertSucceeds(updateDoc(doc(admin(), 'games', 'g1'), { 'results.2': 'no', round: 3 }));
  await assertFails(updateDoc(doc(player(), 'games/g1/players', 'p1'), { 'answers.2': 'no' }));
  await assertSucceeds(updateDoc(doc(player(), 'games/g1/players', 'p1'), { 'answers.3': 'no' }));
});
