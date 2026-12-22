// Two brothers, both offline, both add entries, both come back online:
// the cloud must end up with every entry once, and both must see the
// same khata and the same totals. Runs on the local emulator.
import { test, before, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import {
  makeEnv, dbOf, OWNER, BROTHER, SHOP,
  shopWithBrother, customerDoc, versionDoc,
} from './helpers.js';

let env;
before(async () => { env = await makeEnv(); });
after(async () => { await env.cleanup(); });
beforeEach(async () => { await env.clearFirestore(); });

/** Reads the shop from the SERVER (not the phone's cache). */
async function khataOf(db) {
  const versions = await db.collection(`shops/${SHOP}/entryVersions`).get({ source: 'server' });
  const customers = await db.collection(`shops/${SHOP}/customers`).get({ source: 'server' });
  // The newest version of each entry decides what the khata shows
  // (the same rule as the app: latest `at`, then version id).
  const latest = new Map();
  for (const d of versions.docs) {
    const v = { id: d.id, ...d.data() };
    const old = latest.get(v.entry_uid);
    if (!old || v.at > old.at || (v.at === old.at && v.id > old.id)) latest.set(v.entry_uid, v);
  }
  let total = 0;
  for (const v of latest.values()) {
    if (v.data.is_deleted) continue;
    total += v.data.type === 'credit' ? v.data.amount_paisa : -v.data.amount_paisa;
  }
  return {
    versionIds: versions.docs.map((d) => d.id).sort(),
    entries: [...latest.keys()].sort(),
    customers: Object.fromEntries(customers.docs.map((d) => [d.id, d.data().name])),
    total,
  };
}

test('both add entries offline, reconnect, and see the same khata', async () => {
  await shopWithBrother(env);
  const me = dbOf(env, OWNER);
  const bhai = dbOf(env, BROTHER);
  const shop = (db) => db.collection(`shops/${SHOP}`.split('/')[0]).doc(SHOP);

  // Both phones lose the internet.
  await me.disableNetwork();
  await bhai.disableNetwork();

  // Each adds a customer and some entries while offline. The writes wait
  // on the phone (we don't await them: they finish once online).
  const pending = [];
  const w = (db, path, data) => pending.push(shop(db).collection(path.split('/')[0]).doc(path.split('/')[1]).set(data));
  w(me, 'customers/cA', customerDoc(OWNER, { name: 'Asif' }));
  w(me, 'entryVersions/vA1', versionDoc(OWNER, { entry: 'eA1', customer: 'cA', amount: 120000 }));
  w(me, 'entryVersions/vA2', versionDoc(OWNER, { entry: 'eA2', customer: 'cA', amount: 20000, type: 'payment' }));
  w(bhai, 'customers/cB', customerDoc(BROTHER, { name: 'Bilal' }));
  w(bhai, 'entryVersions/vB1', versionDoc(BROTHER, { entry: 'eB1', customer: 'cB', amount: 75000 }));
  w(bhai, 'entryVersions/vB2', versionDoc(BROTHER, { entry: 'eB2', customer: 'cA', amount: 5000 }));

  // Back online: everything is sent.
  await me.enableNetwork();
  await bhai.enableNetwork();
  await Promise.all(pending);

  const mine = await khataOf(me);
  const his = await khataOf(bhai);
  assert.deepEqual(mine, his, 'both phones see the same khata');
  assert.deepEqual(mine.versionIds, ['vA1', 'vA2', 'vB1', 'vB2'], 'every entry once, no duplicates');
  assert.equal(mine.total, 120000 - 20000 + 75000 + 5000);
  assert.deepEqual(mine.customers, { cA: 'Asif', cB: 'Bilal' });
});

test('sending the same entries again (interrupted upload) makes no duplicates', async () => {
  await shopWithBrother(env);
  const me = dbOf(env, OWNER);
  const send = () => Promise.all([
    me.doc(`shops/${SHOP}/customers/cA`).set(customerDoc(OWNER, { name: 'Asif' })),
    me.doc(`shops/${SHOP}/entryVersions/vA1`).set(versionDoc(OWNER, { entry: 'eA1', customer: 'cA', amount: 120000 })),
  ]);
  await send();
  await send(); // the app was closed half-way and sends all again
  await send();
  const k = await khataOf(me);
  assert.deepEqual(k.versionIds, ['vA1']);
  assert.equal(k.total, 120000);
});

test('both edit the same customer and entry offline: one result for both, history keeps both', async () => {
  await shopWithBrother(env);
  const me = dbOf(env, OWNER);
  const bhai = dbOf(env, BROTHER);
  await me.doc(`shops/${SHOP}/customers/cA`).set(customerDoc(OWNER, { name: 'Asif' }));
  await me.doc(`shops/${SHOP}/entryVersions/v1`).set(versionDoc(OWNER, { entry: 'e1', customer: 'cA', amount: 100000 }));

  await me.disableNetwork();
  await bhai.disableNetwork();
  const pending = [
    // Brother edits first (10:30), I edit later (11:00).
    bhai.doc(`shops/${SHOP}/customers/cA`).set(customerDoc(OWNER, {
      name: 'Asif Bhai', updated_by: BROTHER, updated_at: '2026-12-22T10:30:00.000',
    })),
    bhai.doc(`shops/${SHOP}/entryVersions/v2b`).set(versionDoc(BROTHER, {
      entry: 'e1', customer: 'cA', amount: 110000, prev: 'v1', at: '2026-12-22T10:30:00.000',
    })),
    me.doc(`shops/${SHOP}/customers/cA`).set(customerDoc(OWNER, {
      name: 'Asif Kiryana', updated_by: OWNER, updated_at: '2026-12-22T11:00:00.000',
    })),
    me.doc(`shops/${SHOP}/entryVersions/v2a`).set(versionDoc(OWNER, {
      entry: 'e1', customer: 'cA', amount: 90000, prev: 'v1', at: '2026-12-22T11:00:00.000',
    })),
  ];
  // The brother's phone comes online LAST, so his older edit reaches the
  // server last. The app compares `updated_at` / `at`, so the later edit
  // (mine, 11:00) still wins on both phones.
  await me.enableNetwork();
  await Promise.all(pending.slice(2));
  await bhai.enableNetwork();
  const [stale, version] = await Promise.allSettled(pending.slice(0, 2));
  assert.equal(stale.status, 'rejected', 'the older customer edit is refused');
  assert.equal(version.status, 'fulfilled', 'his entry edit is kept in the history');

  const mine = await khataOf(me);
  const his = await khataOf(bhai);
  assert.deepEqual(mine, his);
  assert.deepEqual(mine.versionIds, ['v1', 'v2a', 'v2b'], 'both edits kept in the history');
  assert.equal(mine.total, 90000, 'the later edit wins');
  assert.equal(mine.customers.cA, 'Asif Kiryana', 'the cloud keeps the later name');
});
