import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../categories/categories_screen.dart';
import '../fx/reporting_currency.dart';
import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../profile/profile_screen.dart';
import '../profile/user_profile.dart';
import '../security/app_lock.dart';
import '../theme/app_theme.dart';
import '../theme/ranga_theme.dart';

/// The directory of secondary features.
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
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'More',
          style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(RangaSpacing.screen),
          children: [
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.account_balance_wallet_outlined,
                      color: RangaColors.primary,
                    ),
                    title: const Text('Accounts'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) =>
                            AccountsScreen(ledger: ledger, payments: payments),
                      ),
                    ),
                  ),
                  const Divider(),
                  ListTile(
                    leading: Icon(
                      Icons.category_outlined,
                      color: RangaColors.primary,
                    ),
                    title: const Text('Categories'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => CategoriesScreen(ledger: ledger),
                      ),
                    ),
                  ),
                  const Divider(),
                  ListTile(
                    leading: Icon(
                      Icons.people_outline,
                      color: RangaColors.primary,
                    ),
                    title: const Text('Beneficiaries'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => BeneficiariesScreen(
                          ledger: ledger,
                          payments: payments,
                        ),
                      ),
                    ),
                  ),
                  const Divider(),
                  ListTile(
                    leading: Icon(
                      Icons.person_outline,
                      color: RangaColors.primary,
                    ),
                    title: const Text('Profile'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => ProfileScreen(
                          appLock: appLock,
                          appTheme: appTheme,
                          profileStore: profileStore,
                          reportingCurrency: reportingCurrency,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: RangaSpacing.screen),
            Text(
              'Coming later',
              style: text.titleSmall?.copyWith(
                color: RangaColors.secondaryText,
              ),
            ),
            const SizedBox(height: RangaSpacing.base),
            const Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  _UnavailableRow(Icons.file_upload_outlined, 'Data export'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnavailableRow extends StatelessWidget {
  const _UnavailableRow(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) =>
      ListTile(enabled: false, leading: Icon(icon), title: Text(label));
}
