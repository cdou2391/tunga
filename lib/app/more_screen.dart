import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../accounts/accounts_screen.dart';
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
import '../planned/planned_payments_screen.dart';
import '../profile/about_screen.dart';
import '../profile/profile_screen.dart';
import '../profile/user_profile.dart';
import '../security/app_lock.dart';
import '../theme/app_theme.dart';
import '../theme/tunga_theme.dart';
import '../updates/app_restart.dart';
import '../updates/app_update_scope.dart';
import '../updates/app_updates_screen.dart';
import '../budgets/budgets_screen.dart';
import 'home_screen.dart' show BalancePrivacyStore, SecureBalancePrivacyStore;

/// The directory of secondary features, as flat rows under hairlines.
class MoreScreen extends StatefulWidget {
  const MoreScreen({
    super.key,
    required this.ledger,
    required this.payments,
    required this.appLock,
    required this.appTheme,
    this.profileStore = const SecureProfileStore(),
    this.reportingCurrency,
    this.monthStart,
    this.privacyStore = const SecureBalancePrivacyStore(),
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

  /// How the installed version is found. Tests can provide their own.
  final Future<String> Function() readVersion;

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends State<MoreScreen> {
  String? _version;

  @override
  void initState() {
    super.initState();
    _loadVersion();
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
    void open(Widget screen) =>
        Navigator.of(context)
            .push<void>(MaterialPageRoute(builder: (_) => screen));
    final rows = [
      _MoreRow(
        icon: Icons.account_balance_wallet_outlined,
        label: 'Accounts',
        onTap: () => open(AccountsScreen(ledger: ledger, payments: payments)),
      ),
      _MoreRow(
        icon: Icons.category_outlined,
        label: 'Categories',
        onTap: () => open(CategoriesScreen(ledger: ledger)),
      ),
      _MoreRow(
        icon: Icons.people_outline,
        label: 'Beneficiaries',
        onTap: () =>
            open(BeneficiariesScreen(ledger: ledger, payments: payments)),
      ),
      _MoreRow(
        icon: Icons.event_repeat,
        label: 'Planned payments',
        onTap: () =>
            open(PlannedPaymentsScreen(ledger: ledger, payments: payments)),
      ),
      _MoreRow(
        icon: Icons.account_balance_outlined,
        label: 'Loans',
        onTap: () => open(LoansScreen(ledger: ledger, payments: payments)),
      ),
      _MoreRow(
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
      _MoreRow(
        icon: Icons.pie_chart_outline,
        label: 'Budgets',
        onTap: () => open(
          BudgetsScreen(
            ledger: ledger,
            payments: payments,
            privacyStore: widget.privacyStore,
          ),
        ),
      ),
      _MoreRow(
        icon: Icons.person_outline,
        label: 'Profile',
        onTap: () => open(
          ProfileScreen(
            appLock: widget.appLock,
            appTheme: widget.appTheme,
            profileStore: widget.profileStore,
            reportingCurrency: widget.reportingCurrency,
            monthStart: widget.monthStart,
            plans: ledger.plans,
            places: ledger.places,
            placeReader: payments.placeReader,
          ),
        ),
      ),
      _MoreRow(
        icon: Icons.file_upload_outlined,
        label: 'Data export',
        onTap: () => open(DataExportScreen(ledger: ledger)),
      ),
      _MoreRow(
        icon: Icons.settings_backup_restore,
        label: 'Backup',
        onTap: () {
          final restarter = AppUpdateScope.maybeOf(context)?.restarter;
          open(
            restarter == null
                ? BackupScreen(ledger: ledger)
                : BackupScreen(ledger: ledger, restarter: restarter),
          );
        },
      ),
      _MoreRow(
        icon: Icons.system_update_alt,
        label: 'Check for updates',
        onTap: () {
          final scope = AppUpdateScope.maybeOf(context);
          open(
            AppUpdatesScreen(
              updates: scope?.updates,
              restarter: scope?.restarter ?? const AndroidAppRestarter(),
            ),
          );
        },
      ),
      _MoreRow(
        icon: Icons.info_outline,
        label: 'About tunga',
        detail: _version == null ? null : 'Version $_version',
        onTap: () => open(AboutScreen(version: _version)),
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: TungaSpacing.gutter,
        title: Text('More', style: TungaText.screenTitle),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            TungaSpacing.gutter,
            TungaSpacing.base,
            TungaSpacing.gutter,
            MediaQuery.paddingOf(context).bottom + TungaSpacing.base,
          ),
          children: [
            for (final (index, row) in rows.indexed) ...[
              if (index > 0) Divider(color: TungaColors.border),
              row,
            ],
          ],
        ),
      ),
    );
  }
}

/// One feature: an icon tile, its name, and a chevron.
class _MoreRow extends StatelessWidget {
  const _MoreRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.detail,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// A line under the name, such as the version.
  final String? detail;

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
                  borderRadius: BorderRadius.circular(TungaSpacing.smallRadius),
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
              Icon(Icons.chevron_right, color: TungaColors.tertiaryText),
            ],
          ),
        ),
      ),
    );
  }
}
