// Tests for firestore.rules: who may read and write what.
import { test, before, after, beforeEach } from 'node:test';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';
import {
  makeEnv, dbOf, assertFails, assertSucceeds,
  OWNER, BROTHER, STRANGER, SHOP, CODE,
  createShopBatch, askToJoin, approve, shopWithBrother,
  customerDoc, versionDoc, now,
} from './helpers.js';

let env;
before(async () => { env = await makeEnv(); });
after(async () => { await env.cleanup(); });
beforeEach(async () => { await env.clearFirestore(); });

// ------------------------------------------------------------ the shop

test('the owner can create a shop', async () => {
  await assertSucceeds(createShopBatch(dbOf(env, OWNER)));
});

test('nobody can create a shop in someone else\'s name', async () => {
  await assertFails(createShopBatch(dbOf(env, STRANGER), { owner: OWNER }));
});

test('signed-out people can read nothing', async () => {
  await createShopBatch(dbOf(env, OWNER));
  const anon = env.unauthenticatedContext().firestore();
  await assertFails(anon.doc(`shops/${SHOP}`).get());
  await assertFails(anon.doc(`joinCodes/${CODE}`).get());
  await assertFails(anon.collection(`shops/${SHOP}/customers`).get());
});

// ------------------------------------------------------- the stranger

test('a stranger can read nothing of the shop', async () => {
  await shopWithBrother(env);
  await dbOf(env, OWNER).doc(`shops/${SHOP}/customers/c1`).set(customerDoc(OWNER));
  const db = dbOf(env, STRANGER);
  await assertFails(db.doc(`shops/${SHOP}`).get());
  await assertFails(db.collection(`shops/${SHOP}/members`).get());
  await assertFails(db.collection(`shops/${SHOP}/customers`).get());
  await assertFails(db.doc(`shops/${SHOP}/customers/c1`).get());
  await assertFails(db.collection(`shops/${SHOP}/entryVersions`).get());
  await assertFails(db.collection(`shops/${SHOP}/joinRequests`).get());
  await assertFails(db.collection(`users/${OWNER}/shops`).get());
});

test('a stranger can write nothing in the shop', async () => {
  await shopWithBrother(env);
  const db = dbOf(env, STRANGER);
  await assertFails(db.doc(`shops/${SHOP}/customers/c9`).set(customerDoc(STRANGER)));
  await assertFails(db.doc(`shops/${SHOP}/entryVersions/v9`).set(versionDoc(STRANGER)));
  await assertFails(db.doc(`shops/${SHOP}`).update({ name: 'Mine now' }));
  await assertFails(db.doc(`users/${STRANGER}/shops/${SHOP}`).set({ at: now() }));
});

test('a stranger cannot list the join codes', async () => {
  await createShopBatch(dbOf(env, OWNER));
  await assertFails(dbOf(env, STRANGER).collection('joinCodes').get());
});

test('a stranger cannot add himself as a member, even with the code', async () => {
  await createShopBatch(dbOf(env, OWNER));
  const db = dbOf(env, STRANGER);
  await assertFails(db.doc(`shops/${SHOP}/members/${STRANGER}`).set({
    name: 'X', email: 'x@example.com', role: 'member', joinedAt: now(), addedBy: STRANGER,
  }));
  await assertFails(db.doc(`shops/${SHOP}/members/${STRANGER}`).set({
    name: 'X', email: 'x@example.com', role: 'owner', joinedAt: now(), addedBy: STRANGER,
  }));
});

// ------------------------------------------------------------ joining

test('with the right code the brother can ask to join', async () => {
  await createShopBatch(dbOf(env, OWNER));
  const db = dbOf(env, BROTHER);
  await assertSucceeds(db.doc(`joinCodes/${CODE}`).get());
  await assertSucceeds(askToJoin(db));
  await assertSucceeds(db.doc(`shops/${SHOP}/joinRequests/${BROTHER}`).get());
});

