// Shop A and shop B belong to two different shopkeepers. Neither may read
// or change ANYTHING of the other, in any collection, in any way.
import { test, before, after } from 'node:test';
import {
  makeEnv, dbOf, assertFails, assertSucceeds,
  createShopBatch, askToJoin, customerDoc, versionDoc, now,
} from './helpers.js';

const A = { shop: 'shopA', code: 'AAA222', owner: 'keeper_a' };
const B = { shop: 'shopB', code: 'BBB333', owner: 'keeper_b' };

let env;
before(async () => {
  env = await makeEnv();
  await env.clearFirestore();
  for (const s of [A, B]) {
    const db = dbOf(env, s.owner);
    await createShopBatch(db, s);
    await db.doc(`shops/${s.shop}/customers/c1`).set(customerDoc(s.owner));
    await db.doc(`shops/${s.shop}/promises/p1`).set(promise(s.owner));
    await db.doc(`shops/${s.shop}/entryVersions/v1`).set(versionDoc(s.owner));
    await askToJoin(dbOf(env, `helper_${s.shop}`), `helper_${s.shop}`, s.code, s.shop);
  }
});
after(async () => { await env.cleanup(); });

const promise = (by) => ({
  customer_uid: 'c1', created_by: by, updated_by: by,
  created_at: '2026-12-22T10:00:00.000',
  updated_at: '2026-12-22T10:00:00.000', server_at: now(),
});
const docs = {
  customers: ['c1', customerDoc],
  promises: ['p1', promise],
  entryVersions: ['v1', (by) => versionDoc(by)],
};

for (const [me, other] of [[A, B], [B, A]]) {
  const who = `${me.shop} -> ${other.shop}`;

  test(`${who}: the owner can use their own shop`, async () => {
    const db = dbOf(env, me.owner);
    await assertSucceeds(db.doc(`shops/${me.shop}`).get());
    for (const [name, [id]] of Object.entries(docs)) {
      await assertSucceeds(db.doc(`shops/${me.shop}/${name}/${id}`).get());
      await assertSucceeds(db.collection(`shops/${me.shop}/${name}`).get());
    }
  });

  test(`${who}: cannot read anything`, async () => {
    const db = dbOf(env, me.owner);
    await assertFails(db.doc(`shops/${other.shop}`).get());
    for (const name of [...Object.keys(docs), 'members', 'joinRequests']) {
      await assertFails(db.collection(`shops/${other.shop}/${name}`).get());
    }
    for (const [name, [id]] of Object.entries(docs)) {
      await assertFails(db.doc(`shops/${other.shop}/${name}/${id}`).get());
    }
    await assertFails(db.doc(`shops/${other.shop}/members/${other.owner}`).get());
    await assertFails(db.collection(`users/${other.owner}/shops`).get());
  });

  test(`${who}: cannot list all shops, or search across shops`, async () => {
    const db = dbOf(env, me.owner);
    await assertFails(db.collection('shops').get());
    await assertFails(db.collection('shops').where('ownerUid', '==', other.owner).get());
    for (const name of [...Object.keys(docs), 'members']) {
      await assertFails(db.collectionGroup(name).get());
    }
  });

  test(`${who}: cannot add, change or delete anything`, async () => {
    const db = dbOf(env, me.owner);
    for (const [name, [id, make]] of Object.entries(docs)) {
      const col = db.collection(`shops/${other.shop}/${name}`);
      await assertFails(col.doc('new').set(make(me.owner)));
      await assertFails(col.doc('new').set(make(other.owner)));
      await assertFails(col.doc(id).set(make(me.owner)));
      await assertFails(col.doc(id).update({ updated_by: me.owner, server_at: now() }));
      await assertFails(col.doc(id).delete());
    }
    await assertFails(db.doc(`shops/${other.shop}`).update({ name: 'Mine' }));
    await assertFails(db.doc(`shops/${other.shop}`).update({ ownerUid: me.owner }));
    await assertFails(db.doc(`shops/${other.shop}`).delete());
    await assertFails(db.doc(`joinCodes/${other.code}`).delete());
  });

  test(`${who}: cannot sneak in as a member or take the shop over`, async () => {
    const db = dbOf(env, me.owner);
    for (const role of ['owner', 'member']) {
      await assertFails(db.doc(`shops/${other.shop}/members/${me.owner}`).set({
        name: 'X', email: 'x@example.com', role, joinedAt: now(), addedBy: me.owner,
      }));
    }
    // Making a "new" shop over the other one.
    await assertFails(createShopBatch(db, { ...me, shop: other.shop, code: 'NEW234' }));
    // A new join code that points at the other shop.
    await assertFails(db.doc('joinCodes/NEW234').set({ shopId: other.shop }));
    // Listing it under "my shops".
    await assertFails(db.doc(`users/${me.owner}/shops/${other.shop}`).set({ at: now() }));
    // Asking to join with the wrong code, and answering a request there.
    await assertFails(askToJoin(db, me.owner, me.code, other.shop));
    await assertFails(db.doc(`shops/${other.shop}/joinRequests/helper_${other.shop}`)
      .update({ status: 'approved' }));
  });
}
