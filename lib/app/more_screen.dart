import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart';
import '../backup/backup_screen.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../categories/categories_screen.dart';
import '../fx/reporting_currency.dart';
import '../export/data_export_screen.dart';
import '../ledger/ledger.dart';
import '../loans/loans_screen.dart';
import '../payments/payment_orchestrator.dart';
import '../planned/planned_payments_screen.dart';
import '../profile/profile_screen.dart';
import '../profile/user_profile.dart';
import '../security/app_lock.dart';
import '../theme/app_theme.dart';
import '../theme/ranga_theme.dart';
import '../updates/app_update_scope.dart';

/// The directory of secondary features, as flat rows under hairlines.
class MoreScreen extends StatelessWidget {
  const MoreScreen({
    super.key,
    required this.ledger,
    required this.payments,
    required this.appLock,
    required this.appTheme,
    this.profileStore = const SecureProfileStore(),
    this.reportingCurrency,
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;
  final AppLock appLock;
  final AppTheme appTheme;
  final ProfileStore profileStore;
  final ReportingCurrency? reportingCurrency;

  @override
  Widget build(BuildContext context) {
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
        icon: Icons.person_outline,
        label: 'Profile',
        onTap: () => open(
          ProfileScreen(
            appLock: appLock,
            appTheme: appTheme,
            profileStore: profileStore,
            reportingCurrency: reportingCurrency,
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
    ];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: RangaSpacing.gutter,
        title: Text('More', style: RangaText.screenTitle),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            RangaSpacing.gutter,
            RangaSpacing.base,
            RangaSpacing.gutter,
            MediaQuery.paddingOf(context).bottom + RangaSpacing.base,
          ),
          children: [
            for (final (index, row) in rows.indexed) ...[
              if (index > 0) Divider(color: RangaColors.border),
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
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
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
                  color: RangaColors.iconTint,
                  border: Border.all(color: RangaColors.border),
                  borderRadius: BorderRadius.circular(RangaSpacing.smallRadius),
                ),
                child: Icon(icon, size: 20, color: RangaColors.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: RangaText.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Icon(Icons.chevron_right, color: RangaColors.tertiaryText),
            ],
          ),
        ),
      ),
    );
  }
}