test('a wrong code cannot even ask', async () => {
  await createShopBatch(dbOf(env, OWNER));
  await assertFails(askToJoin(dbOf(env, BROTHER), BROTHER, 'WRONG1'));
});

test('asking is not joining: still no access until the owner allows', async () => {
  await createShopBatch(dbOf(env, OWNER));
  const db = dbOf(env, BROTHER);
  await askToJoin(db);
  await assertFails(db.doc(`shops/${SHOP}`).get());
  await assertFails(db.collection(`shops/${SHOP}/customers`).get());
});

test('the brother cannot approve himself', async () => {
  await createShopBatch(dbOf(env, OWNER));
  const db = dbOf(env, BROTHER);
  await askToJoin(db);
  await assertFails(db.doc(`shops/${SHOP}/joinRequests/${BROTHER}`).update({ status: 'approved' }));
  await assertFails(db.doc(`shops/${SHOP}/members/${BROTHER}`).set({
    name: 'Ali', email: 'a@example.com', role: 'member', joinedAt: now(), addedBy: OWNER,
  }));
});

test('only the owner sees and answers join requests', async () => {
  await createShopBatch(dbOf(env, OWNER));
  await askToJoin(dbOf(env, BROTHER));
  await assertSucceeds(dbOf(env, OWNER).collection(`shops/${SHOP}/joinRequests`).where('status', '==', 'waiting').get());
  await assertFails(dbOf(env, STRANGER).collection(`shops/${SHOP}/joinRequests`).get());
  await assertSucceeds(approve(dbOf(env, OWNER)));
});

test('after approval the brother is in', async () => {
  await shopWithBrother(env);
  const db = dbOf(env, BROTHER);
  await assertSucceeds(db.doc(`shops/${SHOP}`).get());
  await assertSucceeds(db.collection(`shops/${SHOP}/members`).get());
  await assertSucceeds(db.doc(`users/${BROTHER}/shops/${SHOP}`).set({ at: now() }));
  await assertSucceeds(db.collection(`users/${BROTHER}/shops`).get());
});

test('the owner cannot add someone who never asked', async () => {
  await createShopBatch(dbOf(env, OWNER));
  await assertFails(dbOf(env, OWNER).doc(`shops/${SHOP}/members/${STRANGER}`).set({
    name: 'X', email: 'x@example.com', role: 'member', joinedAt: now(), addedBy: OWNER,
  }));
});

test('a refused person stays out', async () => {
  await createShopBatch(dbOf(env, OWNER));
  await askToJoin(dbOf(env, STRANGER), STRANGER);
  await assertSucceeds(dbOf(env, OWNER).doc(`shops/${SHOP}/joinRequests/${STRANGER}`).update({ status: 'refused' }));
  await assertFails(dbOf(env, STRANGER).doc(`shops/${SHOP}`).get());
});

// ------------------------------------------------------- several shops

const SHOP_B = 'shop2';

test('one person can own a shop and work in another; the shops stay apart', async () => {
  await createShopBatch(dbOf(env, OWNER)); // shop A
  await createShopBatch(dbOf(env, BROTHER), { shop: SHOP_B, code: 'XYZ789', owner: BROTHER });
  // The owner of B becomes staff in A.
  await askToJoin(dbOf(env, BROTHER));
  await assertSucceeds(approve(dbOf(env, OWNER)));
  const b = dbOf(env, BROTHER);
  await assertSucceeds(b.doc(`users/${BROTHER}/shops/${SHOP}`).set({ at: now() }));
  const mine = await assertSucceeds(b.collection(`users/${BROTHER}/shops`).get());
  if (mine.size !== 2) throw new Error(`expected 2 shops, got ${mine.size}`);
  // He reads both; the owner of A sees nothing of B.
  await assertSucceeds(b.collection(`shops/${SHOP}/customers`).get());
  await assertSucceeds(b.collection(`shops/${SHOP_B}/customers`).get());
  const a = dbOf(env, OWNER);
  await assertFails(a.doc(`shops/${SHOP_B}`).get());
  await assertFails(a.collection(`shops/${SHOP_B}/customers`).get());
  await assertFails(a.doc(`shops/${SHOP_B}/customers/c1`).set(customerDoc(OWNER)));
  // Being owner of B gives him no owner rights in A.
  await assertFails(b.doc(`shops/${SHOP}`).update({ name: 'X' }));
  await assertFails(b.doc(`shops/${SHOP}`).update({ deletedAt: now() }));
});

