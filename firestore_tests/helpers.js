// Shared setup for the rules tests. Everything runs against the LOCAL
// Firebase emulator (project "demo-udhaar-khata"), never the real one.
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from '@firebase/rules-unit-testing';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';

export { assertFails, assertSucceeds };

const here = dirname(fileURLToPath(import.meta.url));

export const OWNER = 'owner_hashim';
export const BROTHER = 'brother_ali';
export const STRANGER = 'stranger_x';
export const SHOP = 'shop1';
export const CODE = 'ABC234';

export const now = () => firebase.firestore.FieldValue.serverTimestamp();

export async function makeEnv() {
  return initializeTestEnvironment({
    projectId: 'demo-udhaar-khata',
    firestore: {
      rules: readFileSync(join(here, '..', 'firestore.rules'), 'utf8'),
      host: '127.0.0.1',
      port: 8080,
    },
  });
}

/** The Firestore of one signed-in person. */
export const dbOf = (env, uid) =>
  env.authenticatedContext(uid, { email: `${uid}@example.com` }).firestore();

/** What the app does in "Create shop" (one batch). */
export function createShopBatch(db, { shop = SHOP, code = CODE, owner = OWNER } = {}) {
  const batch = db.batch();
  batch.set(db.doc(`shops/${shop}`), {
    name: 'Test Mart',
    ownerName: 'Test Owner',
    phone: '+923001234567',
    city: 'Lahore',
    logo: '',
    ownerUid: owner,
    joinCode: code,
    createdAt: now(),
  });
  batch.set(db.doc(`shops/${shop}/members/${owner}`), {
    name: 'Hashim',
    email: `${owner}@example.com`,
    role: 'owner',
    joinedAt: now(),
    addedBy: owner,
  });
  batch.set(db.doc(`joinCodes/${code}`), { shopId: shop });
  batch.set(db.doc(`users/${owner}/shops/${shop}`), { at: now() });
  return batch.commit();
}

/** Brother asks to join with the code (what "Join with a code" sends). */
export function askToJoin(db, uid = BROTHER, code = CODE, shop = SHOP) {
  return db.doc(`shops/${shop}/joinRequests/${uid}`).set({
    name: 'Ali',
    email: `${uid}@example.com`,
    joinCode: code,
    status: 'waiting',
    at: now(),
  });
}

/** The owner's "Allow" button. */
export function approve(db, uid = BROTHER) {
  const batch = db.batch();
  batch.set(db.doc(`shops/${SHOP}/members/${uid}`), {
    name: 'Ali',
    email: `${uid}@example.com`,
    role: 'member',
    joinedAt: now(),
    addedBy: OWNER,
  });
  batch.update(db.doc(`shops/${SHOP}/joinRequests/${uid}`), { status: 'approved' });
  return batch.commit();
}

/** A shop with the owner and the brother in it. */
export async function shopWithBrother(env) {
  await createShopBatch(dbOf(env, OWNER));
  await askToJoin(dbOf(env, BROTHER));
  await approve(dbOf(env, OWNER));
}

/** A customer document, shaped like the app's CloudWrite. */
export function customerDoc(by, extra = {}) {
  return {
    name: 'Bilal',
    phone: '03001234567',
    created_at: '2026-12-22T10:00:00.000',
    created_by: by,
    updated_by: by,
    updated_at: '2026-12-22T10:00:00.000',
    deleted: false,
    server_at: now(),
    ...extra,
  };
}

/** An entry version document, shaped like the app's CloudWrite. */
export function versionDoc(by, { entry = 'e1', customer = 'c1', amount = 50000, type = 'credit', at = '2026-12-22T10:05:00.000', prev = null, deleted = 0 } = {}) {
  return {
    entry_uid: entry,
    customer_uid: customer,
    author_uid: by,
    at,
    data: {
      type,
      amount_paisa: amount,
      note: null,
      created_at: at,
      due_date: null,
      is_deleted: deleted,
      edited_at: null,
      edit_reason: null,
      items: null,
      promise_uid: null,
    },
    prev_version_uid: prev,
    server_at: now(),
  };
}
