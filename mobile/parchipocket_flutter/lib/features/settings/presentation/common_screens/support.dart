part of '../common_screens.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    required this.state,
    this.notificationService,
  });
  final AppState state;
  final NotificationService? notificationService;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final NotificationService _service =
      widget.notificationService ?? NotificationService();
  NotificationPreferences _prefs = const NotificationPreferences();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final loaded = await _service.loadPreferences();
      if (!mounted) return;
      setState(() {
        _prefs = loaded;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load notification preferences.';
      });
    }
  }

  Future<void> _toggle(NotificationCategory category, bool value) async {
    if (_saving) return;
    final previous = _prefs;
    setState(() {
      _saving = true;
      _error = null;
      _prefs = switch (category) {
        NotificationCategory.billsExpenses => _prefs.copyWith(
          billsExpenses: value,
        ),
        NotificationCategory.paymentReminders => _prefs.copyWith(
          paymentReminders: value,
        ),
        NotificationCategory.monthlySummaries => _prefs.copyWith(
          monthlySummaries: value,
        ),
        NotificationCategory.budgetAlerts => _prefs.copyWith(
          budgetAlerts: value,
        ),
        NotificationCategory.security => _prefs.copyWith(security: value),
        NotificationCategory.appUpdates => _prefs.copyWith(appUpdates: value),
      };
    });
    try {
      final uid =
          widget.state.isAuthenticated
              ? widget.state.auth?.currentUser?.uid
              : null;
      await _service.savePreference(category, value, uid: uid);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _prefs = previous;
        _error = 'Could not save preference. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PpScaffold(
      state: widget.state,
      title: l10n?.notificationsSettingsTitle ?? 'Notifications',
      backTo:
          widget.state.role == UserRole.customer
              ? 'customerProfile'
              : widget.state.role == UserRole.shopOwner
              ? 'shopSettings'
              : 'vendorProfile',
      body:
          _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                children: <Widget>[
                  Text(
                    'Choose which updates matter to you.',
                    style: TextStyle(
                      fontSize: 12,
                      color: PpThemeColors.of(context).secondary,
                    ),
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: TextStyle(
                        fontSize: 12,
                        color: PpThemeColors.of(context).error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  for (final category in NotificationCategory.values)
                    SwitchListTile(
                      key: ValueKey<String>('notif-toggle-${category.name}'),
                      contentPadding: EdgeInsets.zero,
                      value: _prefs.isEnabled(category),
                      activeThumbColor: PpColors.forest,
                      title: Text(
                        NotificationService.channelNameFor(category),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onChanged: _saving ? null : (v) => _toggle(category, v),
                    ),
                ],
              ),
    );
  }
}

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key, required this.state});
  final AppState state;
  @override
  Widget build(BuildContext context) => PpScaffold(
    state: state,
    title: 'Help & Support',
    backTo:
        state.role == UserRole.customer
            ? 'customerProfile'
            : state.role == UserRole.shopOwner
            ? 'shopSettings'
            : 'vendorProfile',
    body: ListView(
      children: <Widget>[
        const Text(
          'How can we help you?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        _SettingRow(
          icon: Icons.quiz_outlined,
          title: 'Frequently Asked Questions',
          subtitle: 'Common questions about bills',
          onTap: () => state.go('faqs'),
        ),
        _SettingRow(
          icon: Icons.support_agent,
          title: 'Contact Customer Care',
          subtitle: 'Send a support request',
          onTap: () => state.go('support'),
        ),
        _SettingRow(
          icon: Icons.report_gmailerrorred_outlined,
          title: 'Report an Issue',
          subtitle: 'Incorrect bill, login or app problem',
          onTap: () => state.go('support'),
        ),
        _SettingRow(
          icon: Icons.shield_outlined,
          title: 'Privacy & Security',
          subtitle: 'Permissions and personal data',
          onTap: () => state.go('privacy'),
        ),
        if (state.role != UserRole.customer)
          _SettingRow(
            icon: Icons.print_outlined,
            title: 'Printer Help',
            subtitle: 'Preview printer setup',
            onTap: () => state.go('printerSettings'),
          ),
        if (state.isDemoMode) ...<Widget>[
          const SizedBox(height: 14),
          const PpDemoNotice(
            message:
                'Customer care is a visual flow in Demo Mode. Sign in to submit real support tickets.',
          ),
        ],
      ],
    ),
  );
}