test('shop details: wrong or extra fields are refused', async () => {
  await createShopBatch(dbOf(env, OWNER));
  const shop = dbOf(env, OWNER).doc(`shops/${SHOP}`);
  await assertSucceeds(shop.update({ city: 'Karachi', logo: 'abc' }));
  await assertFails(shop.update({ name: '' }));
  await assertFails(shop.update({ logo: 'x'.repeat(150001) }));
  await assertFails(shop.update({ adFreeUntil: now() }));
  await assertFails(shop.update({ joinCode: 'AAAAAA' }));
});

/** What "Delete shop" sends. */
function deleteShop(db) {
  const batch = db.batch();
  batch.update(db.doc(`shops/${SHOP}`), { deletedAt: now() });
  batch.delete(db.doc(`shops/${SHOP}/members/${BROTHER}`));
  batch.delete(db.doc(`joinCodes/${CODE}`));
  return batch.commit();
}

test('only the owner deletes the shop; staff lose access, the khata stays', async () => {
  await shopWithBrother(env);
  await dbOf(env, OWNER).doc(`shops/${SHOP}/customers/c1`).set(customerDoc(OWNER));
  await assertFails(deleteShop(dbOf(env, BROTHER)));
  await assertFails(deleteShop(dbOf(env, STRANGER)));
  await assertSucceeds(deleteShop(dbOf(env, OWNER)));
  await assertFails(dbOf(env, BROTHER).collection(`shops/${SHOP}/customers`).get());
  await assertFails(askToJoin(dbOf(env, STRANGER), STRANGER, 'WRONG1'));
  // The owner can bring it back, with its join code.
  const db = dbOf(env, OWNER);
  const batch = db.batch();
  batch.update(db.doc(`shops/${SHOP}`), { deletedAt: firebase.firestore.FieldValue.delete() });
  batch.set(db.doc(`joinCodes/${CODE}`), { shopId: SHOP });
  await assertSucceeds(batch.commit());
  const khata = await db.collection(`shops/${SHOP}/customers`).get();
  if (khata.size !== 1) throw new Error('the khata must still be there');
});

// ------------------------------------------------------------- members

test('only the owner removes others, and never himself from an open shop', async () => {
  await shopWithBrother(env);
  await assertFails(dbOf(env, BROTHER).doc(`shops/${SHOP}/members/${OWNER}`).delete());
  // (Staff may take THEMSELVES out: see erase_and_retry.test.js.)
  await askToJoin(dbOf(env, STRANGER), STRANGER);
  await assertFails(dbOf(env, STRANGER).doc(`shops/${SHOP}/members/${BROTHER}`).delete());
  await assertFails(dbOf(env, OWNER).doc(`shops/${SHOP}/members/${OWNER}`).delete());
  await assertSucceeds(dbOf(env, OWNER).doc(`shops/${SHOP}/members/${BROTHER}`).delete());
  // Removed = no access any more.
  await assertFails(dbOf(env, BROTHER).collection(`shops/${SHOP}/customers`).get());
});

test('each person may change only their own name, not their role', async () => {
  await shopWithBrother(env);
  const db = dbOf(env, BROTHER);
  await assertSucceeds(db.doc(`shops/${SHOP}/members/${BROTHER}`).update({ name: 'Bhai' }));
  await assertFails(db.doc(`shops/${SHOP}/members/${BROTHER}`).update({ role: 'owner' }));
  await assertFails(db.doc(`shops/${SHOP}/members/${OWNER}`).update({ name: 'Hacked' }));
});

