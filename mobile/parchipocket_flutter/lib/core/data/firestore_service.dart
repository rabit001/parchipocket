import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import '../state/app_state.dart';
import '../monitoring/telemetry.dart';

class BillIdCollisionException implements Exception {
  const BillIdCollisionException(this.billId);

  final String billId;

  @override
  String toString() =>
      'A different bill already uses document ID $billId. Retry to create this bill with a fresh ID.';
}

class ExpenseIdCollisionException implements Exception {
  const ExpenseIdCollisionException(this.expenseId);

  final String expenseId;

  @override
  String toString() =>
      'A different expense already uses document ID $expenseId. Retry with a fresh ID.';
}

class ReceiptClaimException implements Exception {
  const ReceiptClaimException(this.message);
  final String message;
  @override
  String toString() => message;
}

class FirestorePage<T> {
  const FirestorePage({
    required this.items,
    this.lastDocument,
    required this.hasMore,
  });

  final List<T> items;
  final DocumentSnapshot<Map<String, dynamic>>? lastDocument;
  final bool hasMore;
}

typedef HouseholdExpensePage = FirestorePage<HouseholdExpense>;

class FirestoreService {
  FirestoreService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore,
      _auth = auth;

  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _auth;
  bool lastOperationWasOffline = false;
  bool isOfflineMode = false;

  final Set<String> _pendingBillWrites = <String>{};
  final Set<String> _pendingExpenseWrites = <String>{};
  final Set<String> _pendingHouseholdWrites = <String>{};

  void Function(String billId, String uid)? onBillSynced;
  void Function(String billId, String uid, dynamic error)? onBillRejected;
  void Function(String expenseId, String uid)? onExpenseSynced;
  void Function(String expenseId, String uid, dynamic error)? onExpenseRejected;
  void Function(String expenseId, String uid)? onHouseholdExpenseSynced;
  void Function(String expenseId, String uid, dynamic error)?
  onHouseholdExpenseRejected;

  @visibleForTesting
  Set<String> get rawPendingBillWrites => _pendingBillWrites;
  @visibleForTesting
  Set<String> get rawPendingExpenseWrites => _pendingExpenseWrites;
  @visibleForTesting
  Set<String> get rawPendingHouseholdWrites => _pendingHouseholdWrites;

  bool isBillPendingSync(String id) => _pendingBillWrites.contains(id);
  bool isExpensePendingSync(String id) => _pendingExpenseWrites.contains(id);
  bool isHouseholdExpensePendingSync(String id) =>
      _pendingHouseholdWrites.contains(id);
  bool get hasPendingWrites =>
      _pendingBillWrites.isNotEmpty ||
      _pendingExpenseWrites.isNotEmpty ||
      _pendingHouseholdWrites.isNotEmpty;
  Set<String> get pendingBillIds => Set.unmodifiable(_pendingBillWrites);
  Set<String> get pendingExpenseIds => Set.unmodifiable(_pendingExpenseWrites);
  Set<String> get pendingHouseholdExpenseIds =>
      Set.unmodifiable(_pendingHouseholdWrites);

  final Set<String> _listeningDocIds = <String>{};
  final List<StreamSubscription> _metadataSubscriptions = [];

  void _listenToPendingDocument(
    DocumentReference<Map<String, dynamic>> ref,
    String id,
    String writeUid,
    void Function(String id, String uid) onSynced,
    void Function(String id, String uid, dynamic error) onRejected,
  ) {
    if (_listeningDocIds.contains(id)) return;
    _listeningDocIds.add(id);
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? sub;
    sub = ref
        .snapshots(includeMetadataChanges: true)
        .listen(
          (snap) {
            if (!snap.metadata.hasPendingWrites) {
              _listeningDocIds.remove(id);
              onSynced(id, writeUid);
              sub?.cancel();
              if (sub != null) _metadataSubscriptions.remove(sub);
            }
          },
          onError: (err) {
            _listeningDocIds.remove(id);
            onRejected(id, writeUid, err);
            sub?.cancel();
            if (sub != null) _metadataSubscriptions.remove(sub);
          },
        );
    if (_listeningDocIds.contains(id)) {
      _metadataSubscriptions.add(sub);
    } else {
      sub.cancel();
    }
  }

  void clearPendingWrites() {
    _pendingBillWrites.clear();
    _pendingExpenseWrites.clear();
    _pendingHouseholdWrites.clear();
    _listeningDocIds.clear();
    for (final sub in _metadataSubscriptions) {
      sub.cancel();
    }
    _metadataSubscriptions.clear();
  }

  bool isNetworkOrOfflineError(dynamic error) =>
      _isNetworkOrOfflineError(error);

  static bool isNetworkError(dynamic error) {
    if (error == null) return false;
    if (error is FirebaseException) {
      final code = error.code.toLowerCase();
      if (code == 'unavailable' ||
          code == 'network-request-failed' ||
          code == 'deadline-exceeded') {
        return true;
      }
    }
    final message = error.toString().toLowerCase();
    return message.contains('network') ||
        message.contains('offline') ||
        message.contains('unavailable') ||
        message.contains('socketexception') ||
        message.contains('client is offline') ||
        message.contains('failed host lookup') ||
        message.contains('connection timed out') ||
        message.contains('connection closed');
  }

  bool _isNetworkOrOfflineError(dynamic error) => isNetworkError(error);

  Future<QuerySnapshot<Map<String, dynamic>>?> _getQuerySnapshotWithCacheFallback(
    Query<Map<String, dynamic>> query,
  ) async {
    if (isOfflineMode) {
      lastOperationWasOffline = true;
      try {
        return await query.get(const GetOptions(source: Source.cache));
      } catch (_) {
        return null;
      }
    }
    try {
      final snapshot = await query.get();
      lastOperationWasOffline = false;
      return snapshot;
    } catch (e) {
      if (isNetworkOrOfflineError(e)) {
        lastOperationWasOffline = true;
        try {
          return await query.get(const GetOptions(source: Source.cache));
        } catch (_) {
          return null;
        }
      }
      rethrow;
    }
  }

  FirebaseFirestore get firestore {
    if (_firestore != null) return _firestore;
    try {
      if (Firebase.apps.isNotEmpty) {
        return FirebaseFirestore.instance;
      }
    } catch (_) {}
    return FirebaseFirestore.instance;
  }

  FirebaseAuth get auth {
    if (_auth != null) return _auth;
    try {
      if (Firebase.apps.isNotEmpty) {
        return FirebaseAuth.instance;
      }
    } catch (_) {}
    return FirebaseAuth.instance;
  }

  String? get uid => auth.currentUser?.uid;

  DocumentReference<Map<String, dynamic>>? get _userDoc {
    final currentUid = uid;
    if (currentUid == null) return null;
    return firestore.collection('users').doc(currentUid);
  }

  String _docUid(DocumentReference doc) {
    final currentUid = uid;
    if (currentUid != null && currentUid.isNotEmpty) {
      return currentUid;
    }
    try {
      return doc.id;
    } catch (_) {
      return '';
    }
  }

  bool _snapHasPendingWrites(DocumentSnapshot snap) {
    try {
      return snap.metadata.hasPendingWrites;
    } catch (_) {
      return false;
    }
  }

  /// Allocates an ID using Firestore's collision-resistant document ID generator.
  /// The same ID is kept on the bill model and is used as its document path.
  String newBillId() {
    final doc = _userDoc;
    if (doc == null) throw Exception('User not authenticated.');
    return doc.collection('bills').doc().id;
  }

  /// Allocates a stable ID for an expense so retries can reuse the same path.
  String newExpenseId() {
    final doc = _userDoc;
    if (doc == null) throw Exception('User not authenticated.');
    return doc.collection('expenses').doc().id;
  }

  /// Allocates a stable ID for a personal household expense entry.
  String newHouseholdExpenseId() {
    final doc = _userDoc;
    if (doc == null) throw Exception('User not authenticated.');
    return doc.collection('householdExpenses').doc().id;
  }

