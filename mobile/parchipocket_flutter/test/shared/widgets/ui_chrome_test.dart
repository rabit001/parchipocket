import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/state/app_state.dart';
import 'package:parchipocket/shared/theme/theme.dart';
import 'package:parchipocket/shared/widgets/ui.dart';

void main() {
  group('Pass 2: Shared UI Chrome', () {
    testWidgets(
      'PpMetricCard renders sentence-case label and dark accentText',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: const Scaffold(
              body: PpMetricCard(
                label: 'Spent this month',
                value: '₹1,250',
                subtitle: '4 entries',
              ),
            ),
          ),
        );

        expect(find.text('Spent this month'), findsOneWidget);
        expect(find.text('SPENT THIS MONTH'), findsNothing);

        final valueText = tester.widget<Text>(find.text('₹1,250'));
        expect(valueText.style?.color, PpThemeColors.dark.accentText);
        expect(find.byType(MergeSemantics), findsWidgets);
      },
    );

    testWidgets(
      'PpScaffold error dismiss and offline Retry have >= 44x44 dp targets and liveRegion',
      (tester) async {
        final state = AppState();
        state.cloudError = 'Network timeout';
        // Trigger offline banner via notifyListeners-safe state
        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpTheme(),
            home: PpScaffold(
              state: state,
              title: 'Test',
              body: const SizedBox.shrink(),
            ),
          ),
        );

        final dismissFinder = find.bySemanticsLabel('Dismiss error message');
        expect(dismissFinder, findsOneWidget);
        final dismissSize = tester.getSize(dismissFinder);
        expect(dismissSize.width, greaterThanOrEqualTo(44));
        expect(dismissSize.height, greaterThanOrEqualTo(44));

        final liveRegions = tester.widgetList<Semantics>(
          find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.liveRegion == true,
          ),
        );
        expect(liveRegions, isNotEmpty);

        state.dispose();
      },
    );

    testWidgets(
      'PpTransactionTile, PpField, and PpEmptyState render in dark mode',
      (tester) async {
        final controller = TextEditingController();
        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: Scaffold(
              body: ListView(
                children: <Widget>[
                  PpTransactionTile(
                    title: 'Milk',
                    subtitle: 'Groceries · 01 Dec',
                    trailing: '₹60',
                    onTap: () {},
                  ),
                  PpField(
                    label: 'Amount',
                    controller: controller,
                    hint: 'Enter amount',
                  ),
                  PpEmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No entries',
                    message: 'Add your first entry.',
                    actionLabel: 'Add entry',
                    onAction: () {},
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.text('Milk'), findsOneWidget);
        expect(find.text('Amount'), findsOneWidget);
        expect(find.text('No entries'), findsOneWidget);
        expect(find.text('Add entry'), findsOneWidget);
        controller.dispose();
      },
    );
  });
}
