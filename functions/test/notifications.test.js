const assert = require('assert');
const { isCategoryEnabled, sendUserNotification } = require('../src/notifications');

function makeMockDb({ prefs = null, tokens = [] } = {}) {
  const deleted = [];
  const db = {
    collection: () => ({
      doc: () => ({
        collection: (sub) => {
          if (sub === 'notificationPreferences') {
            return {
              doc: () => ({
                get: async () => ({
                  exists: prefs !== null,
                  data: () => prefs,
                }),
              }),
            };
          }
          if (sub === 'fcmTokens') {
            return {
              get: async () => ({
                empty: tokens.length === 0,
                docs: tokens.map((t) => ({
                  data: () => ({ token: t }),
                  ref: { delete: async () => deleted.push(t) },
                })),
              }),
            };
          }
          throw new Error(`Unexpected subcollection: ${sub}`);
        },
      }),
    }),
  };
  return { db, deleted };
}

describe('ParchiPocket Notification Backend', () => {
  it('enforces per-category preferences and always allows security', async () => {
    const { db } = makeMockDb({ prefs: { billsExpenses: false, monthlySummaries: true } });
    assert.strictEqual(await isCategoryEnabled(db, 'u1', 'billsExpenses'), false);
    assert.strictEqual(await isCategoryEnabled(db, 'u1', 'monthlySummaries'), true);
    assert.strictEqual(await isCategoryEnabled(db, 'u1', 'security'), true);
  });

  it('skips delivery when category is disabled', async () => {
    const { db } = makeMockDb({ prefs: { billsExpenses: false }, tokens: ['tok-1'] });
    let called = false;
    const messaging = { sendEachForMulticast: async () => { called = true; } };
    const res = await sendUserNotification(db, messaging, 'u1', 'billsExpenses', {
      title: 'Test',
      body: 'Body',
    });
    assert.strictEqual(called, false);
    assert.deepStrictEqual(res, { sent: 0, skipped: true });
  });

  it('sends to multiple devices and cleans up invalid/unregistered tokens', async () => {
    const { db, deleted } = makeMockDb({
      prefs: { billsExpenses: true },
      tokens: ['valid-tok', 'stale-tok'],
    });
    const messaging = {
      sendEachForMulticast: async ({ tokens }) => {
        assert.deepStrictEqual(tokens, ['valid-tok', 'stale-tok']);
        return {
          successCount: 1,
          responses: [
            { success: true },
            { success: false, error: { code: 'messaging/registration-token-not-registered' } },
          ],
        };
      },
    };
    const res = await sendUserNotification(db, messaging, 'u1', 'billsExpenses', {
      title: 'Bill',
      body: 'Saved',
      route: 'billHistory',
      eventId: 'bill_1',
    });
    assert.deepStrictEqual(res, { sent: 1, cleaned: 1 });
    assert.deepStrictEqual(deleted, ['stale-tok']);
  });

  it('deletes the exact invalid token even when another doc has an empty token', async () => {
    const { db, deleted } = makeMockDb({
      prefs: { billsExpenses: true },
      tokens: ['', 'valid-tok', 'stale-tok'],
    });
    const messaging = {
      sendEachForMulticast: async ({ tokens }) => {
        assert.deepStrictEqual(tokens, ['valid-tok', 'stale-tok']);
        return {
          successCount: 1,
          responses: [
            { success: true },
            { success: false, error: { code: 'messaging/registration-token-not-registered' } },
          ],
        };
      },
    };
    const res = await sendUserNotification(db, messaging, 'u1', 'billsExpenses', {
      title: 'Bill',
      body: 'Saved',
    });
    assert.deepStrictEqual(res, { sent: 1, cleaned: 1 });
    assert.deepStrictEqual(deleted, ['stale-tok']);
  });
});
