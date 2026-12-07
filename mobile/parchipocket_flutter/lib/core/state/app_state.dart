import 'package:cloud_firestore/cloud_firestore.dart'
    show DocumentSnapshot, Timestamp;
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';
import '../../features/account_deletion/data/account_deletion_service.dart';
import '../../features/customer/data/profile_photo_store.dart';
import '../../features/auth/data/google_sign_in_service.dart';
import '../data/firestore_service.dart';
import '../monitoring/telemetry.dart';
import '../notifications/notification_service.dart';

part 'models/app_models.dart';
part 'models/household_expense.dart';

enum SignInMethod { google, phone }

enum DeletionAuthProvider { google, phone, unsupported }

class AppState extends ChangeNotifier {
  AppState({
    FirebaseAuth? auth,
    SharedPreferences? prefs,
    AccountDeletionService? accountDeletionService,
    GoogleSignInService? googleSignInService,
    ProfilePhotoStore? profilePhotoStore,
    NotificationService? notificationService,
    Duration phoneCredentialCleanupNoticeAfter = const Duration(seconds: 8),
  }) : _auth = auth,
       _prefs = prefs,
       _accountDeletionService = accountDeletionService,
       _googleSignInService = googleSignInService,
       _profilePhotoStore = profilePhotoStore,
       _notificationService = notificationService ?? NotificationService(),
       _phoneCredentialCleanupNoticeAfter = phoneCredentialCleanupNoticeAfter {
    _loadPersistedTheme();
    _restoreDemoState();
    _initAuthListener();
  }

  FirebaseAuth? _auth;
  GoogleSignInService? _googleSignInService;
  ProfilePhotoStore? _profilePhotoStore;
  ProfilePhotoStore get profilePhotoStore =>
      _profilePhotoStore ??= DeviceProfilePhotoStore();
  GoogleSignInService get googleSignInService =>
      _googleSignInService ??= DeviceGoogleSignInService();
  set googleSignInService(GoogleSignInService service) =>
      _googleSignInService = service;
  FirebaseAuth? get auth {
    if (_auth != null) return _auth;
    try {
      if (Firebase.apps.isNotEmpty) {
        _auth = FirebaseAuth.instance;
        return _auth;
      }
    } catch (_) {}
    return _auth;
  }

  set auth(FirebaseAuth? instance) => _auth = instance;

  bool get isAuthenticated => auth?.currentUser != null;

  AccountDeletionService? _accountDeletionService;
  AccountDeletionService get accountDeletionService =>
      _accountDeletionService ??= AccountDeletionService(auth: auth);
  set accountDeletionService(AccountDeletionService service) =>
      _accountDeletionService = service;

  bool isDeletingAccount = false;
  String? deletionError;
  String? deletionSuccessMessage;
  String? deletionVerificationId;
  int? deletionResendToken;

  FirestoreService? _firestoreService;
  FirestoreService get firestoreService =>
      _firestoreService ??= _setupFirestoreService(
        FirestoreService(auth: auth),
      );
  set firestoreService(FirestoreService service) =>
      _firestoreService = _setupFirestoreService(service);

  FirestoreService _setupFirestoreService(FirestoreService service) {
    service.onBillSynced = _handleBillSynced;
    service.onBillRejected = _handleBillRejected;
    service.onExpenseSynced = _handleExpenseSynced;
    service.onExpenseRejected = _handleExpenseRejected;
    service.onHouseholdExpenseSynced = _handleHouseholdExpenseSynced;
    service.onHouseholdExpenseRejected = _handleHouseholdExpenseRejected;
    service.isOfflineMode = _isOffline;
    return service;
  }

  void _handleBillSynced(String billId, String writeUid) {
    final currentUid = auth?.currentUser?.uid;
    final currentGen = _authEventGeneration;
    if (currentUid == null ||
        currentUid != writeUid ||
        !_isCurrentAuthenticatedSession(currentUid, currentGen)) {
      return;
    }
    final index = bills.indexWhere((b) => b.id == billId);
    if (index != -1) {
      bills[index].isSaved = true;
    }
    if (selectedBill?.id == billId) {
      selectedBill!.isSaved = true;
    }
    if (_retryableCloudBill?.id == billId) {
      _retryableCloudBill = null;
    }
    for (final b in bills) {
      if (b.id == billId) b.isSaved = true;
    }
    if (selectedBill?.id == billId) selectedBill!.isSaved = true;
    lastNotice = 'Bill synchronized with cloud.';
    if (!firestoreService.hasPendingWrites) {
      _isOffline = false;
    }
    notifyListeners();
  }

  void _handleBillRejected(String billId, String writeUid, dynamic error) {
    final currentUid = auth?.currentUser?.uid;
    final currentGen = _authEventGeneration;
    if (currentUid == null ||
        currentUid != writeUid ||
        !_isCurrentAuthenticatedSession(currentUid, currentGen)) {
      return;
    }
    final idx = bills.indexWhere((b) => b.id == billId);
    if (idx != -1) {
      bills[idx].isSaved = false;
      if (error is BillIdCollisionException) {
        if (_retryableCloudBill?.id == billId) _retryableCloudBill = null;
      } else {
        _retryableCloudBill ??= bills[idx];
      }
    }
    if (selectedBill?.id == billId) {
      selectedBill!.isSaved = false;
    }
    if (!firestoreService.hasPendingWrites) {
      _isOffline = false;
    }
    cloudError = 'Server rejected offline bill: $error';
    lastNotice = 'Offline bill sync failed.';
    notifyListeners();
  }

  void _handleExpenseSynced(String expenseId, String writeUid) {
    final currentUid = auth?.currentUser?.uid;
    final currentGen = _authEventGeneration;
    if (currentUid == null ||
        currentUid != writeUid ||
        !_isCurrentAuthenticatedSession(currentUid, currentGen)) {
      return;
    }
    if (_retryableCloudExpense?.id == expenseId) {
      _retryableCloudExpense = null;
    }
    lastNotice = 'Expense synchronized with cloud.';
    if (!firestoreService.hasPendingWrites) {
      _isOffline = false;
    }
    notifyListeners();
  }

  void _handleExpenseRejected(
    String expenseId,
    String writeUid,
    dynamic error,
  ) {
    final currentUid = auth?.currentUser?.uid;
    final currentGen = _authEventGeneration;
    if (currentUid == null ||
        currentUid != writeUid ||
        !_isCurrentAuthenticatedSession(currentUid, currentGen)) {
      return;
    }
    final idx = expenses.indexWhere((e) => e.id == expenseId);
    if (idx != -1) {
      if (error is ExpenseIdCollisionException) {
        if (_retryableCloudExpense?.id == expenseId) {
          _retryableCloudExpense = null;
        }
      } else {
        _retryableCloudExpense ??= expenses[idx];
      }
    }
    if (!firestoreService.hasPendingWrites) {
      _isOffline = false;
    }
    cloudError = 'Server rejected offline expense: $error';
    lastNotice = 'Offline expense sync failed.';
    notifyListeners();
  }

  void _handleHouseholdExpenseSynced(String expenseId, String writeUid) {
    final currentUid = auth?.currentUser?.uid;
    final currentGen = _authEventGeneration;
    if (currentUid == null ||
        currentUid != writeUid ||
        !_isCurrentAuthenticatedSession(currentUid, currentGen)) {
      return;
    }
    if (_retryableHouseholdExpense?.id == expenseId) {
      _retryableHouseholdExpense = null;
    }
    lastNotice = 'Household expense synchronized with cloud.';
    if (!firestoreService.hasPendingWrites) {
      _isOffline = false;
    }
    notifyListeners();
  }

  void _handleHouseholdExpenseRejected(
    String expenseId,
    String writeUid,
    dynamic error,
  ) {
    final currentUid = auth?.currentUser?.uid;
    final currentGen = _authEventGeneration;
    if (currentUid == null ||
        currentUid != writeUid ||
        !_isCurrentAuthenticatedSession(currentUid, currentGen)) {
      return;
    }
    final idx = householdExpenses.indexWhere((e) => e.id == expenseId);
    if (idx != -1) {
      if (error is ExpenseIdCollisionException) {
        if (_retryableHouseholdExpense?.id == expenseId) {
          _retryableHouseholdExpense = null;
        }
      } else {
        _retryableHouseholdExpense ??= householdExpenses[idx];
      }
    }
    if (!firestoreService.hasPendingWrites) {
      _isOffline = false;
    }
    cloudError = 'Server rejected offline household expense: $error';
    lastNotice = 'Offline household expense sync failed.';
    notifyListeners();
  }

  String verificationId = '';
  int? resendToken;
  String phoneNumber = '';
  String profileMobileNumber = '';
  String? profilePhotoPath;
  bool isProfilePhotoLoading = false;
  String? profilePhotoError;
  bool isPhoneAuthLoading = false;
  String? phoneAuthError;
  String? lastAuthErrorCode;
  DateTime? lastOtpSentAt;

  int get otpCooldownSecondsRemaining {
    if (lastOtpSentAt == null) return 0;
    final elapsed = DateTime.now().difference(lastOtpSentAt!).inSeconds;
    const cooldown = 60;
    return (cooldown - elapsed).clamp(0, cooldown);
  }

  bool isDemoMode = true;
  bool _explicitDemoSession = false;
  bool _authenticationIntentActive = false;
  SignInMethod? _authenticationAttemptMethod;
  bool isCloudLoading = false;
  bool isSigningOut = false;
  bool isGoogleSignInLoading = false;
  String? googleAuthError;
  bool hasExistingCloudProfile = false;
  CloudProfileStatus profileStatus = CloudProfileStatus.unknown;
  String? cloudError;
  String? signOutError;
  String? authenticationCleanupStatus;
  bool isAuthenticationCleanupRetrying = false;

  bool get isAuthenticationCleanupRequired => _authenticationCleanupRequired;
  bool get isAuthenticationCleanupInProgress =>
      _phoneCredentialCleanupTask != null ||
      _demoSignOutTask != null ||
      _authenticationCleanupRetryTask != null;
  bool get shouldBlockPhoneAuthentication =>
      isAuthenticationCleanupInProgress || _authenticationCleanupRequired;

  StreamSubscription<User?>? _authSubscription;
  int _authEventGeneration = 0;
  int _profileLoadGeneration = 0;
  int _sessionGeneration = 0;
  Future<bool>? _demoSignOutTask;
  Future<UserCredential>? _pendingCredentialSignIn;
  Future<bool>? _phoneCredentialCleanupTask;
  Future<bool>? _authenticationCleanupRetryTask;
  bool _authenticationCleanupRequired = false;
  String? _authenticationCleanupTargetUid;
  final Duration _phoneCredentialCleanupNoticeAfter;
  Timer? _phoneCredentialCleanupTimer;
  int _phoneCredentialCleanupGeneration = 0;
  bool _phoneCredentialCleanupUnderlyingResolved = true;
  Future<bool>? _googleSignInTask;
  bool _disposed = false;

  String page = 'splash';
  final List<String> _navigationStack = <String>[];
  bool get canPopPage => _navigationStack.isNotEmpty;
  UserRole role = UserRole.customer;
  String customerName = 'Rabit Mansuri';
  String customerEmail = '';
  String city = 'Ujjain, Madhya Pradesh';
  String shopName = 'Mansuri General Store';
  String shopCategory = 'Kirana';
  String shopAddress = 'Ujjain, Madhya Pradesh';
  String vendorName = 'Raju Tea Stall';
  String vendorCategory = 'Tea / Snacks';
  DemoBill? selectedBill;
  ClaimedReceipt? selectedClaimedReceipt;
  String supportReference = 'PP-SUP-1042';
  String lastNotice = '';
  String? selectedShopName;
  String language = 'English';
  SharedPreferences? _prefs;
  static const String _themePrefKey = 'user_theme_mode';
  static const String _pendingFcmUnregisterPrefKey =
      'pending_fcm_unregister_uid';
  bool _reconcilingPendingFcmUnregister = false;

  @visibleForTesting
  Future<void> reconcilePendingFcmUnregister(String currentUid) async {
    if (_disposed || _reconcilingPendingFcmUnregister) return;
    final pendingUid = _prefs?.getString(_pendingFcmUnregisterPrefKey);
    if (pendingUid == null || pendingUid.isEmpty) return;
    if (pendingUid == currentUid) {
      await _prefs?.remove(_pendingFcmUnregisterPrefKey);
      return;
    }
    _reconcilingPendingFcmUnregister = true;
    try {
      await _notificationService
          .unregisterTokenForUser(pendingUid)
          .timeout(const Duration(seconds: 3));
      if (!_disposed &&
          _prefs?.getString(_pendingFcmUnregisterPrefKey) == pendingUid) {
        await _prefs?.remove(_pendingFcmUnregisterPrefKey);
      }
    } catch (_) {
      // Retain pending UID for next retry if cleanup fails or times out.
    } finally {
      _reconcilingPendingFcmUnregister = false;
    }
  }

  void _loadPersistedTheme() {
    final prefs = _prefs;
    if (prefs != null) {
      _applyThemeString(prefs.getString(_themePrefKey));
      _localeCode = prefs.getString(_localePrefKey) == 'hi' ? 'hi' : 'en';
      language = _languageLabelForLocale(_localeCode);
      _hasSelectedLanguage = prefs.getBool(_localeSelectedPrefKey) ?? false;
      if (prefs.containsKey(_telemetryConsentKey)) {
        telemetryConsent = prefs.getBool(_telemetryConsentKey) ?? false;
        consentUpdatedAt = prefs.getString(_consentTimestampKey);
        TelemetryService.instance.setTelemetryEnabled(telemetryConsent);
      }
    } else {
      SharedPreferences.getInstance()
          .then((p) {
            _prefs = p;
            final saved = p.getString(_themePrefKey);
            final savedLocale = p.getString(_localePrefKey);
            final savedSelected = p.getBool(_localeSelectedPrefKey);
            if (saved != null) {
              _applyThemeString(saved);
            }
            if (savedLocale != null) {
              _localeCode = savedLocale == 'hi' ? 'hi' : 'en';
              language = _languageLabelForLocale(_localeCode);
            }
            if (savedSelected != null) {
              _hasSelectedLanguage = savedSelected;
            }
            if (p.containsKey(_telemetryConsentKey)) {
              telemetryConsent = p.getBool(_telemetryConsentKey) ?? false;
              consentUpdatedAt = p.getString(_consentTimestampKey);
              TelemetryService.instance.setTelemetryEnabled(telemetryConsent);
            }
            if (saved != null ||
                savedLocale != null ||
                savedSelected != null ||
                p.containsKey(_telemetryConsentKey)) {
              notifyListeners();
            }
          })
          .catchError((_) {});
    }
  }

  void _applyThemeString(String? value) {
    if (value == 'light') {
      _themeMode = ThemeMode.light;
    } else if (value == 'dark') {
      _themeMode = ThemeMode.dark;
    } else {
      _themeMode = ThemeMode.system;
    }
  }

  bool _isOffline = false;
  bool get isOffline => _isOffline;
  void setOffline(bool offline) {
    if (_isOffline == offline) return;
    _isOffline = offline;
    _firestoreService?.isOfflineMode = offline;
    notifyListeners();
  }

  bool _isNetworkError(dynamic error) => FirestoreService.isNetworkError(error);

  bool _isRetryingConnection = false;

  Future<void> retryConnection() async {
    final user = auth?.currentUser;
    if (_isRetryingConnection || isDemoMode || user == null) {
      if (isDemoMode || user == null) {
        _isOffline = false;
        notifyListeners();
      }
      return;
    }
    final uid = user.uid;
    final authGeneration = _authEventGeneration;
    _isRetryingConnection = true;

    try {
      clearCloudError();
      await refreshHouseholdExpenses();
      if (_disposed || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return;
      }

      if (_billsLoaded || firestoreService.pendingBillIds.isNotEmpty) {
        final page1 = await firestoreService.loadBillsPage(limit: 50);
        if (_disposed || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
          return;
        }
        if (!isDemoMode && isAuthenticated) {
          final mergedById = <String, DemoBill>{for (final b in bills) b.id: b};
          for (final b in page1.items) {
            mergedById[b.id] = b;
          }
          final merged =
              mergedById.values.toList()
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          bills
            ..clear()
            ..addAll(merged);
          _billsLoaded = true;
          if (!page1.hasMore) {
            _lastBillDoc = page1.lastDocument;
            hasMoreBills = false;
          } else if (_lastBillDoc == null) {
            _lastBillDoc = page1.lastDocument;
            hasMoreBills = true;
          }
        }
      }

      if (role != UserRole.customer &&
          (_expensesLoaded || firestoreService.pendingExpenseIds.isNotEmpty)) {
        final page1 = await firestoreService.loadExpensesPage(limit: 50);
        if (_disposed || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
          return;
        }
        if (!isDemoMode && isAuthenticated) {
          final mergedById = <String, DemoExpense>{
            for (final e in expenses) e.id: e,
          };
          for (final e in page1.items) {
            mergedById[e.id] = e;
          }
          final merged =
              mergedById.values.toList()
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          expenses
            ..clear()
            ..addAll(merged);
          _expensesLoaded = true;
          if (!page1.hasMore) {
            _lastExpenseDoc = page1.lastDocument;
            hasMoreExpenses = false;
          } else if (_lastExpenseDoc == null) {
            _lastExpenseDoc = page1.lastDocument;
            hasMoreExpenses = true;
          }
        }
      }

      if (!isDemoMode && isAuthenticated) {
        _isOffline =
            firestoreService.lastOperationWasOffline ||
            firestoreService.hasPendingWrites;
      }
    } catch (e) {
      if (_disposed || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return;
      }
      if (_isNetworkError(e)) {
        _isOffline = true;
      }
    } finally {
      _isRetryingConnection = false;
      if (!_disposed && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        notifyListeners();
      }
    }
  }

  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;

