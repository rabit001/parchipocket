'use strict';

const admin = require('firebase-admin');
const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');

function ensureAdmin() {
  if (admin.apps.length === 0) admin.initializeApp();
  return admin;
}

const INVALID_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
]);

async function isCategoryEnabled(db, uid, category) {
  if (category === 'security') return true;
  const snap = await db
    .collection('users')
    .doc(uid)
    .collection('notificationPreferences')
    .doc('settings')
    .get();
  if (!snap.exists) return true;
  const data = snap.data() || {};
  return data[category] !== false;
}

async function sendUserNotification(db, messaging, uid, category, payload) {
  const enabled = await isCategoryEnabled(db, uid, category);
  if (!enabled) return { sent: 0, skipped: true };

  const tokensSnap = await db
    .collection('users')
    .doc(uid)
    .collection('fcmTokens')
    .get();
  if (tokensSnap.empty) return { sent: 0, skipped: false };

  const validDocs = tokensSnap.docs.filter((d) => Boolean(d.data().token));
  const tokens = validDocs.map((d) => d.data().token);
  if (tokens.length === 0) return { sent: 0, skipped: false };

  const FCM_MULTICAST_BATCH_SIZE = 500;
  let totalSent = 0;
  const deletions = [];

  for (let i = 0; i < validDocs.length; i += FCM_MULTICAST_BATCH_SIZE) {
    const batchDocs = validDocs.slice(i, i + FCM_MULTICAST_BATCH_SIZE);
    const batchTokens = batchDocs.map((d) => d.data().token);
    const response = await messaging.sendEachForMulticast({
      tokens: batchTokens,
      notification: {
        title: payload.title,
        body: payload.body,
      },
      data: {
        category,
        route: payload.route || '',
        eventId: payload.eventId || '',
      },
    });
    totalSent += response.successCount;
    response.responses.forEach((res, idx) => {
      if (!res.success && res.error && INVALID_TOKEN_CODES.has(res.error.code)) {
        deletions.push(batchDocs[idx].ref.delete());
      }
    });
  }

  if (deletions.length > 0) {
    await Promise.all(deletions);
  }
  return { sent: totalSent, cleaned: deletions.length };
}

exports.isCategoryEnabled = isCategoryEnabled;
exports.sendUserNotification = sendUserNotification;

exports.onBillCreated = onDocumentCreated('users/{uid}/bills/{billId}', async (event) => {
  const data = event.data?.data();
  if (!data) return;
  const adm = ensureAdmin();
  await sendUserNotification(adm.firestore(), adm.messaging(), event.params.uid, 'billsExpenses', {
    title: 'New Bill Recorded',
    body: data.store ? `Bill from ${data.store} saved.` : 'A new bill was saved.',
    route: 'billHistory',
    eventId: `bill_${event.params.billId}`,
  });
});

exports.onHouseholdExpenseCreated = onDocumentCreated(
  'users/{uid}/householdExpenses/{expenseId}',
  async (event) => {
    const data = event.data?.data();
    if (!data || data.isVoided === true) return;
    const adm = ensureAdmin();
    await sendUserNotification(
      adm.firestore(),
      adm.messaging(),
      event.params.uid,
      'billsExpenses',
      {
        title: 'Expense Added',
        body: data.title ? `${data.title} recorded.` : 'A new household expense was recorded.',
        route: 'customerExpenses',
        eventId: `exp_${event.params.expenseId}`,
      },
    );
  },
);

async function forEachActiveUser(db, fn) {
  let lastDoc = null;
  while (true) {
    let query = db
      .collection('users')
      .orderBy(admin.firestore.FieldPath.documentId())
      .limit(100);
    if (lastDoc) query = query.startAfter(lastDoc);
    const usersSnap = await query.get();
    if (usersSnap.empty) break;
    for (const userDoc of usersSnap.docs) {
      if (userDoc.data()?.status === 'deleting') continue;
      await fn(userDoc.id);
    }
    if (usersSnap.docs.length < 100) break;
    lastDoc = usersSnap.docs[usersSnap.docs.length - 1];
  }
}

exports.sendMonthlySummaries = onSchedule('0 9 1 * *', async () => {
  const adm = ensureAdmin();
  const db = adm.firestore();
  const messaging = adm.messaging();
  const now = new Date();
  const start = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - 1, 1));
  const end = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1));

  await forEachActiveUser(db, async (uid) => {
    const expSnap = await db
      .collection('users')
      .doc(uid)
      .collection('householdExpenses')
      .where('createdAt', '>=', start)
      .where('createdAt', '<', end)
      .get();
    if (expSnap.empty) return;
    let total = 0;
    let nonVoidedCount = 0;
    expSnap.docs.forEach((d) => {
      const data = d.data();
      if (!data.isVoided && typeof data.amount === 'number') {
        total += data.amount;
        nonVoidedCount += 1;
      }
    });
    if (total <= 0 || nonVoidedCount === 0) return;
    await sendUserNotification(db, messaging, uid, 'monthlySummaries', {
      title: 'Monthly Spending Summary',
      body: `Last month total: ₹${total.toFixed(0)} across ${nonVoidedCount} entries.`,
      route: 'insights',
      eventId: `summary_${start.getUTCFullYear()}_${start.getUTCMonth() + 1}`,
    });
  });
});

const USERS_PAGE_SIZE = 200;

async function runPaymentReminders(db, messaging, { pageSize = USERS_PAGE_SIZE } = {}) {
  let lastDoc = null;
  while (true) {
    let query = db.collection('users').orderBy('__name__').limit(pageSize);
    if (lastDoc) {
      query = query.startAfter(lastDoc);
    }
    const usersSnap = await query.get();
    if (usersSnap.empty) break;

    for (const userDoc of usersSnap.docs) {
      if (userDoc.data()?.status === 'deleting') continue;
      const uid = userDoc.id;
      const unpaidSnap = await db
        .collection('users')
        .doc(uid)
        .collection('bills')
        .where('paymentMode', '==', 'Udhaar')
        .where('isSettled', '==', false)
        .limit(20)
        .get();
      const unsettled = unpaidSnap.docs;
      if (unsettled.length === 0) continue;
      await sendUserNotification(db, messaging, uid, 'paymentReminders', {
        title: 'Payment Reminder',
        body: `You have ${unsettled.length} pending udhaar bill(s).`,
        route: 'customerHome',
        eventId: `reminder_${new Date().toISOString().slice(0, 10)}`,
      });
    }

    if (usersSnap.docs.length < pageSize) break;
    lastDoc = usersSnap.docs[usersSnap.docs.length - 1];
  }
}

exports.runPaymentReminders = runPaymentReminders;

exports.sendPaymentReminders = onSchedule('0 9 * * *', async () => {
  const adm = ensureAdmin();
  const db = adm.firestore();
  const messaging = adm.messaging();
  await runPaymentReminders(db, messaging);
});
