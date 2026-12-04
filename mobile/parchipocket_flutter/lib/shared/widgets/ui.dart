import 'package:flutter/material.dart';
import '../../core/state/app_state.dart';
import '../theme/theme.dart';

class PpBrandLogo extends StatelessWidget {
  const PpBrandLogo({super.key, this.height = 56});

  static const imageKey = ValueKey<String>('parchipocket-brand-logo');
  static const lightAsset = 'assets/branding/parchipocket_logo_horizontal.png';
  static const darkAsset =
      'assets/branding/parchipocket_logo_horizontal_dark.png';
  static const _aspectRatio = 1094 / 300;

  final double height;

  @override
  Widget build(BuildContext context) {
    final asset =
        Theme.of(context).brightness == Brightness.dark
            ? darkAsset
            : lightAsset;
    return Image.asset(
      asset,
      key: imageKey,
      width: height * _aspectRatio,
      height: height,
      fit: BoxFit.contain,
      semanticLabel: 'ParchiPocket',
    );
  }
}

class AppBackNavigationHandler extends StatelessWidget {
  const AppBackNavigationHandler({
    super.key,
    required this.state,
    required this.child,
    this.blockBack = false,
  });

  final AppState state;
  final Widget child;
  final bool blockBack;

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !blockBack && !state.canPopPage,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !blockBack) state.popPage();
    },
    child: child,
  );
}

class PpScaffold extends StatelessWidget {
  const PpScaffold({
    super.key,
    required this.state,
    required this.title,
    required this.body,
    this.titleWidget,
    this.backTo,
    this.showBack = true,
    this.bottomTab,
    this.trailing,
    this.bottomNav = false,
    this.padding = const EdgeInsets.fromLTRB(
      PpSpacing.s16,
      PpSpacing.s8,
      PpSpacing.s16,
      PpSpacing.s24,
    ),
  });

  final AppState state;
  final String title;
  final Widget? titleWidget;
  final Widget body;
  final String? backTo;
  final bool showBack;
  final String? bottomTab;
  final Widget? trailing;
  final bool bottomNav;
  final EdgeInsets padding;

  String get _homePage => 'customerHome';

  // Shop Owner and Street Vendor navigation is paused while the app focuses
  // on daily household spending. Their legacy screens and data remain in the
  // repository, but they are not reachable from the current navigation.
  List<({String label, IconData icon, String route})> get _tabs => const [
    (label: 'Home', icon: Icons.home_outlined, route: 'customerHome'),
    (
      label: 'Daily Log',
      icon: Icons.receipt_long_outlined,
      route: 'householdExpenses',
    ),
    (
      label: 'Add',
      icon: Icons.add_circle_outline,
      route: 'householdExpenseEntry',
    ),
    (label: 'Insights', icon: Icons.pie_chart_outline, route: 'insights'),
    (label: 'Profile', icon: Icons.person_outline, route: 'customerProfile'),
  ];