  /// Generates 128 bits of entropy from the platform CSPRNG. Only the SHA-256
  /// digest is persisted; rules cannot verify entropy, so callers must use this.
  String newReceiptClaimCode() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  String _claimDigest(String rawCode) =>
      sha256.convert(rawCode.codeUnits).toString();

  Map<String, dynamic> _receiptSnapshot(DemoBill bill) => {
    'id': bill.id,
    'store': bill.store,
    'items':
        bill.items
            .map(
              (item) => {
                'name': item.name,
                'quantity': item.quantity,
                'unitPrice': item.unitPrice,
              },
            )
            .toList(),
    'createdAt': Timestamp.fromDate(bill.createdAt),
    'paymentMode': bill.paymentMode,
  };

  Future<void> createReceiptClaim(
    DemoBill bill, {
    required String rawCode,
    DateTime? expiresAt,
  }) async {
    final uid = this.uid;
    if (uid == null) {
      throw const ReceiptClaimException('Sign in before sharing a receipt.');
    }
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(rawCode)) {
      throw const ReceiptClaimException(
        'The claim code is invalid. Generate a new code and retry.',
      );
    }
    final user = _userDoc!;
    final billRef = user.collection('bills').doc(bill.id);
    final digest = _claimDigest(rawCode);
    final claimRef = firestore.collection('receiptClaims').doc(digest);
    // Leave a clock-skew margin because rules compare this client timestamp
    // against server request.time and enforce a maximum 24-hour lifetime.
    final expiry =
        expiresAt ?? DateTime.now().toUtc().add(const Duration(hours: 23));
    final receipt = _receiptSnapshot(bill);
    late final bool conflict;
    try {
      conflict = await firestore.runTransaction<bool>((transaction) async {
        final existingClaim = await transaction.get(claimRef);
        final source = await transaction.get(billRef);
        if (!source.exists || !_sameReceiptSnapshot(source.data()!, receipt)) {
          return true;
        }
        if (existingClaim.exists) {
          final existing = existingClaim.data()!;
          final existingExpiry = existing['expiresAt'];
          final sameClaim =
              existing['ownerUid'] == uid &&
              existing['sourceBillId'] == bill.id &&
              existing['status'] == 'open' &&
              existingExpiry is Timestamp &&
              existingExpiry.toDate().isAfter(DateTime.now()) &&
              _sameReceiptSnapshot(
                existing['receipt'] as Map<String, dynamic>,
                receipt,
              );
          // An ambiguous successful create is safely retried by recognizing
          // the persisted identity. Never write the document again here: its
          // original expiry is part of the bearer code's lifetime.
          return !sameClaim;
        }
        transaction.set(claimRef, {
          'ownerUid': uid,
          'sourceBillId': bill.id,
          'receipt': receipt,
          'expiresAt': Timestamp.fromDate(expiry),
          'status': 'open',
        });
        return false;
      });
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') {
        throw const ReceiptClaimException(
          'Could not issue this code. Confirm this bill belongs to the signed-in seller account, then generate a new code or retry.',
        );
      }
      rethrow;
    }
    if (conflict) {
      throw const ReceiptClaimException(
        'This code could not be issued. Refresh the bill and generate a new code.',
      );
    }
  }

  Future<ClaimedReceipt> claimReceipt(String rawCode) async {
    final uid = this.uid;
    if (uid == null) {
      throw const ReceiptClaimException('Sign in before claiming a receipt.');
    }
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(rawCode)) {
      throw const ReceiptClaimException(
        'Enter a valid 32-character receipt claim code.',
      );
    }
    final digest = _claimDigest(rawCode);
    final claimRef = firestore.collection('receiptClaims').doc(digest);
    // Read once outside the transaction to turn ordinary invalid/expired-code
    // denials into a useful UI message without throwing from a transaction callback.
    try {
      await claimRef.get();
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') {
        throw const ReceiptClaimException(
          'This code is invalid, expired, or already claimed by another account. Ask the seller for a new code.',
        );
      }
      rethrow;
    }
    String? ownerUid;
    String? sourceBillId;
    Map<String, dynamic>? receipt;
    Timestamp? claimedAt;
    late final bool conflict;
    try {
      conflict = await firestore.runTransaction<bool>((transaction) async {
        final claimSnapshot = await transaction.get(claimRef);
        if (!claimSnapshot.exists) return true;
        final claim = claimSnapshot.data()!;
        final candidateOwner = claim['ownerUid'];
        final candidateBillId = claim['sourceBillId'];
        final candidateReceipt = claim['receipt'];
        if (candidateOwner is! String ||
            candidateBillId is! String ||
            candidateReceipt is! Map) {
          return true;
        }
        final ownerCopyRef = firestore
            .collection('users')
            .doc(uid)
            .collection('claimedReceipts')
            .doc(candidateOwner)
            .collection('bills')
            .doc(candidateBillId);
        final indexRef = firestore
            .collection('users')
            .doc(uid)
            .collection('claimedReceiptsIndex')
            .doc(_receiptIndexId(candidateOwner, candidateBillId));
        final copySnapshot = await transaction.get(ownerCopyRef);
        final indexSnapshot = await transaction.get(indexRef);
        final status = claim['status'];
        final sameReceipt =
            copySnapshot.exists &&
            indexSnapshot.exists &&
            copySnapshot.data()!['recipientUid'] == uid &&
            copySnapshot.data()!['ownerUid'] == candidateOwner &&
            copySnapshot.data()!['sourceBillId'] == candidateBillId &&
            indexSnapshot.data()!['recipientUid'] == uid &&
            indexSnapshot.data()!['ownerUid'] == candidateOwner &&
            indexSnapshot.data()!['sourceBillId'] == candidateBillId &&
            _sameReceiptSnapshot(
              copySnapshot.data()!['receipt'] as Map<String, dynamic>,
              candidateReceipt.cast<String, dynamic>(),
            ) &&
            _sameReceiptSnapshot(
              indexSnapshot.data()!['receipt'] as Map<String, dynamic>,
              candidateReceipt.cast<String, dynamic>(),
            );
        if (status == 'claimed') {
          if (claim['claimedBy'] != uid || !sameReceipt) return true;
          ownerUid = candidateOwner;
          sourceBillId = candidateBillId;
          receipt = candidateReceipt.cast<String, dynamic>();
          claimedAt =
              copySnapshot.data()!['claimedAt'] is Timestamp
                  ? copySnapshot.data()!['claimedAt'] as Timestamp
                  : Timestamp.now();
          return false;
        }
        if (status != 'open' ||
            claim['expiresAt'] is! Timestamp ||
            !(claim['expiresAt'] as Timestamp).toDate().isAfter(
              DateTime.now(),
            )) {
          return true;
        }
        ownerUid = candidateOwner;
        sourceBillId = candidateBillId;
        receipt = candidateReceipt.cast<String, dynamic>();
        claimedAt = Timestamp.now();
        if (!sameReceipt) {
          final copy = {
            'recipientUid': uid,
            'ownerUid': candidateOwner,
            'sourceBillId': candidateBillId,
            'receipt': receipt,
            'claimedAt': FieldValue.serverTimestamp(),
            'claimDigest': digest,
          };
          transaction.set(ownerCopyRef, copy);
          transaction.set(indexRef, copy);
        }
        transaction.update(claimRef, {'status': 'claimed', 'claimedBy': uid});
        return false;
      });
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') {
        throw const ReceiptClaimException(
          'This code is invalid, expired, already claimed, or this account is not set up as a customer. Ask the seller for a new code.',
        );
      }
      rethrow;
    }
    if (conflict ||
        ownerUid == null ||
        sourceBillId == null ||
        receipt == null) {
      throw const ReceiptClaimException(
        'This code is invalid, expired, or has already been claimed by another account. Ask the seller for a new code.',
      );
    }
    return _claimedReceipt(
      ownerUid!,
      sourceBillId!,
      receipt!,
      claimedAt ?? Timestamp.now(),
    );
  }

  String _receiptIndexId(String ownerUid, String billId) => '$ownerUid~$billId';

  ClaimedReceipt _claimedReceipt(
    String ownerUid,
    String billId,
    Map<String, dynamic> receipt,
    Timestamp claimedAt,
  ) {
    final items =
        (receipt['items'] as List<dynamic>).map((raw) {
          final item = raw as Map<String, dynamic>;
          return BillLine(
            name: item['name'] as String,
            quantity: (item['quantity'] as num).toInt(),
            unitPrice: (item['unitPrice'] as num).toDouble(),
          );
        }).toList();
    return ClaimedReceipt(
      ownerUid: ownerUid,
      sourceBillId: billId,
      claimedAt: claimedAt.toDate(),
      bill: DemoBill(
        id: receipt['id'] as String,
        store: receipt['store'] as String,
        items: items,
        createdAt: (receipt['createdAt'] as Timestamp).toDate(),
        paymentMode: receipt['paymentMode'] as String,
        isSaved: true,
      ),
    );
  }

  bool _sameReceiptSnapshot(
    Map<String, dynamic> left,
    Map<String, dynamic> right,
  ) {
    for (final key in const ['id', 'store', 'paymentMode']) {
      if (left[key] != right[key]) return false;
    }
    final leftDate = left['createdAt'];
    final rightDate = right['createdAt'];
    if (leftDate is! Timestamp ||
        rightDate is! Timestamp ||
        leftDate != rightDate) {
      return false;
    }
    final leftItems = left['items'];
    final rightItems = right['items'];
    if (leftItems is! List ||
        rightItems is! List ||
        leftItems.length != rightItems.length) {
      return false;
    }
    for (var i = 0; i < leftItems.length; i++) {
      final a = leftItems[i] as Map;
      final b = rightItems[i] as Map;
      if (a['name'] != b['name'] ||
          a['quantity'] != b['quantity'] ||
          a['unitPrice'] != b['unitPrice']) {
        return false;
      }
    }
    return true;
  }

  Future<List<ClaimedReceipt>> loadClaimedReceipts() async {
    final user = _userDoc;
    if (user == null) return <ClaimedReceipt>[];

    QuerySnapshot<Map<String, dynamic>> index;
    try {
      index = await user.collection('claimedReceiptsIndex').get();
      lastOperationWasOffline = false;
    } catch (e) {
      if (_isNetworkOrOfflineError(e)) {
        lastOperationWasOffline = true;
        try {
          index = await user
              .collection('claimedReceiptsIndex')
              .get(const GetOptions(source: Source.cache));
        } catch (_) {
          return <ClaimedReceipt>[];
        }
      } else {
        rethrow;
      }
    }

    if (index.docs.isEmpty) return <ClaimedReceipt>[];

    final results = <ClaimedReceipt>[];
    final missingCopyEntries = <QueryDocumentSnapshot<Map<String, dynamic>>>[];

    for (final entry in index.docs) {
      final data = entry.data();
      final ownerUid = data['ownerUid'];
      final billId = data['sourceBillId'];
      final receiptMap = data['receipt'];
      final claimedAtTs = data['claimedAt'];

      if (ownerUid is! String || billId is! String) {
        continue;
      }

      // Fast path: direct deserialization from index document
      if (receiptMap is Map<String, dynamic> && claimedAtTs is Timestamp) {
        try {
          final claimed = _claimedReceipt(
            ownerUid,
            billId,
            receiptMap,
            claimedAtTs,
          );
          results.add(claimed);
        } catch (_) {
          // Skip corrupted or unparseable item without aborting the load
        }
        continue;
      }

      // Backward-compatible fallback for legacy index documents missing inline receipt
      missingCopyEntries.add(entry);
    }

    if (missingCopyEntries.isNotEmpty) {
      const effectiveBatchSize = 10;
      for (var i = 0; i < missingCopyEntries.length; i += effectiveBatchSize) {
        final chunk = missingCopyEntries.sublist(
          i,
          min(i + effectiveBatchSize, missingCopyEntries.length),
        );
        final chunkResults = await Future.wait(
          chunk.map((entry) async {
            final data = entry.data();
            final ownerUid = data['ownerUid'] as String;
            final billId = data['sourceBillId'] as String;
            final copy =
                await user
                    .collection('claimedReceipts')
                    .doc(ownerUid)
                    .collection('bills')
                    .doc(billId)
                    .get();
            if (!copy.exists) {
              throw const ReceiptClaimException(
                'A saved receipt copy is missing. Contact support before retrying this claim.',
              );
            }
            final copyData = copy.data();
            if (copyData == null) {
              throw const ReceiptClaimException(
                'A saved receipt copy is missing. Contact support before retrying this claim.',
              );
            }
            final receiptMap = copyData['receipt'];
            final claimedAtTs = copyData['claimedAt'];
            if (receiptMap is! Map<String, dynamic> ||
                claimedAtTs is! Timestamp) {
              throw const ReceiptClaimException(
                'Saved receipt copy has invalid or corrupted data.',
              );
            }
            return _claimedReceipt(ownerUid, billId, receiptMap, claimedAtTs);
          }),
        );
        for (final r in chunkResults) {
          results.add(r);
        }
      }
    }

    results.sort((a, b) => b.claimedAt.compareTo(a.claimedAt));
    return results;
  }

  // Profile serialization & persistence
  Future<void> saveUserProfile({
    required UserRole role,
    required String name,
    required String email,
    required String city,
    required String shopName,
    required String shopCategory,
    required String shopAddress,
    required String vendorName,
    required String vendorCategory,
    String? mobileNumber,
    bool updateMobileNumber = false,
    bool includeBusinessFields = true,
  }) async {
    final doc = _userDoc;
    if (doc == null) throw Exception('User not authenticated.');
    final profile = <String, Object?>{
      'role': role.name,
      'name': name,
      'email': email,
      'city': city,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (includeBusinessFields) {
      profile.addAll({
        'shopName': shopName,
        'shopCategory': shopCategory,
        'shopAddress': shopAddress,
        'vendorName': vendorName,
        'vendorCategory': vendorCategory,
      });
    }
    if (updateMobileNumber) {
      profile['mobileNumber'] =
          mobileNumber == null || mobileNumber.isEmpty
              ? FieldValue.delete()
              : mobileNumber;
    }
    await doc.set(profile, SetOptions(merge: true));
  }

  Future<Map<String, dynamic>?> loadUserProfile() async {
    final doc = _userDoc;
    if (doc == null) return null;
    final snapshot = await doc.get();
    return snapshot.data();
  }

  // Bills serialization & persistence
  Future<void> createBill(DemoBill bill) async {
    final doc = _userDoc;
    if (doc == null) throw Exception('User not authenticated.');
    final billRef = doc.collection('bills').doc(bill.id);
    final data = _serializeBill(bill);

    if (!isOfflineMode) {
      try {
        final hasConflictingBill = await firestore.runTransaction<bool>((
          transaction,
        ) async {
          final existing = await transaction.get(billRef);
          if (existing.exists) {
            if (_isSameBillIdentity(existing.data()!, data)) {
              // A prior create may have committed even if its acknowledgement was lost.
              // Treat an exact retry as success without writing over the existing record.
              return false;
            }
            // Return the outcome from the callback. Throwing here interacts poorly with
            // the Android MethodChannel transaction error protocol, which can complete
            // the Dart future twice for user-thrown callback errors.
            return true;
          }
          transaction.set(billRef, data);
          return false;
        });
        if (hasConflictingBill) throw BillIdCollisionException(bill.id);
        lastOperationWasOffline = false;
        return;
      } catch (e) {
        if (e is BillIdCollisionException) rethrow;
        if (!_isNetworkOrOfflineError(e)) rethrow;
      }
    }

    // Offline fallback: transactions fail offline because they require an active
    // network round-trip. When offline, verify local cache first for collisions or
    // identical retries, then queue via standard document set.
    try {
      final cached = await billRef.get(const GetOptions(source: Source.cache));
      if (cached.exists) {
        final existingData = cached.data();
        if (existingData != null && _isSameBillIdentity(existingData, data)) {
          // Idempotent retry: already queued or cached locally.
          lastOperationWasOffline = true;
          return;
        }
        throw BillIdCollisionException(bill.id);
      }
    } on BillIdCollisionException {
      rethrow;
    } catch (_) {
      // Document not found in local cache.
    }

    lastOperationWasOffline = true;
    _pendingBillWrites.add(bill.id);
    final writeUid = _docUid(doc);
    final writeFuture = billRef
        .set(data)
        .then((_) {
          _pendingBillWrites.remove(bill.id);
          onBillSynced?.call(bill.id, writeUid);
        })
        .catchError((error, stackTrace) async {
          await _reconcileRejectedWrite(
            ref: billRef,
            id: bill.id,
            writeUid: writeUid,
            requestedData: data,
            error: error,
            pendingWrites: _pendingBillWrites,
            isSame: _isSameBillIdentity,
            collisionError: () => BillIdCollisionException(bill.id),
            onSynced: onBillSynced,
            onRejected: onBillRejected,
          );
        });
    try {
      await billRef.get(const GetOptions(source: Source.cache));
    } catch (_) {
      // Cache read fallback if cache source is unsupported or empty.
    }
    unawaited(writeFuture);
  }

  /// Applies allowed monotonic bill changes to a record that must already exist.
  /// Using update() prevents accidental creation if a bill ID is stale or wrong.
  Future<void> saveBill(DemoBill bill) async {
    final doc = _userDoc;
    if (doc == null) throw Exception('User not authenticated.');
    await doc.collection('bills').doc(bill.id).update(_serializeBill(bill));
  }

  Map<String, dynamic> _serializeBill(DemoBill bill) {
    final map = <String, dynamic>{
      'id': bill.id,
      'store': bill.store,
      'items':
          bill.items
              .map(
                (item) => {
                  'name': item.name,
                  'quantity': item.quantity,
                  'unitPrice': item.unitPrice,
                },
              )
              .toList(),
      'createdAt': Timestamp.fromDate(bill.createdAt),
      'paymentMode': bill.paymentMode,
      'customerPhone': bill.customerPhone,
      'isUdhaar': bill.isUdhaar,
      'isSettled': bill.isSettled,
      'isSaved': bill.isSaved,
    };
    if (bill.settledAt != null) {
      map['settledAt'] = Timestamp.fromDate(bill.settledAt!);
    }
    return map;
  }

  bool _isSameBillIdentity(
    Map<String, dynamic> existing,
    Map<String, dynamic> requested,
  ) {
    if (existing['id'] != requested['id'] ||
        existing['store'] != requested['store'] ||
        existing['paymentMode'] != requested['paymentMode'] ||
        existing['customerPhone'] != requested['customerPhone'] ||
        existing['isUdhaar'] != requested['isUdhaar']) {
      return false;
    }
    final existingDate = existing['createdAt'];
    final requestedDate = requested['createdAt'];
    if (existingDate is! Timestamp ||
        requestedDate is! Timestamp ||
        existingDate.seconds != requestedDate.seconds ||
        existingDate.nanoseconds != requestedDate.nanoseconds) {
      return false;
    }
    final existingItems = existing['items'];
    final requestedItems = requested['items'];
    if (existingItems is! List ||
        requestedItems is! List ||
        existingItems.length != requestedItems.length) {
      return false;
    }
    for (var index = 0; index < existingItems.length; index++) {
      final existingItem = existingItems[index];
      final requestedItem = requestedItems[index];
      if (existingItem is! Map ||
          requestedItem is! Map ||
          existingItem['name'] != requestedItem['name'] ||
          existingItem['quantity'] != requestedItem['quantity'] ||
          existingItem['unitPrice'] != requestedItem['unitPrice']) {
        return false;
      }
    }
    return true;
  }

  Future<List<DemoBill>> loadBills() async {
    final doc = _userDoc;
    if (doc == null) return [];
    QuerySnapshot<Map<String, dynamic>> snapshot;
    if (isOfflineMode) {
      lastOperationWasOffline = true;
      try {
        snapshot = await doc
            .collection('bills')
            .orderBy('createdAt', descending: true)
            .get(const GetOptions(source: Source.cache));
      } catch (_) {
        return [];
      }
    } else {
      try {
        snapshot =
            await doc
                .collection('bills')
                .orderBy('createdAt', descending: true)
                .get();
        lastOperationWasOffline = false;
      } catch (e) {
        if (_isNetworkOrOfflineError(e)) {
          lastOperationWasOffline = true;
          try {
            snapshot = await doc
                .collection('bills')
                .orderBy('createdAt', descending: true)
                .get(const GetOptions(source: Source.cache));
          } catch (_) {
            return [];
          }
        } else {
          rethrow;
        }
      }
    }
    final writeUid = _docUid(doc);
    return snapshot.docs
        .map((docSnap) => _trackAndMapBill(docSnap, writeUid))
        .toList();
  }

  DemoBill _trackAndMapBill(
    QueryDocumentSnapshot<Map<String, dynamic>> docSnap,
    String writeUid,
  ) {
    if (_snapHasPendingWrites(docSnap)) {
      _pendingBillWrites.add(docSnap.id);
      lastOperationWasOffline = true;
      _listenToPendingDocument(
        docSnap.reference,
        docSnap.id,
        writeUid,
        (id, uid) {
          _pendingBillWrites.remove(id);
          onBillSynced?.call(id, uid);
        },
        (id, uid, err) {
          _pendingBillWrites.remove(id);
          onBillRejected?.call(id, uid, err);
        },
      );
    }
    final data = docSnap.data();
    final itemsData =
        (data['items'] as List<dynamic>? ?? [])
            .map(
              (item) => BillLine(
                name: item['name'] as String? ?? '',
                quantity: (item['quantity'] as num?)?.toInt() ?? 1,
                unitPrice: (item['unitPrice'] as num?)?.toDouble() ?? 0.0,
              ),
            )
            .toList();

    final createdAtTs = data['createdAt'];
    DateTime createdAt = DateTime.now();
    if (createdAtTs is Timestamp) {
      createdAt = createdAtTs.toDate();
    } else if (createdAtTs is String) {
      createdAt = DateTime.tryParse(createdAtTs) ?? DateTime.now();
    }

    final settledAtTs = data['settledAt'];
    DateTime? settledAt;
    if (settledAtTs is Timestamp) {
      settledAt = settledAtTs.toDate();
    } else if (settledAtTs is String) {
      settledAt = DateTime.tryParse(settledAtTs);
    }

    final isSaved =
        docSnap.metadata.hasPendingWrites
            ? false
            : (data['isSaved'] as bool? ?? true);

    return DemoBill(
      // The Firestore document path is the authoritative bill identity.
      id: docSnap.id,
      store: data['store'] as String? ?? '',
      items: itemsData,
      createdAt: createdAt,
      paymentMode: data['paymentMode'] as String? ?? 'Cash',
      customerPhone: data['customerPhone'] as String? ?? '',
      isUdhaar: data['isUdhaar'] as bool? ?? false,
      isSettled: data['isSettled'] as bool? ?? false,
      settledAt: settledAt,
      isSaved: isSaved,
    );
  }

  Future<FirestorePage<DemoBill>> loadBillsPage({
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = 50,
  }) async {
    if (limit <= 0) {
      return const FirestorePage<DemoBill>(items: <DemoBill>[], hasMore: false);
    }
    try {
      final doc = _userDoc;
      if (doc == null) {
        return const FirestorePage<DemoBill>(
          items: <DemoBill>[],
          hasMore: false,
        );
      }
      Query<Map<String, dynamic>> query = doc
          .collection('bills')
          .orderBy('createdAt', descending: true);
      if (startAfter != null) {
        query = query.startAfterDocument(startAfter);
      }
      query = query.limit(limit);
      final snapshot = await _getQuerySnapshotWithCacheFallback(query);
      if (snapshot == null) {
        return const FirestorePage<DemoBill>(
          items: <DemoBill>[],
          lastDocument: null,
          hasMore: false,
        );
      }
      final writeUid = _docUid(doc);
      final items =
          snapshot.docs
              .map((docSnap) => _trackAndMapBill(docSnap, writeUid))
              .toList();
      final lastDoc = snapshot.docs.isNotEmpty ? snapshot.docs.last : null;
      final hasMore = snapshot.docs.length == limit;
      return FirestorePage<DemoBill>(
        items: items,
        lastDocument: lastDoc,
        hasMore: hasMore,
      );
    } catch (e) {
      if ((e is FirebaseException && e.code == 'no-app') ||
          e.toString().contains('no-app')) {
        final fallbackItems = await loadBills();
        return FirestorePage<DemoBill>(items: fallbackItems, hasMore: false);
      }
      rethrow;
    }
  }

  // Expenses serialization & persistence
  Future<void> addExpense(DemoExpense expense) async {
    final doc = _userDoc;
    if (doc == null) throw Exception('User not authenticated.');
    final collection = doc.collection('expenses');
    final expenseId = expense.id.isEmpty ? collection.doc().id : expense.id;
    final expenseRef = collection.doc(expenseId);
    final data = {
      'title': expense.title,
      'category': expense.category,
      'amount': expense.amount,
      'createdAt': Timestamp.fromDate(expense.createdAt),
    };

    if (!isOfflineMode) {
      try {
        final hasConflictingExpense = await firestore.runTransaction<bool>((
          transaction,
        ) async {
          final existing = await transaction.get(expenseRef);
          if (existing.exists) {
            // A retry after a lost acknowledgement succeeds only for an exact
            // match; expense rules deny updates to existing records.
            return !_isSameExpense(existing.data()!, data);
          }
          transaction.set(expenseRef, data);
          return false;
        });

        if (hasConflictingExpense) {
          throw ExpenseIdCollisionException(expenseId);
        }
        lastOperationWasOffline = false;
        return;
      } catch (e) {
        if (e is ExpenseIdCollisionException) rethrow;
        if (!_isNetworkOrOfflineError(e)) rethrow;
      }
    }

    // Offline fallback: check local cache before queueing set.
    try {
      final cached = await expenseRef.get(
        const GetOptions(source: Source.cache),
      );
      if (cached.exists) {
        final existingData = cached.data();
        if (existingData != null && _isSameExpense(existingData, data)) {
          lastOperationWasOffline = true;
          return;
        }
        throw ExpenseIdCollisionException(expenseId);
      }
    } on ExpenseIdCollisionException {
      rethrow;
    } catch (_) {
      // Document not found in local cache.
    }

    lastOperationWasOffline = true;
    _pendingExpenseWrites.add(expenseId);
    final writeUid = _docUid(doc);
    final writeFuture = expenseRef
        .set(data)
        .then((_) {
          _pendingExpenseWrites.remove(expenseId);
          onExpenseSynced?.call(expenseId, writeUid);
        })
        .catchError((error, stackTrace) async {
          await _reconcileRejectedWrite(
            ref: expenseRef,
            id: expenseId,
            writeUid: writeUid,
            requestedData: data,
            error: error,
            pendingWrites: _pendingExpenseWrites,
            isSame: _isSameExpense,
            collisionError: () => ExpenseIdCollisionException(expenseId),
            onSynced: onExpenseSynced,
            onRejected: onExpenseRejected,
          );
        });
    try {
      await expenseRef.get(const GetOptions(source: Source.cache));
    } catch (_) {
      // Cache read fallback.
    }
    unawaited(writeFuture);
  }

  bool _isSameExpense(
    Map<String, dynamic> existing,
    Map<String, dynamic> requested,
  ) {
    if (existing['title'] != requested['title'] ||
        existing['category'] != requested['category'] ||
        existing['amount'] != requested['amount']) {
      return false;
    }
    final existingDate = existing['createdAt'];
    final requestedDate = requested['createdAt'];
    return existingDate is Timestamp &&
        requestedDate is Timestamp &&
        existingDate.seconds == requestedDate.seconds &&
        existingDate.nanoseconds == requestedDate.nanoseconds;
  }

  Future<List<DemoExpense>> loadExpenses() async {
    final doc = _userDoc;
    if (doc == null) return [];
    QuerySnapshot<Map<String, dynamic>> snapshot;
    if (isOfflineMode) {
      lastOperationWasOffline = true;
      try {
        snapshot = await doc
            .collection('expenses')
            .orderBy('createdAt', descending: true)
            .get(const GetOptions(source: Source.cache));
      } catch (_) {
        return [];
      }
    } else {
      try {
        snapshot =
            await doc
                .collection('expenses')
                .orderBy('createdAt', descending: true)
                .get();
        lastOperationWasOffline = false;
      } catch (e) {
        if (_isNetworkOrOfflineError(e)) {
          lastOperationWasOffline = true;
          try {
            snapshot = await doc
                .collection('expenses')
                .orderBy('createdAt', descending: true)
                .get(const GetOptions(source: Source.cache));
          } catch (_) {
            return [];
          }
        } else {
          rethrow;
        }
      }
    }
    final writeUid = _docUid(doc);
    return snapshot.docs
        .map((docSnap) => _trackAndMapExpense(docSnap, writeUid))
        .toList();
  }

  DemoExpense _trackAndMapExpense(
    QueryDocumentSnapshot<Map<String, dynamic>> docSnap,
    String writeUid,
  ) {
    if (_snapHasPendingWrites(docSnap)) {
      _pendingExpenseWrites.add(docSnap.id);
      lastOperationWasOffline = true;
      _listenToPendingDocument(
        docSnap.reference,
        docSnap.id,
        writeUid,
        (id, uid) {
          _pendingExpenseWrites.remove(id);
          onExpenseSynced?.call(id, uid);
        },
        (id, uid, err) {
          _pendingExpenseWrites.remove(id);
          onExpenseRejected?.call(id, uid, err);
        },
      );
    }
    final data = docSnap.data();
    final createdAtTs = data['createdAt'];
    DateTime createdAt = DateTime.now();
    if (createdAtTs is Timestamp) {
      createdAt = createdAtTs.toDate();
    } else if (createdAtTs is String) {
      createdAt = DateTime.tryParse(createdAtTs) ?? DateTime.now();
    }
    return DemoExpense(
      id: docSnap.id,
      title: data['title'] as String? ?? '',
      category: data['category'] as String? ?? '',
      amount: (data['amount'] as num?)?.toDouble() ?? 0.0,
      createdAt: createdAt,
    );
  }

  Future<FirestorePage<DemoExpense>> loadExpensesPage({
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = 50,
  }) async {
    if (limit <= 0) {
      return const FirestorePage<DemoExpense>(
        items: <DemoExpense>[],
        hasMore: false,
      );
    }
    try {
      final doc = _userDoc;
      if (doc == null) {
        return const FirestorePage<DemoExpense>(
          items: <DemoExpense>[],
          hasMore: false,
        );
      }
      Query<Map<String, dynamic>> query = doc
          .collection('expenses')
          .orderBy('createdAt', descending: true);
      if (startAfter != null) {
        query = query.startAfterDocument(startAfter);
      }
      query = query.limit(limit);
      final snapshot = await _getQuerySnapshotWithCacheFallback(query);
      if (snapshot == null) {
        return const FirestorePage<DemoExpense>(
          items: <DemoExpense>[],
          lastDocument: null,
          hasMore: false,
        );
      }
      final writeUid = _docUid(doc);
      final items =
          snapshot.docs
              .map((docSnap) => _trackAndMapExpense(docSnap, writeUid))
              .toList();
      final lastDoc = snapshot.docs.isNotEmpty ? snapshot.docs.last : null;
      final hasMore = snapshot.docs.length == limit;
      return FirestorePage<DemoExpense>(
        items: items,
        lastDocument: lastDoc,
        hasMore: hasMore,
      );
    } catch (e) {
      if ((e is FirebaseException && e.code == 'no-app') ||
          e.toString().contains('no-app')) {
        final fallbackItems = await loadExpenses();
        return FirestorePage<DemoExpense>(items: fallbackItems, hasMore: false);
      }
      rethrow;
    }
  }

  // Personal household spending is separate from seller business expenses.
  Future<void> addHouseholdExpense(HouseholdExpense expense) async {
    final doc = _userDoc;
    if (doc == null) throw Exception('User not authenticated.');
    final collection = doc.collection('householdExpenses');
    final expenseId = expense.id.isEmpty ? collection.doc().id : expense.id;
    final expenseRef = collection.doc(expenseId);
    final data = <String, dynamic>{
      'id': expenseId,
      'title': expense.title,
      'category': expense.category,
      'amount': expense.amount,
      'createdAt': Timestamp.fromDate(expense.createdAt),
      'source': expense.source,
    };
    if (expense.expenseDate != null) {
      data['expenseDate'] = Timestamp.fromDate(expense.expenseDate!);
    }

    if (!isOfflineMode) {
      try {
        final hasConflictingExpense = await firestore.runTransaction<bool>((
          transaction,
        ) async {
          final existing = await transaction.get(expenseRef);
          if (existing.exists) {
            // An ambiguous retry is safe only if this is the exact same entry.
            return !_isSameHouseholdExpense(existing.data()!, data);
          }
          transaction.set(expenseRef, data);
          return false;
        });

        if (hasConflictingExpense) {
          throw ExpenseIdCollisionException(expenseId);
        }
        lastOperationWasOffline = false;
        return;
      } catch (e) {
        if (e is ExpenseIdCollisionException) rethrow;
        if (!_isNetworkOrOfflineError(e)) rethrow;
      }
    }

    // Offline fallback: check local cache before queueing set.
    try {
      final cached = await expenseRef.get(
        const GetOptions(source: Source.cache),
      );
      if (cached.exists) {
        final existingData = cached.data();
        if (existingData != null &&
            _isSameHouseholdExpense(existingData, data)) {
          lastOperationWasOffline = true;
          return;
        }
        throw ExpenseIdCollisionException(expenseId);
      }
    } on ExpenseIdCollisionException {
      rethrow;
    } catch (_) {
      // Document not found in local cache.
    }

    lastOperationWasOffline = true;
    _pendingHouseholdWrites.add(expenseId);
    final writeUid = _docUid(doc);
    final writeFuture = expenseRef
        .set(data)
        .then((_) {
          _pendingHouseholdWrites.remove(expenseId);
          onHouseholdExpenseSynced?.call(expenseId, writeUid);
        })
        .catchError((error, stackTrace) async {
          await _reconcileRejectedWrite(
            ref: expenseRef,
            id: expenseId,
            writeUid: writeUid,
            requestedData: data,
            error: error,
            pendingWrites: _pendingHouseholdWrites,
            isSame: _isSameHouseholdExpense,
            collisionError: () => ExpenseIdCollisionException(expenseId),
            onSynced: onHouseholdExpenseSynced,
            onRejected: onHouseholdExpenseRejected,
          );
        });
    try {
      await expenseRef.get(const GetOptions(source: Source.cache));
    } catch (_) {
      // Cache read fallback.
    }
    unawaited(writeFuture);
  }

  /// Reconciles a `permission-denied` fallback write against the server in case
  /// the prior `runTransaction` committed on the server before its ACK was lost.
  Future<void> _reconcileRejectedWrite({
    required DocumentReference<Map<String, dynamic>> ref,
    required String id,
    required String writeUid,
    required Map<String, dynamic> requestedData,
    required Object error,
    required Set<String> pendingWrites,
    required bool Function(Map<String, dynamic>, Map<String, dynamic>) isSame,
    required Object Function() collisionError,
    required void Function(String id, String writeUid)? onSynced,
    required void Function(String id, String writeUid, dynamic error)?
    onRejected,
  }) async {
    Object resolvedError = error;
    if (error is FirebaseException && error.code == 'permission-denied') {
      try {
        final serverSnap = await ref.get(const GetOptions(source: Source.server));
        final serverData = serverSnap.data();
        if (serverSnap.exists && serverData != null) {
          if (isSame(serverData, requestedData)) {
            pendingWrites.remove(id);
            onSynced?.call(id, writeUid);
            return;
          }
          resolvedError = collisionError();
        }
      } catch (_) {
        // Genuine permission-denied or offline: fall through to onRejected.
      }
    }
    pendingWrites.remove(id);
    onRejected?.call(id, writeUid, resolvedError);
  }

  Future<void> updateHouseholdExpense(HouseholdExpense expense) async {
    final doc = _userDoc;
    if (doc == null) throw Exception('User not authenticated.');
    if (expense.id.trim().isEmpty) {
      throw ArgumentError('Expense ID cannot be empty.');
    }
    final title = expense.title.trim();
    if (title.isEmpty || title.length > 100) {
      throw ArgumentError('Title must be between 1 and 100 characters.');
    }
    final category = expense.category.trim();
    if (category.isEmpty || category.length > 50) {
      throw ArgumentError('Category must be between 1 and 50 characters.');
    }
    if (!expense.amount.isFinite ||
        expense.amount <= 0 ||
        expense.amount > 10000000) {
      throw ArgumentError('Amount must be a positive number up to 10,000,000.');
    }

    final expenseRef = doc.collection('householdExpenses').doc(expense.id);

    final error = await firestore.runTransaction<String?>((transaction) async {
      final snapshot = await transaction.get(expenseRef);
      if (!snapshot.exists) {
        return 'Cannot update non-existent household expense.';
      }
      final data = snapshot.data();
      if (data == null) {
        return 'Household expense data is missing.';
      }

      if (data['isVoided'] == true) {
        return 'Cannot update a voided household expense.';
      }

      final existingHistoryRaw = data['history'];
      final existingHistory = <Map<String, dynamic>>[];
      if (existingHistoryRaw is List) {
        for (final item in existingHistoryRaw) {
          if (item is Map) {
            existingHistory.add(Map<String, dynamic>.from(item));
          }
        }
      }

      if (existingHistory.length >= 10) {
        return 'Maximum correction history limit of 10 reached.';
      }

      // Snapshot prior document state
      final snapshotMap = <String, dynamic>{
        'title': data['title'],
        'category': data['category'],
        'amount': data['amount'],
      };
      if (data.containsKey('expenseDate') && data['expenseDate'] != null) {
        snapshotMap['expenseDate'] = data['expenseDate'];
      }
      if (data.containsKey('updatedAt') && data['updatedAt'] != null) {
        snapshotMap['modifiedAt'] = data['updatedAt'];
      }

      final newHistory = <Map<String, dynamic>>[
        ...existingHistory,
        snapshotMap,
      ];

      final updateData = <String, dynamic>{
        'id': expense.id,
        'title': title,
        'category': category,
        'amount': expense.amount,
        'createdAt': data['createdAt'],
        'source': data['source'],
        'updatedAt': FieldValue.serverTimestamp(),
        'history': newHistory,
      };

      // Handle expenseDate: preserve existing or allow introducing/updating
      if (expense.expenseDate != null) {
        updateData['expenseDate'] = Timestamp.fromDate(expense.expenseDate!);
      } else if (data.containsKey('expenseDate') &&
          data['expenseDate'] != null) {
        updateData['expenseDate'] = data['expenseDate'];
      }

      // Preserve isVoided: false if present on existing document
      if (data.containsKey('isVoided')) {
        updateData['isVoided'] = data['isVoided'];
      }

      transaction.set(expenseRef, updateData);
      return null;
    });

    if (error != null) {
      throw StateError(error);
    }
  }

  Future<void> voidHouseholdExpense(String expenseId, {String? reason}) async {
    final doc = _userDoc;
    if (doc == null) throw Exception('User not authenticated.');
    if (expenseId.trim().isEmpty) {
      throw ArgumentError('Expense ID cannot be empty.');
    }
    final trimmedReason = reason?.trim();
    if (trimmedReason != null && trimmedReason.length > 200) {
      throw ArgumentError('Void reason cannot exceed 200 characters.');
    }

    final expenseRef = doc.collection('householdExpenses').doc(expenseId);

    final error = await firestore.runTransaction<String?>((transaction) async {
      final snapshot = await transaction.get(expenseRef);
      if (!snapshot.exists) {
        return 'Cannot void non-existent household expense.';
      }
      final data = snapshot.data();
      if (data == null) {
        return 'Household expense data is missing.';
      }

      if (data['isVoided'] == true) {
        return 'Expense is already voided.';
      }

      final voidData = <String, dynamic>{
        'id': data['id'],
        'title': data['title'],
        'category': data['category'],
        'amount': data['amount'],
        'createdAt': data['createdAt'],
        'source': data['source'],
        'isVoided': true,
        'voidedAt': FieldValue.serverTimestamp(),
      };

      if (data.containsKey('expenseDate') && data['expenseDate'] != null) {
        voidData['expenseDate'] = data['expenseDate'];
      }
      if (data.containsKey('updatedAt') && data['updatedAt'] != null) {
        voidData['updatedAt'] = data['updatedAt'];
      }
      if (data.containsKey('history') && data['history'] != null) {
        voidData['history'] = data['history'];
      }
      if (trimmedReason != null && trimmedReason.isNotEmpty) {
        voidData['voidReason'] = trimmedReason;
      }

      transaction.set(expenseRef, voidData);
      return null;
    });

    if (error != null) {
      throw StateError(error);
    }
  }

  bool _isSameHouseholdExpense(
    Map<String, dynamic> existing,
    Map<String, dynamic> requested,
  ) {
    if (existing['id'] != requested['id'] ||
        existing['title'] != requested['title'] ||
        existing['category'] != requested['category'] ||
        existing['amount'] != requested['amount'] ||
        existing['source'] != requested['source']) {
      return false;
    }
    final existingDate = existing['createdAt'];
    final requestedDate = requested['createdAt'];
    if (existingDate is! Timestamp ||
        requestedDate is! Timestamp ||
        existingDate.seconds != requestedDate.seconds ||
        existingDate.nanoseconds != requestedDate.nanoseconds) {
      return false;
    }
    final existingExpenseDate = existing['expenseDate'];
    final requestedExpenseDate = requested['expenseDate'];
    if (existingExpenseDate != null || requestedExpenseDate != null) {
      if (existingExpenseDate is! Timestamp ||
          requestedExpenseDate is! Timestamp ||
          existingExpenseDate.seconds != requestedExpenseDate.seconds ||
          existingExpenseDate.nanoseconds != requestedExpenseDate.nanoseconds) {
        return false;
      }
    }
    return true;
  }

  Future<HouseholdExpensePage> loadHouseholdExpensesPage({
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = 50,
  }) {
    return TelemetryService.instance.measureTrace(
      traceName: 'daily_log_page_fetch',
      action: () async {
        try {
          final doc = _userDoc;
          if (doc == null) {
            final fallbackItems = await loadHouseholdExpenses();
            return HouseholdExpensePage(items: fallbackItems, hasMore: false);
          }
          Query<Map<String, dynamic>> query = doc
              .collection('householdExpenses')
              .orderBy('createdAt', descending: true);
          if (startAfter != null) {
            query = query.startAfterDocument(startAfter);
          }
          query = query.limit(limit);
          QuerySnapshot<Map<String, dynamic>> snapshot;
          if (isOfflineMode) {
            lastOperationWasOffline = true;
            try {
              snapshot = await query.get(
                const GetOptions(source: Source.cache),
              );
            } catch (_) {
              return const HouseholdExpensePage(
                items: [],
                lastDocument: null,
                hasMore: false,
              );
            }
          } else {
            try {
              snapshot = await query.get();
              lastOperationWasOffline = false;
            } catch (e) {
              if (_isNetworkOrOfflineError(e)) {
                lastOperationWasOffline = true;
                try {
                  snapshot = await query.get(
                    const GetOptions(source: Source.cache),
                  );
                } catch (_) {
                  return const HouseholdExpensePage(
                    items: [],
                    lastDocument: null,
                    hasMore: false,
                  );
                }
              } else {
                rethrow;
              }
            }
          }
          final writeUid = _docUid(doc);
          final items =
              snapshot.docs
                  .map(
                    (docSnap) =>
                        _trackAndMapHouseholdExpense(docSnap, writeUid),
                  )
                  .toList();

          final lastDoc = snapshot.docs.isNotEmpty ? snapshot.docs.last : null;
          final hasMore = snapshot.docs.length == limit;

          return HouseholdExpensePage(
            items: items,
            lastDocument: lastDoc,
            hasMore: hasMore,
          );
        } catch (e) {
          if ((e is FirebaseException && e.code == 'no-app') ||
              e.toString().contains('no-app')) {
            final fallbackItems = await loadHouseholdExpenses();
            return HouseholdExpensePage(items: fallbackItems, hasMore: false);
          }
          rethrow;
        }
      },
    );
  }

  Future<List<HouseholdExpense>> loadHouseholdExpenses() async {
    final doc = _userDoc;
    if (doc == null) return <HouseholdExpense>[];
    QuerySnapshot<Map<String, dynamic>> snapshot;
    if (isOfflineMode) {
      lastOperationWasOffline = true;
      try {
        snapshot = await doc
            .collection('householdExpenses')
            .orderBy('createdAt', descending: true)
            .get(const GetOptions(source: Source.cache));
      } catch (_) {
        return <HouseholdExpense>[];
      }
    } else {
      try {
        snapshot =
            await doc
                .collection('householdExpenses')
                .orderBy('createdAt', descending: true)
                .get();
        lastOperationWasOffline = false;
      } catch (e) {
        if (_isNetworkOrOfflineError(e)) {
          lastOperationWasOffline = true;
          try {
            snapshot = await doc
                .collection('householdExpenses')
                .orderBy('createdAt', descending: true)
                .get(const GetOptions(source: Source.cache));
          } catch (_) {
            return <HouseholdExpense>[];
          }
        } else {
          rethrow;
        }
      }
    }
    final writeUid = _docUid(doc);
    return snapshot.docs
        .map((docSnap) => _trackAndMapHouseholdExpense(docSnap, writeUid))
        .toList();
  }

  /// Fetches all documents matching [baseQuery] across pages using cursor-based
  /// pagination until the query is exhausted or [maxTotalDocuments] is reached.
  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  _fetchAllRangeDocuments(
    Query<Map<String, dynamic>> baseQuery,
    int batchSize, {
    int? maxTotalDocuments,
  }) async {
    if (maxTotalDocuments != null && maxTotalDocuments <= 0) {
      return <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    }
    final effectiveBatchSize = batchSize > 0 ? batchSize : 500;
    final docs = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    DocumentSnapshot<Map<String, dynamic>>? lastDoc;

    while (true) {
      final remaining =
          maxTotalDocuments != null
              ? (maxTotalDocuments - docs.length)
              : effectiveBatchSize;
      if (remaining <= 0) break;
      final currentBatch = min(effectiveBatchSize, remaining);

      var query = baseQuery.limit(currentBatch);
      if (lastDoc != null) {
        query = query.startAfterDocument(lastDoc);
      }
      QuerySnapshot<Map<String, dynamic>> snapshot;
      if (isOfflineMode) {
        lastOperationWasOffline = true;
        try {
          snapshot = await query.get(const GetOptions(source: Source.cache));
        } catch (_) {
          break;
        }
      } else {
        try {
          snapshot = await query.get();
          lastOperationWasOffline = false;
        } catch (e) {
          if (_isNetworkOrOfflineError(e)) {
            lastOperationWasOffline = true;
            try {
              snapshot = await query.get(
                const GetOptions(source: Source.cache),
              );
            } catch (_) {
              break;
            }
          } else {
            rethrow;
          }
        }
      }
      if (snapshot.docs.isEmpty) {
        break;
      }
      docs.addAll(snapshot.docs);
      lastDoc = snapshot.docs.last;
      if (snapshot.docs.length < currentBatch) {
        break;
      }
    }

    return docs;
  }

  HouseholdExpense _trackAndMapHouseholdExpense(
    QueryDocumentSnapshot<Map<String, dynamic>> docSnap,
    String writeUid,
  ) {
    if (_snapHasPendingWrites(docSnap)) {
      _pendingHouseholdWrites.add(docSnap.id);
      lastOperationWasOffline = true;
      _listenToPendingDocument(
        docSnap.reference,
        docSnap.id,
        writeUid,
        (id, uid) {
          _pendingHouseholdWrites.remove(id);
          onHouseholdExpenseSynced?.call(id, uid);
        },
        (id, uid, err) {
          _pendingHouseholdWrites.remove(id);
          onHouseholdExpenseRejected?.call(id, uid, err);
        },
      );
    }
    return HouseholdExpense.fromMap(docSnap.data(), id: docSnap.id);
  }

  /// Loads non-voided household expenses whose effective date falls within
  /// [startDate] (inclusive) and [endDate] (exclusive).
  ///
  /// Merges results from querying by expenseDate and by createdAt to capture
  /// both modern custom-dated entries and legacy documents without expenseDate.
  /// Cursor-based pagination is used to fetch all matching records across both
  /// queries in [batchSize] batches until exhausted or [limit] is reached,
  /// avoiding silent truncation while respecting requested caps.
  Future<List<HouseholdExpense>> loadHouseholdExpensesForDateRange(
    DateTime startDate,
    DateTime endDate, {
    int batchSize = 500,
    int? limit,
  }) => _loadHouseholdExpensesRangeInternal(
    startDate,
    endDate,
    batchSize: batchSize,
    limit: limit,
    includeCreatedAtQuery: true,
  );

  /// Loads non-voided household expenses whose explicit `expenseDate` falls
  /// within [startDate] (inclusive) and [endDate] (exclusive).
  ///
  /// Used when `createdAt` entries for the range are already covered by an
  /// initial `createdAt DESC` page, avoiding duplicate `createdAt` reads.
  Future<List<HouseholdExpense>> loadHouseholdExpensesByExpenseDateRange(
    DateTime startDate,
    DateTime endDate, {
    int batchSize = 500,
    int? limit,
  }) => _loadHouseholdExpensesRangeInternal(
    startDate,
    endDate,
    batchSize: batchSize,
    limit: limit,
    includeCreatedAtQuery: false,
  );

  Future<List<HouseholdExpense>> _loadHouseholdExpensesRangeInternal(
    DateTime startDate,
    DateTime endDate, {
    int batchSize = 500,
    int? limit,
    required bool includeCreatedAtQuery,
  }) {
    return TelemetryService.instance.measureTrace(
      traceName: 'monthly_expense_aggregation',
      action: () async {
        try {
          if (limit != null && limit <= 0) {
            return <HouseholdExpense>[];
          }

          final doc = _userDoc;
          if (doc == null) {
            final all = await loadHouseholdExpenses();
            final matches =
                all.where((e) {
                    if (e.isVoided) return false;
                    final effective = e.effectiveDate;
                    return !effective.isBefore(startDate) &&
                        effective.isBefore(endDate);
                  }).toList()
                  ..sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate));
            if (limit != null && matches.length > limit) {
              return matches.take(limit).toList();
            }
            return matches;
          }

          final effectiveBatchSize = batchSize > 0 ? batchSize : 500;
          final collection = doc.collection('householdExpenses');
          final startTimestamp = Timestamp.fromDate(startDate);
          final endTimestamp = Timestamp.fromDate(endDate);

          final expenseDateQuery = collection
              .where('expenseDate', isGreaterThanOrEqualTo: startTimestamp)
              .where('expenseDate', isLessThan: endTimestamp)
              .orderBy('expenseDate');

          final futures =
              <Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>>[
                _fetchAllRangeDocuments(
                  expenseDateQuery,
                  effectiveBatchSize,
                  maxTotalDocuments: limit,
                ),
              ];

          if (includeCreatedAtQuery) {
            final createdAtQuery = collection
                .where('createdAt', isGreaterThanOrEqualTo: startTimestamp)
                .where('createdAt', isLessThan: endTimestamp)
                .orderBy('createdAt');
            futures.add(
              _fetchAllRangeDocuments(
                createdAtQuery,
                effectiveBatchSize,
                maxTotalDocuments: limit,
              ),
            );
          }

          final results = await Future.wait(futures);
          final writeUid = _docUid(doc);
          final merged = <String, HouseholdExpense>{};

          for (final docSnap in results[0]) {
            merged[docSnap.id] = _trackAndMapHouseholdExpense(
              docSnap,
              writeUid,
            );
          }
          if (results.length > 1) {
            for (final docSnap in results[1]) {
              merged.putIfAbsent(
                docSnap.id,
                () => _trackAndMapHouseholdExpense(docSnap, writeUid),
              );
            }
          }

          final filtered =
              merged.values.where((expense) {
                if (expense.isVoided) return false;
                final effective = expense.effectiveDate;
                return !effective.isBefore(startDate) &&
                    effective.isBefore(endDate);
              }).toList();

          filtered.sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate));
          if (limit != null && filtered.length > limit) {
            return filtered.take(limit).toList();
          }
          return filtered;
        } on FirebaseException catch (error) {
          if (error.code != 'no-app') rethrow;
          final all = await loadHouseholdExpenses();
          final matches =
              all.where((e) {
                  if (e.isVoided) return false;
                  final effective = e.effectiveDate;
                  return !effective.isBefore(startDate) &&
                      effective.isBefore(endDate);
                }).toList()
                ..sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate));
          if (limit != null && matches.length > limit) {
            return matches.take(limit).toList();
          }
          return matches;
        }
      },
    );
  }

  /// Convenience wrapper to load household expenses for a calendar month.
  Future<List<HouseholdExpense>> loadHouseholdExpensesForMonth(
    int year,
    int month, {
    int batchSize = 500,
    int? limit,
  }) {
    final startDate = DateTime(year, month, 1);
    final endDate = DateTime(year, month + 1, 1);
    return loadHouseholdExpensesForDateRange(
      startDate,
      endDate,
      batchSize: batchSize,
      limit: limit,
    );
  }

  // Saved Shops serialization & persistence
  String _savedShopId(String shopName) =>
      'shop_${sha256.convert(utf8.encode(shopName.trim().toLowerCase()))}';

  String _legacySavedShopId(String shopName) =>
      shopName.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  Future<void> saveShop(String shopName) async {
    final doc = _userDoc;
    if (doc == null) throw Exception('User not authenticated.');
    final shopId = _savedShopId(shopName);
    await doc.collection('savedShops').doc(shopId).set({
      'shopName': shopName.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> removeSavedShop(String shopName) async {
    final doc = _userDoc;
    if (doc == null) return;
    final collection = doc.collection('savedShops');
    final ids = <String>{_savedShopId(shopName), _legacySavedShopId(shopName)};
    await Future.wait(ids.map((id) => collection.doc(id).delete()));
  }

  Future<Set<String>> loadSavedShops() async {
    final doc = _userDoc;
    if (doc == null) return {};
    final snapshot = await doc.collection('savedShops').get();
    return snapshot.docs
        .map((d) => d.data()['shopName'] as String? ?? '')
        .where((s) => s.isNotEmpty)
        .toSet();
  }
}
