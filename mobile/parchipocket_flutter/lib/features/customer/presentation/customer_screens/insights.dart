part of '../customer_screens.dart';

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key, required this.state});
  final AppState state;

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  late DateTime _selectedMonth;
  final Map<String, List<HouseholdExpense>> _monthExpenseCache =
      <String, List<HouseholdExpense>>{};
  final Set<String> _loadingMonths = <String>{};

  static const List<String> _monthNames = <String>[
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

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month, 1);
    widget.state.ensureBillsLoaded().catchError((_) {});
    unawaited(_ensureMonthAndTrendsLoaded(_selectedMonth));
  }

  Future<void> _ensureMonthAndTrendsLoaded(
    DateTime month, {
    bool forceRefresh = false,
  }) async {
    await _ensureMonthLoaded(month, forceRefresh: forceRefresh);
    for (var i = 1; i <= 5; i++) {
      final m = DateTime(month.year, month.month - i, 1);
      unawaited(_ensureMonthLoaded(m, forceRefresh: forceRefresh));
    }
  }

  String _monthKey(DateTime month) => '${month.year}-${month.month}';

  Future<void> _ensureMonthLoaded(
    DateTime month, {
    bool forceRefresh = false,
  }) async {
    if (!widget.state.isAuthenticated || widget.state.isDemoMode) return;
    final key = _monthKey(month);
    if (!forceRefresh &&
        (_monthExpenseCache.containsKey(key) || _loadingMonths.contains(key))) {
      return;
    }
    _loadingMonths.add(key);
    try {
      final loaded = await widget.state.firestoreService
          .loadHouseholdExpensesForMonth(month.year, month.month);
      if (!mounted) return;
      setState(() => _monthExpenseCache[key] = loaded);
    } catch (_) {
      // Keep local fallback entries if cloud month fetch fails.
    } finally {
      _loadingMonths.remove(key);
    }
  }

  String _formatMonth(DateTime month) =>
      '${_monthNames[month.month - 1]} ${month.year}';

  Future<void> _showMonthPickerDialog(
    BuildContext context,
    DateTime currentMonth,
  ) async {
    var pickerYear = _selectedMonth.year;
    final picked = await showDialog<DateTime>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setDialogState) => AlertDialog(
                  title: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      IconButton(
                        icon: const Icon(Icons.chevron_left_rounded),
                        onPressed: () => setDialogState(() => pickerYear--),
                      ),
                      Text(
                        '$pickerYear',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right_rounded),
                        onPressed:
                            pickerYear < currentMonth.year
                                ? () => setDialogState(() => pickerYear++)
                                : null,
                      ),
                    ],
                  ),
                  content: SizedBox(
                    width: 280,
                    child: GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      mainAxisSpacing: 6,
                      crossAxisSpacing: 6,
                      childAspectRatio: 2.0,
                      children: <Widget>[
                        for (var m = 1; m <= 12; m++)
                          Builder(
                            builder: (context) {
                              final candidate = DateTime(pickerYear, m, 1);
                              final isFuture = candidate.isAfter(currentMonth);
                              final isSelected =
                                  candidate.year == _selectedMonth.year &&
                                  candidate.month == _selectedMonth.month;
                              return OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  backgroundColor:
                                      isSelected
                                          ? PpColors.forest.withValues(
                                            alpha: 0.15,
                                          )
                                          : null,
                                  padding: EdgeInsets.zero,
                                ),
                                onPressed:
                                    isFuture
                                        ? null
                                        : () =>
                                            Navigator.of(ctx).pop(candidate),
                                child: Text(
                                  _monthNames[m - 1].substring(0, 3),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight:
                                        isSelected
                                            ? FontWeight.w800
                                            : FontWeight.w500,
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
          ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedMonth = picked);
      unawaited(_ensureMonthLoaded(picked));
    }
  }

  List<HouseholdExpense> _entriesForMonth(DateTime month) {
    final start = DateTime(month.year, month.month, 1);
    final end = DateTime(month.year, month.month + 1, 1);
    final source =
        _monthExpenseCache[_monthKey(month)] ?? widget.state.householdExpenses;
    return source.where((e) {
      if (e.isVoided) return false;
      final local = e.effectiveDate.toLocal();
      return !local.isBefore(start) && local.isBefore(end);
    }).toList();
  }

  int _billsForMonth(DateTime month) {
    final start = DateTime(month.year, month.month, 1);
    final end = DateTime(month.year, month.month + 1, 1);
    return widget.state.bills.where((b) {
      final local = b.createdAt.toLocal();
      return !local.isBefore(start) && local.isBefore(end);
    }).length;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final tokens = PpThemeColors.of(context);
    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month, 1);
    final canGoNext = _selectedMonth.isBefore(currentMonth);
    final prevMonth = DateTime(
      _selectedMonth.year,
      _selectedMonth.month - 1,
      1,
    );

    final entries = _entriesForMonth(_selectedMonth);
    final total = entries.fold<double>(0, (sum, e) => sum + e.amount);
    final prevEntries = _entriesForMonth(prevMonth);
    final prevTotal = prevEntries.fold<double>(0, (sum, e) => sum + e.amount);
    final billCount = _billsForMonth(_selectedMonth);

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

    final trendMonths = <DateTime>[
      for (var i = 5; i >= 0; i--)
        DateTime(_selectedMonth.year, _selectedMonth.month - i, 1),
    ];
    final trendTotals = <double>[
      for (final m in trendMonths)
        _entriesForMonth(m).fold<double>(0, (s, e) => s + e.amount),
    ];
    final maxTrend = trendTotals.fold<double>(0, (m, v) => v > m ? v : m);

    final observations = <String>[];
    if (sortedCategories.isNotEmpty) {
      final top = sortedCategories.first;
      observations.add(
        'Highest spending category: ${top.key} (${money(top.value)}).',
      );
    }
    if (prevTotal > 0) {
      final diff = total - prevTotal;
      final pct = ((diff / prevTotal) * 100).abs().toStringAsFixed(0);
      observations.add(
        diff >= 0
            ? 'Spending increased by $pct% compared to ${_formatMonth(prevMonth)}.'
            : 'Spending decreased by $pct% compared to ${_formatMonth(prevMonth)}.',
      );
    } else if (entries.isNotEmpty) {
      observations.add(
        'No spending recorded in ${_formatMonth(prevMonth)} for comparison.',
      );
    }

    return PpScaffold(
      state: state,
      title: 'Monthly Insights',
      showBack: false,
      bottomNav: true,
      bottomTab: 'insights',
      body: RefreshIndicator(
        onRefresh: () async {
          await _ensureMonthLoaded(_selectedMonth, forceRefresh: true);
          await state.refreshCurrentMonthExpenses();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: <Widget>[
            PpCard(
              child: Row(
                children: <Widget>[
                  IconButton(
                    key: const ValueKey<String>('insights-prev-month'),
                    tooltip: 'Previous month',
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: () {
                      setState(() => _selectedMonth = prevMonth);
                      unawaited(_ensureMonthLoaded(prevMonth));
                    },
                  ),
                  Expanded(
                    child: InkWell(
                      key: const ValueKey<String>('insights-month-picker-btn'),
                      borderRadius: BorderRadius.circular(PpRadii.sm),
                      onTap:
                          () => _showMonthPickerDialog(context, currentMonth),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Text(
                              _formatMonth(_selectedMonth),
                              key: const ValueKey<String>(
                                'insights-selected-month',
                              ),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.calendar_month_outlined, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('insights-next-month'),
                    tooltip: 'Next month',
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed:
                        canGoNext
                            ? () {
                              final nextMonth = DateTime(
                                _selectedMonth.year,
                                _selectedMonth.month + 1,
                                1,
                              );
                              setState(() => _selectedMonth = nextMonth);
                              unawaited(_ensureMonthLoaded(nextMonth));
                            }
                            : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: PpSpacing.s12),
            Row(
              children: <Widget>[
                Expanded(
                  child: PpMetricCard(
                    label:
                        _selectedMonth == currentMonth
                            ? 'This month'
                            : _formatMonth(_selectedMonth),
                    value: money(total),
                    subtitle:
                        '${entries.length} entries · ${state.isDemoMode ? 'Calculated from local demo household entries' : 'Calculated from your saved household entries'}',
                  ),
                ),
                const SizedBox(width: PpSpacing.s8),
                Expanded(
                  child: PpMetricCard(
                    label: 'Bills',
                    value: '$billCount',
                    subtitle: _formatMonth(_selectedMonth),
                  ),
                ),
              ],
            ),
            const SizedBox(height: PpSpacing.s20),
            const PpSectionTitle('Spending by category'),
            const SizedBox(height: PpSpacing.s8),
            if (sortedCategories.isEmpty)
              PpEmptyState(
                icon: Icons.pie_chart_outline,
                title: 'No transactions for ${_formatMonth(_selectedMonth)}',
                message:
                    'Add a purchase or select another month to view historical insights.',
                actionLabel: 'Add a purchase',
                onAction: () => state.go('householdExpenseEntry'),
              )
            else
              for (final item in sortedCategories) ...<Widget>[
                PpCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              item.key,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            money(item.value),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          minHeight: 6,
                          value:
                              total > 0
                                  ? (item.value / total).clamp(0.0, 1.0)
                                  : 0,
                          semanticsLabel: item.key,
                          semanticsValue:
                              '${(total > 0 ? (item.value / total).clamp(0.0, 1.0) * 100 : 0).round()}%',
                          backgroundColor: tokens.border,
                          color: PpColors.forest,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: PpSpacing.s8),
              ],
            if (observations.isNotEmpty) ...<Widget>[
              const SizedBox(height: PpSpacing.s16),
              const PpSectionTitle('Observations'),
              const SizedBox(height: PpSpacing.s8),
              PpCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (final obs in observations)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• $obs',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: PpSpacing.s16),
            const PpSectionTitle('Monthly Spending Trend'),
            const SizedBox(height: PpSpacing.s8),
            PpCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  for (var i = 0; i < trendMonths.length; i++)
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            height:
                                maxTrend > 0
                                    ? (trendTotals[i] / maxTrend) * 64 + 6
                                    : 6,
                            width: 18,
                            decoration: BoxDecoration(
                              color:
                                  trendMonths[i] == _selectedMonth
                                      ? PpColors.forest
                                      : PpColors.forest.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _monthNames[trendMonths[i].month - 1].substring(
                              0,
                              3,
                            ),
                            style: TextStyle(
                              fontSize: 10,
                              color: tokens.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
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
    name: 'Sharma Kirana & General',
    category: 'Groceries',
    distance: '180 m',
    address: 'Shop 4, Shastri Nagar Market',
  ),
  (
    name: 'Gupta Dairy & Sweets',
    category: 'Dairy & Snacks',
    distance: '320 m',
    address: 'Near Central Park Gate 2',
  ),
  (
    name: 'Patel Medical Store',
    category: 'Pharmacy',
    distance: '450 m',
    address: '12 Station Road',
  ),
];