  @override
  Widget build(BuildContext context) {
    final hasError = state.cloudError != null && state.cloudError!.isNotEmpty;
    final isLoading = state.isCloudLoading;

    return Scaffold(
      appBar: AppBar(
        leading:
            showBack
                ? IconButton(
                  tooltip: 'Back',
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                  onPressed: () => state.popPage(fallback: backTo ?? _homePage),
                )
                : null,
        title: titleWidget ?? Text(title),
        actions:
            trailing != null
                ? <Widget>[trailing!]
                : bottomNav
                ? <Widget>[
                  IconButton(
                    key: const ValueKey<String>('appbar-profile-button'),
                    tooltip: 'Profile',
                    icon: const Icon(Icons.account_circle_outlined, size: 26),
                    onPressed:
                        () => state.go(
                          state.role == UserRole.customer
                              ? 'customerProfile'
                              : state.role == UserRole.shopOwner
                              ? 'shopSettings'
                              : 'vendorProfile',
                        ),
                  ),
                ]
                : null,
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: padding,
          child: Column(
            children: <Widget>[
              if (isLoading)
                Padding(
                  padding: const EdgeInsets.only(bottom: PpSpacing.s8),
                  child: Semantics(
                    label: 'Loading',
                    child: const LinearProgressIndicator(minHeight: 3),
                  ),
                ),
              if (hasError)
                Builder(
                  builder: (ctx) {
                    final tokens = PpThemeColors.of(ctx);
                    return Semantics(
                      liveRegion: true,
                      container: true,
                      explicitChildNodes: true,
                      child: Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: PpSpacing.s8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: PpSpacing.s12,
                          vertical: PpSpacing.s4,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.errorSoft,
                          borderRadius: BorderRadius.circular(PpRadii.sm),
                          border: Border.all(
                            color: tokens.error.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.error_outline,
                              size: 16,
                              color: tokens.error,
                            ),
                            const SizedBox(width: PpSpacing.s8),
                            Expanded(
                              child: Text(
                                state.cloudError!,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: tokens.error,
                                ),
                              ),
                            ),
                            Semantics(
                              button: true,
                              excludeSemantics: true,
                              label: 'Dismiss error message',
                              child: InkWell(
                                borderRadius: BorderRadius.circular(PpRadii.md),
                                onTap: () => state.clearCloudError(),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  child: Center(
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 16,
                                      color: tokens.error,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              if (state.isOffline)
                Builder(
                  builder: (ctx) {
                    final isDark = Theme.of(ctx).brightness == Brightness.dark;
                    final bannerBg =
                        isDark
                            ? const Color(0xFF2C2416)
                            : const Color(0xFFFFF8E1);
                    final bannerBorder =
                        isDark
                            ? const Color(0xFF5C4720)
                            : const Color(0xFFFFE082);
                    final bannerFg =
                        isDark
                            ? const Color(0xFFFFD54F)
                            : const Color(0xFF7F5200);
                    return Semantics(
                      liveRegion: true,
                      container: true,
                      explicitChildNodes: true,
                      child: Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: PpSpacing.s8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: PpSpacing.s12,
                          vertical: PpSpacing.s4,
                        ),
                        decoration: BoxDecoration(
                          color: bannerBg,
                          borderRadius: BorderRadius.circular(PpRadii.sm),
                          border: Border.all(color: bannerBorder),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.wifi_off_rounded,
                              size: 16,
                              color: bannerFg,
                            ),
                            const SizedBox(width: PpSpacing.s8),
                            Expanded(
                              child: Text(
                                'Offline mode: showing cached records.',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: bannerFg,
                                ),
                              ),
                            ),
                            Semantics(
                              button: true,
                              excludeSemantics: true,
                              label: 'Retry connection',
                              child: InkWell(
                                borderRadius: BorderRadius.circular(PpRadii.sm),
                                onTap: () => state.retryConnection(),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  child: Center(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: PpSpacing.s8,
                                      ),
                                      child: Text(
                                        'Retry',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: bannerFg,
                                          decoration: TextDecoration.underline,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              Expanded(child: body),
            ],
          ),
        ),
      ),
      bottomNavigationBar:
          bottomNav
              ? NavigationBar(
                height: 68,
                selectedIndex:
                    _tabs
                        .indexWhere(
                          (tab) => tab.route == (bottomTab ?? state.page),
                        )
                        .clamp(0, _tabs.length - 1)
                        .toInt(),
                onDestinationSelected:
                    (index) => state.selectTab(_tabs[index].route),
                destinations: _tabs
                    .map(
                      (tab) => NavigationDestination(
                        icon: Icon(tab.icon),
                        label: tab.label,
                      ),
                    )
                    .toList(growable: false),
              )
              : null,
    );
  }
}

class PpPrimaryButton extends StatelessWidget {
  const PpPrimaryButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.icon,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: ElevatedButton(
      onPressed: onPressed,
      child:
          icon == null
              ? Text(label)
              : Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(icon, size: 18),
                  const SizedBox(width: 8),
                  Flexible(child: Text(label, textAlign: TextAlign.center)),
                ],
              ),
    ),
  );
}

class PpSecondaryButton extends StatelessWidget {
  const PpSecondaryButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.icon,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: OutlinedButton(
      onPressed: onPressed,
      child:
          icon == null
              ? Text(label)
              : Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(icon, size: 18),
                  const SizedBox(width: 8),
                  Flexible(child: Text(label, textAlign: TextAlign.center)),
                ],
              ),
    ),
  );
}

class PpCard extends StatelessWidget {
  const PpCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.color,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Card(
    color: color ?? Theme.of(context).cardTheme.color,
    child: Padding(padding: padding, child: child),
  );
}

class PpSectionTitle extends StatelessWidget {
  const PpSectionTitle(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = PpThemeColors.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: tokens.ink,
            ),
          ),
        ),
        if (action != null)
          TextButton(
            onPressed: onAction,
            child: Text(
              action!,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
      ],
    );
  }
}

