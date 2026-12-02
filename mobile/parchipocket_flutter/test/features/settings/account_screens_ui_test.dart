import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/state/app_state.dart';
import 'package:parchipocket/features/settings/presentation/common_screens.dart';
import 'package:parchipocket/shared/theme/theme.dart';
import 'package:parchipocket/shared/widgets/ui.dart';

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  return l1 > l2 ? (l1 + 0.05) / (l2 + 0.05) : (l2 + 0.05) / (l1 + 0.05);
}

void main() {
  group('Pass 6: Account Screens Light & Dark Mode UI', () {
    for (final entry
        in <String, ({ThemeData theme, PpThemeColors tokens})>{
          'light': (theme: buildPpTheme(), tokens: PpThemeColors.light),
          'dark': (theme: buildPpDarkTheme(), tokens: PpThemeColors.dark),
        }.entries) {
      testWidgets(
        'PrivacyScreen error card & OutlinedButton use ${entry.key} tokens with >= 4.5:1 contrast',
        (tester) async {
          final state = AppState();
          addTearDown(state.dispose);

          await tester.pumpWidget(
            MaterialApp(
              theme: entry.value.theme,
              home: PrivacyScreen(state: state),
            ),
          );
          await tester.pumpAndSettle();

          final deleteHeading = tester.widget<Text>(
            find.text('Delete account'),
          );
          expect(deleteHeading.style?.color, entry.value.tokens.error);

          final errorCards =
              tester
                  .widgetList<PpCard>(find.byType(PpCard))
                  .where((c) => c.color == entry.value.tokens.errorSoft)
                  .toList();
          expect(errorCards, hasLength(1));

          final button = tester.widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Review account deletion'),
          );
          final fg = button.style?.foregroundColor?.resolve(<WidgetState>{});
          expect(fg, entry.value.tokens.error);
          expect(
            _contrastRatio(fg!, entry.value.tokens.errorSoft),
            greaterThanOrEqualTo(4.5),
          );
        },
      );

      testWidgets(
        'DeleteAccountReviewScreen notice card uses ${entry.key} tokens with >= 4.5:1 contrast',
        (tester) async {
          final state = AppState();
          addTearDown(state.dispose);

          await tester.pumpWidget(
            MaterialApp(
              theme: entry.value.theme,
              home: DeleteAccountReviewScreen(state: state),
            ),
          );
          await tester.pumpAndSettle();

          final noticeCards =
              tester
                  .widgetList<PpCard>(find.byType(PpCard))
                  .where((c) => c.color == entry.value.tokens.soft)
                  .toList();
          expect(noticeCards, hasLength(1));

          final heading = tester.widget<Text>(
            find.text('Important Notice regarding Receipts:'),
          );
          expect(heading.style?.color, entry.value.tokens.ink);
          expect(
            _contrastRatio(heading.style!.color!, entry.value.tokens.soft),
            greaterThanOrEqualTo(4.5),
          );
        },
      );

      testWidgets(
        'LogoutScreen & DeleteAccountConfirmScreen use ${entry.key} tokens',
        (tester) async {
          final state = AppState();
          addTearDown(state.dispose);

          await tester.pumpWidget(
            MaterialApp(
              theme: entry.value.theme,
              home: LogoutScreen(state: state),
            ),
          );
          await tester.pumpAndSettle();

          final logoutAvatar = tester.widget<CircleAvatar>(
            find.byType(CircleAvatar),
          );
          expect(logoutAvatar.backgroundColor, entry.value.tokens.soft);

          final logoutSubtitle = tester.widget<Text>(
            find.text(
              'You will need to sign in again to access your account in the live app.',
            ),
          );
          expect(logoutSubtitle.style?.color, entry.value.tokens.secondary);

          await tester.pumpWidget(
            MaterialApp(
              theme: entry.value.theme,
              home: DeleteAccountConfirmScreen(state: state),
            ),
          );
          await tester.pumpAndSettle();

          final demoAvatar = tester.widget<CircleAvatar>(
            find.byType(CircleAvatar),
          );
          expect(demoAvatar.backgroundColor, entry.value.tokens.soft);

          final demoText = tester.widget<Text>(
            find.text(
              'You are exploring ParchiPocket in offline demo mode. No remote Firebase cloud account exists for this session.',
            ),
          );
          expect(demoText.style?.color, entry.value.tokens.secondary);
        },
      );
    }
  });
}
