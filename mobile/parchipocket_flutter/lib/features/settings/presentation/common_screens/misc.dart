part of '../common_screens.dart';

class LanguageScreen extends StatefulWidget {
  const LanguageScreen({super.key, required this.state});
  final AppState state;

  @override
  State<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends State<LanguageScreen> {
  late String _pendingLocale = widget.state.localeCode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isFirstLogin =
        !widget.state.hasSelectedLanguage && widget.state.page != 'language';
    return PopScope(
      canPop: !isFirstLogin,
      child: PpScaffold(
        state: widget.state,
        title: l10n?.languageSettingsTitle ?? 'Language',
        showBack: !isFirstLogin,
        backTo:
            isFirstLogin
                ? null
                : widget.state.role == UserRole.customer
                ? 'settings'
                : widget.state.role == UserRole.shopOwner
                ? 'shopSettings'
                : 'vendorProfile',
        body: ListView(
          children: <Widget>[
            Text(
              l10n?.chooseLanguageTitle ?? 'Choose your language',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              l10n?.chooseLanguageSubtitle ??
                  'You can change this anytime in Profile → Settings.',
              style: TextStyle(
                fontSize: 12,
                color: PpThemeColors.of(context).secondary,
              ),
            ),
            const SizedBox(height: 12),
            RadioGroup<String>(
              groupValue: _pendingLocale,
              onChanged: (value) {
                if (value != null) {
                  setState(() => _pendingLocale = value);
                }
              },
              child: Column(
                children: <Widget>[
                  for (final entry in <(String, String)>[
                    ('en', l10n?.languageEnglish ?? 'English'),
                    ('hi', l10n?.languageHindi ?? 'हिन्दी (Hindi)'),
                  ])
                    Card(
                      child: ListTile(
                        title: Text(
                          entry.$2,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        trailing: Radio<String>(
                          value: entry.$1,
                          activeColor: PpColors.forest,
                        ),
                        onTap: () => setState(() => _pendingLocale = entry.$1),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            PpPrimaryButton(
              isFirstLogin
                  ? (l10n?.continueLabel ?? 'Continue')
                  : (l10n?.saveLabel ?? 'Save'),
              onPressed: () {
                widget.state.setLocale(_pendingLocale);
                if (!isFirstLogin) {
                  widget.state.popPage();
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key, required this.state});
  final AppState state;
  @override
  Widget build(BuildContext context) => PpScaffold(
    state: state,
    title: 'About ParchiPocket',
    backTo:
        state.role == UserRole.customer
            ? 'customerProfile'
            : state.role == UserRole.shopOwner
            ? 'shopSettings'
            : 'vendorProfile',
    body: ListView(
      children: <Widget>[
        const SizedBox(height: 20),
        const Center(
          child: CircleAvatar(
            radius: 39,
            backgroundColor: PpColors.forest,
            child: Text(
              'P',
              style: TextStyle(
                color: Colors.white,
                fontSize: 40,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'ParchiPocket',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 5),
        Text(
          appVersionSubtitle(state),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, color: PpColors.secondary),
        ),
        const SizedBox(height: 22),
        if (state.isDemoMode) ...<Widget>[
          const PpDemoNotice(
            message:
                'This is a functional UI starter with local in-memory demo state. Authentication, remote database, secure receipt links, actual QR scanning, PDF export and printer integration remain to be built.',
          ),
          const SizedBox(height: 18),
        ],
        const _PrivacyTile(
          title: 'Purpose',
          detail:
              'Help customers keep small purchase receipts and help small sellers organise bills, sales, expenses and udhaar.',
        ),
        if (state.isDemoMode)
          const _PrivacyTile(
            title: 'Data shown in this build',
            detail:
                'Sample records are for testing interface and workflow only. Do not use this demo as a business ledger.',
          ),
      ],
    ),
  );
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.state});
  final AppState state;
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController search = TextEditingController();
  String type = 'All';
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bills =
        widget.state.customerBills
            .where(
              (b) => '${b.store} ${b.id} ${b.displayNumber}'
                  .toLowerCase()
                  .contains(search.text.toLowerCase()),
            )
            .toList();
    final shops =
        <String>[
              'Sharma Kirana Store',
              'Gupta General Store',
              'Fresh Mart',
              'Singh Dairy',
              'Raju Vegetables',
            ]
            .where((s) => s.toLowerCase().contains(search.text.toLowerCase()))
            .toList();
    return PpScaffold(
      state: widget.state,
      title: 'Search',
      backTo: 'customerHome',
      bottomNav: true,
      bottomTab: 'customerHome',
      body: Column(
        children: <Widget>[
          TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Shop name, item or bill ID',
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: <Widget>[
              for (final value in <String>['All', 'Shops', 'Bills'])
                ChoiceChip(
                  label: Text(value),
                  selected: type == value,
                  onSelected: (_) => setState(() => type = value),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              children: <Widget>[
                if (type != 'Bills') ...<Widget>[
                  const PpSectionTitle('Shops'),
                  for (final shop in shops)
                    PpTransactionTile(
                      title: shop,
                      subtitle: 'Local shop · Sample directory',
                      trailing: 'Shop',
                      onTap: () {
                        widget.state.lastNotice = shop;
                        widget.state.go('shopDetails');
                      },
                    ),
                ],
                if (type != 'Shops') ...<Widget>[
                  const SizedBox(height: 8),
                  const PpSectionTitle('Bills'),
                  for (final bill in bills)
                    PpTransactionTile(
                      title: bill.store,
                      subtitle:
                          '${bill.displayNumber} · ${formatShortDate(bill.createdAt)}',
                      trailing: money(bill.total),
                      onTap: () => widget.state.openBill(bill),
                      icon: Icons.receipt_long_outlined,
                    ),
                ],
                const SizedBox(height: 10),
                const PpDemoNotice(
                  message:
                      'Search covers local demo shop and receipt data only.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