class PpDemoNotice extends StatelessWidget {
  const PpDemoNotice({
    super.key,
    this.message =
        'Demo mode. Data is stored locally in this running app only.',
  });
  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = PpThemeColors.of(context);
    return Container(
      padding: const EdgeInsets.all(PpSpacing.s12),
      decoration: BoxDecoration(
        color: tokens.soft,
        borderRadius: BorderRadius.circular(PpRadii.md),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.info_outline, size: 18, color: tokens.accentText),
          const SizedBox(width: PpSpacing.s8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 11, height: 1.4, color: tokens.ink),
            ),
          ),
        ],
      ),
    );
  }
}

class PpMetricCard extends StatelessWidget {
  const PpMetricCard({
    super.key,
    required this.label,
    required this.value,
    this.subtitle,
    this.color = PpColors.forest,
  });
  final String label;
  final String value;
  final String? subtitle;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = PpThemeColors.of(context);
    final effectiveColor = color == PpColors.forest ? tokens.accentText : color;
    return MergeSemantics(
      child: PpCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: tokens.secondary,
              ),
            ),
            const SizedBox(height: PpSpacing.s8),
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                color: effectiveColor,
              ),
            ),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: PpSpacing.s4),
              Text(
                subtitle!,
                style: TextStyle(fontSize: 11, color: tokens.secondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String money(num value) => '₹${value.toStringAsFixed(value % 1 == 0 ? 0 : 2)}';
String formatShortDate(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')} ${_month(value.month)}';
String formatDateTime(DateTime value) =>
    '${formatShortDate(value)} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
String _month(int month) =>
    const <String>[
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
    ][month - 1];

class PpTransactionTile extends StatelessWidget {
  const PpTransactionTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.onTap,
    this.icon = Icons.storefront_outlined,
  });
  final String title;
  final String subtitle;
  final String trailing;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = PpThemeColors.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: PpSpacing.s8),
      child: InkWell(
        borderRadius: BorderRadius.circular(PpRadii.lg),
        onTap: onTap,
        child: Semantics(
          button: true,
          excludeSemantics: true,
          label: '$title, $subtitle, $trailing',
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: PpSpacing.s12,
              vertical: PpSpacing.s12,
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: tokens.soft,
                    borderRadius: BorderRadius.circular(PpRadii.sm),
                  ),
                  child: Icon(icon, size: 20, color: tokens.accentText),
                ),
                const SizedBox(width: PpSpacing.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: tokens.ink,
                        ),
                      ),
                      const SizedBox(height: PpSpacing.s4),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: tokens.secondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: PpSpacing.s8),
                Text(
                  trailing,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                    color: tokens.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PpField extends StatelessWidget {
  const PpField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.keyboardType,
    this.readOnly = false,
    this.maxLines = 1,
  });
  final String label;
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;
  final bool readOnly;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final tokens = PpThemeColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: tokens.secondary,
          ),
        ),
        const SizedBox(height: PpSpacing.s8),
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          readOnly: readOnly,
          maxLines: maxLines,
          decoration: InputDecoration(hintText: hint),
        ),
      ],
    );
  }
}

class PpEmptyState extends StatelessWidget {
  const PpEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = PpThemeColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: PpSpacing.s24,
          horizontal: PpSpacing.s24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: tokens.soft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: tokens.accentText, size: 28),
            ),
            const SizedBox(height: PpSpacing.s16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 16,
                color: tokens.ink,
              ),
            ),
            const SizedBox(height: PpSpacing.s8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: tokens.secondary,
                height: 1.4,
              ),
            ),
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(height: PpSpacing.s16),
              ElevatedButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(actionLabel!),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(160, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: PpSpacing.s16,
                    vertical: PpSpacing.s8,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

extension PpFirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