class FaqScreen extends StatelessWidget {
  const FaqScreen({super.key, required this.state});
  final AppState state;
  static const List<({String question, String answer})>
  questions = <({String question, String answer})>[
    (
      question: 'How do I save a receipt?',
      answer:
          'Scan a receipt QR or enter its bill code, then review the shop and total before saving.',
    ),
    (
      question: 'Can I use ParchiPocket without an account?',
      answer:
          'A shared receipt may be opened via a link in a future build. Saving a private bill history will require sign-in.',
    ),
    (
      question: 'How can a shop print bills?',
      answer:
          'A shop owner can pair a supported thermal printer once Bluetooth and printer support have been implemented.',
    ),
    (
      question: 'Can I correct an incorrect bill?',
      answer:
          'Report the bill and contact the seller. The app should not silently change the original seller receipt.',
    ),
    (
      question: 'How are expenses recorded?',
      answer:
          'Shop owners record expenses separately from sales. These records alone are not a full profit calculation.',
    ),
    (
      question: 'Is the demo data real?',
      answer: 'No. The current app uses sample records held in local memory.',
    ),
  ];
  @override
  Widget build(BuildContext context) => PpScaffold(
    state: state,
    title: 'FAQs',
    backTo: 'help',
    body: ListView(
      children: <Widget>[
        const Text(
          'Quick answers to common questions.',
          style: TextStyle(fontSize: 12, color: PpColors.secondary),
        ),
        const SizedBox(height: 10),
        for (final item in questions)
          Card(
            child: ExpansionTile(
              title: Text(
                item.question,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: <Widget>[
                Text(
                  item.answer,
                  style: const TextStyle(
                    fontSize: 11,
                    color: PpColors.secondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        PpPrimaryButton(
          'Contact Customer Care',
          onPressed: () => state.go('support'),
        ),
      ],
    ),
  );
}

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key, required this.state, this.supportClient});
  final AppState state;
  final SupportIssueClient? supportClient;
  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  final TextEditingController billId = TextEditingController();
  final TextEditingController description = TextEditingController();
  final TextEditingController contact = TextEditingController();
  String issueType = 'Bills and expenses';
  String? error;
  bool _isSubmitting = false;

  static const List<String> _categories = <String>[
    'Login and registration',
    'Bills and expenses',
    'Notifications',
    'App performance',
    'Synchronization',
    'Account and security',
    'Other',
  ];

  @override
  void dispose() {
    billId.dispose();
    description.dispose();
    contact.dispose();
    super.dispose();
  }

  Future<void> _submitReport() async {
    if (_isSubmitting) return;
    if (!widget.state.isAuthenticated) {
      setState(
        () =>
            error =
                'Please sign in with your account to submit a support report.',
      );
      return;
    }
    final title = billId.text.trim();
    final desc = description.text.trim();
    if (title.length < 5 || desc.length < 15) {
      setState(
        () =>
            error =
                AppLocalizations.of(context)?.supportValidationError ??
                'Please enter a title (5+ chars) and detailed description (15+ chars).',
      );
      return;
    }

    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(
              l10n?.supportSubmitConfirmTitle ??
                  'Submit to Public GitHub Issues?',
            ),
            content: Text(
              l10n?.supportSubmitConfirmBody ??
                  'Your report (without auth tokens or passwords) will be posted to the public ParchiPocket GitHub issue tracker.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(l10n?.cancelLabel ?? 'Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(l10n?.confirmLabel ?? 'Confirm'),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isSubmitting = true;
      error = null;
    });
    try {
      final result = await (widget.supportClient ?? SupportIssueClient())
          .submitIssue(
            title: title,
            category: issueType,
            description: desc,
            appVersion: kAppVersion,
            deviceInfo: Theme.of(context).platform.name,
            contact: contact.text.trim(),
          );
      if (!mounted) return;
      widget.state.supportReference = '#${result.issueNumber}';
      widget.state.lastNotice = 'Issue created: #${result.issueNumber}';
      widget.state.go('supportSubmitted');
    } catch (e) {
      if (!mounted) return;
      setState(() => error = 'Could not submit report. Please try again.');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PpScaffold(
    state: widget.state,
    title: 'Report an issue',
    backTo: 'help',
    body: ListView(
      children: <Widget>[
        const Text(
          'Tell us what went wrong. Never include passwords, OTPs or payment PINs.',
          style: TextStyle(fontSize: 12, color: PpColors.secondary),
        ),
        const SizedBox(height: 16),
        const Text(
          'Issue type',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: PpColors.secondary,
          ),
        ),
        const SizedBox(height: 7),
        DropdownButtonFormField<String>(
          initialValue: issueType,
          items:
              _categories
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
          onChanged: (v) => setState(() => issueType = v ?? 'Other'),
        ),
        const SizedBox(height: 13),
        PpField(
          label: 'Issue Title',
          controller: billId,
          hint: 'Short summary of the issue',
        ),
        const SizedBox(height: 13),
        PpField(
          label: 'Description',
          controller: description,
          hint: 'Describe the problem',
          maxLines: 4,
        ),
        const SizedBox(height: 13),
        PpField(
          label: 'Contact (optional)',
          controller: contact,
          hint: 'Email or mobile number',
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              error!,
              style: const TextStyle(color: PpColors.error, fontSize: 11),
            ),
          ),
        const SizedBox(height: 15),
        PpPrimaryButton(
          _isSubmitting ? 'Submitting…' : 'Submit Support Request',
          onPressed: _isSubmitting ? null : _submitReport,
        ),
      ],
    ),
  );
}

class SupportSubmittedScreen extends StatelessWidget {
  const SupportSubmittedScreen({super.key, required this.state});
  final AppState state;
  @override
  Widget build(BuildContext context) => PpScaffold(
    state: state,
    title: 'Request submitted',
    backTo: 'help',
    body: ListView(
      children: <Widget>[
        const SizedBox(height: 26),
        const Center(
          child: CircleAvatar(
            radius: 38,
            backgroundColor: PpColors.soft,
            child: Icon(Icons.check_rounded, size: 38, color: PpColors.forest),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Support request created',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 9),
        Text(
          'Reference ID: ${state.supportReference}',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 12,
            color: PpColors.forest,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 22),
        PpPrimaryButton(
          'Back to Help & Support',
          onPressed: () => state.go('help'),
        ),
        const SizedBox(height: 10),
        PpSecondaryButton(
          'Back to Profile',
          onPressed:
              () => state.go(
                state.role == UserRole.customer
                    ? 'customerProfile'
                    : state.role == UserRole.shopOwner
                    ? 'shopSettings'
                    : 'vendorProfile',
              ),
        ),
      ],
    ),
  );
}
