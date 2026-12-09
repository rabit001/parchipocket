part of '../common_screens.dart';

class LogoutScreen extends StatelessWidget {
  const LogoutScreen({super.key, required this.state});
  final AppState state;
  @override
  Widget build(BuildContext context) => PpScaffold(
    state: state,
    title: 'Log out',
    backTo:
        state.role == UserRole.customer
            ? 'settings'
            : state.role == UserRole.shopOwner
            ? 'shopSettings'
            : 'vendorProfile',
    body: ListView(
      children: <Widget>[
        const SizedBox(height: 25),
        Center(
          child: CircleAvatar(
            radius: 35,
            backgroundColor: PpThemeColors.of(context).soft,
            child: Icon(
              Icons.logout,
              color: PpThemeColors.of(context).accentText,
              size: 32,
            ),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Log out of ParchiPocket?',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Text(
          'You will need to sign in again to access your account in the live app.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            color: PpThemeColors.of(context).secondary,
          ),
        ),
        const SizedBox(height: 22),
        PpDemoNotice(
          message:
              state.isDemoMode
                  ? 'Logging out returns to the welcome screen and clears demo session data.'
                  : 'Logging out ends your Firebase session and clears account data from this device.',
        ),
        const SizedBox(height: 21),
        if (state.signOutError != null) ...<Widget>[
          PpCard(
            color: PpThemeColors.of(context).errorSoft,
            child: Text(
              state.signOutError!,
              style: TextStyle(
                color: PpThemeColors.of(context).error,
                fontSize: 11,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        PpPrimaryButton(
          state.isSigningOut ? 'Logging out…' : 'Log Out',
          onPressed:
              state.isSigningOut || state.isCloudLoading
                  ? null
                  : () async {
                    final success = await state.signOut();
                    if (!context.mounted || success) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          state.signOutError ??
                              'Could not log out. Please retry.',
                        ),
                      ),
                    );
                  },
        ),
        const SizedBox(height: 10),
        PpSecondaryButton(
          'Stay Signed In',
          onPressed:
              state.isSigningOut || state.isCloudLoading
                  ? null
                  : () => state.go(
                    state.role == UserRole.customer
                        ? 'settings'
                        : state.role == UserRole.shopOwner
                        ? 'shopSettings'
                        : 'vendorProfile',
                  ),
        ),
      ],
    ),
  );
}

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key, required this.state});
  final AppState state;

  void _showPolicyDialog(BuildContext context, String title, String body) {
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            content: SingleChildScrollView(
              child: Text(body, style: const TextStyle(fontSize: 13)),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(l10n?.closeLabel ?? 'Close'),
              ),
            ],
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PpScaffold(
      state: state,
      title: l10n?.privacySecurityTitle ?? 'Privacy & Security',
      backTo:
          state.role == UserRole.customer
              ? 'settings'
              : state.role == UserRole.shopOwner
              ? 'shopSettings'
              : 'vendorProfile',
      body: ListView(
        children: <Widget>[
          Text(
            'Keep account access and receipt sharing in your control. Policy v${AppState.currentPrivacyPolicyVersion}.',
            style: TextStyle(
              fontSize: 12,
              color: PpThemeColors.of(context).secondary,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: SwitchListTile(
              value: state.telemetryConsent,
              activeThumbColor: PpColors.forest,
              title: Text(
                l10n?.consentTelemetryTitle ??
                    'Optional Diagnostics & Telemetry',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                state.consentUpdatedAt == null
                    ? (l10n?.consentTelemetryDesc ??
                        'Share anonymized crash and performance diagnostics.')
                    : '${l10n?.consentTelemetryDesc ?? 'Share anonymized crash and performance diagnostics.'}\nUpdated: ${state.consentUpdatedAt}',
                style: TextStyle(
                  fontSize: 11,
                  color: PpThemeColors.of(context).secondary,
                ),
              ),
              onChanged: state.setTelemetryConsent,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: Text(
                l10n?.privacyPolicyTitle ?? 'Privacy Policy',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                l10n?.consentNotificationsDesc ??
                    'Notification permission is managed separately.',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap:
                  () => _showPolicyDialog(
                    context,
                    l10n?.privacyPolicyTitle ?? 'Privacy Policy',
                    'ParchiPocket stores your bills, household expenses, and account profile securely in Firebase Firestore under your user ID. '
                    'Optional diagnostics/telemetry is off by default and can be withdrawn anytime. '
                    'Notification permissions are managed separately in Settings and Android system settings. '
                    'Passwords and auth tokens are never stored in plain text or included in support reports.',
                  ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(
                l10n?.termsConditionsTitle ?? 'Terms & Conditions',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap:
                  () => _showPolicyDialog(
                    context,
                    l10n?.termsConditionsTitle ?? 'Terms & Conditions',
                    'ParchiPocket is provided for personal and small-business digital billing and expense tracking. '
                    'You retain ownership of your records and may export or delete your account at any time.',
                  ),
            ),
          ),
          const SizedBox(height: 12),
          PpCard(
            color: PpThemeColors.of(context).errorSoft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Delete account',
                  style: TextStyle(
                    fontSize: 12,
                    color: PpThemeColors.of(context).error,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Permanent action. SMS re-verification and a final confirmation are required.',
                  style: TextStyle(
                    fontSize: 10,
                    color: PpThemeColors.of(context).ink,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: PpThemeColors.of(context).error,
                    side: BorderSide(
                      color: PpThemeColors.of(
                        context,
                      ).error.withValues(alpha: 0.5),
                    ),
                  ),
                  onPressed: () => state.go('deleteReview'),
                  child: const Text('Review account deletion'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PpSecondaryButton('Log Out', onPressed: () => state.go('logout')),
          const SizedBox(height: 10),
          if (state.isDemoMode)
            const PpDemoNotice(
              message:
                  'In demo mode, no server-side account or personal data is deleted.',
            ),
        ],
      ),
    );
  }
}

class _PrivacyTile extends StatelessWidget {
  const _PrivacyTile({required this.title, required this.detail});
  final String title, detail;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Text(
            detail,
            style: TextStyle(
              fontSize: 10,
              color: PpThemeColors.of(context).secondary,
            ),
          ),
        ],
      ),
    ),
  );
}

class DeleteAccountReviewScreen extends StatelessWidget {
  const DeleteAccountReviewScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => PpScaffold(
    state: state,
    title: 'Delete account',
    backTo: 'privacy',
    body: ListView(
      children: <Widget>[
        const SizedBox(height: 10),
        Icon(
          Icons.warning_amber_rounded,
          size: 45,
          color: PpThemeColors.of(context).error,
        ),
        const SizedBox(height: 10),
        const Text(
          'Review Before Deleting',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          'Deleting your account is permanent and cannot be undone. All your personal data and account credentials will be permanently erased.',
          style: TextStyle(
            fontSize: 12,
            color: PpThemeColors.of(context).secondary,
          ),
        ),
        const SizedBox(height: 18),
        const PpCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'What will be deleted:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 9),
              Text(
                '• Your profile information, verified phone number, and authentication login.\n\n'
                '• All business bills and recorded merchant expenses.\n\n'
                '• All household expenses, categories, and monthly spending insights.\n\n'
                '• All saved shop bookmarks and claimed receipt lookup indexes.',
                style: TextStyle(fontSize: 11, height: 1.35),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PpCard(
          color: PpThemeColors.of(context).soft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Important Notice regarding Receipts:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: PpThemeColors.of(context).ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '• Merchant Receipts: If you are a seller, digital receipts already claimed by customers are preserved in customer accounts as their independent proof of purchase.\n\n'
                '• Customer Claims: If you are a customer, your claimed receipt copies will be removed from your account, and your identity unlinked from receipt claims.',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.35,
                  color: PpThemeColors.of(context).secondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        PpPrimaryButton(
          'Proceed to Identity Verification',
          onPressed: () => state.go('deleteConfirm'),
        ),
        const SizedBox(height: 9),
        PpSecondaryButton(
          'Cancel and Keep Account',
          onPressed: () => state.go('privacy'),
        ),
      ],
    ),
  );
}

class DeleteAccountConfirmScreen extends StatefulWidget {
  const DeleteAccountConfirmScreen({super.key, required this.state});
  final AppState state;

  @override
  State<DeleteAccountConfirmScreen> createState() =>
      _DeleteAccountConfirmScreenState();
}

class _DeleteAccountConfirmScreenState
    extends State<DeleteAccountConfirmScreen> {
  final TextEditingController _otpController = TextEditingController();
  bool _otpSent = false;
  bool _isSendingOtp = false;

  @override
  void dispose() {
    _otpController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;

    if (state.isDemoMode) {
      return PpScaffold(
        state: state,
        title: 'Demo Session',
        backTo: 'deleteReview',
        body: ListView(
          children: <Widget>[
            const SizedBox(height: 22),
            Center(
              child: CircleAvatar(
                radius: 34,
                backgroundColor: PpThemeColors.of(context).soft,
                child: Icon(
                  Icons.info_outline_rounded,
                  color: PpThemeColors.of(context).secondary,
                  size: 34,
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Demo Mode Active',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Text(
              'You are exploring ParchiPocket in offline demo mode. No remote Firebase cloud account exists for this session.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: PpThemeColors.of(context).secondary,
              ),
            ),
            const SizedBox(height: 22),
            PpPrimaryButton(
              'Reset Demo Data Locally',
              onPressed: () {
                state.resetDemoData();
                state.go('privacy');
              },
            ),
            const SizedBox(height: 10),
            PpSecondaryButton(
              'Back to Privacy',
              onPressed: () => state.go('privacy'),
            ),
          ],
        ),
      );
    }

    final provider = state.deletionAuthProvider;
    final user = state.auth?.currentUser;
    final userPhone = user?.phoneNumber ?? state.phoneNumber;
    final maskedPhone =
        userPhone.length > 4
            ? '${userPhone.substring(0, userPhone.length - 4).replaceAll(RegExp(r'\d'), '*')}${userPhone.substring(userPhone.length - 4)}'
            : userPhone;
    final userEmail = user?.email ?? '';

    return PpScaffold(
      state: state,
      title: 'Final Confirmation',
      backTo: 'deleteReview',
      body: ListView(
        children: <Widget>[
          const SizedBox(height: 16),
          Center(
            child: CircleAvatar(
              radius: 34,
              backgroundColor: PpThemeColors.of(context).errorSoft,
              child: Icon(
                Icons.warning_rounded,
                color: PpThemeColors.of(context).error,
                size: 34,
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Confirm Account Deletion',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (provider == DeletionAuthProvider.google) ...<Widget>[
            Text(
              userEmail.isNotEmpty
                  ? 'To protect your data, re-authenticate with your Google account ($userEmail) before permanently deleting your account.'
                  : 'To protect your data, re-authenticate with your linked Google account before permanently deleting your account.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: PpThemeColors.of(context).secondary,
              ),
            ),
          ] else if (provider == DeletionAuthProvider.phone) ...<Widget>[
            Text(
              'To protect your data, re-verify ownership of registered phone number $maskedPhone via SMS OTP.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: PpThemeColors.of(context).secondary,
              ),
            ),
          ] else ...<Widget>[
            Text(
              'Account deletion requires identity re-authentication. Your account does not have a supported re-authentication provider configured. Please contact support.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: PpThemeColors.of(context).secondary,
              ),
            ),
          ],
          const SizedBox(height: 20),
          if (state.deletionError != null) ...<Widget>[
            PpCard(
              color: PpThemeColors.of(context).errorSoft,
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.error_outline,
                    color: PpThemeColors.of(context).error,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.deletionError!,
                      style: TextStyle(
                        fontSize: 11,
                        color: PpThemeColors.of(context).error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (provider == DeletionAuthProvider.google) ...<Widget>[
            PpPrimaryButton(
              state.isDeletingAccount
                  ? 'Re-authenticating & Deleting...'
                  : 'Re-authenticate with Google & Delete',
              onPressed:
                  state.isDeletingAccount
                      ? null
                      : () async {
                        await state.deleteAccountWithGoogle();
                      },
            ),
          ] else if (provider == DeletionAuthProvider.phone) ...<Widget>[
            if (!_otpSent) ...<Widget>[
              PpPrimaryButton(
                _isSendingOtp
                    ? 'Sending SMS OTP...'
                    : 'Send SMS Verification Code',
                onPressed:
                    _isSendingOtp
                        ? null
                        : () async {
                          setState(() => _isSendingOtp = true);
                          var sent = false;
                          try {
                            sent = await state.sendDeletionReauthOtp(
                              onCodeSent: (_) {
                                if (mounted) setState(() => _otpSent = true);
                              },
                            );
                          } finally {
                            if (mounted) {
                              setState(() {
                                _isSendingOtp = false;
                                if (sent) _otpSent = true;
                              });
                            }
                          }
                        },
              ),
            ] else ...<Widget>[
              TextField(
                controller: _otpController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: '6-digit SMS OTP',
                  hintText: 'Enter code received via SMS',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              PpPrimaryButton(
                state.isDeletingAccount
                    ? 'Deleting Account & Data...'
                    : 'Permanently Delete Account',
                onPressed:
                    state.isDeletingAccount ||
                            _otpController.text.trim().length != 6
                        ? null
                        : () async {
                          await state.deleteAccountWithOtp(
                            _otpController.text.trim(),
                          );
                        },
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed:
                    state.isDeletingAccount
                        ? null
                        : () async {
                          setState(() => _isSendingOtp = true);
                          try {
                            await state.sendDeletionReauthOtp();
                          } finally {
                            if (mounted) setState(() => _isSendingOtp = false);
                          }
                        },
                child: const Text('Resend Verification SMS'),
              ),
            ],
          ] else ...<Widget>[
            PpSecondaryButton(
              'Back to Privacy',
              onPressed: () => state.go('privacy'),
            ),
          ],
          if (provider != DeletionAuthProvider.unsupported) ...<Widget>[
            const SizedBox(height: 14),
            PpSecondaryButton(
              'Cancel and Go Back',
              onPressed:
                  state.isDeletingAccount ? null : () => state.go('privacy'),
            ),
          ],
        ],
      ),
    );
  }
}
