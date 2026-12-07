'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { sendUserNotification, runPaymentReminders } = require('../src/notifications/index.js');

test('RT-03: sendUserNotification batches >500 FCM tokens and cleans invalid tokens', async () => {
  const deletedRefs = [];
  const tokenDocs = Array.from({ length: 505 }, (_, i) => ({
    id: `t-${i}`,
    data: () => ({ token: `tok-${i}` }),
    ref: { delete: async () => deletedRefs.push(`t-${i}`) },
  }));

  const db = {
    collection: (name) => {
      assert.equal(name, 'users');
      return {
        doc: () => ({
          get: async () => ({ exists: true, data: () => ({}) }),
          collection: (sub) => {
            if (sub === 'notificationPreferences') {
              return {
                doc: () => ({
                  get: async () => ({ exists: false, data: () => ({}) }),
                }),
              };
            }
            return {
              get: async () => ({ empty: false, docs: tokenDocs }),
            };
          },
        }),
      };
    },
  };

  const batchSizes = [];
  const messaging = {
    sendEachForMulticast: async ({ tokens }) => {
      batchSizes.push(tokens.length);
      const responses = tokens.map((_, idx) => {
        if (batchSizes.length === 1 && idx === 1) {
          return {
            success: false,
            error: { code: 'messaging/registration-token-not-registered' },
          };
        }
        return { success: true };
      });
      return {
        successCount: responses.filter((r) => r.success).length,
        responses,
      };
    },
  };

  const result = await sendUserNotification(db, messaging, 'u1', 'paymentReminders', {
    title: 'Hi',
    body: 'Body',
  });

  assert.deepEqual(batchSizes, [500, 5]);
  assert.equal(result.sent, 504);
  assert.equal(result.cleaned, 1);
  assert.deepEqual(deletedRefs, ['t-1']);
});

test('RT-03: runPaymentReminders paginates users and skips deleting users', async () => {
  const allUsers = [
    { id: 'u1', data: () => ({ status: 'active' }) },
    { id: 'u2', data: () => ({ status: 'deleting' }) },
    { id: 'u3', data: () => ({ status: 'active' }) },
  ];
  const notifiedUids = [];

  const db = {
    collection: (name) => {
      assert.equal(name, 'users');
      return {
        orderBy: () => {
          let cursorId = null;
          let lim = 200;
          const q = {
            limit: (n) => {
              lim = n;
              return q;
            },
            startAfter: (doc) => {
              cursorId = doc.id;
              return q;
            },
            get: async () => {
              const startIdx = cursorId ? allUsers.findIndex((u) => u.id === cursorId) + 1 : 0;
              const slice = allUsers.slice(startIdx, startIdx + lim);
              return { empty: slice.length === 0, docs: slice };
            },
          };
          return q;
        },
        doc: (uid) => ({
          get: async () => ({ exists: true, data: () => ({}) }),
          collection: (sub) => {
            if (sub === 'bills') {
              return {
                where: () => ({
                  where: () => ({
                    limit: () => ({
                      get: async () => ({ docs: [{ id: 'b1' }] }),
                    }),
                  }),
                }),
              };
            }
            if (sub === 'notificationPreferences') {
              return {
                doc: () => ({
                  get: async () => ({ exists: false, data: () => ({}) }),
                }),
              };
            }
            if (sub === 'fcmTokens') {
              notifiedUids.push(uid);
              return { get: async () => ({ empty: true, docs: [] }) };
            }
            throw new Error(`Unexpected subcollection ${sub}`);
          },
        }),
      };
    },
  };

  await runPaymentReminders(db, { sendEachForMulticast: async () => ({ successCount: 0, responses: [] }) }, { pageSize: 2 });
  assert.deepEqual(notifiedUids, ['u1', 'u3']);
});
