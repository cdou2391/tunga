import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../accounts/accounts_screen.dart';
import '../backup/device_settings.dart';
import '../backup/backup_screen.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../categories/categories_screen.dart';
import '../fx/reporting_currency.dart';
import '../goals/goals_screen.dart';
import '../insights/month_start_setting.dart';
import '../export/data_export_screen.dart';
import '../ledger/ledger.dart';
import '../loans/loans_screen.dart';
import '../payments/payment_orchestrator.dart';
import '../places/merchant_places_screen.dart';
import '../planned/planned_payments_screen.dart';
import '../profile/about_screen.dart';
import '../profile/profile_card.dart';
import '../profile/profile_screen.dart';
import '../profile/user_profile.dart';
import '../security/app_lock.dart';
import '../theme/app_theme.dart';
import '../theme/tunga_theme.dart';
import '../updates/app_update_scope.dart';
import '../updates/app_updates.dart';
import 'home_screen.dart' show BalancePrivacyStore, SecureBalancePrivacyStore;

/// The menu that slides in from the left: the directory of secondary
/// features, in groups of rows under hairlines, under who's using the app,
/// which can be changed here.
class AppMenu extends StatefulWidget {
  const AppMenu({
    super.key,
    required this.ledger,
    required this.payments,
    required this.appLock,
    required this.appTheme,
    this.profileStore = const SecureProfileStore(),
    this.reportingCurrency,
    this.monthStart,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.settings,
    this.readVersion = _installedVersion,
  });

  static Future<String> _installedVersion() async =>
      (await PackageInfo.fromPlatform()).version;

  final Ledger ledger;
  final PaymentOrchestrator payments;
  final AppLock appLock;
  final AppTheme appTheme;
  final ProfileStore profileStore;
  final ReportingCurrency? reportingCurrency;
  final MonthStartSetting? monthStart;

  /// Whether amounts are hidden, as chosen on Home.
  final BalancePrivacyStore privacyStore;

  /// The settings kept on the phone, for backups to carry.
  final DeviceSettings? settings;

  /// How the installed version is found. Tests can provide their own.
  final Future<String> Function() readVersion;

  @override
  State<AppMenu> createState() => _AppMenuState();
}

class _AppMenuState extends State<AppMenu> {
  String? _version;
  UserProfile? _profile;

  @override
  void initState() {
    super.initState();
    _loadVersion();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    UserProfile? profile;
    try {
      profile = await widget.profileStore.read();
    } on Exception {
      // Shown as not added yet.
    }
    if (mounted) setState(() => _profile = profile);
  }

  Future<void> _loadVersion() async {
    try {
      final version = await widget.readVersion();
      if (mounted) setState(() => _version = version);
    } on Exception {
      // About stays available even when the version can't be read.
    }
  }

