import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/state/app_state.dart';
import 'core/notifications/notification_service.dart';
import 'app_check_activation.dart';
import 'firebase_options.dart';
import 'core/monitoring/telemetry.dart';
import 'features/auth/presentation/auth_screens.dart';
import 'features/app_update/presentation/app_update_manager.dart';
import 'features/app_update/presentation/app_update_screen.dart';
import 'features/settings/presentation/common_screens.dart';
import 'features/customer/presentation/customer_screens.dart';
import 'features/receipts/presentation/receipt_claim_screens.dart';
import 'features/shop_owner/presentation/shop_screens.dart';
import 'features/street_vendor/presentation/vendor_screens.dart';
import 'shared/theme/theme.dart';
import 'shared/widgets/ui.dart';

const bool kUseFirebaseEmulator = bool.fromEnvironment(
  'PP_USE_FIREBASE_EMULATOR',
);

@visibleForTesting
bool shouldUseFirebaseEmulator({
  required bool debugMode,
  required bool flagEnabled,
}) => debugMode && flagEnabled;

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SharedPreferences? prefs;
  try {
    prefs = await SharedPreferences.getInstance();
  } catch (e) {
    debugPrint('Could not initialize SharedPreferences: $e');
  }
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  if (shouldUseFirebaseEmulator(
    debugMode: kDebugMode,
    flagEnabled: kUseFirebaseEmulator,
  )) {
    FirebaseFirestore.instance.useFirestoreEmulator('10.0.2.2', 8088);
    await FirebaseAuth.instance.useAuthEmulator('10.0.2.2', 9099);
  }
  final appCheckProviders = appCheckProvidersFor(debugMode: kDebugMode);
  await activateAppCheckSafely(
    activate:
        () => FirebaseAppCheck.instance.activate(
          androidProvider: appCheckProviders.android,
          appleProvider: appCheckProviders.apple,
        ),
    debugMode: kDebugMode,
    debugLog: debugPrint,
  );
  final telemetryInitialized = await TelemetryService.instance.initialize(
    telemetryEnabled: kTelemetryDefaultEnabled,
    debugLog: debugPrint,
  );
  if (telemetryInitialized && kTelemetryDefaultEnabled) {
    TelemetryService.instance.setupErrorHandlers(telemetryEnabled: true);
  }
  runApp(ParchiPocketApp(prefs: prefs));
}

class ParchiPocketApp extends StatefulWidget {
  const ParchiPocketApp({
    super.key,
    this.prefs,
    this.appState,
    this.updateManager,
  });

  final SharedPreferences? prefs;
  final AppState? appState;
  final AppUpdateManager? updateManager;

  @override
  State<ParchiPocketApp> createState() => _ParchiPocketAppState();
}