  static const String _localePrefKey = 'app_locale_code';
  static const String _localeSelectedPrefKey = 'app_locale_selected';
  String _localeCode = 'en';
  bool _hasSelectedLanguage = false;
  String get localeCode => _localeCode;
  bool get hasSelectedLanguage => _hasSelectedLanguage;

  static String _languageLabelForLocale(String code) =>
      code == 'hi' ? 'Hindi' : 'English';

  void setLocale(String code) {
    final normalized = code == 'hi' ? 'hi' : 'en';
    if (_localeCode == normalized && _hasSelectedLanguage) return;
    _localeCode = normalized;
    language = _languageLabelForLocale(normalized);
    _hasSelectedLanguage = true;
    final prefs = _prefs;
    if (prefs != null) {
      prefs.setString(_localePrefKey, normalized);
      prefs.setBool(_localeSelectedPrefKey, true);
    } else {
      SharedPreferences.getInstance()
          .then((p) {
            _prefs = p;
            p.setString(_localePrefKey, normalized);
            p.setBool(_localeSelectedPrefKey, true);
          })
          .catchError((_) {});
    }
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    final prefs = _prefs;
    if (prefs != null) {
      prefs.setString(_themePrefKey, mode.name);
    } else {
      SharedPreferences.getInstance()
          .then((p) {
            _prefs = p;
            p.setString(_themePrefKey, mode.name);
          })
          .catchError((_) {});
    }
    notifyListeners();
  }

  bool notificationsEnabled = true;
  bool spendingSummaryEnabled = true;
  bool productUpdatesEnabled = false;

  static const String currentPrivacyPolicyVersion = '2026-12-01';
  static const String _telemetryConsentKey = 'privacy_telemetry_consent';
  static const String _consentVersionKey = 'privacy_consent_version';
  static const String _consentTimestampKey = 'privacy_consent_timestamp';
  bool telemetryConsent = false;
  String? consentUpdatedAt;

  final NotificationService _notificationService;
  String? _registeredFcmUid;

  void setTelemetryConsent(bool value) {
    telemetryConsent = value;
    consentUpdatedAt = DateTime.now().toUtc().toIso8601String();
    TelemetryService.instance.setTelemetryEnabled(value);
    final prefs = _prefs;
    if (prefs != null) {
      prefs.setBool(_telemetryConsentKey, value);
      prefs.setString(_consentVersionKey, currentPrivacyPolicyVersion);
      prefs.setString(_consentTimestampKey, consentUpdatedAt!);
    } else {
      SharedPreferences.getInstance()
          .then((p) {
            _prefs = p;
            p.setBool(_telemetryConsentKey, value);
            p.setString(_consentVersionKey, currentPrivacyPolicyVersion);
            p.setString(_consentTimestampKey, consentUpdatedAt!);
          })
          .catchError((_) {});
    }
    notifyListeners();
  }

  final List<DemoBill> bills = <DemoBill>[];
  final List<ClaimedReceipt> claimedReceipts = <ClaimedReceipt>[];
  final List<DemoExpense> expenses = <DemoExpense>[];
  final List<HouseholdExpense> householdExpenses = <HouseholdExpense>[];
  final List<HouseholdExpense> _monthlyHouseholdExpenses = <HouseholdExpense>[];
  int? _loadedMonthlyExpensesYear;
  int? _loadedMonthlyExpensesMonth;
  bool hasMoreHouseholdExpenses = false;
  bool isLoadingMoreHouseholdExpenses = false;
  DocumentSnapshot<Map<String, dynamic>>? _lastHouseholdExpenseDoc;
  final Set<String> savedShops = <String>{};
  int _billSequence = 10500;
  int _vendorBillSequence = 2403;
  DemoBill? _retryableCloudBill;
  DemoExpense? _retryableCloudExpense;
  HouseholdExpense? _retryableHouseholdExpense;
  final Set<String> _pendingHouseholdExpenseOperations = <String>{};

  bool isHouseholdExpenseOperationPending(String expenseId) =>
      _pendingHouseholdExpenseOperations.contains(expenseId);

  void _initAuthListener() {
    final authInstance = auth;
    if (authInstance == null) return;

    _navigationStack.clear();
    page = 'authLoading';
    _authSubscription = authInstance.authStateChanges().listen(
      (user) => unawaited(_handleAuthStateChanged(user)),
      onError: (Object error) {
        if (_disposed ||
            isSigningOut ||
            _explicitDemoSession ||
            _authenticationCleanupRequired ||
            _phoneCredentialCleanupTask != null) {
          return;
        }
        isCloudLoading = false;
        profileStatus = CloudProfileStatus.failed;
        cloudError =
            'Unable to check your sign-in session. Check your connection and retry.';
        _navigationStack.clear();
        page = 'profileLoadError';
        notifyListeners();
      },
    );
  }

  Future<void> _handleAuthStateChanged(User? user) async {
    if (_disposed ||
        isSigningOut ||
        _authenticationCleanupRequired ||
        _phoneCredentialCleanupTask != null) {
      return;
    }

    final eventGeneration = ++_authEventGeneration;
    _profileLoadGeneration++;
    _navigationStack.clear();
    if (_explicitDemoSession) return;

    if (user == null) {
      if (_authenticationIntentActive) return;
      final prevFcmUid = _registeredFcmUid;
      _registeredFcmUid = null;
      if (prevFcmUid != null && prevFcmUid.isNotEmpty) {
        unawaited(
          _notificationService
              .unregisterTokenForUser(prevFcmUid)
              .catchError((_) {}),
        );
      }
      _authenticationAttemptMethod = null;
      _restoreDemoState();
      page = 'splash';
      notifyListeners();
      return;
    }
    if (auth?.currentUser?.uid != user.uid) return;

    _authenticationIntentActive = false;
    _authenticationAttemptMethod = null;
    _clearCloudAccountState();
    isDemoMode = false;
    isPhoneAuthLoading = false;
    isCloudLoading = true;
    profileStatus = CloudProfileStatus.loading;
    page = 'authLoading';
    notifyListeners();

    await loadUserDataFromCloud(
      expectedUid: user.uid,
      expectedAuthGeneration: eventGeneration,
    );
    if (!_isCurrentAuthEvent(eventGeneration, user.uid)) return;
    if (profileStatus == CloudProfileStatus.missing) {
      final providerName = user.displayName?.trim();
      if (providerName != null && providerName.isNotEmpty) {
        customerName = providerName;
      }
      customerEmail = user.email ?? customerEmail;
    }
    navigateAfterAuth();
  }

  bool _isCurrentAuthEvent(int generation, String uid) =>
      !_disposed &&
      !isSigningOut &&
      !isDemoMode &&
      !_explicitDemoSession &&
      _authEventGeneration == generation &&
      auth?.currentUser?.uid == uid;

  Future<CloudProfileStatus> loadUserDataFromCloud({
    String? expectedUid,
    int? expectedAuthGeneration,
  }) async {
    if (isDemoMode || _explicitDemoSession) {
      return CloudProfileStatus.unknown;
    }
    final user = auth?.currentUser;
    if (user == null) {
      profileStatus = CloudProfileStatus.failed;
      cloudError = 'You are signed out. Sign in again to load your account.';
      return profileStatus;
    }

    final uid = expectedUid ?? user.uid;
    final loadGeneration = ++_profileLoadGeneration;
    bool isCurrentLoad() =>
        !_disposed &&
        !isSigningOut &&
        !isDemoMode &&
        !_explicitDemoSession &&
        _profileLoadGeneration == loadGeneration &&
        auth?.currentUser?.uid == uid &&
        (expectedAuthGeneration == null ||
            _authEventGeneration == expectedAuthGeneration);

    isCloudLoading = true;
    isDemoMode = false;
    profileStatus = CloudProfileStatus.loading;
    cloudError = null;
    notifyListeners();

    CloudProfileStatus result;
    try {
      final profile = await firestoreService.loadUserProfile();
      if (!isCurrentLoad()) return CloudProfileStatus.unknown;

      if (profile != null) {
        final roleValue = profile['role'];
        if (roleValue is! String ||
            !UserRole.values.any((candidate) => candidate.name == roleValue)) {
          throw const FormatException(
            'The saved account role is missing or invalid.',
          );
        }

        final loadedName = profile['name'];
        if (loadedName is! String || loadedName.trim().isEmpty) {
          throw const FormatException(
            'The saved account profile is missing a valid name.',
          );
        }

        hasExistingCloudProfile = true;
        role = UserRole.values.firstWhere(
          (candidate) => candidate.name == roleValue,
        );
        customerName = loadedName;
        customerEmail = profile['email'] as String? ?? customerEmail;
        city = profile['city'] as String? ?? city;
        profileMobileNumber = profile['mobileNumber'] as String? ?? '';
        shopName = profile['shopName'] as String? ?? shopName;
        shopCategory = profile['shopCategory'] as String? ?? shopCategory;
        shopAddress = profile['shopAddress'] as String? ?? shopAddress;
        vendorName = profile['vendorName'] as String? ?? vendorName;
        vendorCategory = profile['vendorCategory'] as String? ?? vendorCategory;
        profileStatus = CloudProfileStatus.loaded;
        result = profileStatus;
      } else {
        hasExistingCloudProfile = false;
        profileStatus = CloudProfileStatus.missing;
        result = profileStatus;
      }
    } catch (e) {
      if (!isCurrentLoad()) return CloudProfileStatus.unknown;
      hasExistingCloudProfile = false;
      profileStatus = CloudProfileStatus.failed;
      cloudError =
          e is FormatException
              ? e.message
              : 'Could not read your account profile. Check your connection and try again. ($e)';
      isCloudLoading = false;
      notifyListeners();
      return profileStatus;
    }

    try {
      await TelemetryService.instance.measureTrace(
        traceName: 'initial_dashboard_data_load',
        action: () async {
          // Stage all reads first. If one collection fails, do not apply only a
          // subset of cloud data alongside demo or stale records.
          final now = DateTime.now();
          final householdBundle = await _loadHouseholdPageAndCurrentMonth(
            now: now,
            isStillValid: isCurrentLoad,
          );
          if (!isCurrentLoad() || householdBundle == null) return;
          final cloudSavedShops = await firestoreService.loadSavedShops();
          if (!isCurrentLoad()) return;
          final cloudClaims = await firestoreService.loadClaimedReceipts();
          if (!isCurrentLoad()) return;

          bills.clear();
          _billsLoaded = false;
          _lastBillDoc = null;
          hasMoreBills = false;
          claimedReceipts
            ..clear()
            ..addAll(cloudClaims);
          expenses.clear();
          _expensesLoaded = false;
          _lastExpenseDoc = null;
          hasMoreExpenses = false;
          householdExpenses
            ..clear()
            ..addAll(householdBundle.page.items);
          _lastHouseholdExpenseDoc = householdBundle.page.lastDocument;
          hasMoreHouseholdExpenses = householdBundle.page.hasMore;
          _monthlyHouseholdExpenses
            ..clear()
            ..addAll(householdBundle.monthlyItems);
          _loadedMonthlyExpensesYear = now.year;
          _loadedMonthlyExpensesMonth = now.month;
          _isOffline =
              firestoreService.lastOperationWasOffline ||
              firestoreService.hasPendingWrites;
          savedShops
            ..clear()
            ..addAll(cloudSavedShops);
        },
      );
      if (!isCurrentLoad()) return CloudProfileStatus.unknown;
    } catch (e) {
      if (!isCurrentLoad()) return CloudProfileStatus.unknown;
      cloudError =
          'Your profile loaded, but some saved data could not be loaded. ($e)';
    } finally {
      if (isCurrentLoad()) {
        isCloudLoading = false;
        notifyListeners();
      }
    }

    return result;
  }

  void navigateAfterAuth() {
    if (isDemoMode || _explicitDemoSession) return;
    final currentUid = auth?.currentUser?.uid;
    if (currentUid != null &&
        currentUid.isNotEmpty &&
        _registeredFcmUid != currentUid) {
      final prevUid = _registeredFcmUid;
      _registeredFcmUid = currentUid;
      if (prevUid != null && prevUid.isNotEmpty) {
        unawaited(_notificationService.unregisterTokenForUser(prevUid));
      }
      unawaited(reconcilePendingFcmUnregister(currentUid));
      unawaited(_notificationService.registerTokenForUser(currentUid));
    }
    _navigationStack.clear();
    switch (profileStatus) {
      case CloudProfileStatus.loaded:
        if (!hasExistingCloudProfile) {
          page = 'profileLoadError';
          cloudError =
              'Your saved profile could not be verified. Retry before continuing.';
          break;
        }
        // The current product scope is Home & Family daily spending. Existing
        // seller roles remain stored for backward compatibility, but all
        // authenticated profiles now enter the household experience.
        page = 'customerHome';
      case CloudProfileStatus.missing:
        page = 'customerSetup';
      case CloudProfileStatus.failed:
        page = 'profileLoadError';
      case CloudProfileStatus.loading:
      case CloudProfileStatus.unknown:
        page = 'authLoading';
    }
    notifyListeners();
  }

  Future<void> retryProfileLoad() async {
    if (isDemoMode || _explicitDemoSession) return;
    final user = auth?.currentUser;
    if (user == null) {
      profileStatus = CloudProfileStatus.failed;
      cloudError = 'You are signed out. Sign in again to load your account.';
      _navigationStack.clear();
      page = 'login';
      notifyListeners();
      return;
    }
    await _handleAuthStateChanged(user);
  }

  /// Starts an explicit, local-only demo session before any asynchronous auth
  /// sign-out or listener callback can run. Old auth/profile work is invalidated
  /// and its results cannot replace demo state.
  Future<void> enterDemoMode({String landingPage = 'customerSetup'}) async {
    _sessionGeneration++;
    _authEventGeneration++;
    _profileLoadGeneration++;
    _navigationStack.clear();
    _authenticationIntentActive = false;
    _authenticationAttemptMethod = null;
    isGoogleSignInLoading = false;
    _explicitDemoSession = true;
    isSigningOut = false;
    _restoreDemoState();
    page = landingPage;
    notifyListeners();

    if (_demoSignOutTask != null) return;
    final authInstance = auth;
    final pendingSignIn = _pendingCredentialSignIn;
    if (authInstance == null ||
        (authInstance.currentUser == null && pendingSignIn == null)) {
      return;
    }

    final pendingPhoneCleanup = _phoneCredentialCleanupTask;
    if (pendingPhoneCleanup != null) {
      final task = _finishDemoSignOutAfterPhoneCleanup(
        authInstance,
        pendingPhoneCleanup,
      );
      _demoSignOutTask = task;
      await _completeDemoSignOut(task);
      return;
    }

    final task = _finishDemoSignOut(authInstance, pendingSignIn: pendingSignIn);
    _demoSignOutTask = task;
    if (pendingSignIn != null) {
      unawaited(_completeDemoSignOut(task));
      return;
    }
    await _completeDemoSignOut(task);
  }

  Future<bool> _finishDemoSignOutAfterPhoneCleanup(
    FirebaseAuth authInstance,
    Future<bool> pendingPhoneCleanup,
  ) async {
    final phoneCleanupSucceeded = await pendingPhoneCleanup;
    if (!phoneCleanupSucceeded && _authenticationCleanupRequired) {
      return false;
    }
    if (authInstance.currentUser == null) return true;
    return _finishDemoSignOut(authInstance);
  }

  Future<void> _completeDemoSignOut(Future<bool> task) async {
    try {
      final signedOut = await task;
      _authenticationCleanupRequired = !signedOut;
      if (signedOut) _authenticationCleanupTargetUid = null;
      if (!signedOut && _authenticationCleanupTargetUid == null) {
        _authenticationCleanupTargetUid = auth?.currentUser?.uid;
      }
      authenticationCleanupStatus =
          signedOut
              ? null
              : 'The previous sign-in could not be closed. Retry cleanup before signing in again.';
      if (!signedOut && !_disposed && _explicitDemoSession) {
        signOutError =
            'Demo mode is active, but the previous Firebase session could not be signed out.';
        notifyListeners();
      } else if (signedOut && !_disposed) {
        signOutError = null;
        notifyListeners();
      }
    } finally {
      if (identical(_demoSignOutTask, task)) _demoSignOutTask = null;
    }
  }

