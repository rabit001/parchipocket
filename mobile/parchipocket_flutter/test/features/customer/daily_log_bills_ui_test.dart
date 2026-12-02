import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/state/app_state.dart';
import 'package:parchipocket/features/customer/presentation/customer_screens.dart';
import 'package:parchipocket/shared/theme/theme.dart';
import 'package:parchipocket/shared/widgets/ui.dart';

void main() {
  group('Pass 4: Daily Log & Bills UI', () {
    testWidgets(
      'HouseholdExpenseEntryScreen date chips have >= 44dp height in dark mode',
      (tester) async {
        final state = AppState();
        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: HouseholdExpenseEntryScreen(
              state: state,
              initialMode: 'manual',
            ),
          ),
        );
        await tester.pumpAndSettle();

        final todayChip = find.text('Today');
        expect(todayChip, findsOneWidget);
        final chipContainer = find.ancestor(
          of: todayChip,
          matching: find.byType(AnimatedContainer),
        );
        expect(chipContainer, findsOneWidget);
        expect(tester.getSize(chipContainer).height, greaterThanOrEqualTo(44));

        state.dispose();
      },
    );

    testWidgets('BillsScreen renders search label and semantics in dark mode', (
      tester,
    ) async {
      final state = AppState();
      await tester.pumpWidget(
        MaterialApp(theme: buildPpDarkTheme(), home: BillsScreen(state: state)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Search bills'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Search bills by store or bill ID')),
        findsOneWidget,
      );

      state.dispose();
    });

    testWidgets(
      'Pass 5: Dark theme onPrimary has >= 4.5:1 contrast and PpTransactionTile has 8dp bottom margin',
      (tester) async {
        final dark = buildPpDarkTheme();
        final primary = dark.colorScheme.primary;
        final onPrimary = dark.colorScheme.onPrimary;
        final lum1 = primary.computeLuminance();
        final lum2 = onPrimary.computeLuminance();
        final contrast =
            (lum1 > lum2
                ? (lum1 + 0.05) / (lum2 + 0.05)
                : (lum2 + 0.05) / (lum1 + 0.05));
        expect(contrast, greaterThanOrEqualTo(4.5));

        await tester.pumpWidget(
          MaterialApp(
            theme: dark,
            home: Scaffold(
              body: PpTransactionTile(
                title: 'Milk',
                subtitle: 'Today',
                trailing: '₹60',
                onTap: () {},
                icon: Icons.shopping_bag_outlined,
              ),
            ),
          ),
        );
        final card = tester.widget<Card>(find.byType(Card));
        expect(card.margin, const EdgeInsets.only(bottom: PpSpacing.s8));
      },
    );

    testWidgets(
      'Pass 5: HouseholdExpenseEntryScreen modeOption & date chip use dark tokens and >= 44dp height',
      (tester) async {
        final state = AppState();
        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: HouseholdExpenseEntryScreen(
              state: state,
              initialMode: 'manual',
            ),
          ),
        );
        await tester.pumpAndSettle();

        final todayText = tester.widget<Text>(find.text('Today'));
        expect(todayText.style?.color, PpThemeColors.dark.accentText);

        final speakFinder = find.text('Speak');
        final typeFinder = find.text('Type manually');
        expect(speakFinder, findsOneWidget);
        expect(typeFinder, findsOneWidget);
        expect(tester.getSize(speakFinder).height, greaterThan(0));

        final speakInkWell = find.ancestor(
          of: speakFinder,
          matching: find.byType(InkWell),
        );
        expect(
          tester.getSize(speakInkWell.first).height,
          greaterThanOrEqualTo(44),
        );

        state.dispose();
      },
    );

    testWidgets(
      'Pass 5: BillsScreen filter chips wrap cleanly at 1.8x text scale',
      (tester) async {
        final state = AppState();
        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            builder:
                (ctx, child) => MediaQuery(
                  data: MediaQuery.of(
                    ctx,
                  ).copyWith(textScaler: const TextScaler.linear(1.8)),
                  child: child!,
                ),
            home: BillsScreen(state: state),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(Wrap), findsWidgets);
        expect(find.text('This Month'), findsOneWidget);
        expect(tester.takeException(), isNull);

        state.dispose();
      },
    );

    testWidgets(
      'Pass 5B: HouseholdExpenseEntryScreen & dialogs render dark-mode tokens',
      (tester) async {
        final state = AppState();
        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: HouseholdExpenseEntryScreen(
              state: state,
              initialMode: 'manual',
            ),
          ),
        );
        await tester.pumpAndSettle();

        final subtitle = tester.widget<Text>(
          find.text('Capture it now. Understand it later.'),
        );
        expect(subtitle.style?.color, PpThemeColors.dark.secondary);

        final footer = tester.widget<Text>(
          find.text('Your Daily Log and Insights use saved purchases.'),
        );
        expect(footer.style?.color, PpThemeColors.dark.secondary);

        final expense = HouseholdExpense(
          id: 'exp-1',
          title: 'Milk',
          category: 'Dairy',
          amount: 60,
          createdAt: DateTime(2026, 12, 1),
          expenseDate: DateTime(2026, 12, 1),
          source: 'manual',
          isVoided: true,
          voidReason: 'Duplicate',
          voidedAt: DateTime(2026, 12, 1),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: Scaffold(
              body: HouseholdExpenseDetailDialog(
                state: state,
                expense: expense,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final voidedBadge = tester.widget<Text>(find.text('VOIDED'));
        expect(voidedBadge.style?.color, PpThemeColors.dark.error);

        final categoryLabel = tester.widget<Text>(find.text('Category'));
        expect(categoryLabel.style?.color, PpThemeColors.dark.secondary);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: Scaffold(
              body: EditHouseholdExpenseDialog(state: state, expense: expense),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Edit expense'), findsOneWidget);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: Scaffold(
              body: VoidExpenseConfirmationDialog(
                state: state,
                expense: expense,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final auditHeader = tester.widget<Text>(
          find.text('Important audit information'),
        );
        expect(auditHeader.style?.color, PpThemeColors.dark.error);

        state.dispose();
      },
    );

    testWidgets(
      'Pass 7: BillsScreen highlights Daily Log tab and expense dialogs/entry do not overflow at 1.6x text scale on 320px width',
      (tester) async {
        final state = AppState();
        addTearDown(state.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: BillsScreen(state: state),
          ),
        );
        await tester.pumpAndSettle();

        final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(navBar.selectedIndex, 1);

        final longExpense = HouseholdExpense(
          id: 'exp-long',
          title:
              'Very long household grocery purchase title that would overflow an unbounded Row',
          category: 'Food & Dining',
          amount: 1250,
          createdAt: DateTime(2026, 12, 1),
          expenseDate: DateTime(2026, 12, 1),
          source: 'manual',
        );

        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            builder:
                (ctx, child) => MediaQuery(
                  data: MediaQuery.of(
                    ctx,
                  ).copyWith(textScaler: const TextScaler.linear(1.6)),
                  child: child!,
                ),
            home: Scaffold(
              body: HouseholdExpenseDetailDialog(
                state: state,
                expense: longExpense,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            builder:
                (ctx, child) => MediaQuery(
                  data: MediaQuery.of(
                    ctx,
                  ).copyWith(textScaler: const TextScaler.linear(1.6)),
                  child: child!,
                ),
            home: HouseholdExpenseEntryScreen(
              state: state,
              initialMode: 'manual',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