class _ParchiPocketAppState extends State<ParchiPocketApp>
    with WidgetsBindingObserver {
  String? _pendingNotificationRoute;

  late final NotificationService _notificationService = NotificationService(
    onNavigate: (route) {
      final safeRoute = NotificationService.sanitizeRoute(route);
      if (safeRoute == null) return;
      if (state.isAuthenticated && !state.isDemoMode) {
        _pendingNotificationRoute = null;
        state.go(safeRoute);
      } else {
        _pendingNotificationRoute = safeRoute;
      }
    },
  );
  late final AppState state =
      widget.appState ??
      AppState(prefs: widget.prefs, notificationService: _notificationService);
  late final AppUpdateManager updateManager =
      widget.updateManager ??
      AppUpdateManager.forAndroid(preferences: widget.prefs);

  void _flushPendingNotificationRoute() {
    final pending = _pendingNotificationRoute;
    if (pending != null && state.isAuthenticated && !state.isDemoMode) {
      _pendingNotificationRoute = null;
      state.go(pending);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    state.addListener(_flushPendingNotificationRoute);
    unawaited(_notificationService.initialize());
  }

  @override
  void dispose() {
    state.removeListener(_flushPendingNotificationRoute);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_notificationService.dispose());
    if (widget.updateManager == null) updateManager.dispose();
    if (widget.appState == null) state.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycleState) {
    if (lifecycleState == AppLifecycleState.resumed) {
      unawaited(updateManager.onAppResumed());
      if (state.isAuthenticated && !state.isDemoMode) {
        state.refreshHouseholdExpenses();
      }
    }
  }

  Widget _screenForCurrentPage() {
    if (state.isAuthenticated &&
        !state.isDemoMode &&
        !state.hasSelectedLanguage &&
        (state.page == 'customerHome' || state.page == 'customerSetup')) {
      return LanguageScreen(state: state);
    }
    return switch (state.page) {
      'authLoading' => AuthSessionLoadingScreen(state: state),
      'profileLoadError' => ProfileLoadErrorScreen(state: state),
      'splash' => SplashScreen(state: state),
      'login' => LoginScreen(state: state),
      'phoneLogin' => PhoneLoginScreen(state: state),
      'verifyOtp' => OtpScreen(state: state),
      'roleSelection' => RoleSelectionScreen(state: state),
      'customerSetup' => CustomerSetupScreen(state: state),
      'shopSetup' => ShopSetupScreen(state: state),
      'vendorSetup' => VendorSetupScreen(state: state),
      'customerHome' => CustomerHomeScreen(state: state),
      'householdExpenses' => HouseholdExpensesScreen(state: state),
      'householdExpenseEntry' => HouseholdExpenseEntryScreen(state: state),
      'householdExpenseEntryManual' => HouseholdExpenseEntryScreen(
        state: state,
        initialMode: 'manual',
      ),
      'bills' => BillsScreen(state: state),
      'billDetail' => BillDetailScreen(state: state),
      'scan' => ScanBillScreen(state: state),
      'issueReceiptClaim' => ReceiptClaimIssueScreen(state: state),
      'insights' => InsightsScreen(state: state),
      'nearbyShops' => NearbyShopsScreen(state: state),
      'shopDetails' => ShopDetailsScreen(state: state),
      'savedShops' => SavedShopsScreen(state: state),
      'customerProfile' => CustomerProfileScreen(state: state),
      'editProfile' => EditProfileScreen(state: state),
      'shopHome' => ShopHomeScreen(state: state),
      'createBill' => CreateBillScreen(state: state),
      'receipt' => ReceiptScreen(state: state),
      'billHistory' => BillHistoryScreen(state: state),
      'expenses' => ExpensesScreen(state: state),
      'expenseSaved' => ExpenseSavedScreen(state: state),
      'udhaar' => UdhaarScreen(state: state),
      'confirmSettlement' => ConfirmSettlementScreen(state: state),
      'salesReports' => SalesReportsScreen(state: state),
      'exportPreview' => ExportReportPreviewScreen(state: state),
      'customers' => CustomerDirectoryScreen(state: state),
      'printerSettings' => PrinterSettingsScreen(state: state),
      'printerTest' => PrinterTestScreen(state: state),
      'vendorHome' => VendorHomeScreen(state: state),
      'vendorBill' => CreateBillScreen(state: state, vendorMode: true),
      'vendorReceipt' => ReceiptScreen(state: state, vendorMode: true),
      'vendorSales' => VendorSalesScreen(state: state),
      'vendorProfile' => VendorProfileScreen(state: state),
      'settings' => SettingsScreen(state: state),
      'appUpdates' => AppUpdateScreen(state: state, manager: updateManager),
      'shopSettings' => ShopSettingsScreen(state: state),
      'notifications' => NotificationsScreen(
        state: state,
        notificationService: _notificationService,
      ),
      'help' => HelpScreen(state: state),
      'faqs' => FaqScreen(state: state),
      'support' => SupportScreen(state: state),
      'supportSubmitted' => SupportSubmittedScreen(state: state),
      'shareReceipt' => ShareReceiptScreen(state: state),
      'sharePreview' => SharePreviewScreen(state: state),
      'logout' => LogoutScreen(state: state),
      'privacy' => PrivacyScreen(state: state),
      'deleteReview' => DeleteAccountReviewScreen(state: state),
      'deleteConfirm' => DeleteAccountConfirmScreen(state: state),
      'language' => LanguageScreen(state: state),
      'about' => AboutScreen(state: state),
      'search' => SearchScreen(state: state),
      _ => SplashScreen(state: state),
    };
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: state,
    builder:
        (context, _) => MaterialApp(
          title: 'ParchiPocket',
          debugShowCheckedModeBanner: false,
          theme: buildPpTheme(),
          darkTheme: buildPpDarkTheme(),
          themeMode: state.themeMode,
          locale: Locale(state.localeCode),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AnimatedBuilder(
            animation: updateManager,
            builder:
                (context, _) => AppBackNavigationHandler(
                  state: state,
                  blockBack:
                      state.page == 'appUpdates' &&
                      updateManager.isMandatoryUpdate,
                  child: AppUpdatePromptHost(
                    manager: updateManager,
                    navigationReady:
                        state.page != 'splash' && state.page != 'authLoading',
                    isOnUpdateScreen: state.page == 'appUpdates',
                    onOpenUpdates: () => state.go('appUpdates'),
                    child: _screenForCurrentPage(),
                  ),
                ),
          ),
        ),
  );
}