test('only the owner may rename the shop; nobody can change its owner', async () => {
  await shopWithBrother(env);
  await assertFails(dbOf(env, BROTHER).doc(`shops/${SHOP}`).update({ name: 'X' }));
  await assertSucceeds(dbOf(env, OWNER).doc(`shops/${SHOP}`).update({ name: 'Kohasar Mart 2' }));
  await assertFails(dbOf(env, OWNER).doc(`shops/${SHOP}`).update({ ownerUid: BROTHER }));
  await assertFails(dbOf(env, OWNER).doc(`shops/${SHOP}`).delete());
});

// ------------------------------------------------------------ customers

test('a member adds a customer in his own name only', async () => {
  await shopWithBrother(env);
  const db = dbOf(env, BROTHER);
  await assertSucceeds(db.doc(`shops/${SHOP}/customers/c1`).set(customerDoc(BROTHER)));
  await assertFails(db.doc(`shops/${SHOP}/customers/c2`).set(customerDoc(BROTHER, { created_by: OWNER })));
  await assertFails(db.doc(`shops/${SHOP}/customers/c3`).set(customerDoc(BROTHER, { updated_by: OWNER })));
});

test('the other brother can edit it, signing it as himself', async () => {
  await shopWithBrother(env);
  await dbOf(env, BROTHER).doc(`shops/${SHOP}/customers/c1`).set(customerDoc(BROTHER));
  const db = dbOf(env, OWNER);
  await assertSucceeds(db.doc(`shops/${SHOP}/customers/c1`).set(customerDoc(BROTHER, {
    name: 'Bilal Bhai', updated_by: OWNER, updated_at: '2026-12-22T11:00:00.000',
  })));
  // ...but not as his brother, and not changing who made it or when.
  await assertFails(db.doc(`shops/${SHOP}/customers/c1`).set(customerDoc(BROTHER, { updated_by: BROTHER })));
  await assertFails(db.doc(`shops/${SHOP}/customers/c1`).set(customerDoc(OWNER, { updated_by: OWNER })));
  await assertFails(db.doc(`shops/${SHOP}/customers/c1`).set(customerDoc(BROTHER, {
    updated_by: OWNER, created_at: '2025-01-01T00:00:00.000',
  })));
});

test('an older edit cannot overwrite a newer one', async () => {
  await shopWithBrother(env);
  await dbOf(env, OWNER).doc(`shops/${SHOP}/customers/c1`).set(customerDoc(OWNER, { updated_at: '2026-12-22T11:00:00.000' }));
  await assertFails(dbOf(env, BROTHER).doc(`shops/${SHOP}/customers/c1`).set(customerDoc(OWNER, {
    name: 'Old', updated_by: BROTHER, updated_at: '2026-12-22T10:00:00.000',
  })));
});

test('customers are never really deleted: only marked deleted', async () => {
  await shopWithBrother(env);
  const db = dbOf(env, OWNER);
  await db.doc(`shops/${SHOP}/customers/c1`).set(customerDoc(OWNER));
  await assertFails(db.doc(`shops/${SHOP}/customers/c1`).delete());
  await assertSucceeds(db.doc(`shops/${SHOP}/customers/c1`).set({
    deleted: true, updated_by: OWNER, updated_at: '2026-12-22T12:00:00.000', server_at: now(),
  }, { merge: true }));
  // A customer deleted before it was ever sent: just the mark.
  await assertSucceeds(db.doc(`shops/${SHOP}/customers/c7`).set({
    deleted: true, updated_by: OWNER, updated_at: '2026-12-22T12:00:00.000', server_at: now(),
  }, { merge: true }));
});

test('the server time cannot be faked', async () => {
  await shopWithBrother(env);
  const fake = new Date('2030-01-01');
  await assertFails(dbOf(env, OWNER).doc(`shops/${SHOP}/customers/c1`).set(customerDoc(OWNER, { server_at: fake })));
});

