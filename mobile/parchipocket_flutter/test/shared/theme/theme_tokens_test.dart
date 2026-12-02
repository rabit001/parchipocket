import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/shared/theme/theme.dart';

void main() {
  group('Pass 1: PpThemeColors & Design Tokens', () {
    testWidgets('Light theme resolves PpThemeColors.light', (tester) async {
      late PpThemeColors resolved;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildPpTheme(),
          home: Builder(
            builder: (context) {
              resolved = PpThemeColors.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(resolved.page, PpThemeColors.light.page);
      expect(resolved.card, PpThemeColors.light.card);
      expect(resolved.soft, PpThemeColors.light.soft);
      expect(resolved.accent, PpColors.forest);
      expect(resolved.accentText, PpColors.forest);
      expect(resolved.secondary, const Color(0xFF5A685D));
    });

    testWidgets(
      'Dark theme resolves PpThemeColors.dark with accessible accentText',
      (tester) async {
        late PpThemeColors resolved;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: Builder(
              builder: (context) {
                resolved = PpThemeColors.of(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        expect(resolved.page, PpThemeColors.dark.page);
        expect(resolved.card, PpThemeColors.dark.card);
        expect(resolved.soft, PpThemeColors.dark.soft);
        expect(resolved.accent, PpColors.forest);
        expect(resolved.accentText, const Color(0xFF4DB687));
        expect(resolved.secondary, const Color(0xFF98A69C));
      },
    );

    test('Spacing and radii tokens follow 4dp grid and 8/12/16 scale', () {
      expect(PpSpacing.s4, 4.0);
      expect(PpSpacing.s8, 8.0);
      expect(PpSpacing.s12, 12.0);
      expect(PpSpacing.s16, 16.0);
      expect(PpSpacing.s20, 20.0);
      expect(PpSpacing.s24, 24.0);

      expect(PpRadii.sm, 8.0);
      expect(PpRadii.md, 12.0);
      expect(PpRadii.lg, 16.0);
    });

    test('Button themes standardize minimum height to 48 dp', () {
      final light = buildPpTheme();
      final dark = buildPpDarkTheme();

      expect(
        light.elevatedButtonTheme.style?.minimumSize?.resolve(<WidgetState>{}),
        const Size.fromHeight(48),
      );
      expect(
        light.outlinedButtonTheme.style?.minimumSize?.resolve(<WidgetState>{}),
        const Size.fromHeight(48),
      );
      expect(
        dark.elevatedButtonTheme.style?.minimumSize?.resolve(<WidgetState>{}),
        const Size.fromHeight(48),
      );
      expect(
        dark.outlinedButtonTheme.style?.minimumSize?.resolve(<WidgetState>{}),
        const Size.fromHeight(48),
      );
    });
  });
}
