part of '../customer_screens.dart';

class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final entries = state.monthlyHouseholdExpenses;
    final total = state.spentThisMonth;
    final categoryValues = <String, double>{};
    for (final entry in entries) {
      categoryValues.update(
        entry.category,
        (value) => value + entry.amount,
        ifAbsent: () => entry.amount,
      );
    }
    final sortedCategories =
        categoryValues.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    final modeNotice =
        state.isDemoMode
            ? 'Calculated from local demo household entries'
            : 'Calculated from your saved household entries';

    final tokens = PpThemeColors.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return PpScaffold(
      state: state,
      title: 'Spending insights',
      showBack: false,
      bottomNav: true,
      bottomTab: 'insights',
      body: RefreshIndicator(
        onRefresh: () => state.refreshCurrentMonthExpenses(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: <Widget>[
            Text(
              'See where your household money goes.',
              style: TextStyle(fontSize: 12, color: tokens.secondary),
            ),
            const SizedBox(height: PpSpacing.s16),
            PpMetricCard(
              label: 'This month',
              value: money(total),
              subtitle: '${entries.length} entries · $modeNotice',
            ),
            const SizedBox(height: PpSpacing.s20),
            const PpSectionTitle('Spending by category'),
            const SizedBox(height: PpSpacing.s8),
            if (sortedCategories.isEmpty)
              PpEmptyState(
                icon: Icons.pie_chart_outline,
                title: 'Not enough data yet',
                message:
                    'Add a few purchases to see the category breakdown for this month.',
                actionLabel: 'Add a purchase',
                onAction: () => state.go('householdExpenseEntry'),
              )
            else
              for (final entry in sortedCategories)
                Padding(
                  padding: const EdgeInsets.only(bottom: PpSpacing.s16),
                  child: Column(
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              entry.key,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: tokens.ink,
                              ),
                            ),
                          ),
                          Text(
                            money(entry.value),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                              color: tokens.accentText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: PpSpacing.s8),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          begin: 0,
                          end: total == 0 ? 0 : entry.value / total,
                        ),
                        duration:
                            disableAnimations
                                ? Duration.zero
                                : const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        builder:
                            (context, animatedValue, _) => ClipRRect(
                              borderRadius: BorderRadius.circular(PpRadii.sm),
                              child: LinearProgressIndicator(
                                value: animatedValue,
                                minHeight: 8,
                                semanticsLabel: entry.key,
                                semanticsValue:
                                    '${((total == 0 ? 0 : entry.value / total) * 100).round()}%',
                                color: tokens.accentText,
                                backgroundColor: tokens.soft,
                              ),
                            ),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: PpSpacing.s8),
            TextButton.icon(
              onPressed: () => state.go('householdExpenses'),
              icon: const Icon(Icons.history),
              label: const Text('View daily log'),
            ),
          ],
        ),
      ),
    );
  }
}

const List<({String name, String category, String distance, String address})>
demoShops = <({String name, String category, String distance, String address})>[
  (
    name: 'Sharma Kirana Store',
    category: 'Grocery',
    distance: '0.5 km',
    address: 'Freeganj, Ujjain',
  ),
  (
    name: 'Gupta General Store',
    category: 'General',
    distance: '1.2 km',
    address: 'Tower Chowk, Ujjain',
  ),
  (
    name: 'Fresh Mart',
    category: 'Supermarket',
    distance: '1.5 km',
    address: 'Freeganj, Ujjain',
  ),
  (
    name: 'Singh Dairy',
    category: 'Dairy',
    distance: '2.0 km',
    address: 'Gopal Mandir, Ujjain',
  ),
  (
    name: 'Raju Vegetables',
    category: 'Produce',
    distance: '2.2 km',
    address: 'Local market, Ujjain',
  ),
];