  Future<bool> _finishDemoSignOut(
    FirebaseAuth authInstance, {
    Future<UserCredential>? pendingSignIn,
  }) async {
    pendingSignIn ??= _pendingCredentialSignIn;
    String? pendingUserUid;
    if (pendingSignIn != null) {
      try {
        pendingUserUid = (await pendingSignIn).user?.uid;
      } catch (_) {
        // Sign-out below also cleans up a credential operation that completed
        // successfully after demo mode was selected.
      }
    }
    if (authInstance.currentUser == null) {
      _authenticationCleanupTargetUid = pendingUserUid;
      _authenticationCleanupRequired = false;
      return true;
    }
    final targetUid = authInstance.currentUser?.uid ?? pendingUserUid;
    try {
      await _signOutGoogleProviderIfNeeded(authInstance.currentUser);
      await authInstance.signOut();
      final signedOut = authInstance.currentUser == null;
      _authenticationCleanupRequired = !signedOut;
      if (signedOut) {
        _authenticationCleanupTargetUid = null;
      } else {
        _authenticationCleanupTargetUid = targetUid;
      }
      return signedOut;
    } catch (_) {
      _authenticationCleanupTargetUid = targetUid;
      _authenticationCleanupRequired = true;
      return false;
    }
  }

  void _startAbandonedPhoneCredentialCleanup() {
    if (_phoneCredentialCleanupTask != null) return;
    final pending = _pendingCredentialSignIn;
    final authInstance = auth;
    if (pending == null || authInstance == null) return;

    _authenticationCleanupRequired = true;
    authenticationCleanupStatus = null;
    _phoneCredentialCleanupUnderlyingResolved = false;
    final cleanupGeneration = ++_phoneCredentialCleanupGeneration;
    final authEventGeneration = _authEventGeneration;
    final task = _cleanupAbandonedPhoneCredential(authInstance, pending);
    _phoneCredentialCleanupTask = task;
    _phoneCredentialCleanupTimer = Timer(_phoneCredentialCleanupNoticeAfter, () {
      if (_disposed ||
          cleanupGeneration != _phoneCredentialCleanupGeneration ||
          authEventGeneration != _authEventGeneration ||
          !identical(_phoneCredentialCleanupTask, task) ||
          _phoneCredentialCleanupUnderlyingResolved ||
          !_authenticationCleanupRequired) {
        return;
      }
      authenticationCleanupStatus =
          'Your previous sign-in is still finishing. New sign-ins will be available when it completes.';
      notifyListeners();
    });
    unawaited(
      _completeAbandonedPhoneCredentialCleanup(task, cleanupGeneration),
    );
  }

  Future<bool> _cleanupAbandonedPhoneCredential(
    FirebaseAuth authInstance,
    Future<UserCredential> pending,
  ) async {
    try {
      UserCredential? result;
      try {
        result = await pending;
      } catch (_) {
        // A failed credential exchange cannot create this attempt's session.
      }

      final currentUser = authInstance.currentUser;
      final resultUid = result?.user?.uid;
      if (currentUser == null) {
        _authenticationCleanupRequired = false;
        _authenticationCleanupTargetUid = null;
        return true;
      }
      if (resultUid == null || currentUser.uid != resultUid) {
        // The current account cannot be proven to belong to the abandoned
        // credential exchange. Preserve it and block this competing attempt.
        _authenticationCleanupRequired = false;
        _authenticationCleanupTargetUid = null;
        return false;
      }

      _authenticationCleanupTargetUid = currentUser.uid;
      await _signOutGoogleProviderIfNeeded(currentUser);
      await authInstance.signOut();
      if (authInstance.currentUser != null) {
        throw StateError('Firebase session remained active after sign-out.');
      }
      _authenticationCleanupRequired = false;
      _authenticationCleanupTargetUid = null;
      return true;
    } catch (_) {
      _authenticationCleanupRequired = true;
      return false;
    } finally {
      _phoneCredentialCleanupUnderlyingResolved = true;
    }
  }

  Future<void> _completeAbandonedPhoneCredentialCleanup(
    Future<bool> task,
    int cleanupGeneration,
  ) async {
    bool signedOut;
    try {
      signedOut = await task;
    } catch (_) {
      _authenticationCleanupRequired = true;
      signedOut = false;
    }
    if (cleanupGeneration != _phoneCredentialCleanupGeneration ||
        !identical(_phoneCredentialCleanupTask, task)) {
      return;
    }
    _phoneCredentialCleanupTimer?.cancel();
    _phoneCredentialCleanupTimer = null;
    _phoneCredentialCleanupTask = null;
    if (_disposed) return;
    if (!signedOut && _authenticationCleanupRequired) {
      signOutError =
          'Could not close the previous sign-in. Retry before signing in again.';
      authenticationCleanupStatus =
          'The previous sign-in could not be closed. Retry cleanup before signing in again.';
      notifyListeners();
      return;
    }

    authenticationCleanupStatus = null;
    signOutError = null;
    notifyListeners();
    final currentUser = auth?.currentUser;
    if (!_explicitDemoSession && currentUser != null) {
      // A different current user was preserved; let the normal listener load
      // that user's profile after the abandoned attempt has been cleaned up.
      unawaited(_handleAuthStateChanged(currentUser));
    }
  }

  Future<bool> _retryRequiredAuthenticationCleanup() async {
    final authInstance = auth;
    if (authInstance == null) return false;
    final currentUser = authInstance.currentUser;
    final targetUid = _authenticationCleanupTargetUid;
    if (currentUser != null &&
        targetUid != null &&
        currentUser.uid != targetUid) {
      // A newer session replaced the one whose cleanup failed. Preserve it.
      _authenticationCleanupRequired = false;
      _authenticationCleanupTargetUid = null;
      authenticationCleanupStatus = null;
      unawaited(_handleAuthStateChanged(currentUser));
      return false;
    }

    try {
      await _signOutGoogleProviderIfNeeded(currentUser);
      // Retry Firebase signOut even when currentUser is null: the previous
      // sign-out future failed, so its completion was never confirmed.
      await authInstance.signOut();
      if (authInstance.currentUser != null) return false;
      _authenticationCleanupRequired = false;
      _authenticationCleanupTargetUid = null;
      return true;
    } catch (_) {
      _authenticationCleanupRequired = true;
      return false;
    }
  }

  Future<bool> retryAuthenticationCleanup() {
    final phoneCleanup = _phoneCredentialCleanupTask;
    if (phoneCleanup != null) return phoneCleanup;
    final demoCleanup = _demoSignOutTask;
    if (demoCleanup != null) return demoCleanup;
    final existingRetry = _authenticationCleanupRetryTask;
    if (existingRetry != null) return existingRetry;
    if (!_authenticationCleanupRequired) return Future<bool>.value(true);

    isAuthenticationCleanupRetrying = true;
    authenticationCleanupStatus = 'Retrying previous sign-in cleanup…';
    notifyListeners();

    late final Future<bool> retryTask;
    retryTask = _runAuthenticationCleanupRetry().whenComplete(() {
      if (identical(_authenticationCleanupRetryTask, retryTask)) {
        _authenticationCleanupRetryTask = null;
      }
      isAuthenticationCleanupRetrying = false;
      notifyListeners();
    });
    _authenticationCleanupRetryTask = retryTask;
    return retryTask;
  }

  Future<bool> _runAuthenticationCleanupRetry() async {
    var cleaned = false;
    try {
      cleaned = await _retryRequiredAuthenticationCleanup();
    } catch (_) {
      _authenticationCleanupRequired = true;
    }
    if (cleaned) {
      authenticationCleanupStatus = null;
      signOutError = null;
    } else if (_authenticationCleanupRequired) {
      authenticationCleanupStatus =
          'The previous sign-in could not be closed. Retry cleanup before signing in again.';
      signOutError = 'Could not close the previous session. Retry sign-in.';
    }
    return cleaned;
  }

  /// Leaves demo mode only for an explicit sign-in action. A stale session is
  /// signed out first; if that fails, sign-in is blocked and demo remains local.
  Future<bool> beginAuthentication({
    SignInMethod method = SignInMethod.phone,
  }) async {
    if (_disposed || isSigningOut) return false;
    if (_authenticationIntentActive) {
      if (isAuthenticationCleanupInProgress || _authenticationCleanupRequired) {
        return false;
      }
      return _authenticationAttemptMethod == method &&
          !isDemoMode &&
          !_explicitDemoSession;
    }

    final session = ++_sessionGeneration;
    _authenticationIntentActive = true;
    _authenticationAttemptMethod = method;
    final pendingDemoSignOut = _demoSignOutTask;
    if (pendingDemoSignOut != null) {
      final signedOut = await pendingDemoSignOut;
      if (session != _sessionGeneration) return false;
      if (!signedOut) {
        signOutError = 'Could not close the previous session. Retry sign-in.';
        _releaseAuthenticationAttempt(method);
        notifyListeners();
        return false;
      }
    }

    final pendingPhoneCleanup = _phoneCredentialCleanupTask;
    if (pendingPhoneCleanup != null) {
      final cleaned = await pendingPhoneCleanup;
      if (session != _sessionGeneration) return false;
      if (!cleaned) {
        signOutError = 'Could not close the previous session. Retry sign-in.';
        _releaseAuthenticationAttempt(method);
        notifyListeners();
        return false;
      }
    }

    if (_authenticationCleanupRequired) {
      final cleaned = await retryAuthenticationCleanup();
      if (session != _sessionGeneration) return false;
      if (!cleaned) {
        signOutError = 'Could not close the previous session. Retry sign-in.';
        _releaseAuthenticationAttempt(method);
        notifyListeners();
        return false;
      }
    }

    final authInstance = auth;
    if (_explicitDemoSession && authInstance?.currentUser != null) {
      final signedOut = await _finishDemoSignOut(authInstance!);
      if (session != _sessionGeneration) return false;
      if (!signedOut) {
        signOutError = 'Could not close the previous session. Retry sign-in.';
        _releaseAuthenticationAttempt(method);
        notifyListeners();
        return false;
      }
    }

    if (session != _sessionGeneration) return false;
    _explicitDemoSession = false;
    _authenticationIntentActive = true;
    _authenticationAttemptMethod = method;
    _authEventGeneration++;
    _profileLoadGeneration++;
    _clearCloudAccountState();
    isDemoMode = false;
    profileStatus = CloudProfileStatus.unknown;
    isCloudLoading = false;
    cloudError = null;
    signOutError = null;
    googleAuthError = null;
    authenticationCleanupStatus = null;
    notifyListeners();
    return true;
  }

  Future<bool> signInWithGoogle() {
    if (_disposed || _googleSignInTask != null) {
      return Future<bool>.value(false);
    }
    if (_authenticationIntentActive &&
        _authenticationAttemptMethod != SignInMethod.google) {
      return Future<bool>.value(false);
    }
    googleAuthError = null;
    isGoogleSignInLoading = true;
    notifyListeners();
    final task = _performGoogleSignIn();
    _googleSignInTask = task;
    return task.whenComplete(() {
      if (identical(_googleSignInTask, task)) _googleSignInTask = null;
    });
  }

  Future<bool> _performGoogleSignIn() async {
    int? attemptGeneration;
    Future<UserCredential>? pending;
    try {
      if (!await beginAuthentication(method: SignInMethod.google)) {
        if (!_disposed && !_explicitDemoSession) {
          googleAuthError =
              signOutError ?? 'Could not start sign-in. Please retry.';
          isGoogleSignInLoading = false;
          notifyListeners();
        }
        return false;
      }
      attemptGeneration = _sessionGeneration;
      final idToken = await googleSignInService.authenticate();
      if (!_isCurrentAuthenticationGeneration(attemptGeneration)) return false;
      if (idToken == null) {
        _finishGoogleSignInFailure(null);
        return false;
      }
      if (idToken.trim().isEmpty) {
        _finishGoogleSignInFailure(
          'Google sign-in could not complete. Please try again.',
        );
        return false;
      }

      final authInstance = auth;
      if (authInstance == null) {
        _finishGoogleSignInFailure(
          'Google sign-in is unavailable right now. Please try again.',
        );
        return false;
      }
      final credential = GoogleAuthProvider.credential(idToken: idToken);
      pending = authInstance.signInWithCredential(credential);
      _pendingCredentialSignIn = pending;
      await pending;
      if (!_isCurrentAuthenticationGeneration(attemptGeneration)) return false;
      // The auth-state listener owns profile loading and navigation.
      isGoogleSignInLoading = false;
      googleAuthError = null;
      notifyListeners();
      return true;
    } catch (_) {
      if (_disposed ||
          _explicitDemoSession ||
          (attemptGeneration != null &&
              !_isCurrentAuthenticationGeneration(attemptGeneration))) {
        return false;
      }
      _finishGoogleSignInFailure(
        'Google sign-in failed. Check your connection and try again.',
      );
      return false;
    } finally {
      if (identical(_pendingCredentialSignIn, pending)) {
        _pendingCredentialSignIn = null;
      }
      if (!_disposed &&
          !_explicitDemoSession &&
          (attemptGeneration == null ||
              _sessionGeneration == attemptGeneration)) {
        isGoogleSignInLoading = false;
        notifyListeners();
      }
    }
  }

  void _finishGoogleSignInFailure(String? message) {
    _releaseAuthenticationAttempt(SignInMethod.google);
    _explicitDemoSession = false;
    _restoreDemoState();
    _navigationStack.clear();
    page = 'login';
    googleAuthError = message;
    isGoogleSignInLoading = false;
    notifyListeners();
  }

  void _releaseAuthenticationAttempt(SignInMethod method) {
    if (_authenticationAttemptMethod != method) return;
    _authenticationAttemptMethod = null;
    _authenticationIntentActive = false;
  }

  Future<void> _signOutGoogleProviderIfNeeded(User? user) async {
    bool usesGoogle;
    try {
      usesGoogle =
          user?.providerData.any(
            (provider) => provider.providerId == GoogleAuthProvider.PROVIDER_ID,
          ) ??
          false;
    } catch (_) {
      usesGoogle = false;
    }
    if (!usesGoogle) return;
    try {
      await googleSignInService.signOut();
    } catch (_) {
      // Firebase sign-out must continue if provider cleanup fails.
    }
  }

  Future<bool> signOut() async {
    if (isSigningOut) return false;

    isSigningOut = true;
    signOutError = null;
    final eventGeneration = ++_authEventGeneration;
    _profileLoadGeneration++;
    notifyListeners();

    try {
      final fcmUid = _registeredFcmUid ?? auth?.currentUser?.uid;
      _registeredFcmUid = null;
      if (fcmUid != null && fcmUid.isNotEmpty) {
        try {
          await _notificationService
              .unregisterTokenForUser(fcmUid)
              .timeout(const Duration(seconds: 3));
          _prefs?.remove(_pendingFcmUnregisterPrefKey);
        } catch (_) {
          _prefs?.setString(_pendingFcmUnregisterPrefKey, fcmUid);
        }
      }
      final authInstance = auth;
      final pendingPhoneCleanup = _phoneCredentialCleanupTask;
      if (pendingPhoneCleanup != null && !await pendingPhoneCleanup) {
        signOutError =
            'Could not close the previous sign-in. Retry before logging out.';
        return false;
      }
      if (authInstance == null && _authenticationCleanupRequired) {
        throw StateError('Firebase sign-out is unavailable.');
      }
      if (authInstance != null &&
          (authInstance.currentUser != null ||
              _authenticationCleanupRequired)) {
        final targetUid =
            authInstance.currentUser?.uid ?? _authenticationCleanupTargetUid;
        _authenticationCleanupTargetUid = targetUid;
        _authenticationCleanupRequired = true;
        await _signOutGoogleProviderIfNeeded(authInstance.currentUser);
        await authInstance.signOut();
        if (authInstance.currentUser != null) {
          throw StateError('Firebase session remained active after sign-out.');
        }
        _authenticationCleanupRequired = false;
        _authenticationCleanupTargetUid = null;
      } else {
        _authenticationCleanupRequired = false;
        _authenticationCleanupTargetUid = null;
      }
      if (_disposed || _authEventGeneration != eventGeneration) return true;
      _authenticationIntentActive = false;
      _authenticationAttemptMethod = null;
      authenticationCleanupStatus = null;
      _restoreDemoState();
      _navigationStack.clear();
      page = 'splash';
      return true;
    } catch (e) {
      if (_disposed || _authEventGeneration != eventGeneration) return false;
      _authenticationCleanupRequired = true;
      _authenticationCleanupTargetUid ??= auth?.currentUser?.uid;
      authenticationCleanupStatus =
          'The previous sign-in could not be closed. Retry cleanup before signing in again.';
      signOutError = 'Could not sign out. Check your connection and try again.';
      return false;
    } finally {
      if (_authEventGeneration == eventGeneration) {
        isSigningOut = false;
        notifyListeners();
      }
    }
  }

