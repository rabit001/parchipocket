const fs = require('fs');
const path = require('path');
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');
const {
  doc,
  getDoc,
  getDocs,
  collection,
  setDoc,
  updateDoc,
  deleteDoc,
  Timestamp,
} = require('firebase/firestore');

describe('ParchiPocket Firestore Security Rules', () => {
  let testEnv;

  before(async () => {
    const rulesPath = path.resolve(__dirname, '../../firestore.rules');
    testEnv = await initializeTestEnvironment({
      projectId: 'demo-parchipocket',
      firestore: {
        rules: fs.readFileSync(rulesPath, 'utf8'),
        host: '127.0.0.1',
        port: 8088,
      },
    });
  });

  after(async () => {
    if (testEnv) {
      await testEnv.cleanup();
    }
  });

  beforeEach(async () => {
    await testEnv.clearFirestore();
  });

  it('allows public get of /app_config/android_update', async () => {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'app_config/android_update'), {
        latestVersion: '0.2.0',
        minimumSupportedVersion: '0.1.5',
        forceUpdate: false,
      });
    });

    const unauthDb = testEnv.unauthenticatedContext().firestore();
    await assertSucceeds(getDoc(doc(unauthDb, 'app_config/android_update')));
  });

  it('denies listing /app_config and reading unrelated /app_config/other', async () => {
    const unauthDb = testEnv.unauthenticatedContext().firestore();
    await assertFails(getDocs(collection(unauthDb, 'app_config')));
    await assertFails(getDoc(doc(unauthDb, 'app_config/other')));
  });

  it('denies client create, update, and delete on /app_config/android_update', async () => {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'app_config/android_update'), {
        latestVersion: '0.2.0',
      });
    });

    const authDb = testEnv.authenticatedContext('user-1').firestore();
    await assertFails(
      setDoc(doc(authDb, 'app_config/android_update'), { latestVersion: '9.9.9' }),
    );
    await assertFails(
      updateDoc(doc(authDb, 'app_config/android_update'), { forceUpdate: true }),
    );
    await assertFails(deleteDoc(doc(authDb, 'app_config/android_update')));
  });

  it('enforces user ownership on /users/{uid} and /users/{uid}/householdExpenses/{id}', async () => {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'users/alice'), {
        status: 'active',
        role: 'customer',
      });
      await setDoc(doc(context.firestore(), 'users/alice/householdExpenses/exp-1'), {
        title: 'Milk',
        amount: 60,
        category: 'Dairy',
      });
    });

    const unauthDb = testEnv.unauthenticatedContext().firestore();
    await assertFails(getDoc(doc(unauthDb, 'users/alice')));
    await assertFails(getDoc(doc(unauthDb, 'users/alice/householdExpenses/exp-1')));

    const bobDb = testEnv.authenticatedContext('bob').firestore();
    await assertFails(getDoc(doc(bobDb, 'users/alice')));
    await assertFails(getDoc(doc(bobDb, 'users/alice/householdExpenses/exp-1')));

    const aliceDb = testEnv.authenticatedContext('alice').firestore();
    await assertSucceeds(getDoc(doc(aliceDb, 'users/alice')));
    await assertSucceeds(getDoc(doc(aliceDb, 'users/alice/householdExpenses/exp-1')));
  });

  it('enforces ownerUid == request.auth.uid on receiptClaims creation', async () => {
    const now = Timestamp.now();
    const expiresAt = Timestamp.fromMillis(now.toMillis() + 60 * 60 * 1000);
    const receipt = {
      id: 'bill-1',
      store: 'Tea Stall',
      items: [{ name: 'Tea', quantity: 1, unitPrice: 20 }],
      createdAt: now,
      paymentMode: 'cash',
    };

    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'users/seller-1'), {
        status: 'active',
        role: 'shopOwner',
      });
      await setDoc(doc(context.firestore(), 'users/customer-1'), {
        status: 'active',
        role: 'customer',
      });
      await setDoc(doc(context.firestore(), 'users/seller-1/bills/bill-1'), {
        id: 'bill-1',
        store: 'Tea Stall',
        items: [{ name: 'Tea', quantity: 1, unitPrice: 20 }],
        createdAt: now,
        paymentMode: 'cash',
      });
    });

    const unauthDb = testEnv.unauthenticatedContext().firestore();
    await assertFails(
      setDoc(doc(unauthDb, 'receiptClaims/digest-unauth'), {
        ownerUid: 'seller-1',
        sourceBillId: 'bill-1',
        receipt,
        expiresAt,
        status: 'open',
      }),
    );

    const sellerDb = testEnv.authenticatedContext('seller-1').firestore();
    await assertFails(
      setDoc(doc(sellerDb, 'receiptClaims/digest-spoof'), {
        ownerUid: 'victim-uid',
        sourceBillId: 'bill-1',
        receipt,
        expiresAt,
        status: 'open',
      }),
    );

    await assertSucceeds(
      setDoc(doc(sellerDb, 'receiptClaims/digest-valid'), {
        ownerUid: 'seller-1',
        sourceBillId: 'bill-1',
        receipt,
        expiresAt,
        status: 'open',
      }),
    );

    await assertFails(deleteDoc(doc(sellerDb, 'receiptClaims/digest-valid')));

    const customerDb = testEnv.authenticatedContext('customer-1').firestore();
    await assertFails(
      updateDoc(doc(customerDb, 'receiptClaims/digest-valid'), {
        status: 'claimed',
        claimedBy: 'customer-1',
      }),
    );
  });

  it('validates notificationPreferences field types and rejects unknown fields', async () => {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'users/alice'), { role: 'customer' });
    });

    const aliceDb = testEnv.authenticatedContext('alice').firestore();
    await assertSucceeds(
      setDoc(doc(aliceDb, 'users/alice/notificationPreferences/settings'), {
        billsExpenses: true,
        paymentReminders: false,
        updatedAt: new Date(),
      }),
    );

    await assertFails(
      setDoc(doc(aliceDb, 'users/alice/notificationPreferences/settings'), {
        billsExpenses: 'not-a-bool',
      }),
    );

    await assertFails(
      setDoc(doc(aliceDb, 'users/alice/notificationPreferences/settings'), {
        unknownField: true,
      }),
    );
  });
});