  @override
  Widget build(BuildContext context) {
    final ledger = widget.ledger;
    final payments = widget.payments;
    // The menu closes first, so coming back shows the tab.
    Future<void> open(Widget screen) {
      Scaffold.maybeOf(context)?.closeDrawer();
      return Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => screen));
    }

    Future<void> openSettings() async {
      await open(
        ProfileScreen(
          appLock: widget.appLock,
          appTheme: widget.appTheme,
          reportingCurrency: widget.reportingCurrency,
          monthStart: widget.monthStart,
          plans: ledger.plans,
          places: ledger.places,
          placeReader: payments.placeReader,
          privacyStore: widget.privacyStore,
        ),
      );
    }

    Future<void> editProfile() async {
      final saved = await Navigator.of(context).push<UserProfile>(
        MaterialPageRoute(
          builder: (_) =>
              EditProfileScreen(store: widget.profileStore, profile: _profile),
        ),
      );
      if (saved != null && mounted) setState(() => _profile = saved);
    }

    final updates = AppUpdateScope.maybeOf(context)?.updates;
    final groups = <(String, List<Widget>)>[
      (
        'MONEY',
        [
          _MenuRow(
            icon: Icons.account_balance_wallet_outlined,
            label: 'Accounts',
            onTap: () =>
                open(AccountsScreen(ledger: ledger, payments: payments)),
          ),
          _MenuRow(
            icon: Icons.flag_outlined,
            label: 'Goals',
            onTap: () => open(
              GoalsScreen(
                ledger: ledger,
                payments: payments,
                privacyStore: widget.privacyStore,
              ),
            ),
          ),
          _MenuRow(
            icon: Icons.account_balance_outlined,
            label: 'Loans',
            onTap: () => open(LoansScreen(ledger: ledger, payments: payments)),
          ),
          _MenuRow(
            icon: Icons.event_repeat,
            label: 'Planned payments',
            onTap: () =>
                open(PlannedPaymentsScreen(ledger: ledger, payments: payments)),
          ),
        ],
      ),
      (
        'PEOPLE & LABELS',
        [
          _MenuRow(
            icon: Icons.people_outline,
            label: 'Beneficiaries',
            onTap: () =>
                open(BeneficiariesScreen(ledger: ledger, payments: payments)),
          ),
          _MenuRow(
            icon: Icons.category_outlined,
            label: 'Categories',
            onTap: () => open(CategoriesScreen(ledger: ledger)),
          ),
          _MenuRow(
            icon: Icons.storefront_outlined,
            label: 'Merchant places',
            onTap: () => open(
              MerchantPlacesScreen(
                places: ledger.places,
                reader: payments.placeReader,
              ),
            ),
          ),
        ],
      ),
      (
        'YOUR DATA',
        [
          _MenuRow(
            icon: Icons.settings_backup_restore,
            label: 'Backup',
            onTap: () {
              final restarter = AppUpdateScope.maybeOf(context)?.restarter;
              open(
                restarter == null
                    ? BackupScreen(ledger: ledger, settings: widget.settings)
                    : BackupScreen(
                        ledger: ledger,
                        restarter: restarter,
                        settings: widget.settings,
                      ),
              );
            },
          ),
          _MenuRow(
            icon: Icons.file_upload_outlined,
            label: 'Data export',
            onTap: () => open(DataExportScreen(ledger: ledger)),
          ),
        ],
      ),
      (
        'APP',
        [
          _MenuRow(
            icon: Icons.settings_outlined,
            label: 'Settings',
            onTap: openSettings,
          ),
          ListenableBuilder(
            listenable: updates ?? const AlwaysStoppedAnimation(0),
            builder: (context, _) {
              final ready = updates?.state == AppUpdateState.restartRequired;
              final version = _version == null ? null : 'Version $_version';
              return _MenuRow(
                icon: Icons.info_outline,
                label: 'About tunga',
                detail: ready
                    ? [?version, 'Update ready'].join(' · ')
                    : version,
                hasNews: ready,
                onTap: () => open(
                  AboutScreen(
                    version: _version,
                    updates: updates,
                    restarter: AppUpdateScope.maybeOf(context)?.restarter,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    ];
    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            TungaSpacing.gutter,
            TungaSpacing.base,
            TungaSpacing.gutter,
            TungaSpacing.base,
          ),
          children: [
            ProfileCard(profile: _profile, onEdit: editProfile),
            for (final (title, rows) in groups) ...[
              const SizedBox(height: TungaSpacing.screen + 4),
              Padding(
                padding: const EdgeInsets.only(bottom: TungaSpacing.fine),
                child: Semantics(
                  header: true,
                  child: Text(title, style: TungaText.overline),
                ),
              ),
              for (final (index, row) in rows.indexed) ...[
                if (index > 0) Divider(color: TungaColors.border),
                row,
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// One feature: an icon tile, its name, and a chevron.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.detail,
    this.hasNews = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// A line under the name, such as the version.
  final String? detail;

  /// Shows a dot, such as when an update is ready.
  final bool hasNews;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: detail == null ? label : '$label, $detail',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: TungaColors.iconTint,
                  border: Border.all(color: TungaColors.border),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 20, color: TungaColors.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TungaText.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (detail != null)
                      Text(
                        detail!,
                        style: TungaText.bodySmall.copyWith(
                          color: TungaColors.secondaryText,
                        ),
                      ),
                  ],
                ),
              ),
              if (hasNews)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: TungaSpacing.base),
                  decoration: BoxDecoration(
                    color: TungaColors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              Icon(Icons.chevron_right, color: TungaColors.tertiaryText),
            ],
          ),
        ),
      ),
    );
  }
}

/// The room [menuButton] takes at the left of an app bar.
const double menuButtonWidth =
    TungaSpacing.gutter - 2 + TungaSpacing.touchTarget;

/// The button at the top-left of a tab that opens the menu, or null on a
/// screen opened on top of the tabs, which keeps its back button.
Widget? menuButton(BuildContext context) {
  // Tabs have scaffolds of their own; the menu is on the one around them all.
  final shell = context.findRootAncestorStateOfType<ScaffoldState>();
  if (shell == null || !shell.hasDrawer) return null;
  return Padding(
    padding: const EdgeInsets.only(left: TungaSpacing.gutter - 2),
    child: Center(
      child: IconButton(
        tooltip: 'Menu',
        icon: const Icon(Icons.menu, size: 20),
        style: IconButton.styleFrom(
          fixedSize: const Size.square(TungaSpacing.tapTarget),
          foregroundColor: TungaColors.text,
          side: BorderSide(color: TungaColors.border),
        ),
        onPressed: shell.openDrawer,
      ),
    ),
  );
}