  void _clearCloudAccountState() {
    _firestoreService?.clearPendingWrites();
    _retryableCloudBill = null;
    _retryableCloudExpense = null;
    _retryableHouseholdExpense = null;
    hasExistingCloudProfile = false;
    profileStatus = CloudProfileStatus.loading;
    customerName = '';
    customerEmail = '';
    profileMobileNumber = '';
    profilePhotoPath = null;
    city = '';
    shopName = '';
    shopCategory = '';
    shopAddress = '';
    vendorName = '';
    vendorCategory = '';
    bills.clear();
    claimedReceipts.clear();
    expenses.clear();
    householdExpenses.clear();
    _monthlyHouseholdExpenses.clear();
    _loadedMonthlyExpensesYear = null;
    _loadedMonthlyExpensesMonth = null;
    savedShops.clear();
    selectedShopName = null;
    selectedBill = null;
    selectedClaimedReceipt = null;
    hasMoreHouseholdExpenses = false;
    isLoadingMoreHouseholdExpenses = false;
    _lastHouseholdExpenseDoc = null;
    _pendingHouseholdExpenseOperations.clear();
    _billsLoaded = false;
    hasMoreBills = false;
    isLoadingBills = false;
    isLoadingMoreBills = false;
    _lastBillDoc = null;
    _billsLoadFuture = null;
    _billsLoadFutureIsAll = false;
    _expensesLoaded = false;
    hasMoreExpenses = false;
    isLoadingExpenses = false;
    isLoadingMoreExpenses = false;
    _lastExpenseDoc = null;
    _expensesLoadFuture = null;
    _expensesLoadFutureIsAll = false;
  }

  bool _isCurrentAuthenticatedSession(String uid, int generation) =>
      !_disposed &&
      !isSigningOut &&
      !isDemoMode &&
      !_explicitDemoSession &&
      generation == _authEventGeneration &&
      auth?.currentUser?.uid == uid;

