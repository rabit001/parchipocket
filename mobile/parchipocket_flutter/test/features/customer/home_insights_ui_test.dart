import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/state/app_state.dart';
import 'package:parchipocket/features/customer/presentation/customer_screens.dart';
import 'package:parchipocket/shared/theme/theme.dart';

void main() {
  group('Pass 3: Home & Insights UI', () {
    testWidgets(
      'CustomerHomeScreen renders sentence-case labels and dark-mode stat cards',
      (tester) async {
        final state = AppState();
        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: CustomerHomeScreen(state: state),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Total household spend'), findsOneWidget);
        expect(find.text('Spent today'), findsOneWidget);
        expect(find.text('Purchases today'), findsOneWidget);
        expect(find.text('TOTAL HOUSEHOLD SPEND'), findsNothing);
        expect(find.text('SPENT TODAY'), findsNothing);

        final spentTodayLabel = tester.widget<Text>(find.text('Spent today'));
        expect(spentTodayLabel.style?.fontSize, greaterThanOrEqualTo(11));

        // Verify _HomeStatCard uses dark card surface instead of hardcoded white.
        final darkContainers = tester.widgetList<Container>(
          find.byWidgetPredicate((w) {
            if (w is! Container) return false;
            final dec = w.decoration;
            return dec is BoxDecoration && dec.color == PpThemeColors.dark.card;
          }),
        );
        expect(darkContainers.length, greaterThanOrEqualTo(2));

        state.dispose();
      },
    );

    testWidgets(
      'InsightsScreen renders sentence-case metric, progress semantics, and reduced motion',
      (tester) async {
        final state = AppState();
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              theme: buildPpDarkTheme(),
              home: InsightsScreen(state: state),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('This month'), findsOneWidget);
        expect(find.text('THIS MONTH'), findsNothing);

        final bars =
            tester
                .widgetList<LinearProgressIndicator>(
                  find.byType(LinearProgressIndicator),
                )
                .toList();
        expect(bars, isNotEmpty);
        expect(bars.first.semanticsLabel, isNotNull);
        expect(bars.first.semanticsValue, endsWith('%'));

        state.dispose();
      },
    );
  });
}
