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

// One answer write as the app sends it.
const answer = (round, pick, ms, changes) => ({
  [`answers.${round}`]: pick,
  [`times.${round}`]: ms,
  [`changes.${round}`]: changes,
});

test('joining: own doc, empty maps, current round, active game only', async () => {
  const fresh = {
    name: 'Alex', answers: {}, times: {}, changes: {}, joinedAt: serverTimestamp(), joinedRound: 2,
  };
  await assertFails(setDoc(doc(player('p2'), 'games/g1/players', 'p3'), fresh));
  await assertFails(
    setDoc(doc(player('p2'), 'games/g1/players', 'p2'), { ...fresh, answers: { 1: 'yes' } }),
  );
  await assertFails(
    setDoc(doc(player('p2'), 'games/g1/players', 'p2'), { ...fresh, joinedRound: 1 }),
  );
  await assertFails(
    setDoc(doc(player('p2'), 'games/g1/players', 'p2'), { ...fresh, times: { 2: 5 } }),
  );
  await assertSucceeds(setDoc(doc(player('p2'), 'games/g1/players', 'p2'), fresh));

  await env.withSecurityRulesDisabled((ctx) =>
    updateDoc(doc(ctx.firestore(), 'games', 'g1'), { status: 'ended' }),
  );
  await assertFails(setDoc(doc(player('p4'), 'games/g1/players', 'p4'), fresh));
});

test('answers: only the current round, only yes/no, only own doc', async () => {
  const mine = doc(player(), 'games/g1/players', 'p1');
  await assertFails(updateDoc(mine, answer(1, 'no', 900, 0))); // rewrite a past round
  await assertFails(updateDoc(mine, answer(3, 'no', 900, 0))); // pre-answer a future round
  await assertFails(updateDoc(mine, answer(2, 'maybe', 900, 0)));
  await assertFails(updateDoc(mine, { 'answers.2': 'no' })); // time and counter are required
  await assertFails(updateDoc(mine, { ...answer(2, 'no', 900, 0), score: 99 }));
  await assertFails(updateDoc(doc(player('p2'), 'games/g1/players', 'p1'), answer(2, 'no', 900, 0)));
  await assertSucceeds(updateDoc(mine, answer(2, 'no', 900, 0)));
});

test('time to answer: whole non-negative milliseconds up to an hour', async () => {
  const mine = doc(player(), 'games/g1/players', 'p1');
  await assertFails(updateDoc(mine, answer(2, 'no', -1, 0)));
  await assertFails(updateDoc(mine, answer(2, 'no', 1.5, 0)));
  await assertFails(updateDoc(mine, answer(2, 'no', '900', 0)));
  await assertFails(updateDoc(mine, answer(2, 'no', 3600001, 0)));
  await assertSucceeds(updateDoc(mine, answer(2, 'no', 0, 0)));
});

test('answer changes: first pick counts 0, each switch adds exactly 1', async () => {
  const mine = doc(player(), 'games/g1/players', 'p1');
  await assertFails(updateDoc(mine, answer(2, 'no', 900, 1))); // first pick must be 0
  await assertSucceeds(updateDoc(mine, answer(2, 'no', 900, 0)));
  await assertFails(updateDoc(mine, answer(2, 'no', 1200, 1))); // same pick is not a change
  await assertFails(updateDoc(mine, answer(2, 'yes', 1200, 0))); // counter must go up
  await assertFails(updateDoc(mine, answer(2, 'yes', 1200, 2))); // ...by exactly one
  await assertSucceeds(updateDoc(mine, answer(2, 'yes', 1200, 1)));
  await assertSucceeds(updateDoc(mine, answer(2, 'no', 1750, 2)));
});

test('manual rounds: no answering until the admin begins the round', async () => {
  await env.withSecurityRulesDisabled((ctx) =>
    updateDoc(doc(ctx.firestore(), 'games', 'g1'), { roundStarted: false }),
  );
  const mine = doc(player(), 'games/g1/players', 'p1');
  await assertFails(updateDoc(mine, answer(2, 'no', 900, 0)));
  await assertFails(updateDoc(doc(player(), 'games', 'g1'), { roundStarted: true }));
  await assertSucceeds(updateDoc(doc(admin(), 'games', 'g1'), { roundStarted: true }));
  await assertSucceeds(updateDoc(mine, answer(2, 'no', 900, 0)));
});

test('only admins change the begin-each-round setting', async () => {
  await assertFails(setDoc(doc(player(), 'meta', 'state'), { beginEachRound: true }));
  await assertSucceeds(
    setDoc(doc(admin(), 'meta', 'state'), { beginEachRound: true }, { merge: true }),
  );
});

test('only admins clear the current game pointer', async () => {
  await env.withSecurityRulesDisabled((ctx) =>
    setDoc(doc(ctx.firestore(), 'meta', 'state'), { currentGameId: 'g1', beginEachRound: true }),
  );
  await assertFails(updateDoc(doc(player(), 'meta', 'state'), { currentGameId: null }));
  await assertSucceeds(updateDoc(doc(admin(), 'meta', 'state'), { currentGameId: null }));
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
  await assertFails(updateDoc(doc(player(), 'games/g1/players', 'p1'), answer(2, 'no', 900, 0)));
  await assertSucceeds(updateDoc(doc(player(), 'games/g1/players', 'p1'), answer(3, 'no', 900, 0)));
});

test('game history: anyone signed in reads it; only admins write it', async () => {
  const record = { gameId: 'g1', rounds: 3, winners: [] };
  const result = { gameId: 'g1', uid: 'p1', name: 'Ann', correct: 2 };
  await assertSucceeds(setDoc(doc(admin(), 'gameResults/g1'), record));
  await assertSucceeds(setDoc(doc(admin(), 'playerResults/g1_p1'), result));
  await assertSucceeds(getDoc(doc(player(), 'gameResults/g1')));
  await assertSucceeds(getDoc(doc(player('p2'), 'playerResults/g1_p1')));

  // Players can't write or rewrite history, even their own results.
  await assertFails(setDoc(doc(player(), 'playerResults/g1_p1'), { ...result, correct: 3 }));
  await assertFails(setDoc(doc(player(), 'playerResults/g2_p1'), result));
  await assertFails(updateDoc(doc(player(), 'playerResults/g1_p1'), { correct: 3 }));
  await assertFails(deleteDoc(doc(player(), 'playerResults/g1_p1')));
  await assertFails(setDoc(doc(player(), 'gameResults/g1'), record));
  await assertFails(setDoc(doc(stranger(), 'gameResults/g9'), record));

  // Signed-out visitors can't read it.
  const anon = env.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(anon, 'gameResults/g1')));
  await assertFails(getDoc(doc(anon, 'playerResults/g1_p1')));
});