  void _restoreDemoState() {
    _retryableCloudBill = null;
    _retryableCloudExpense = null;
    _retryableHouseholdExpense = null;
    _firestoreService?.clearPendingWrites();
    isDemoMode = true;
    isCloudLoading = false;
    hasExistingCloudProfile = false;
    profileStatus = CloudProfileStatus.unknown;
    cloudError = null;
    signOutError = null;
    role = UserRole.customer;
    customerName = 'Rabit Mansuri';
    customerEmail = '';
    profileMobileNumber = '';
    profilePhotoPath = null;
    city = 'Ujjain, Madhya Pradesh';
    shopName = 'Mansuri General Store';
    shopCategory = 'Kirana';
    shopAddress = 'Ujjain, Madhya Pradesh';
    vendorName = 'Raju Tea Stall';
    vendorCategory = 'Tea / Snacks';
    verificationId = '';
    resendToken = null;
    phoneNumber = '';
    isPhoneAuthLoading = false;
    phoneAuthError = null;
    lastAuthErrorCode = null;
    lastOtpSentAt = null;
    selectedBill = null;
    selectedClaimedReceipt = null;
    claimedReceipts.clear();
    hasMoreHouseholdExpenses = false;
    isLoadingMoreHouseholdExpenses = false;
    _lastHouseholdExpenseDoc = null;
    _pendingHouseholdExpenseOperations.clear();
    _billsLoaded = false;
    hasMoreBills = false;
    isLoadingBills = false;
    isLoadingMoreBills = false;
    _lastBillDoc = null;
    _billsLoadFuture = null;
    _billsLoadFutureIsAll = false;
    _expensesLoaded = false;
    hasMoreExpenses = false;
    isLoadingExpenses = false;
    isLoadingMoreExpenses = false;
    _lastExpenseDoc = null;
    _expensesLoadFuture = null;
    _expensesLoadFutureIsAll = false;
    _monthlyHouseholdExpenses.clear();
    _loadedMonthlyExpensesYear = null;
    _loadedMonthlyExpensesMonth = null;
    lastNotice = '';
    selectedShopName = null;
    supportReference = 'PP-SUP-1042';
    language = _languageLabelForLocale(_localeCode);
    notificationsEnabled = true;
    spendingSummaryEnabled = true;
    productUpdatesEnabled = false;
    _billSequence = 10500;
    _vendorBillSequence = 2403;
    bills
      ..clear()
      ..addAll(_demoBills());
    expenses
      ..clear()
      ..addAll(<DemoExpense>[
        DemoExpense(
          title: 'Stock purchase',
          category: 'Stock',
          amount: 300,
          createdAt: DateTime(2026, 10, 19, 10, 30),
        ),
        DemoExpense(
          title: 'Transport',
          category: 'Transport',
          amount: 150,
          createdAt: DateTime(2026, 10, 19, 9, 20),
        ),
      ]);
    householdExpenses
      ..clear()
      ..addAll(<HouseholdExpense>[
        HouseholdExpense(
          title: 'Vegetables',
          category: 'Vegetables',
          amount: 250,
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
        HouseholdExpense(
          title: 'Milk',
          category: 'Dairy',
          amount: 60,
          createdAt: DateTime.now().subtract(const Duration(hours: 4)),
        ),
        HouseholdExpense(
          title: 'Bus fare',
          category: 'Transport',
          amount: 30,
          createdAt: DateTime.now().subtract(const Duration(days: 1)),
        ),
      ]);
    savedShops
      ..clear()
      ..addAll(<String>{
        'Sharma Kirana Store',
        'Gupta General Store',
        'Fresh Mart',
      });
  }

  List<DemoBill> _demoBills() => <DemoBill>[
    DemoBill(
      id: 'PP-10482',
      store: 'Sharma Kirana Store',
      items: <BillLine>[
        BillLine(name: 'Maggi', quantity: 1, unitPrice: 40),
        BillLine(name: 'Bread', quantity: 1, unitPrice: 30),
        BillLine(name: 'Milk', quantity: 1, unitPrice: 50),
        BillLine(name: 'Chips', quantity: 1, unitPrice: 60),
      ],
      createdAt: DateTime(2026, 10, 12, 17, 24),
      paymentMode: 'Cash',
      isSaved: true,
    ),
    DemoBill(
      id: 'PP-10481',
      store: 'Gupta General Store',
      items: <BillLine>[
        BillLine(name: 'Household items', quantity: 1, unitPrice: 240),
      ],
      createdAt: DateTime(2026, 10, 10, 11, 8),
      paymentMode: 'UPI',
      isSaved: true,
    ),
    DemoBill(
      id: 'PP-10480',
      store: 'Fresh Mart',
      items: <BillLine>[
        BillLine(name: 'Groceries', quantity: 1, unitPrice: 320),
      ],
      createdAt: DateTime(2026, 10, 8, 18, 42),
      paymentMode: 'UPI',
      isSaved: true,
    ),
    DemoBill(
      id: 'PP-10470',
      store: 'Mansuri General Store',
      items: <BillLine>[
        BillLine(name: 'Grocery order', quantity: 1, unitPrice: 450),
      ],
      createdAt: DateTime(2026, 10, 12, 12),
      paymentMode: 'Udhaar',
      customerPhone: '•••• 4421',
      isUdhaar: true,
      isSettled: false,
      isSaved: false,
    ),
    DemoBill(
      id: 'PP-10462',
      store: 'Mansuri General Store',
      items: <BillLine>[
        BillLine(name: 'Walk-in purchase', quantity: 1, unitPrice: 300),
      ],
      createdAt: DateTime(2026, 10, 11, 16),
      paymentMode: 'Udhaar',
      isUdhaar: true,
      isSettled: false,
      isSaved: false,
    ),
    DemoBill(
      id: 'PP-10455',
      store: 'Mansuri General Store',
      items: <BillLine>[
        BillLine(name: 'Household order', quantity: 1, unitPrice: 650),
      ],
      createdAt: DateTime(2026, 10, 10, 10),
      paymentMode: 'Udhaar',
      customerPhone: '•••• 1184',
      isUdhaar: true,
      isSettled: false,
      isSaved: false,
    ),
  ];

  @override
  void dispose() {
    _disposed = true;
    _phoneCredentialCleanupGeneration++;
    _phoneCredentialCleanupTimer?.cancel();
    _authEventGeneration++;
    _profileLoadGeneration++;
    unawaited(_authSubscription?.cancel());
    _firestoreService?.clearPendingWrites();
    super.dispose();
  }

  void go(String nextPage) {
    _abandonPhoneAttemptIfLeaving(nextPage);
    _pushPage(nextPage);
    notifyListeners();
  }

  void _abandonPhoneAttemptIfLeaving(String destination) {
    if (_authenticationAttemptMethod != SignInMethod.phone ||
        destination == 'phoneLogin' ||
        destination == 'verifyOtp') {
      return;
    }
    _sessionGeneration++;
    _releaseAuthenticationAttempt(SignInMethod.phone);
    isPhoneAuthLoading = false;
    _authEventGeneration++;
    _profileLoadGeneration++;
    _startAbandonedPhoneCredentialCleanup();
  }

  void _pushPage(String nextPage) {
    if (_isNavigationRoot(nextPage)) {
      _navigationStack.clear();
    } else if (page != nextPage) {
      _navigationStack.add(page);
    }
    page = nextPage;
  }

  bool _isNavigationRoot(String route) => const <String>{
    'splash',
    'authLoading',
    'profileLoadError',
    'login',
    'customerHome',
    'customerSetup',
  }.contains(route);

  void setRootPage(String route) {
    _navigationStack.clear();
    page = route;
    notifyListeners();
  }

  void selectTab(String route) {
    _navigationStack.clear();
    page = route;
    notifyListeners();
  }

  bool popPage({String? fallback}) {
    if (_navigationStack.isEmpty) {
      if (fallback == null) return false;
      _abandonPhoneAttemptIfLeaving(fallback);
      page = fallback;
      notifyListeners();
      return true;
    }
    final previousPage = _navigationStack.removeLast();
    _abandonPhoneAttemptIfLeaving(previousPage);
    page = previousPage;
    notifyListeners();
    return true;
  }

  String get _profilePhotoScope => auth?.currentUser?.uid ?? 'demo';

  Future<void> loadProfilePhoto() async {
    if (isProfilePhotoLoading) return;
    final scope = _profilePhotoScope;
    isProfilePhotoLoading = true;
    profilePhotoError = null;
    notifyListeners();
    try {
      final path = await profilePhotoStore.load(scope);
      if (_disposed || scope != _profilePhotoScope) return;
      profilePhotoPath = path;
    } catch (_) {
      if (_disposed || scope != _profilePhotoScope) return;
      profilePhotoError = 'Saved profile photo could not be loaded.';
    } finally {
      if (!_disposed && scope == _profilePhotoScope) {
        isProfilePhotoLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> chooseProfilePhoto() async {
    if (isProfilePhotoLoading || _disposed) return false;
    final scope = _profilePhotoScope;
    isProfilePhotoLoading = true;
    profilePhotoError = null;
    notifyListeners();
    try {
      final path = await profilePhotoStore.pickAndPersist(scope);
      if (_disposed || scope != _profilePhotoScope) return false;
      if (path == null) return false;
      profilePhotoPath = path;
      return true;
    } catch (error) {
      if (_disposed || scope != _profilePhotoScope) return false;
      profilePhotoError =
          error is FormatException
              ? error.message
              : 'Profile photo could not be saved. Please try again.';
      return false;
    } finally {
      if (!_disposed && scope == _profilePhotoScope) {
        isProfilePhotoLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> removeProfilePhoto() async {
    if (isProfilePhotoLoading || _disposed) return false;
    final scope = _profilePhotoScope;
    isProfilePhotoLoading = true;
    profilePhotoError = null;
    notifyListeners();
    try {
      await profilePhotoStore.clear(scope);
      if (_disposed || scope != _profilePhotoScope) return false;
      profilePhotoPath = null;
      return true;
    } catch (error) {
      if (_disposed || scope != _profilePhotoScope) return false;
      profilePhotoError =
          error is FormatException
              ? error.message
              : 'Profile photo could not be removed. Please try again.';
      return false;
    } finally {
      if (!_disposed && scope == _profilePhotoScope) {
        isProfilePhotoLoading = false;
        notifyListeners();
      }
    }
  }

  void openShop(String name) {
    selectedShopName = name;
    go('shopDetails');
  }

  void setRole(UserRole value) {
    _navigationStack.clear();
    if (!isDemoMode && profileStatus != CloudProfileStatus.missing) {
      // Existing cloud profiles retain their stored role to satisfy Firestore security rules
      if (profileStatus == CloudProfileStatus.loaded &&
          hasExistingCloudProfile) {
        page = 'customerHome';
        lastNotice =
            'Role is locked for existing cloud profile (${role.label}).';
      } else if (profileStatus == CloudProfileStatus.failed) {
        page = 'profileLoadError';
      } else {
        page = 'authLoading';
      }
      notifyListeners();
      return;
    }

    if (value != UserRole.customer) {
      // Seller/vendor experiences are paused in the current product scope.
      role = UserRole.customer;
      page = 'customerSetup';
      lastNotice = 'Only Home & Family is available in this version.';
      notifyListeners();
      return;
    }
    role = UserRole.customer;
    page = 'customerSetup';
    notifyListeners();
  }

  String get activeStoreName =>
      role == UserRole.streetVendor ? vendorName : shopName;

  List<DemoBill> get customerBills =>
      bills.where((bill) => bill.isSaved).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<DemoBill> get shopBills =>
      bills
          .where((bill) => bill.store == shopName || bill.store == vendorName)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<DemoBill> get udhaarBills =>
      shopBills.where((bill) => bill.isUdhaar && !bill.isSettled).toList();

  List<DemoBill> get settledUdhaarBills =>
      shopBills.where((bill) => bill.isUdhaar && bill.isSettled).toList();

  List<DemoBill> get paidBills =>
      shopBills.where((bill) => !bill.isUdhaar || bill.isSettled).toList();

  double get grossSales =>
      shopBills.fold<double>(0, (sum, bill) => sum + bill.total);

  double get recordedSales => grossSales;

  double get collectedPayments =>
      paidBills.fold<double>(0, (sum, bill) => sum + bill.total);

  double get outstandingTotal =>
      udhaarBills.fold<double>(0, (sum, bill) => sum + bill.total);

  double get expensesTotal =>
      expenses.fold<double>(0, (sum, item) => sum + item.amount);

  bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool isSameMonth(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;

  double todayGrossSales({DateTime? now}) {
    final target = now ?? DateTime.now();
    return shopBills
        .where((b) => isSameDay(b.createdAt, target))
        .fold<double>(0, (sum, b) => sum + b.total);
  }

  double todayCollectedPayments({DateTime? now}) {
    final target = now ?? DateTime.now();
    return shopBills
        .where((b) {
          if (!b.isUdhaar) {
            return isSameDay(b.createdAt, target);
          }
          if (b.isSettled) {
            if (b.settledAt != null) {
              return isSameDay(b.settledAt!, target);
            }
            return isSameDay(b.createdAt, target);
          }
          return false;
        })
        .fold<double>(0, (sum, b) => sum + b.total);
  }

  double monthlyGrossSales({DateTime? now}) {
    final target = now ?? DateTime.now();
    return shopBills
        .where((b) => isSameMonth(b.createdAt, target))
        .fold<double>(0, (sum, b) => sum + b.total);
  }

  double monthlyCollectedPayments({DateTime? now}) {
    final target = now ?? DateTime.now();
    return shopBills
        .where((b) {
          if (!b.isUdhaar) {
            return isSameMonth(b.createdAt, target);
          }
          if (b.isSettled) {
            if (b.settledAt != null) {
              return isSameMonth(b.settledAt!, target);
            }
            return isSameMonth(b.createdAt, target);
          }
          return false;
        })
        .fold<double>(0, (sum, b) => sum + b.total);
  }

  void openBill(DemoBill bill) {
    selectedClaimedReceipt = null;
    selectedBill = bill;
    _pushPage('billDetail');
    notifyListeners();
  }

  void openClaimedReceipt(ClaimedReceipt receipt) {
    selectedBill = null;
    selectedClaimedReceipt = receipt;
    _pushPage('billDetail');
    notifyListeners();
  }

  String newReceiptClaimCode() => firestoreService.newReceiptClaimCode();

  Future<void> issueReceiptClaim(DemoBill bill, String rawCode) async {
    if (isDemoMode || !isAuthenticated) {
      throw StateError(
        'Sign in with a shop-owner or vendor account to issue a receipt code.',
      );
    }
    if (isCloudLoading || isSigningOut) {
      throw StateError(
        'Another account operation is still in progress. Please wait.',
      );
    }
    isCloudLoading = true;
    cloudError = null;
    notifyListeners();
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;
    try {
      await firestoreService.createReceiptClaim(bill, rawCode: rawCode);
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        lastNotice = 'Receipt claim code is ready. It expires within 24 hours.';
      }
    } catch (error) {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        if (_isNetworkError(error)) {
          _isOffline = true;
        }
        cloudError = error.toString();
      }
      rethrow;
    } finally {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  Future<ClaimedReceipt> claimReceipt(String rawCode) async {
    if (isDemoMode || !isAuthenticated) {
      throw StateError('Sign in with a customer account to claim a receipt.');
    }
    if (isCloudLoading || isSigningOut) {
      throw StateError(
        'Another account operation is still in progress. Please wait.',
      );
    }
    isCloudLoading = true;
    cloudError = null;
    notifyListeners();
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;
    try {
      final receipt = await firestoreService.claimReceipt(rawCode);
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        throw StateError(
          'Your sign-in session changed while claiming a receipt.',
        );
      }
      claimedReceipts.removeWhere(
        (entry) =>
            entry.ownerUid == receipt.ownerUid &&
            entry.sourceBillId == receipt.sourceBillId,
      );
      claimedReceipts.insert(0, receipt);
      lastNotice = 'Receipt added to your account.';
      return receipt;
    } catch (error) {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        if (_isNetworkError(error)) {
          _isOffline = true;
        }
        cloudError = error.toString();
      }
      rethrow;
    } finally {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  Future<DemoBill> createBill({
    required List<BillLine> items,
    required String paymentMode,
    String customerPhone = '',
    required bool vendorMode,
  }) async {
    if (isCloudLoading || isSigningOut) {
      throw StateError(
        'Another account operation is still in progress. Please wait.',
      );
    }
    if (items.isEmpty) {
      throw Exception('A bill must contain at least 1 item.');
    }
    if (items.length > 10) {
      const err = 'Maximum 10 items allowed per bill.';
      lastNotice = err;
      notifyListeners();
      throw Exception(err);
    }
    final hasInvalidItem = items.any((item) {
      final itemTotal = item.total;
      return item.name.trim().isEmpty ||
          item.quantity < 1 ||
          !item.unitPrice.isFinite ||
          item.unitPrice <= 0 ||
          !itemTotal.isFinite ||
          itemTotal <= 0;
    });

    final billTotal = items.fold<double>(0, (sum, item) => sum + item.total);

    if (hasInvalidItem || !billTotal.isFinite || billTotal <= 0) {
      const err =
          'Each bill item needs a name, a quantity of at least 1, and a valid price; the total must be finite and greater than ₹0.';
      throw ArgumentError(err);
    }
    final cloudBill = !isDemoMode && isAuthenticated;
    final store = vendorMode ? vendorName : shopName;
    final rawCustomerPhone = customerPhone.trim();
    final normalizedPhone =
        rawCustomerPhone.isEmpty ? '' : formatPhoneNumber(rawCustomerPhone);

    if (normalizedPhone == null) {
      const err = 'Enter a valid customer mobile number or leave it blank.';
      throw ArgumentError(err);
    }
    DemoBill bill;
    if (cloudBill &&
        _matchesRetryableBill(
          store: store,
          items: items,
          paymentMode: paymentMode,
          customerPhone: normalizedPhone,
        )) {
      bill = _retryableCloudBill!;
    } else {
      bill = DemoBill(
        id:
            cloudBill
                ? firestoreService.newBillId()
                : vendorMode
                ? 'PP-${_vendorBillSequence++}'
                : 'PP-${_billSequence++}',
        store: store,
        items: List<BillLine>.from(items),
        createdAt: DateTime.now(),
        paymentMode: paymentMode,
        customerPhone: normalizedPhone,
        isUdhaar: paymentMode == 'Udhaar',
        isSettled: false,
        isSaved: false,
      );
      if (cloudBill) _retryableCloudBill = bill;
    }

    if (!cloudBill) {
      bills.insert(0, bill);
      selectedBill = bill;
      page = vendorMode ? 'vendorReceipt' : 'receipt';
      lastNotice = 'Bill created (demo).';
      notifyListeners();
      return bill;
    }

    isCloudLoading = true;
    cloudError = null;
    notifyListeners();
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;

    try {
      await firestoreService.createBill(bill);
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        throw StateError(
          'Your sign-in session changed before the bill was saved.',
        );
      }
      if (!bills.any((b) => b.id == bill.id)) {
        bills.insert(0, bill);
      }
      if (identical(_retryableCloudBill, bill)) _retryableCloudBill = null;
      selectedBill = bill;
      page = vendorMode ? 'vendorReceipt' : 'receipt';
      final isPending = firestoreService.isBillPendingSync(bill.id);
      if (isPending) {
        bill.isSaved = false;
        lastNotice = 'Bill saved offline. Pending synchronization when online.';
        _isOffline = true;
      } else {
        bill.isSaved = true;
        if (!lastNotice.contains('synchronized')) {
          lastNotice = 'Bill created successfully.';
        }
        if (!firestoreService.hasPendingWrites) {
          _isOffline = false;
        }
      }
      cloudError = null;
      return bill;
    } catch (e) {
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        rethrow;
      }
      if (e is BillIdCollisionException &&
          identical(_retryableCloudBill, bill)) {
        _retryableCloudBill = null;
      }
      if (_isNetworkError(e)) {
        _isOffline = true;
      }
      cloudError = e.toString();
      lastNotice = 'Failed to save bill to cloud: $e';
      rethrow;
    } finally {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  bool _matchesRetryableBill({
    required String store,
    required List<BillLine> items,
    required String paymentMode,
    required String customerPhone,
  }) {
    final pending = _retryableCloudBill;
    if (pending == null ||
        pending.store != store ||
        pending.paymentMode != paymentMode ||
        pending.customerPhone != customerPhone ||
        pending.isUdhaar != (paymentMode == 'Udhaar') ||
        pending.items.length != items.length) {
      return false;
    }
    for (var index = 0; index < items.length; index++) {
      final existing = pending.items[index];
      final candidate = items[index];
      if (existing.name != candidate.name ||
          existing.quantity != candidate.quantity ||
          existing.unitPrice != candidate.unitPrice) {
        return false;
      }
    }
    return true;
  }

  Future<bool> saveSelectedBill() async {
    final bill = selectedBill;
    if (bill == null) return false;
    if (isCloudLoading || isSigningOut) return false;

    if (isDemoMode || !isAuthenticated) {
      bill.isSaved = true;
      final billIndex = bills.indexWhere((b) => b.id == bill.id);
      if (billIndex != -1) bills[billIndex].isSaved = true;
      lastNotice = 'Receipt saved (demo).';
      cloudError = null;
      _isOffline = false;
      notifyListeners();
      return true;
    }

    isCloudLoading = true;
    cloudError = null;
    notifyListeners();
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;

    final updatedBill = DemoBill(
      id: bill.id,
      store: bill.store,
      items: bill.items,
      createdAt: bill.createdAt,
      paymentMode: bill.paymentMode,
      customerPhone: bill.customerPhone,
      isUdhaar: bill.isUdhaar,
      isSettled: bill.isSettled,
      settledAt: bill.settledAt,
      isSaved: true,
    );

    try {
      await firestoreService.saveBill(updatedBill);
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      if (selectedBill?.id == bill.id) {
        selectedBill!.isSaved = true;
      }
      final billIndex = bills.indexWhere((b) => b.id == bill.id);
      if (billIndex != -1) bills[billIndex].isSaved = true;
      lastNotice = 'Receipt saved to cloud.';
      cloudError = null;
      if (!firestoreService.hasPendingWrites) {
        _isOffline = false;
      }
      return true;
    } catch (e) {
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      cloudError = e.toString();
      lastNotice = 'Failed to save receipt to cloud: $e';
      return false;
    } finally {
      if (!_disposed &&
          uid != null &&
          _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> markSettled(DemoBill bill) async {
    if (isCloudLoading || isSigningOut) return false;
    if (!bill.isUdhaar) {
      const err = 'Only Udhaar bills can be marked as settled.';
      cloudError = null;
      _isOffline = false;
      lastNotice = err;
      notifyListeners();
      return false;
    }

    if (bill.isSettled) return true;
    final now = DateTime.now();
    if (isDemoMode || !isAuthenticated) {
      bill.isSettled = true;
      bill.settledAt = now;
      lastNotice = '${bill.id} settled (demo).';
      cloudError = null;
      _isOffline = false;
      notifyListeners();
      return true;
    }

    isCloudLoading = true;
    cloudError = null;
    notifyListeners();
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;

    final updatedBill = DemoBill(
      id: bill.id,
      store: bill.store,
      items: bill.items,
      createdAt: bill.createdAt,
      paymentMode: bill.paymentMode,
      customerPhone: bill.customerPhone,
      isUdhaar: bill.isUdhaar,
      isSettled: true,
      settledAt: now,
      isSaved: bill.isSaved,
    );

    try {
      await firestoreService.saveBill(updatedBill);
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      bill.isSettled = true;
      bill.settledAt = now;
      lastNotice = '${bill.id} marked as settled.';
      cloudError = null;
      _isOffline = false;
      return true;
    } catch (e) {
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      cloudError = e.toString();
      lastNotice = 'Failed to update settlement: $e';
      return false;
    } finally {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> addHouseholdExpense({
    required String title,
    required String category,
    required double amount,
    String source = 'manual',
    DateTime? expenseDate,
  }) async {
    if (isCloudLoading || isSigningOut) return false;
    final normalizedTitle = title.trim();
    final normalizedCategory = category.trim();
    if (normalizedTitle.isEmpty ||
        normalizedTitle.length > 100 ||
        normalizedCategory.isEmpty ||
        normalizedCategory.length > 50 ||
        !amount.isFinite ||
        amount <= 0 ||
        amount > 10000000 ||
        !const <String>{'manual', 'voice'}.contains(source)) {
      const error = 'Enter a purchase, category and amount greater than ₹0.';
      cloudError = error;
      lastNotice = error;
      notifyListeners();
      return false;
    }

    final cloudWrite = !isDemoMode && isAuthenticated;
    final pending = _retryableHouseholdExpense;
    final isRetry =
        cloudWrite &&
        pending != null &&
        pending.title == normalizedTitle &&
        pending.category == normalizedCategory &&
        pending.amount == amount &&
        pending.source == source &&
        pending.expenseDate == expenseDate;

    final HouseholdExpense expense;
    if (isRetry) {
      expense = pending;
    } else {
      expense = HouseholdExpense(
        id: cloudWrite ? firestoreService.newHouseholdExpenseId() : '',
        title: normalizedTitle,
        category: normalizedCategory,
        amount: amount,
        createdAt: DateTime.now(),
        source: source,
        expenseDate: expenseDate,
      );
      if (cloudWrite) _retryableHouseholdExpense = expense;
    }

    if (!cloudWrite) {
      householdExpenses.insert(0, expense);
      lastNotice = 'Household expense recorded in demo mode.';
      _pushPage('householdExpenses');
      cloudError = null;
      _isOffline = false;
      notifyListeners();
      return true;
    }

    isCloudLoading = true;
    cloudError = null;
    notifyListeners();
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;
    try {
      await firestoreService.addHouseholdExpense(expense);
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      if (!householdExpenses.any((e) => e.id == expense.id)) {
        householdExpenses.insert(0, expense);
      }
      if (identical(_retryableHouseholdExpense, expense)) {
        _retryableHouseholdExpense = null;
      }
      if (_loadedMonthlyExpensesYear != null &&
          _loadedMonthlyExpensesMonth != null) {
        final eff = expense.effectiveDate;
        if (eff.year == _loadedMonthlyExpensesYear &&
            eff.month == _loadedMonthlyExpensesMonth) {
          _monthlyHouseholdExpenses.removeWhere((e) => e.id == expense.id);
          _monthlyHouseholdExpenses.add(expense);
          _monthlyHouseholdExpenses.sort(
            (a, b) => b.effectiveDate.compareTo(a.effectiveDate),
          );
        }
      }
      final isPending = firestoreService.isHouseholdExpensePendingSync(
        expense.id,
      );
      if (isPending) {
        lastNotice =
            'Household expense saved offline. Pending synchronization when online.';
        _isOffline = true;
      } else {
        if (!lastNotice.contains('synchronized')) {
          lastNotice = 'Household expense saved to cloud.';
        }
        if (!firestoreService.hasPendingWrites) {
          _isOffline = false;
        }
      }
      _pushPage('householdExpenses');
      cloudError = null;
      return true;
    } catch (error) {
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      if (error is ExpenseIdCollisionException &&
          identical(_retryableHouseholdExpense, expense)) {
        _retryableHouseholdExpense = null;
      }
      if (_isNetworkError(error)) {
        _isOffline = true;
      }
      cloudError = error.toString();
      lastNotice = 'Household expense was not saved. Retry the same entry.';
      return false;
    } finally {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  bool _billsLoaded = false;
  bool hasMoreBills = false;
  bool isLoadingBills = false;
  bool isLoadingMoreBills = false;
  DocumentSnapshot<Map<String, dynamic>>? _lastBillDoc;
  Future<void>? _billsLoadFuture;
  bool _billsLoadFutureIsAll = false;

  bool _expensesLoaded = false;
  bool hasMoreExpenses = false;
  bool isLoadingExpenses = false;
  bool isLoadingMoreExpenses = false;
  DocumentSnapshot<Map<String, dynamic>>? _lastExpenseDoc;
  Future<void>? _expensesLoadFuture;
  bool _expensesLoadFutureIsAll = false;

  Future<void> ensureBillsLoaded({
    bool loadAll = false,
    int pageSize = 50,
  }) async {
    if (_disposed || isDemoMode || !isAuthenticated) {
      hasMoreBills = false;
      return;
    }
    if (_billsLoaded && (!loadAll || !hasMoreBills)) {
      return;
    }
    if (_billsLoadFuture != null) {
      if (!loadAll || _billsLoadFutureIsAll) {
        return _billsLoadFuture!;
      }
      await _billsLoadFuture;
      if (_disposed || isDemoMode || !isAuthenticated) return;
      if (_billsLoaded && !hasMoreBills) return;
      if (_billsLoadFuture != null) {
        return _billsLoadFuture!;
      }
    }

    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;
    if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
      return;
    }

    final completer = Completer<void>();
    _billsLoadFuture = completer.future;
    _billsLoadFutureIsAll = loadAll;
    isLoadingBills = true;

    try {
      if (!_billsLoaded) {
        final page1 = await firestoreService.loadBillsPage(limit: pageSize);
        if (_disposed || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
          return;
        }
        final mergedById = <String, DemoBill>{for (final b in bills) b.id: b};
        for (final b in page1.items) {
          mergedById[b.id] = b;
        }
        final sorted =
            mergedById.values.toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        bills
          ..clear()
          ..addAll(sorted);
        _billsLoaded = true;
        _lastBillDoc = page1.lastDocument;
        hasMoreBills = page1.hasMore;
        _isOffline =
            firestoreService.lastOperationWasOffline ||
            firestoreService.hasPendingWrites;
      }

      while (loadAll && hasMoreBills && _lastBillDoc != null) {
        final nextPage = await firestoreService.loadBillsPage(
          startAfter: _lastBillDoc,
          limit: pageSize,
        );
        if (_disposed || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
          return;
        }
        if (nextPage.items.isEmpty) {
          hasMoreBills = false;
          break;
        }
        final mergedById = <String, DemoBill>{for (final b in bills) b.id: b};
        for (final b in nextPage.items) {
          mergedById[b.id] = b;
        }
        final sorted =
            mergedById.values.toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        bills
          ..clear()
          ..addAll(sorted);
        _lastBillDoc = nextPage.lastDocument;
        hasMoreBills = nextPage.hasMore;
        _isOffline =
            firestoreService.lastOperationWasOffline ||
            firestoreService.hasPendingWrites;
      }
    } catch (e) {
      if (!_disposed && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        if (_isNetworkError(e)) {
          _isOffline = true;
        }
        cloudError = 'Could not load bills: $e';
      }
    } finally {
      if (identical(_billsLoadFuture, completer.future)) {
        _billsLoadFuture = null;
        _billsLoadFutureIsAll = false;
      }
      isLoadingBills = false;
      if (!completer.isCompleted) {
        completer.complete();
      }
      if (!_disposed && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        notifyListeners();
      }
    }
  }

  Future<bool> loadMoreBills({int pageSize = 50}) async {
    if (isDemoMode) {
      hasMoreBills = false;
      return false;
    }
    if (isLoadingMoreBills || !hasMoreBills) {
      return false;
    }
    final lastDoc = _lastBillDoc;
    if (lastDoc == null) {
      hasMoreBills = false;
      return false;
    }
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;
    if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
      return false;
    }

    isLoadingMoreBills = true;
    notifyListeners();

    try {
      final page = await firestoreService.loadBillsPage(
        startAfter: lastDoc,
        limit: pageSize,
      );
      if (_disposed || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      final mergedById = <String, DemoBill>{for (final b in bills) b.id: b};
      for (final b in page.items) {
        mergedById[b.id] = b;
      }
      final sorted =
          mergedById.values.toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      bills
        ..clear()
        ..addAll(sorted);
      _lastBillDoc = page.lastDocument;
      hasMoreBills = page.hasMore;
      _isOffline =
          firestoreService.lastOperationWasOffline ||
          firestoreService.hasPendingWrites;
      cloudError = null;
      return true;
    } catch (e) {
      if (!_disposed && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        if (_isNetworkError(e)) {
          _isOffline = true;
        }
        cloudError = e.toString();
      }
      return false;
    } finally {
      if (!_disposed && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isLoadingMoreBills = false;
        notifyListeners();
      }
    }
  }

  Future<void> ensureExpensesLoaded({
    bool loadAll = false,
    int pageSize = 50,
  }) async {
    if (_disposed ||
        isDemoMode ||
        !isAuthenticated ||
        role == UserRole.customer) {
      hasMoreExpenses = false;
      return;
    }
    if (_expensesLoaded && (!loadAll || !hasMoreExpenses)) {
      return;
    }
    if (_expensesLoadFuture != null) {
      if (!loadAll || _expensesLoadFutureIsAll) {
        return _expensesLoadFuture!;
      }
      await _expensesLoadFuture;
      if (_disposed || isDemoMode || !isAuthenticated) return;
      if (_expensesLoaded && !hasMoreExpenses) return;
      if (_expensesLoadFuture != null) {
        return _expensesLoadFuture!;
      }
    }

    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;
    if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
      return;
    }

    final completer = Completer<void>();
    _expensesLoadFuture = completer.future;
    _expensesLoadFutureIsAll = loadAll;
    isLoadingExpenses = true;

    try {
      if (!_expensesLoaded) {
        final page1 = await firestoreService.loadExpensesPage(limit: pageSize);
        if (_disposed || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
          return;
        }
        final mergedById = <String, DemoExpense>{
          for (final e in expenses) e.id: e,
        };
        for (final e in page1.items) {
          mergedById[e.id] = e;
        }
        final sorted =
            mergedById.values.toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        expenses
          ..clear()
          ..addAll(sorted);
        _expensesLoaded = true;
        _lastExpenseDoc = page1.lastDocument;
        hasMoreExpenses = page1.hasMore;
        _isOffline =
            firestoreService.lastOperationWasOffline ||
            firestoreService.hasPendingWrites;
      }

      while (loadAll && hasMoreExpenses && _lastExpenseDoc != null) {
        final nextPage = await firestoreService.loadExpensesPage(
          startAfter: _lastExpenseDoc,
          limit: pageSize,
        );
        if (_disposed || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
          return;
        }
        if (nextPage.items.isEmpty) {
          hasMoreExpenses = false;
          break;
        }
        final mergedById = <String, DemoExpense>{
          for (final e in expenses) e.id: e,
        };
        for (final e in nextPage.items) {
          mergedById[e.id] = e;
        }
        final sorted =
            mergedById.values.toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        expenses
          ..clear()
          ..addAll(sorted);
        _lastExpenseDoc = nextPage.lastDocument;
        hasMoreExpenses = nextPage.hasMore;
        _isOffline =
            firestoreService.lastOperationWasOffline ||
            firestoreService.hasPendingWrites;
      }
    } catch (e) {
      if (!_disposed && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        if (_isNetworkError(e)) {
          _isOffline = true;
        }
        cloudError = 'Could not load expenses: $e';
      }
    } finally {
      if (identical(_expensesLoadFuture, completer.future)) {
        _expensesLoadFuture = null;
        _expensesLoadFutureIsAll = false;
      }
      isLoadingExpenses = false;
      if (!completer.isCompleted) {
        completer.complete();
      }
      if (!_disposed && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        notifyListeners();
      }
    }
  }

  Future<bool> loadMoreExpenses({int pageSize = 50}) async {
    if (isDemoMode || role == UserRole.customer) {
      hasMoreExpenses = false;
      return false;
    }
    if (isLoadingMoreExpenses || !hasMoreExpenses) {
      return false;
    }
    final lastDoc = _lastExpenseDoc;
    if (lastDoc == null) {
      hasMoreExpenses = false;
      return false;
    }
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;
    if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
      return false;
    }

    isLoadingMoreExpenses = true;
    notifyListeners();

    try {
      final page = await firestoreService.loadExpensesPage(
        startAfter: lastDoc,
        limit: pageSize,
      );
      if (_disposed || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      final mergedById = <String, DemoExpense>{
        for (final e in expenses) e.id: e,
      };
      for (final e in page.items) {
        mergedById[e.id] = e;
      }
      final sorted =
          mergedById.values.toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      expenses
        ..clear()
        ..addAll(sorted);
      _lastExpenseDoc = page.lastDocument;
      hasMoreExpenses = page.hasMore;
      _isOffline =
          firestoreService.lastOperationWasOffline ||
          firestoreService.hasPendingWrites;
      cloudError = null;
      return true;
    } catch (e) {
      if (!_disposed && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        if (_isNetworkError(e)) {
          _isOffline = true;
        }
        cloudError = e.toString();
      }
      return false;
    } finally {
      if (!_disposed && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isLoadingMoreExpenses = false;
        notifyListeners();
      }
    }
  }

  Future<bool> loadMoreHouseholdExpenses({int pageSize = 50}) async {
    if (isDemoMode) {
      hasMoreHouseholdExpenses = false;
      return false;
    }
    if (isLoadingMoreHouseholdExpenses || !hasMoreHouseholdExpenses) {
      return false;
    }
    final lastDoc = _lastHouseholdExpenseDoc;
    if (lastDoc == null) {
      hasMoreHouseholdExpenses = false;
      return false;
    }

    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;
    if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
      return false;
    }

    isLoadingMoreHouseholdExpenses = true;
    notifyListeners();

    try {
      final page = await firestoreService.loadHouseholdExpensesPage(
        startAfter: lastDoc,
        limit: pageSize,
      );
      if (_disposed ||
          isDemoMode ||
          isSigningOut ||
          !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }

      final existingIds = householdExpenses.map((e) => e.id).toSet();
      for (final item in page.items) {
        if (!existingIds.contains(item.id)) {
          householdExpenses.add(item);
          existingIds.add(item.id);
        }
      }
      _lastHouseholdExpenseDoc = page.lastDocument;
      hasMoreHouseholdExpenses = page.hasMore;
      cloudError = null;
      return true;
    } catch (e) {
      if (!_disposed && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        if (_isNetworkError(e)) {
          _isOffline = true;
        }
        cloudError = e.toString();
      }
      return false;
    } finally {
      if (!_disposed && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isLoadingMoreHouseholdExpenses = false;
        notifyListeners();
      }
    }
  }

  /// Active (non-voided) household expenses.
  Iterable<HouseholdExpense> get activeHouseholdExpenses =>
      householdExpenses.where((e) => !e.isVoided);

  /// Non-voided household expenses for the current month.
  ///
  /// In cloud mode, this is populated via [FirestoreService.loadHouseholdExpensesForMonth].
  /// In demo mode or if monthly query has not run, falls back to filtering [activeHouseholdExpenses].
  List<HouseholdExpense> get monthlyHouseholdExpenses {
    final now = DateTime.now();
    if (!isDemoMode &&
        _loadedMonthlyExpensesYear == now.year &&
        _loadedMonthlyExpensesMonth == now.month) {
      return List.unmodifiable(
        _monthlyHouseholdExpenses.where((e) => !e.isVoided),
      );
    }
    return List.unmodifiable(
      activeHouseholdExpenses.where((e) {
        final d = e.effectiveDate;
        return d.year == now.year && d.month == now.month;
      }),
    );
  }

  /// Total spending across all active household expenses.
  double get totalHouseholdSpend =>
      activeHouseholdExpenses.fold<double>(0.0, (sum, e) => sum + e.amount);

  /// Household spend for today based on each expense's effectiveDate.
  double get spentToday {
    final now = DateTime.now();
    return spentOnDay(now);
  }

  /// Household spend on a specific calendar day based on effectiveDate.
  double spentOnDay(DateTime day) {
    final source =
        (!isDemoMode &&
                _loadedMonthlyExpensesYear == day.year &&
                _loadedMonthlyExpensesMonth == day.month)
            ? _monthlyHouseholdExpenses.where((e) => !e.isVoided)
            : activeHouseholdExpenses;
    return source
        .where((e) {
          final date = e.effectiveDate;
          return date.year == day.year &&
              date.month == day.month &&
              date.day == day.day;
        })
        .fold<double>(0.0, (sum, e) => sum + e.amount);
  }

  /// Household spend for the current calendar month based on effectiveDate.
  double get spentThisMonth {
    final now = DateTime.now();
    return householdSpendForMonth(now.year, now.month);
  }

  /// Alias matching requirements for total monthly household spend.
  double get totalHouseholdSpendThisMonth => spentThisMonth;

  /// Household spend for a specific year and month based on effectiveDate.
  double householdSpendForMonth(int year, int month) {
    final source =
        (!isDemoMode &&
                _loadedMonthlyExpensesYear == year &&
                _loadedMonthlyExpensesMonth == month)
            ? _monthlyHouseholdExpenses.where((e) => !e.isVoided)
            : activeHouseholdExpenses;
    return source
        .where((e) {
          final date = e.effectiveDate;
          return date.year == year && date.month == month;
        })
        .fold<double>(0.0, (sum, e) => sum + e.amount);
  }

  bool _isRefreshingHouseholdExpenses = false;
  bool get isRefreshingHouseholdExpenses => _isRefreshingHouseholdExpenses;

  Future<({HouseholdExpensePage page, List<HouseholdExpense> monthlyItems})?>
  _loadHouseholdPageAndCurrentMonth({
    required DateTime now,
    required bool Function() isStillValid,
  }) async {
    final pageResult = await firestoreService.loadHouseholdExpensesPage(
      limit: 50,
    );
    if (!isStillValid()) return null;

    final startOfMonth = DateTime(now.year, now.month, 1);
    final endOfMonth = DateTime(now.year, now.month + 1, 1);
    bool isInCurrentMonth(HouseholdExpense e) {
      if (e.isVoided) return false;
      final effective = e.effectiveDate;
      return !effective.isBefore(startOfMonth) &&
          effective.isBefore(endOfMonth);
    }

    // Case A: Fewer than 50 total documents -> entire collection is already in
    // pageResult.items; derive monthly aggregate in memory without extra queries.
    if (!pageResult.hasMore) {
      final monthly =
          pageResult.items.where(isInCurrentMonth).toList()
            ..sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate));
      return (page: pageResult, monthlyItems: monthly);
    }

    // Case B: 50+ total documents and page 1 already reaches before startOfMonth ->
    // all createdAt >= startOfMonth entries are in pageResult.items; skip createdAt query.
    if (pageResult.items.isNotEmpty &&
        pageResult.items.last.createdAt.isBefore(startOfMonth)) {
      final expenseDateMatches = await firestoreService
          .loadHouseholdExpensesByExpenseDateRange(startOfMonth, endOfMonth);
      if (!isStillValid()) return null;

      final merged = <String, HouseholdExpense>{};
      for (final e in pageResult.items) {
        merged[e.id] = e;
      }
      for (final e in expenseDateMatches) {
        merged[e.id] = e;
      }
      final monthly =
          merged.values.where(isInCurrentMonth).toList()
            ..sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate));
      return (page: pageResult, monthlyItems: monthly);
    }

    // Case C: 50+ documents created in the current month -> fetch complete month
    // via both date queries while keeping Daily Log at 50 items.
    final monthlyResult = await firestoreService.loadHouseholdExpensesForMonth(
      now.year,
      now.month,
    );
    if (!isStillValid()) return null;
    return (page: pageResult, monthlyItems: monthlyResult);
  }

  /// Refreshes the current month's household expenses from Firestore.
  ///
  /// In demo mode or when unauthenticated, this is a no-op.
  Future<void> refreshCurrentMonthExpenses() async {
    if (isDemoMode || !isAuthenticated || _isRefreshingHouseholdExpenses) {
      return;
    }
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;
    _isRefreshingHouseholdExpenses = true;
    try {
      final now = DateTime.now();
      final items = await firestoreService.loadHouseholdExpensesForMonth(
        now.year,
        now.month,
      );
      if (_disposed ||
          isSigningOut ||
          uid == null ||
          !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return;
      }
      _monthlyHouseholdExpenses
        ..clear()
        ..addAll(items);
      _loadedMonthlyExpensesYear = now.year;
      _loadedMonthlyExpensesMonth = now.month;
      cloudError = null;
      _isOffline =
          firestoreService.lastOperationWasOffline ||
          firestoreService.hasPendingWrites;
      notifyListeners();
    } catch (e) {
      if (_disposed ||
          isSigningOut ||
          uid == null ||
          !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return;
      }
      if (_isNetworkError(e)) {
        _isOffline = true;
      }
      cloudError = 'Could not refresh insights: $e';
      notifyListeners();
    } finally {
      _isRefreshingHouseholdExpenses = false;
    }
  }

  /// Refreshes all household expenses (first page of daily log and current month query).
  ///
  /// In demo mode or when unauthenticated, triggers a local notification update.
  Future<void> refreshHouseholdExpenses() async {
    if (isDemoMode) {
      notifyListeners();
      return;
    }
    if (!isAuthenticated || _isRefreshingHouseholdExpenses) return;
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;
    _isRefreshingHouseholdExpenses = true;
    try {
      final now = DateTime.now();
      final bundle = await _loadHouseholdPageAndCurrentMonth(
        now: now,
        isStillValid:
            () =>
                !_disposed &&
                !isSigningOut &&
                uid != null &&
                _isCurrentAuthenticatedSession(uid, authGeneration),
      );
      if (bundle == null) {
        return;
      }
      householdExpenses
        ..clear()
        ..addAll(bundle.page.items);
      _lastHouseholdExpenseDoc = bundle.page.lastDocument;
      hasMoreHouseholdExpenses = bundle.page.hasMore;
      _monthlyHouseholdExpenses
        ..clear()
        ..addAll(bundle.monthlyItems);
      _loadedMonthlyExpensesYear = now.year;
      _loadedMonthlyExpensesMonth = now.month;
      cloudError = null;
      _isOffline =
          firestoreService.lastOperationWasOffline ||
          firestoreService.hasPendingWrites;
      notifyListeners();
    } catch (e) {
      if (_disposed ||
          isSigningOut ||
          uid == null ||
          !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return;
      }
      if (_isNetworkError(e)) {
        _isOffline = true;
      }
      cloudError = 'Could not refresh expenses: $e';
      notifyListeners();
    } finally {
      _isRefreshingHouseholdExpenses = false;
    }
  }

  /// Clears any active cloud error message.
  void clearCloudError() {
    if (cloudError != null) {
      cloudError = null;
      notifyListeners();
    }
  }

  /// Updates an existing household expense.
  ///
  /// In cloud mode, executes a Firestore transaction via [FirestoreService].
  /// In demo mode, records a correction snapshot and updates local state.
  Future<bool> updateHouseholdExpense(HouseholdExpense expense) async {
    if (_disposed || isSigningOut) return false;
    final trimmedId = expense.id.trim();
    if (trimmedId.isEmpty) {
      throw ArgumentError('Expense ID cannot be empty.');
    }

    if (_pendingHouseholdExpenseOperations.contains(trimmedId)) {
      throw StateError('An operation is already in progress for this expense.');
    }

    var index = householdExpenses.indexWhere((e) => e.id == trimmedId);
    final HouseholdExpense existing;
    if (index != -1) {
      existing = householdExpenses[index];
    } else {
      final mIndex = _monthlyHouseholdExpenses.indexWhere(
        (e) => e.id == trimmedId,
      );
      if (mIndex != -1) {
        existing = _monthlyHouseholdExpenses[mIndex];
      } else {
        throw StateError('Household expense not found.');
      }
    }
    if (existing.isVoided) {
      throw StateError('Cannot modify a voided household expense.');
    }

    final normalizedTitle = expense.title.trim();
    if (normalizedTitle.isEmpty || normalizedTitle.length > 100) {
      throw ArgumentError('Title must be between 1 and 100 characters.');
    }
    final normalizedCategory = expense.category.trim();
    if (normalizedCategory.isEmpty || normalizedCategory.length > 50) {
      throw ArgumentError('Category must be between 1 and 50 characters.');
    }
    if (!expense.amount.isFinite ||
        expense.amount <= 0 ||
        expense.amount > 10000000) {
      throw ArgumentError('Amount must be positive, finite and <= 10,000,000.');
    }

    final targetExpenseDate = expense.expenseDate ?? existing.expenseDate;

    if (existing.history.length >= 10) {
      throw StateError('Maximum correction history limit of 10 reached.');
    }

    // Build the prior state snapshot
    final snapshot = ExpenseCorrectionSnapshot(
      title: existing.title,
      category: existing.category,
      amount: existing.amount,
      expenseDate: existing.expenseDate,
      modifiedAt: existing.updatedAt,
    );
    final newHistory = <ExpenseCorrectionSnapshot>[
      ...existing.history,
      snapshot,
    ];

    final updatedLocal = existing.copyWith(
      title: normalizedTitle,
      category: normalizedCategory,
      amount: expense.amount,
      expenseDate: targetExpenseDate,
      updatedAt: DateTime.now(),
      history: newHistory,
    );

    final cloudWrite = !isDemoMode && isAuthenticated;
    if (!cloudWrite) {
      if (index != -1) {
        householdExpenses[index] = updatedLocal;
      }
      final mIndex = _monthlyHouseholdExpenses.indexWhere(
        (e) => e.id == trimmedId,
      );
      if (mIndex != -1) {
        _monthlyHouseholdExpenses[mIndex] = updatedLocal;
      }
      lastNotice = 'Household expense updated in demo mode.';
      cloudError = null;
      _isOffline = false;
      notifyListeners();
      return true;
    }

    _pendingHouseholdExpenseOperations.add(trimmedId);
    isCloudLoading = true;
    cloudError = null;
    notifyListeners();

    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;

    try {
      final targetForCloud = expense.copyWith(
        id: existing.id,
        title: normalizedTitle,
        category: normalizedCategory,
        amount: expense.amount,
        createdAt: existing.createdAt,
        source: existing.source,
        expenseDate: targetExpenseDate,
      );

      await firestoreService.updateHouseholdExpense(targetForCloud);

      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }

      final currentIndex = householdExpenses.indexWhere(
        (e) => e.id == trimmedId,
      );
      if (currentIndex != -1) {
        householdExpenses[currentIndex] = updatedLocal;
      }

      final eff = updatedLocal.effectiveDate;
      final mIndex = _monthlyHouseholdExpenses.indexWhere(
        (e) => e.id == trimmedId,
      );
      final isCurrentMonth =
          _loadedMonthlyExpensesYear != null &&
          _loadedMonthlyExpensesMonth != null &&
          eff.year == _loadedMonthlyExpensesYear &&
          eff.month == _loadedMonthlyExpensesMonth;
      if (isCurrentMonth) {
        if (mIndex != -1) {
          _monthlyHouseholdExpenses[mIndex] = updatedLocal;
        } else {
          _monthlyHouseholdExpenses.add(updatedLocal);
        }
        _monthlyHouseholdExpenses.sort(
          (a, b) => b.effectiveDate.compareTo(a.effectiveDate),
        );
      } else if (mIndex != -1) {
        _monthlyHouseholdExpenses.removeAt(mIndex);
      }

      if (_loadedMonthlyExpensesYear != null &&
          _loadedMonthlyExpensesMonth != null) {
        try {
          final refreshed = await firestoreService
              .loadHouseholdExpensesForMonth(
                _loadedMonthlyExpensesYear!,
                _loadedMonthlyExpensesMonth!,
              );
          if (_isCurrentAuthenticatedSession(uid, authGeneration)) {
            _monthlyHouseholdExpenses
              ..clear()
              ..addAll(refreshed);
          }
        } catch (_) {
          // Fallback to in-memory update
        }
      }

      lastNotice = 'Household expense updated in cloud.';
      cloudError = null;
      _isOffline = false;
      return true;
    } catch (error) {
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      if (_isNetworkError(error)) {
        _isOffline = true;
      }
      cloudError = error.toString();
      rethrow;
    } finally {
      _pendingHouseholdExpenseOperations.remove(trimmedId);
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  /// Marks a household expense as voided (soft-delete).
  ///
  /// In cloud mode, executes a Firestore transaction via [FirestoreService].
  /// In demo mode, marks the item voided in local memory.
  Future<bool> voidHouseholdExpense(String expenseId, {String? reason}) async {
    if (_disposed || isSigningOut) return false;
    final trimmedId = expenseId.trim();
    if (trimmedId.isEmpty) {
      throw ArgumentError('Expense ID cannot be empty.');
    }
    final trimmedReason = reason?.trim();
    if (trimmedReason != null && trimmedReason.length > 200) {
      throw ArgumentError('Void reason cannot exceed 200 characters.');
    }

    if (_pendingHouseholdExpenseOperations.contains(trimmedId)) {
      throw StateError('An operation is already in progress for this expense.');
    }

    var index = householdExpenses.indexWhere((e) => e.id == trimmedId);
    final HouseholdExpense existing;
    if (index != -1) {
      existing = householdExpenses[index];
    } else {
      final mIndex = _monthlyHouseholdExpenses.indexWhere(
        (e) => e.id == trimmedId,
      );
      if (mIndex != -1) {
        existing = _monthlyHouseholdExpenses[mIndex];
      } else {
        throw StateError('Household expense not found.');
      }
    }
    if (existing.isVoided) {
      throw StateError('Expense is already voided.');
    }

    final voidedLocal = existing.copyWith(
      isVoided: true,
      voidedAt: DateTime.now(),
      voidReason: trimmedReason,
    );

    final cloudWrite = !isDemoMode && isAuthenticated;
    if (!cloudWrite) {
      if (index != -1) {
        householdExpenses[index] = voidedLocal;
      }
      _monthlyHouseholdExpenses.removeWhere((e) => e.id == trimmedId);
      lastNotice = 'Household expense voided in demo mode.';
      cloudError = null;
      _isOffline = false;
      notifyListeners();
      return true;
    }

    _pendingHouseholdExpenseOperations.add(trimmedId);
    isCloudLoading = true;
    cloudError = null;
    notifyListeners();

    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;

    try {
      await firestoreService.voidHouseholdExpense(
        trimmedId,
        reason: trimmedReason,
      );

      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }

      final currentIndex = householdExpenses.indexWhere(
        (e) => e.id == trimmedId,
      );
      if (currentIndex != -1) {
        householdExpenses[currentIndex] = voidedLocal;
      }
      _monthlyHouseholdExpenses.removeWhere((e) => e.id == trimmedId);

      if (_loadedMonthlyExpensesYear != null &&
          _loadedMonthlyExpensesMonth != null) {
        try {
          final refreshed = await firestoreService
              .loadHouseholdExpensesForMonth(
                _loadedMonthlyExpensesYear!,
                _loadedMonthlyExpensesMonth!,
              );
          if (_isCurrentAuthenticatedSession(uid, authGeneration)) {
            _monthlyHouseholdExpenses
              ..clear()
              ..addAll(refreshed);
          }
        } catch (_) {
          // Fallback to in-memory removal
        }
      }

      lastNotice = 'Household expense voided in cloud.';
      cloudError = null;
      _isOffline = false;
      return true;
    } catch (error) {
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      if (_isNetworkError(error)) {
        _isOffline = true;
      }
      cloudError = error.toString();
      rethrow;
    } finally {
      _pendingHouseholdExpenseOperations.remove(trimmedId);
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> addExpense({
    required String title,
    required String category,
    required double amount,
  }) async {
    if (isCloudLoading || isSigningOut) return false;
    if (!amount.isFinite || amount <= 0) {
      const err = 'Expense amount must be a finite number greater than ₹0.';
      cloudError = err;
      lastNotice = err;
      notifyListeners();
      return false;
    }

    final normalizedTitle =
        title.trim().isEmpty ? 'Other expense' : title.trim();
    final cloudWrite = !isDemoMode && isAuthenticated;
    final pending = _retryableCloudExpense;
    final isRetry =
        cloudWrite &&
        pending != null &&
        pending.title == normalizedTitle &&
        pending.category == category &&
        pending.amount == amount;

    final DemoExpense expense;
    if (isRetry) {
      expense = pending;
    } else {
      expense = DemoExpense(
        id: cloudWrite ? firestoreService.newExpenseId() : '',
        title: normalizedTitle,
        category: category,
        amount: amount,
        createdAt: DateTime.now(),
      );
      if (cloudWrite) _retryableCloudExpense = expense;
    }

    if (!cloudWrite) {
      expenses.insert(0, expense);
      lastNotice = 'Expense recorded (demo).';
      _pushPage('expenseSaved');
      cloudError = null;
      _isOffline = false;
      notifyListeners();
      return true;
    }

    isCloudLoading = true;
    cloudError = null;
    notifyListeners();
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;

    try {
      await firestoreService.addExpense(expense);
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      if (!expenses.any((e) => e.id == expense.id)) {
        expenses.insert(0, expense);
      }
      if (identical(_retryableCloudExpense, expense)) {
        _retryableCloudExpense = null;
      }
      final isPending = firestoreService.isExpensePendingSync(expense.id);
      if (isPending) {
        lastNotice =
            'Expense saved offline. Pending synchronization when online.';
        _isOffline = true;
      } else {
        if (!lastNotice.contains('synchronized')) {
          lastNotice = 'Expense saved to cloud.';
        }
        if (!firestoreService.hasPendingWrites) {
          _isOffline = false;
        }
      }
      _pushPage('expenseSaved');
      cloudError = null;
      return true;
    } catch (e) {
      // A write from the previous account/session must not surface an error
      // into a demo session or a newly authenticated account.
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      if (e is ExpenseIdCollisionException &&
          identical(_retryableCloudExpense, expense)) {
        _retryableCloudExpense = null;
      }
      if (_isNetworkError(e)) {
        _isOffline = true;
      }
      // Keep the same expense ID for an identical retry after an ambiguous
      // acknowledgement, preventing duplicate ledger entries.
      cloudError = e.toString();
      lastNotice = 'Failed to record expense: $e';
      return false;
    } finally {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> toggleSavedShop(String name) async {
    if (isCloudLoading || isSigningOut) return false;
    final isCurrentlySaved = savedShops.contains(name);

    if (isDemoMode || !isAuthenticated) {
      if (isCurrentlySaved) {
        savedShops.remove(name);
        lastNotice = 'Removed from saved shops.';
      } else {
        savedShops.add(name);
        lastNotice = 'Shop saved.';
      }
      cloudError = null;
      _isOffline = false;
      notifyListeners();
      return true;
    }

    isCloudLoading = true;
    cloudError = null;
    notifyListeners();
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;

    try {
      if (isCurrentlySaved) {
        await firestoreService.removeSavedShop(name);
        if (uid == null ||
            !_isCurrentAuthenticatedSession(uid, authGeneration)) {
          return false;
        }
        savedShops.remove(name);
        lastNotice = 'Removed from saved shops.';
      } else {
        await firestoreService.saveShop(name);
        if (uid == null ||
            !_isCurrentAuthenticatedSession(uid, authGeneration)) {
          return false;
        }
        savedShops.add(name);
        lastNotice = 'Shop saved.';
      }
      cloudError = null;
      _isOffline = false;
      return true;
    } catch (e) {
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      cloudError = e.toString();
      lastNotice = 'Failed to update saved shop: $e';
      return false;
    } finally {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  void submitSupport() {
    supportReference =
        'PP-SUP-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}';
    _pushPage('supportSubmitted');
    notifyListeners();
  }

  Future<bool> updateProfile({
    required String name,
    required String email,
    required String location,
    String? mobileNumber,
    bool updateMobileNumber = false,
    String? successPage = 'customerProfile',
  }) async {
    if (isCloudLoading || isSigningOut) return false;
    final newName = name.trim().isEmpty ? customerName : name.trim();
    final newEmail = email.trim();
    final newCity = location.trim().isEmpty ? city : location.trim();
    final newMobile =
        updateMobileNumber
            ? (mobileNumber == null || mobileNumber.trim().isEmpty
                ? ''
                : formatPhoneNumber(mobileNumber))
            : profileMobileNumber;
    if (updateMobileNumber &&
        mobileNumber != null &&
        mobileNumber.trim().isNotEmpty &&
        newMobile == null) {
      cloudError = 'Enter a valid mobile number, including its country code.';
      notifyListeners();
      return false;
    }

    if (isDemoMode || !isAuthenticated) {
      customerName = newName;
      customerEmail = newEmail;
      city = newCity;
      if (updateMobileNumber) profileMobileNumber = newMobile ?? '';
      lastNotice = 'Profile updated (demo).';
      if (successPage != null) page = successPage;
      cloudError = null;
      _isOffline = false;
      notifyListeners();
      return true;
    }

    isCloudLoading = true;
    cloudError = null;
    notifyListeners();
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;

    try {
      await firestoreService.saveUserProfile(
        role: role,
        name: newName,
        email: newEmail,
        city: newCity,
        shopName: shopName,
        shopCategory: shopCategory,
        shopAddress: shopAddress,
        vendorName: vendorName,
        vendorCategory: vendorCategory,
        mobileNumber: updateMobileNumber ? newMobile : null,
        updateMobileNumber: updateMobileNumber,
        includeBusinessFields: false,
      );
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      customerName = newName;
      customerEmail = newEmail;
      city = newCity;
      if (updateMobileNumber) profileMobileNumber = newMobile ?? '';
      hasExistingCloudProfile = true;
      profileStatus = CloudProfileStatus.loaded;
      lastNotice = 'Profile updated in cloud.';
      if (successPage != null) page = successPage;
      cloudError = null;
      _isOffline = false;
      return true;
    } catch (e) {
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      cloudError = e.toString();
      lastNotice = 'Failed to update profile: $e';
      return false;
    } finally {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> updateShop({
    required String ownerName,
    required String name,
    required String category,
    required String address,
  }) async {
    if (isCloudLoading || isSigningOut) return false;
    final newOwnerName = ownerName.trim();
    if (newOwnerName.isEmpty) {
      cloudError =
          'Enter the owner/contact full name before saving the shop profile.';
      notifyListeners();
      return false;
    }
    final newShopName = name.trim().isEmpty ? shopName : name.trim();
    final newCategory = category;
    final newAddress = address.trim().isEmpty ? shopAddress : address.trim();

    if (isDemoMode || !isAuthenticated) {
      customerName = newOwnerName;
      shopName = newShopName;
      shopCategory = newCategory;
      shopAddress = newAddress;
      lastNotice = 'Shop updated (demo).';
      cloudError = null;
      _isOffline = false;
      notifyListeners();
      return true;
    }

    isCloudLoading = true;
    cloudError = null;
    notifyListeners();
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;

    try {
      await firestoreService.saveUserProfile(
        role: role,
        name: newOwnerName,
        email: customerEmail,
        city: city,
        shopName: newShopName,
        shopCategory: newCategory,
        shopAddress: newAddress,
        vendorName: vendorName,
        vendorCategory: vendorCategory,
      );
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      customerName = newOwnerName;
      shopName = newShopName;
      shopCategory = newCategory;
      shopAddress = newAddress;
      hasExistingCloudProfile = true;
      profileStatus = CloudProfileStatus.loaded;
      lastNotice = 'Shop profile updated in cloud.';
      cloudError = null;
      _isOffline = false;
      return true;
    } catch (e) {
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      cloudError = e.toString();
      lastNotice = 'Failed to update shop: $e';
      return false;
    } finally {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> updateVendor({
    required String ownerName,
    required String name,
    required String category,
  }) async {
    if (isCloudLoading || isSigningOut) return false;
    final newOwnerName = ownerName.trim();
    if (newOwnerName.isEmpty) {
      cloudError =
          'Enter the owner/contact full name before saving the vendor profile.';
      notifyListeners();
      return false;
    }
    final newVendorName = name.trim().isEmpty ? vendorName : name.trim();
    final newCategory = category;

    if (isDemoMode || !isAuthenticated) {
      customerName = newOwnerName;
      vendorName = newVendorName;
      vendorCategory = newCategory;
      lastNotice = 'Vendor updated (demo).';
      cloudError = null;
      _isOffline = false;
      notifyListeners();
      return true;
    }

    isCloudLoading = true;
    cloudError = null;
    notifyListeners();
    final uid = auth?.currentUser?.uid;
    final authGeneration = _authEventGeneration;

    try {
      await firestoreService.saveUserProfile(
        role: role,
        name: newOwnerName,
        email: customerEmail,
        city: city,
        shopName: shopName,
        shopCategory: shopCategory,
        shopAddress: shopAddress,
        vendorName: newVendorName,
        vendorCategory: newCategory,
      );
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      customerName = newOwnerName;
      vendorName = newVendorName;
      vendorCategory = newCategory;
      hasExistingCloudProfile = true;
      profileStatus = CloudProfileStatus.loaded;
      lastNotice = 'Vendor profile updated in cloud.';
      cloudError = null;
      _isOffline = false;
      return true;
    } catch (e) {
      if (uid == null || !_isCurrentAuthenticatedSession(uid, authGeneration)) {
        return false;
      }
      cloudError = e.toString();
      lastNotice = 'Failed to update vendor: $e';
      return false;
    } finally {
      if (uid != null && _isCurrentAuthenticatedSession(uid, authGeneration)) {
        isCloudLoading = false;
        notifyListeners();
      }
    }
  }

  void setNotificationsEnabled(bool value) {
    notificationsEnabled = value;
    notifyListeners();
  }

  void setSpendingSummaryEnabled(bool value) {
    spendingSummaryEnabled = value;
    notifyListeners();
  }

  void setProductUpdatesEnabled(bool value) {
    productUpdatesEnabled = value;
    notifyListeners();
  }

  void setLanguage(String value) {
    language = value;
    notifyListeners();
  }

  String? formatPhoneNumber(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // Allow digits, spaces, hyphens, parentheses and one leading + only.
    if (!RegExp(r'^\+?[\d\s\-()]+$').hasMatch(trimmed)) {
      return null;
    }

    var cleaned = trimmed.replaceAll(RegExp(r'[\s\-()]'), '');

    if (cleaned.startsWith('+')) {
      final digitsOnly = cleaned.substring(1);

      if (!RegExp(r'^[1-9]\d{6,14}$').hasMatch(digitsOnly)) {
        return null;
      }

      if (digitsOnly.startsWith('91')) {
        var indianMobile = digitsOnly.substring(2);
        if (indianMobile.startsWith('0') && indianMobile.length == 11) {
          indianMobile = indianMobile.substring(1);
        }

        if (!RegExp(r'^[6-9]\d{9}$').hasMatch(indianMobile)) {
          return null;
        }

        return '+91$indianMobile';
      }

      return '+$digitsOnly';
    }
    if (cleaned.startsWith('0') && cleaned.length == 11) {
      cleaned = cleaned.substring(1);
    }

    if (RegExp(r'^[6-9]\d{9}$').hasMatch(cleaned)) {
      return '+91$cleaned';
    }

    return null;
  }

  Future<void> sendPhoneOtp({
    required String rawPhone,
    required VoidCallback onSuccessCodeSent,
    required void Function(String error) onError,
    bool isResend = false,
  }) async {
    if (isPhoneAuthLoading) return;
    if (shouldBlockPhoneAuthentication) {
      final error =
          authenticationCleanupStatus ??
          'Please wait for the previous sign-in cleanup to finish.';
      phoneAuthError = error;
      notifyListeners();
      onError(error);
      return;
    }
    final remaining = otpCooldownSecondsRemaining;
    if (remaining > 0) {
      final err = 'Please wait ${remaining}s before requesting another OTP.';
      phoneAuthError = err;
      notifyListeners();
      onError(err);
      return;
    }

    final formatted = formatPhoneNumber(rawPhone);
    if (formatted == null) {
      const err =
          'Please enter a valid 10-digit mobile number (e.g. 9876543210 or +919876543210).';
      phoneAuthError = err;
      notifyListeners();
      onError(err);
      return;
    }

    isPhoneAuthLoading = true;
    phoneAuthError = null;
    notifyListeners();
    if (!await beginAuthentication(method: SignInMethod.phone)) {
      isPhoneAuthLoading = false;
      final err =
          signOutError ??
          'Another sign-in is already in progress. Please finish it or retry.';
      phoneAuthError = err;
      notifyListeners();
      onError(err);
      return;
    }
    final authAttemptGeneration = ++_sessionGeneration;

    phoneNumber = formatted;
    lastAuthErrorCode = null;
    notifyListeners();

    try {
      if (auth == null) {
        throw Exception('FirebaseAuth instance not available.');
      }
      await auth!.verifyPhoneNumber(
        phoneNumber: formatted,
        timeout: const Duration(seconds: 60),
        forceResendingToken: isResend ? resendToken : null,
        verificationCompleted: (PhoneAuthCredential credential) async {
          if (!_isCurrentAuthenticationGeneration(authAttemptGeneration)) {
            return;
          }
          Future<UserCredential>? pending;
          try {
            if (_pendingCredentialSignIn != null) return;
            isPhoneAuthLoading = true;
            notifyListeners();
            pending = auth!.signInWithCredential(credential);
            _pendingCredentialSignIn = pending;
            await pending;
            if (!_isCurrentAuthenticationGeneration(authAttemptGeneration)) {
              return;
            }
            isPhoneAuthLoading = false;
            phoneAuthError = null;
            notifyListeners();
          } catch (e) {
            if (!_isCurrentAuthenticationGeneration(authAttemptGeneration)) {
              return;
            }
            isPhoneAuthLoading = false;
            final err = _mapAuthException(e);
            phoneAuthError = err;
            notifyListeners();
            onError(err);
          } finally {
            if (identical(_pendingCredentialSignIn, pending)) {
              _pendingCredentialSignIn = null;
            }
          }
        },
        verificationFailed: (FirebaseAuthException e) {
          if (!_isCurrentAuthenticationGeneration(authAttemptGeneration)) {
            return;
          }
          isPhoneAuthLoading = false;
          final err = _mapAuthException(e);
          phoneAuthError = err;
          notifyListeners();
          onError(err);
        },
        codeSent: (String verId, int? forceResendingToken) {
          if (!_isCurrentAuthenticationGeneration(authAttemptGeneration)) {
            return;
          }
          verificationId = verId;
          resendToken = forceResendingToken;
          lastOtpSentAt = DateTime.now();
          isPhoneAuthLoading = false;
          phoneAuthError = null;
          notifyListeners();
          onSuccessCodeSent();
        },
        codeAutoRetrievalTimeout: (String verId) {
          if (!_isCurrentAuthenticationGeneration(authAttemptGeneration)) {
            return;
          }
          verificationId = verId;
        },
      );
    } catch (e) {
      if (!_isCurrentAuthenticationGeneration(authAttemptGeneration)) return;
      isPhoneAuthLoading = false;
      final err = _mapAuthException(e);
      phoneAuthError = err;
      notifyListeners();
      onError(err);
    }
  }

  Future<void> verifySmsCode({
    required String smsCode,
    required void Function(String error) onError,
  }) async {
    if (shouldBlockPhoneAuthentication) {
      final error =
          authenticationCleanupStatus ??
          'Please wait for the previous sign-in cleanup to finish.';
      phoneAuthError = error;
      notifyListeners();
      onError(error);
      return;
    }
    if (isPhoneAuthLoading || _pendingCredentialSignIn != null) return;
    final cleanCode = smsCode.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(cleanCode)) {
      const err = 'Please enter a valid 6-digit OTP.';
      phoneAuthError = err;
      notifyListeners();
      onError(err);
      return;
    }

    if (verificationId.isEmpty) {
      const err = 'Verification session expired. Please request a new OTP.';
      phoneAuthError = err;
      notifyListeners();
      onError(err);
      return;
    }

    isPhoneAuthLoading = true;
    phoneAuthError = null;
    notifyListeners();
    if (!await beginAuthentication(method: SignInMethod.phone)) {
      isPhoneAuthLoading = false;
      final err =
          signOutError ??
          'Another sign-in is already in progress. Please finish it or retry.';
      phoneAuthError = err;
      notifyListeners();
      onError(err);
      return;
    }
    final authAttemptGeneration = _sessionGeneration;

    lastAuthErrorCode = null;
    notifyListeners();

    Future<UserCredential>? pending;
    try {
      if (auth == null) {
        throw Exception('FirebaseAuth instance not available.');
      }
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode: cleanCode,
      );
      pending = auth!.signInWithCredential(credential);
      _pendingCredentialSignIn = pending;
      await pending;
      if (!_isCurrentAuthenticationGeneration(authAttemptGeneration)) return;
      isPhoneAuthLoading = false;
      phoneAuthError = null;
      // The auth-state listener owns profile loading and routing. Waiting here
      // would start a duplicate Firestore read and create competing route changes.
      notifyListeners();
    } catch (e) {
      if (!_isCurrentAuthenticationGeneration(authAttemptGeneration)) return;
      isPhoneAuthLoading = false;
      final err = _mapAuthException(e);
      phoneAuthError = err;
      notifyListeners();
      onError(err);
    } finally {
      if (identical(_pendingCredentialSignIn, pending)) {
        _pendingCredentialSignIn = null;
      }
    }
  }

  bool _isCurrentAuthenticationGeneration(int generation) =>
      !_disposed &&
      generation == _sessionGeneration &&
      !_explicitDemoSession &&
      !isDemoMode;

  String _mapAuthException(dynamic e) {
    if (e is FirebaseAuthException) {
      lastAuthErrorCode = e.code;
      switch (e.code) {
        case 'invalid-phone-number':
          return 'The phone number entered is invalid. Please check the number and try again.';
        case 'quota-exceeded':
          return 'SMS quota for this project has been exceeded. Please try again later.';
        case 'too-many-requests':
          return 'Too many requests from this device. Please try again later.';
        case 'network-request-failed':
          return 'Network error. Please check your internet connection.';
        case 'invalid-verification-code':
          return 'Invalid OTP entered. Please check and try again.';
        case 'invalid-verification-id':
          return 'Verification session expired. Please request a new OTP.';
        case 'session-expired':
          return 'OTP has expired. Please request a new OTP.';
        case 'user-disabled':
          return 'This user account has been disabled.';
        case 'operation-not-allowed':
          return 'Phone authentication is not enabled in Firebase Console.';
        case 'app-not-authorized':
          return 'Device app verification failed. Please ensure the app is installed from an authorized source with valid signing certificates registered in Firebase.';
        case 'captcha-check-failed':
          return 'reCAPTCHA verification failed or was cancelled. Please try again.';
        case 'missing-client-identifier':
          return 'Device verification could not be completed. Ensure Google Play Services are available and up to date.';
        case 'invalid-app-credential':
          return 'App verification failed. Please verify that your app is up to date and try again.';
        case 'billing-not-enabled':
          return 'SMS service is currently unavailable for this project. Please contact support.';
        default:
          if (e.message != null && e.message!.isNotEmpty) {
            return e.message!;
          }
          return 'Authentication failed (${e.code}). Please try again.';
      }
    }
    return e.toString();
  }

  @visibleForTesting
  String mapAuthException(dynamic e) => _mapAuthException(e);

  DeletionAuthProvider get deletionAuthProvider {
    if (isDemoMode || _explicitDemoSession) {
      return DeletionAuthProvider.unsupported;
    }
    final user = auth?.currentUser;
    if (user == null) return DeletionAuthProvider.unsupported;

    final providers = user.providerData.map((p) => p.providerId).toSet();
    final phone = user.phoneNumber?.trim() ?? '';
    final hasPhone =
        phone.isNotEmpty || providers.contains(PhoneAuthProvider.PROVIDER_ID);
    final hasGoogle = providers.contains(GoogleAuthProvider.PROVIDER_ID);

    if (user.providerData.isNotEmpty) {
      final primary = user.providerData.first.providerId;
      if (primary == GoogleAuthProvider.PROVIDER_ID) {
        return DeletionAuthProvider.google;
      }
      if (primary == PhoneAuthProvider.PROVIDER_ID && hasPhone) {
        return DeletionAuthProvider.phone;
      }
    }

    if (hasGoogle && !hasPhone) {
      return DeletionAuthProvider.google;
    }
    if (hasPhone) {
      return DeletionAuthProvider.phone;
    }
    if (hasGoogle) {
      return DeletionAuthProvider.google;
    }
    return DeletionAuthProvider.unsupported;
  }

  Future<bool> sendDeletionReauthOtp({
    void Function(String verificationId)? onCodeSent,
    void Function(String error)? onError,
  }) async {
    if (isDemoMode || _explicitDemoSession) {
      deletionError =
          'Account deletion is not supported in Demo Mode. Reset demo data locally instead.';
      notifyListeners();
      onError?.call(deletionError!);
      return false;
    }

    final user = auth?.currentUser;
    if (user == null) {
      deletionError = 'You must be signed in to request account deletion.';
      notifyListeners();
      onError?.call(deletionError!);
      return false;
    }

    final targetPhone = user.phoneNumber?.trim() ?? '';
    if (targetPhone.isEmpty) {
      deletionError =
          'No verified phone number found on account to re-authenticate.';
      notifyListeners();
      onError?.call(deletionError!);
      return false;
    }

    final uid = user.uid;
    final authGeneration = _authEventGeneration;

    deletionError = null;
    notifyListeners();

    final completer = Completer<bool>();

    bool isCurrentSession() =>
        !_disposed && _isCurrentAuthenticatedSession(uid, authGeneration);

    try {
      await auth!.verifyPhoneNumber(
        phoneNumber: targetPhone,
        timeout: const Duration(seconds: 60),
        forceResendingToken: deletionResendToken,
        verificationCompleted: (PhoneAuthCredential credential) async {
          if (!isCurrentSession()) {
            if (!completer.isCompleted) completer.complete(false);
            return;
          }
          try {
            await user.reauthenticateWithCredential(credential);
            if (!isCurrentSession()) {
              if (!completer.isCompleted) completer.complete(false);
              return;
            }
            if (!completer.isCompleted) completer.complete(true);
          } on FirebaseAuthException catch (e) {
            if (!isCurrentSession()) {
              if (!completer.isCompleted) completer.complete(false);
              return;
            }
            deletionError =
                e.message ??
                'SMS auto-verification failed. Please try again.';
            notifyListeners();
            try {
              onError?.call(deletionError!);
              if (!completer.isCompleted) completer.complete(false);
            } catch (err, st) {
              if (!completer.isCompleted) completer.completeError(err, st);
            }
          } catch (e) {
            if (!isCurrentSession()) {
              if (!completer.isCompleted) completer.complete(false);
              return;
            }
            deletionError = 'SMS auto-verification failed: $e';
            notifyListeners();
            try {
              onError?.call(deletionError!);
              if (!completer.isCompleted) completer.complete(false);
            } catch (err, st) {
              if (!completer.isCompleted) completer.completeError(err, st);
            }
          }
        },
        verificationFailed: (FirebaseAuthException e) {
          if (!isCurrentSession()) {
            if (!completer.isCompleted) completer.complete(false);
            return;
          }
          deletionError =
              e.message ?? 'SMS verification failed. Check phone connection.';
          notifyListeners();
          try {
            onError?.call(deletionError!);
            if (!completer.isCompleted) completer.complete(false);
          } catch (err, st) {
            if (!completer.isCompleted) completer.completeError(err, st);
          }
        },
        codeSent: (String vId, int? resendToken) {
          if (!isCurrentSession()) {
            if (!completer.isCompleted) completer.complete(false);
            return;
          }
          deletionVerificationId = vId;
          deletionResendToken = resendToken;
          notifyListeners();
          try {
            onCodeSent?.call(vId);
            if (!completer.isCompleted) completer.complete(true);
          } catch (err, st) {
            if (!completer.isCompleted) completer.completeError(err, st);
          }
        },
        codeAutoRetrievalTimeout: (String vId) {
          if (!isCurrentSession()) return;
          deletionVerificationId = vId;
        },
      );
    } catch (e) {
      if (!isCurrentSession()) return false;
      deletionError = 'Failed to send verification SMS: $e';
      notifyListeners();
      onError?.call(deletionError!);
      return false;
    }

    return completer.future;
  }

  Future<bool> deleteAccountWithGoogle({
    bool skipFreshnessCheckForTest = false,
  }) async {
    if (isDemoMode || _explicitDemoSession) {
      deletionError =
          'Demo mode sessions cannot perform server-side account deletion.';
      notifyListeners();
      return false;
    }

    final user = auth?.currentUser;
    if (user == null) {
      deletionError = 'You must be signed in to delete your account.';
      notifyListeners();
      return false;
    }

    final hasGoogle = user.providerData.any(
      (p) => p.providerId == GoogleAuthProvider.PROVIDER_ID,
    );
    if (!hasGoogle) {
      deletionError =
          'Google re-authentication is not available for this account.';
      notifyListeners();
      return false;
    }

    if (isDeletingAccount) return false;

    isDeletingAccount = true;
    deletionError = null;
    notifyListeners();

    try {
      final idToken = await googleSignInService.authenticate();
      if (idToken == null) {
        // User cancelled account selection; leave account untouched.
        return false;
      }

      if (idToken.trim().isEmpty) {
        deletionError =
            'Google re-authentication could not obtain a valid token. Please try again.';
        return false;
      }

      final credential = GoogleAuthProvider.credential(idToken: idToken);
      await user.reauthenticateWithCredential(credential);

      return await _completeAccountDeletion(
        user,
        skipFreshnessCheckForTest: skipFreshnessCheckForTest,
      );
    } on FirebaseAuthException catch (e) {
      deletionError =
          e.message ?? 'Google re-authentication failed. Please try again.';
      return false;
    } catch (e) {
      deletionError = 'Account deletion failed: $e';
      return false;
    } finally {
      isDeletingAccount = false;
      notifyListeners();
    }
  }

  Future<bool> deleteAccountWithOtp(
    String smsCode, {
    bool skipFreshnessCheckForTest = false,
  }) async {
    if (isDemoMode || _explicitDemoSession) {
      deletionError =
          'Demo mode sessions cannot perform server-side account deletion.';
      notifyListeners();
      return false;
    }

    final user = auth?.currentUser;
    if (user == null) {
      deletionError = 'You must be signed in to delete your account.';
      notifyListeners();
      return false;
    }

    if (deletionVerificationId == null || deletionVerificationId!.isEmpty) {
      deletionError = 'Please request an SMS verification code first.';
      notifyListeners();
      return false;
    }

    if (isDeletingAccount) return false;

    isDeletingAccount = true;
    deletionError = null;
    notifyListeners();

    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: deletionVerificationId!,
        smsCode: smsCode.trim(),
      );
      await user.reauthenticateWithCredential(credential);

      return await _completeAccountDeletion(
        user,
        skipFreshnessCheckForTest: skipFreshnessCheckForTest,
      );
    } on FirebaseAuthException catch (e) {
      deletionError =
          e.message ??
          'SMS re-authentication failed. Check your code and try again.';
      return false;
    } catch (e) {
      deletionError = 'Account deletion failed: $e';
      return false;
    } finally {
      isDeletingAccount = false;
      notifyListeners();
    }
  }

  Future<bool> _completeAccountDeletion(
    User user, {
    bool skipFreshnessCheckForTest = false,
  }) async {
    final deletionResult = await accountDeletionService.invokeDeletion(
      skipFreshnessCheckForTest: skipFreshnessCheckForTest,
    );
    if (deletionResult['success'] != true ||
        deletionResult['completed'] != true) {
      deletionError =
          deletionResult['leaseActive'] == true
              ? 'Account deletion is already in progress. Keep your session active and try again shortly.'
              : 'The account deletion service has not confirmed completion. Your session is still active; retry after checking the account status.';
      return false;
    }

    _clearCloudAccountState();
    try {
      if (_profilePhotoStore != null || profilePhotoPath != null) {
        await profilePhotoStore.clear(user.uid);
      }
    } catch (_) {}
    try {
      await firestoreService.firestore.clearPersistence();
    } catch (_) {}

    try {
      await _signOutGoogleProviderIfNeeded(user);
      await auth?.signOut();
    } catch (_) {}

    _restoreDemoState();
    isDemoMode = true;
    deletionVerificationId = null;
    deletionResendToken = null;
    deletionSuccessMessage =
        'Your account and personal data have been permanently deleted.';
    _navigationStack.clear();
    page = 'splash';
    return true;
  }

  void resetDemoData() {
    _restoreDemoState();
    deletionError = null;
    deletionSuccessMessage = 'Demo records reset to default state.';
    notifyListeners();
  }
}