// -------------------------------------------------------------- history

test('entry history: add only, in your own name', async () => {
  await shopWithBrother(env);
  const db = dbOf(env, BROTHER);
  await assertSucceeds(db.doc(`shops/${SHOP}/entryVersions/v1`).set(versionDoc(BROTHER)));
  await assertFails(db.doc(`shops/${SHOP}/entryVersions/v2`).set(versionDoc(OWNER)));
});

test('entry history can never be changed or deleted', async () => {
  await shopWithBrother(env);
  await dbOf(env, BROTHER).doc(`shops/${SHOP}/entryVersions/v1`).set(versionDoc(BROTHER));
  for (const uid of [OWNER, BROTHER]) {
    const db = dbOf(env, uid);
    await assertFails(db.doc(`shops/${SHOP}/entryVersions/v1`).set(versionDoc(BROTHER, { amount: 1 })));
    await assertFails(db.doc(`shops/${SHOP}/entryVersions/v1`).update({ author_uid: OWNER }));
    await assertFails(db.doc(`shops/${SHOP}/entryVersions/v1`).delete());
  }
});

test('sending the same version again is allowed (resumed upload)', async () => {
  await shopWithBrother(env);
  const db = dbOf(env, BROTHER);
  await db.doc(`shops/${SHOP}/entryVersions/v1`).set(versionDoc(BROTHER));
  await assertSucceeds(db.doc(`shops/${SHOP}/entryVersions/v1`).set(versionDoc(BROTHER)));
});

test('an edit or a delete is a NEW version, by whoever made it', async () => {
  await shopWithBrother(env);
  await dbOf(env, BROTHER).doc(`shops/${SHOP}/entryVersions/v1`).set(versionDoc(BROTHER));
  const db = dbOf(env, OWNER);
  await assertSucceeds(db.doc(`shops/${SHOP}/entryVersions/v2`).set(
    versionDoc(OWNER, { amount: 60000, prev: 'v1', at: '2026-12-22T11:00:00.000' })));
  await assertSucceeds(db.doc(`shops/${SHOP}/entryVersions/v3`).set(
    versionDoc(OWNER, { deleted: 1, prev: 'v2', at: '2026-12-22T12:00:00.000' })));
});

// ------------------------------------------------------------- promises

test('promises: your own name, never deleted, created_at fixed', async () => {
  await shopWithBrother(env);
  const p = (by, extra = {}) => ({
    customer_uid: 'c1', entry_uid: 'e1', amount_paisa: 10000,
    promised_at: '2026-12-25T18:00:00.000', status: 'pending',
    created_at: '2026-12-22T10:00:00.000',
    updated_by: by, updated_at: '2026-12-22T10:00:00.000', server_at: now(), ...extra,
  });
  await assertSucceeds(dbOf(env, BROTHER).doc(`shops/${SHOP}/promises/p1`).set(p(BROTHER)));
  await assertFails(dbOf(env, BROTHER).doc(`shops/${SHOP}/promises/p2`).set(p(OWNER)));
  await assertSucceeds(dbOf(env, OWNER).doc(`shops/${SHOP}/promises/p1`).set(p(OWNER, { status: 'kept' })));
  await assertFails(dbOf(env, OWNER).doc(`shops/${SHOP}/promises/p1`).set(p(OWNER, { created_at: '2020-01-01T00:00:00.000' })));
  await assertFails(dbOf(env, OWNER).doc(`shops/${SHOP}/promises/p1`).delete());
});

// --------------------------------------------------------- anything else

test('anything not listed in the rules is refused', async () => {
  await shopWithBrother(env);
  const db = dbOf(env, OWNER);
  await assertFails(db.doc('somethingElse/x').set({ a: 1 }));
  await assertFails(db.doc(`shops/${SHOP}/secrets/x`).set({ a: 1 }));
  await assertFails(db.collection('shops').get());
  await assertFails(db.collection('users').get());
});
