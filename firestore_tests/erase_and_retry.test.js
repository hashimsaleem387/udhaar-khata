// "Create shop" can be repeated without ever making two shops, and
// "Delete my account" can erase one's own closed shop and nothing else.
import { test, before, beforeEach, after } from 'node:test';
import assert from 'node:assert/strict';
import {
  makeEnv, dbOf, assertFails, assertSucceeds, OWNER, BROTHER, STRANGER, SHOP,
  createShopBatch, shopWithBrother, customerDoc, versionDoc, now,
} from './helpers.js';

let env;
before(async () => { env = await makeEnv(); });
beforeEach(async () => { await env.clearFirestore(); });
after(async () => { await env.cleanup(); });

const KHATA = ['customers/c1', 'entryVersions/v1', 'joinRequests/brother_ali'];

async function fullShop() {
  await shopWithBrother(env);
  const db = dbOf(env, OWNER);
  await db.doc(`shops/${SHOP}/customers/c1`).set(customerDoc(OWNER));
  await db.doc(`shops/${SHOP}/entryVersions/v1`).set(versionDoc(OWNER));
  return db;
}
const close = (db) => db.doc(`shops/${SHOP}`).update({ deletedAt: now() });
const everyShop = () => {
  let ids;
  return env.withSecurityRulesDisabled(async (c) => {
    ids = (await c.firestore().collection('shops').get()).docs.map((d) => d.id);
  }).then(() => ids);
};

test('creating the same shop again (lost answer, new code) never makes a second one', async () => {
  const db = dbOf(env, OWNER);
  await assertSucceeds(createShopBatch(db, { code: 'AAA222' }));
  // The app repeats with the SAME shop id: refused, the first one stays.
  await assertFails(createShopBatch(db, { code: 'BBB333' }));
  assert.deepEqual(await everyShop(), [SHOP]);
  assert.equal((await db.doc(`shops/${SHOP}`).get()).data().joinCode, 'AAA222');
  assert.equal((await db.doc('joinCodes/BBB333').get()).exists, false);
});

test('two tries at the same moment: one shop', async () => {
  const db = dbOf(env, OWNER);
  await Promise.allSettled([
    createShopBatch(db, { code: 'AAA222' }),
    createShopBatch(dbOf(env, OWNER), { code: 'BBB333' }),
  ]);
  assert.deepEqual(await everyShop(), [SHOP]);
});

test('nothing of an OPEN shop can be erased, not even by the owner', async () => {
  const db = await fullShop();
  for (const path of ['customers/c1', 'entryVersions/v1']) {
    await assertFails(db.doc(`shops/${SHOP}/${path}`).delete());
  }
  await assertFails(db.doc(`shops/${SHOP}`).delete());
  await assertFails(db.doc(`shops/${SHOP}/members/${OWNER}`).delete());
});

test('the owner can erase their own closed shop completely', async () => {
  const db = await fullShop();
  await close(db);
  await assertSucceeds(db.doc(`shops/${SHOP}/members/${BROTHER}`).delete());
  for (const path of KHATA) {
    await assertSucceeds(db.doc(`shops/${SHOP}/${path}`).delete());
  }
  const last = db.batch();
  last.delete(db.doc(`shops/${SHOP}/members/${OWNER}`));
  last.delete(db.doc(`shops/${SHOP}`));
  await assertSucceeds(last.commit());
  await assertSucceeds(db.doc(`users/${OWNER}/shops/${SHOP}`).delete());
  assert.deepEqual(await everyShop(), []);
});

test('staff, strangers and other shopkeepers can never erase a shop, open or closed', async () => {
  const db = await fullShop();
  const other = dbOf(env, 'keeper_b');
  await createShopBatch(other, { shop: 'shopB', code: 'BBB333', owner: 'keeper_b' });
  await other.doc('shops/shopB').update({ deletedAt: now() }); // own shop closed
  for (const closed of [false, true]) {
    if (closed) await close(db);
    for (const uid of [BROTHER, STRANGER, 'keeper_b']) {
      const them = dbOf(env, uid);
      for (const path of ['customers/c1', 'entryVersions/v1', `members/${OWNER}`]) {
        await assertFails(them.doc(`shops/${SHOP}/${path}`).delete());
      }
      await assertFails(them.doc(`shops/${SHOP}`).delete());
    }
  }
  await assertFails(dbOf(env, STRANGER).doc(`shops/${SHOP}/joinRequests/${BROTHER}`).delete());
});

test('staff may leave a shop (and take their email with them), but not remove others', async () => {
  await fullShop();
  const staff = dbOf(env, BROTHER);
  await assertFails(staff.doc(`shops/${SHOP}/members/${OWNER}`).delete());
  const batch = staff.batch();
  batch.delete(staff.doc(`shops/${SHOP}/joinRequests/${BROTHER}`));
  batch.delete(staff.doc(`shops/${SHOP}/members/${BROTHER}`));
  await assertSucceeds(batch.commit());
  await assertFails(staff.doc(`shops/${SHOP}/customers/c1`).get());
});
