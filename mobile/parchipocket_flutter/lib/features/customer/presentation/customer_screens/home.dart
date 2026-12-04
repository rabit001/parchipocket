part of '../customer_screens.dart';

class CustomerHomeScreen extends StatelessWidget {
  const CustomerHomeScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final entries = state.activeHouseholdExpenses.toList();
    final month = state.monthlyHouseholdExpenses;
    final today =
        month
            .where(
              (e) =>
                  e.effectiveDate.year == now.year &&
                  e.effectiveDate.month == now.month &&
                  e.effectiveDate.day == now.day,
            )
            .toList();
    final todayTotal = state.spentToday;
    final monthTotal = state.spentThisMonth;
    final parts = state.customerName.trim().split(RegExp(r'\s+'));
    final firstName =
        parts.isEmpty || parts.first.isEmpty ? 'there' : parts.first;
    final greeting =
        now.hour < 12
            ? 'Good morning'
            : now.hour < 17
            ? 'Good afternoon'
            : 'Good evening';
    const months = <String>[
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final monthLabel = months[now.month - 1];

    final tokens = PpThemeColors.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return PpScaffold(
      state: state,
      title: 'ParchiPocket',
      titleWidget: const PpBrandLogo(height: 28),
      showBack: false,
      bottomNav: true,
      bottomTab: 'customerHome',
      padding: const EdgeInsets.fromLTRB(
        PpSpacing.s16,
        PpSpacing.s4,
        PpSpacing.s16,
        PpSpacing.s16,
      ),
      trailing: IconButton(
        tooltip: 'Profile',
        onPressed: () => state.go('customerProfile'),
        icon: CircleAvatar(
          radius: 15,
          backgroundColor: tokens.accent,
          child: Text(
            parts.isEmpty || parts.first.isEmpty
                ? 'U'
                : parts.first.substring(0, 1).toUpperCase(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => state.refreshHouseholdExpenses(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: <Widget>[
            Text(
              '$greeting, $firstName',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
            const SizedBox(height: PpSpacing.s4),
            Text(
              'Here’s how your household is doing.',
              style: TextStyle(
                fontSize: 12,
                color: tokens.secondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: PpSpacing.s16),
            Row(
              children: <Widget>[
                Icon(
                  Icons.calendar_month_outlined,
                  size: 16,
                  color: tokens.accentText,
                ),
                const SizedBox(width: PpSpacing.s8),
                Text(
                  '$monthLabel ${now.year}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: tokens.secondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: PpSpacing.s8),
            InkWell(
              key: const ValueKey<String>('home-monthly-total-card'),
              borderRadius: BorderRadius.circular(PpRadii.lg),
              onTap: () => state.go('insights'),
              child: Container(
                padding: const EdgeInsets.all(PpSpacing.s20),
                decoration: BoxDecoration(
                  color: tokens.accent,
                  borderRadius: BorderRadius.circular(PpRadii.lg),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Total household spend',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: PpSpacing.s8),
                    AnimatedSwitcher(
                      duration:
                          disableAnimations
                              ? Duration.zero
                              : const Duration(milliseconds: 200),
                      child: Text(
                        money(monthTotal),
                        key: ValueKey<double>(monthTotal),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 31,
                          height: 1.15,
                          fontWeight: FontWeight.w600,
                          fontFeatures: <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: PpSpacing.s8),
                    Text(
                      'Across your household · ${month.length} purchases',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: PpSpacing.s12),
            Row(
              children: <Widget>[
                Expanded(
                  child: _HomeStatCard(
                    label: 'Spent today',
                    value: money(todayTotal),
                    detail: 'Today’s total',
                    icon: Icons.currency_rupee_rounded,
                  ),
                ),
                const SizedBox(width: PpSpacing.s12),
                Expanded(
                  child: _HomeStatCard(
                    label: 'Purchases today',
                    value: '${today.length}',
                    detail:
                        today.length == 1
                            ? 'purchase entry'
                            : 'purchase entries',
                    icon: Icons.receipt_long_outlined,
                  ),
                ),
              ],
            ),
            const SizedBox(height: PpSpacing.s20),
            Text(
              'Add a purchase',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
            const SizedBox(height: PpSpacing.s4),
            Text(
              'Choose what feels easiest.',
              style: TextStyle(fontSize: 11, color: tokens.secondary),
            ),
            const SizedBox(height: PpSpacing.s12),
            Row(
              children: <Widget>[
                Expanded(
                  child: _HomeQuickAction(
                    title: 'Speak',
                    detail: 'Say item + amount',
                    icon: Icons.mic_none_rounded,
                    primary: true,
                    onTap: () => state.go('householdExpenseEntry'),
                  ),
                ),
                const SizedBox(width: PpSpacing.s12),
                Expanded(
                  child: _HomeQuickAction(
                    title: 'Type manually',
                    detail: 'Enter details',
                    icon: Icons.edit_outlined,
                    primary: false,
                    onTap: () => state.go('householdExpenseEntryManual'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: PpSpacing.s20),
            PpSectionTitle(
              'Recent purchases',
              action: 'View all',
              onAction: () => state.go('householdExpenses'),
            ),
            const SizedBox(height: PpSpacing.s8),
            if (entries.isEmpty)
              PpEmptyState(
                icon: Icons.shopping_bag_outlined,
                title: 'No purchases recorded yet',
                message:
                    'Add your first purchase by speaking or typing the details.',
                actionLabel: 'Add a purchase',
                onAction: () => state.go('householdExpenseEntry'),
              )
            else
              for (final entry in entries.take(3))
                PpTransactionTile(
                  title: entry.title,
                  subtitle:
                      '${entry.category} · ${formatShortDate(entry.effectiveDate)} · ${entry.source == 'voice' ? 'Voice' : 'Manual'}${entry.history.isNotEmpty ? ' · Edited' : ''}',
                  trailing: money(entry.amount),
                  icon: Icons.shopping_bag_outlined,
                  onTap:
                      () => showDialog<void>(
                        context: context,
                        builder:
                            (dialogContext) => HouseholdExpenseDetailDialog(
                              state: state,
                              expense: entry,
                            ),
                      ),
                ),
            if (entries.isNotEmpty)
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  onPressed: () => state.go('householdExpenses'),
                  icon: const Icon(Icons.receipt_long_outlined, size: 17),
                  label: const Text('Open daily spending log'),
                ),
              ),
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: () => state.go('scan'),
              icon: const Icon(Icons.qr_code_scanner, size: 18),
              label: const Text('Scan a shop receipt QR'),
            ),
            if (state.isDemoMode)
              const PpDemoNotice(
                message:
                    'Demo mode uses sample entries in memory. Sign in to keep your own household records in the cloud.',
              ),
          ],
        ),
      ),
    );
  }
}

class _HomeStatCard extends StatelessWidget {
  const _HomeStatCard({
    required this.label,
    required this.value,
    required this.detail,
    required this.icon,
  });

  final String label;
  final String value;
  final String detail;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = PpThemeColors.of(context);
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.all(PpSpacing.s12),
        decoration: BoxDecoration(
          color: tokens.card,
          borderRadius: BorderRadius.circular(PpRadii.lg),
          border: Border.all(color: tokens.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 15,
                  backgroundColor: tokens.soft,
                  child: Icon(icon, size: 16, color: tokens.accentText),
                ),
                const SizedBox(width: PpSpacing.s8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: tokens.secondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: PpSpacing.s12),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                color: tokens.ink,
              ),
            ),
            const SizedBox(height: PpSpacing.s4),
            Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: tokens.secondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeQuickAction extends StatelessWidget {
  const _HomeQuickAction({
    required this.title,
    required this.detail,
    required this.icon,
    required this.primary,
    required this.onTap,
  });

  final String title;
  final String detail;
  final IconData icon;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = PpThemeColors.of(context);
    final titleColor = primary ? Colors.white : tokens.ink;

    return Material(
      color: primary ? tokens.accent : tokens.card,
      borderRadius: BorderRadius.circular(PpRadii.lg),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(PpRadii.lg),
        child: Container(
          constraints: const BoxConstraints(minHeight: 80),
          padding: const EdgeInsets.symmetric(
            horizontal: PpSpacing.s12,
            vertical: PpSpacing.s12,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(PpRadii.lg),
            border: Border.all(color: primary ? tokens.accent : tokens.border),
          ),
          child: Row(
            children: <Widget>[
              CircleAvatar(
                radius: 17,
                backgroundColor: primary ? PpColors.forestLight : tokens.soft,
                child: Icon(
                  icon,
                  size: 18,
                  color: primary ? Colors.white : tokens.accentText,
                ),
              ),
              const SizedBox(width: PpSpacing.s8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: PpSpacing.s4),
                    Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.25,
                        color: primary ? Colors.white : tokens.secondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

bool isSameCalendarDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String formatExpenseDate(DateTime date) {
  const months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final monthName =
      (date.month >= 1 && date.month <= 12) ? months[date.month - 1] : '';
  return '${date.day.toString().padLeft(2, '0')} $monthName ${date.year}';
}

const List<String> kHouseholdExpenseCategories = <String>[
  'Groceries',
  'Vegetables',
  'Dairy',
  'Food & Dining',
  'Household',
  'Transport',
  'Utilities',
  'Health',
  'Education',
  'Other',
];
