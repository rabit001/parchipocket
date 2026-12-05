import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_hi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('hi'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'ParchiPocket'**
  String get appTitle;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navDailyLog.
  ///
  /// In en, this message translates to:
  /// **'Daily Log'**
  String get navDailyLog;

  /// No description provided for @navInsights.
  ///
  /// In en, this message translates to:
  /// **'Insights'**
  String get navInsights;

  /// No description provided for @navBills.
  ///
  /// In en, this message translates to:
  /// **'Bills'**
  String get navBills;

  /// No description provided for @navProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get navProfile;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @chooseLanguageTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose your language'**
  String get chooseLanguageTitle;

  /// No description provided for @chooseLanguageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'You can change this anytime in Profile → Settings.'**
  String get chooseLanguageSubtitle;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageHindi.
  ///
  /// In en, this message translates to:
  /// **'हिन्दी (Hindi)'**
  String get languageHindi;

  /// No description provided for @continueLabel.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueLabel;

  /// No description provided for @saveLabel.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get saveLabel;

  /// No description provided for @cancelLabel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancelLabel;

  /// No description provided for @retryLabel.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retryLabel;

  /// No description provided for @submitLabel.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get submitLabel;

  /// No description provided for @confirmLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirmLabel;

  /// No description provided for @closeLabel.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get closeLabel;

  /// No description provided for @logoutLabel.
  ///
  /// In en, this message translates to:
  /// **'Logout'**
  String get logoutLabel;

  /// No description provided for @languageSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get languageSettingsTitle;

  /// No description provided for @notificationsSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notificationsSettingsTitle;

  /// No description provided for @privacySecurityTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy & Security'**
  String get privacySecurityTitle;

  /// No description provided for @helpSupportTitle.
  ///
  /// In en, this message translates to:
  /// **'Help & Support'**
  String get helpSupportTitle;

  /// No description provided for @appInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'App Information'**
  String get appInfoTitle;

  /// No description provided for @appVersionLabel.
  ///
  /// In en, this message translates to:
  /// **'App Version'**
  String get appVersionLabel;

  /// No description provided for @notificationPermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'Stay updated with ParchiPocket'**
  String get notificationPermissionTitle;

  /// No description provided for @notificationPermissionBody.
  ///
  /// In en, this message translates to:
  /// **'Enable notifications for bill updates, payment reminders, monthly summaries, budget alerts, and security notices.'**
  String get notificationPermissionBody;

  /// No description provided for @notificationPermissionAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow Notifications'**
  String get notificationPermissionAllow;

  /// No description provided for @notificationPermissionNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not Now'**
  String get notificationPermissionNotNow;

  /// No description provided for @notificationPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Notifications are disabled. You can enable them in system settings.'**
  String get notificationPermissionDenied;

  /// No description provided for @notifCatBillsExpenses.
  ///
  /// In en, this message translates to:
  /// **'Bill & Expense Updates'**
  String get notifCatBillsExpenses;

  /// No description provided for @notifCatPaymentReminders.
  ///
  /// In en, this message translates to:
  /// **'Payment Reminders'**
  String get notifCatPaymentReminders;

  /// No description provided for @notifCatMonthlySummaries.
  ///
  /// In en, this message translates to:
  /// **'Monthly Summaries'**
  String get notifCatMonthlySummaries;

  /// No description provided for @notifCatBudgetAlerts.
  ///
  /// In en, this message translates to:
  /// **'Budget Alerts'**
  String get notifCatBudgetAlerts;

  /// No description provided for @notifCatSecurity.
  ///
  /// In en, this message translates to:
  /// **'Account & Security'**
  String get notifCatSecurity;

  /// No description provided for @notifCatAppUpdates.
  ///
  /// In en, this message translates to:
  /// **'App Updates'**
  String get notifCatAppUpdates;

  /// No description provided for @privacyPolicyTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get privacyPolicyTitle;

  /// No description provided for @termsConditionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Terms & Conditions'**
  String get termsConditionsTitle;

  /// No description provided for @consentTelemetryTitle.
  ///
  /// In en, this message translates to:
  /// **'Optional Diagnostics & Telemetry'**
  String get consentTelemetryTitle;

  /// No description provided for @consentTelemetryDesc.
  ///
  /// In en, this message translates to:
  /// **'Share anonymized crash and performance diagnostics to help improve ParchiPocket.'**
  String get consentTelemetryDesc;

  /// No description provided for @consentNotificationsDesc.
  ///
  /// In en, this message translates to:
  /// **'Notification permission is managed separately and can be changed anytime.'**
  String get consentNotificationsDesc;

  /// No description provided for @consentWithdrawnNotice.
  ///
  /// In en, this message translates to:
  /// **'Optional consent withdrawn.'**
  String get consentWithdrawnNotice;

  /// No description provided for @supportSubmitConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Submit to Public GitHub Issues?'**
  String get supportSubmitConfirmTitle;

  /// No description provided for @supportSubmitConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Your report (without auth tokens or passwords) will be posted to the public ParchiPocket GitHub issue tracker.'**
  String get supportSubmitConfirmBody;

  /// No description provided for @supportIssueTitle.
  ///
  /// In en, this message translates to:
  /// **'Issue Title'**
  String get supportIssueTitle;

  /// No description provided for @supportIssueCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get supportIssueCategory;

  /// No description provided for @supportIssueDescription.
  ///
  /// In en, this message translates to:
  /// **'Detailed Description'**
  String get supportIssueDescription;

  /// No description provided for @supportContactOptional.
  ///
  /// In en, this message translates to:
  /// **'Contact Info (Optional)'**
  String get supportContactOptional;

  /// No description provided for @supportAttachScreenshot.
  ///
  /// In en, this message translates to:
  /// **'Attach Screenshot (Optional)'**
  String get supportAttachScreenshot;

  /// No description provided for @supportValidationError.
  ///
  /// In en, this message translates to:
  /// **'Please enter a title and detailed description.'**
  String get supportValidationError;

  /// No description provided for @supportSuccessPrefix.
  ///
  /// In en, this message translates to:
  /// **'Issue created: #'**
  String get supportSuccessPrefix;

  /// No description provided for @insightsMonthlyTitle.
  ///
  /// In en, this message translates to:
  /// **'Monthly Insights'**
  String get insightsMonthlyTitle;

  /// No description provided for @insightsIncome.
  ///
  /// In en, this message translates to:
  /// **'Total Income'**
  String get insightsIncome;

  /// No description provided for @insightsExpenses.
  ///
  /// In en, this message translates to:
  /// **'Total Expenses'**
  String get insightsExpenses;

  /// No description provided for @insightsBalance.
  ///
  /// In en, this message translates to:
  /// **'Net Balance'**
  String get insightsBalance;

  /// No description provided for @insightsBillCount.
  ///
  /// In en, this message translates to:
  /// **'Bills'**
  String get insightsBillCount;

  /// No description provided for @insightsCategoryBreakdown.
  ///
  /// In en, this message translates to:
  /// **'Category Breakdown'**
  String get insightsCategoryBreakdown;

  /// No description provided for @insightsMonthlyTrend.
  ///
  /// In en, this message translates to:
  /// **'Monthly Spending Trend'**
  String get insightsMonthlyTrend;

  /// No description provided for @insightsEmptyMonth.
  ///
  /// In en, this message translates to:
  /// **'No transactions recorded for this month.'**
  String get insightsEmptyMonth;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'hi'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'hi':
      return AppLocalizationsHi();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
