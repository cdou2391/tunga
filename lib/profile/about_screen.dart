import 'package:flutter/material.dart';

import '../theme/tunga_theme.dart';
import '../updates/app_restart.dart';
import '../updates/app_update_scope.dart';
import '../updates/app_updates.dart';
import '../updates/app_updates_screen.dart';
import 'web_links.dart';

/// A short introduction to what tunga does and how it keeps records.
class AboutScreen extends StatelessWidget {
  const AboutScreen({
    super.key,
    this.version,
    this.links = const AndroidWebLinks(),
    this.updates,
    this.restarter,
  });

  final String? version;
  final WebLinks links;

  /// What Check for updates checks with. Without them, the app's own.
  final AppUpdates? updates;
  final AppRestarter? restarter;

  Future<void> _openPrivacyPolicy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await links.open(privacyPolicyUrl);
    } on Exception {
      // Said below.
    }
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Couldn’t open it. It’s at tunga.corecrest.tech/privacy-policy',
          ),
        ),
      );
    }
  }

  static const _features = [
    'Start MTN MoMo transfers, merchant payments and airtime purchases.',
    'Track bank accounts, mobile money, cash and other balances in multiple currencies.',
    'Record income and spending, and transfer money between your own accounts.',
    'Review transaction history, payment details and net worth.',
    'Record transactions from your MTN MoMo and Bank of Kigali texts, and find your accounts in them.',
    'Save beneficiaries for quicker payments, with their past transactions linked.',
    'Plan bills and other payments, with reminders on your phone.',
    "Track loans: what's left, the next installment and each repayment.",
  ];

  static const _sections = [
    (
      'Clear records',
      'Find your transactions and payment details in Activities. With SMS access, '
          'tunga reads texts from the MTN MoMo and Bank of Kigali senders you choose '
          'to record transactions, confirm payments and keep balances up to date. '
          'Anything it can\'t check waits in Notifications for you to confirm.',
    ),
    (
      'Privacy on your phone',
      'Your financial records, and everything tunga reads from your texts, stay '
          'encrypted on your phone. Turn on fingerprint access in Settings to protect '
          'access to tunga. Reminders are set on your phone; nothing is sent anywhere. '
          'Picking a contact uses only that name and number. Merchant places, if '
          'you turn them on, are read only while you pay and stay on your phone; '
          'with Place names on, only their coordinates go to your map service. '
          "QR codes are scanned on your phone; the camera picture isn't kept.",
    ),
    (
      'Need a hand?',
      'For a payment problem, check its details in Activities and contact your '
          'mobile money provider or bank. For anything about tunga, write to '
          'info@corecrest.tech.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget heading(String title) => Semantics(
      header: true,
      child: Text(
        title,
        style: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'About tunga',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: DefaultTextStyle.merge(
          style: text.bodyLarge?.copyWith(height: 1.5),
          child: ListView(
            padding: const EdgeInsets.all(TungaSpacing.screen),
            children: [
              Text('tunga', style: text.headlineLarge),
              if (version != null) ...[
                const SizedBox(height: TungaSpacing.fine),
                Text(
                  'Version $version',
                  style: text.bodySmall?.copyWith(
                    color: TungaColors.secondaryText,
                  ),
                ),
              ],
              const SizedBox(height: TungaSpacing.base),
              _UpdatesButton(
                updates: updates ?? AppUpdateScope.maybeOf(context)?.updates,
                restarter:
                    restarter ?? AppUpdateScope.maybeOf(context)?.restarter,
              ),
              const SizedBox(height: TungaSpacing.screen),
              const Text(
                'tunga brings everyday payments and your financial records '
                'together in one place. Send money, pay merchants, buy airtime, '
                'and keep a clear view of your accounts and transactions — '
                'built for everyday use in Rwanda.',
              ),
              const SizedBox(height: TungaSpacing.screen * 2),
              heading('What you can do'),
              const SizedBox(height: TungaSpacing.screen),
              for (final feature in _features)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const ExcludeSemantics(child: Text('•')),
                      const SizedBox(width: 12),
                      Expanded(child: Text(feature)),
                    ],
                  ),
                ),
              for (final (title, body) in _sections) ...[
                const SizedBox(height: TungaSpacing.screen * 2),
                heading(title),
                const SizedBox(height: TungaSpacing.screen),
                Text(body),
              ],
              const SizedBox(height: TungaSpacing.screen * 2),
              Text(
                'Built for Rwanda.',
                style: text.bodyMedium?.copyWith(
                  color: TungaColors.secondaryText,
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => _openPrivacyPolicy(context),
                  child: const Text('Privacy policy'),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => showLicensePage(
                    context: context,
                    applicationName: 'tunga',
                    applicationVersion: version,
                  ),
                  child: const Text('Open-source licences'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens App updates; says when an update is waiting to be applied.
class _UpdatesButton extends StatelessWidget {
  const _UpdatesButton({required this.updates, required this.restarter});

  final AppUpdates? updates;
  final AppRestarter? restarter;

  void _open(BuildContext context) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => AppUpdatesScreen(
        updates: updates,
        restarter: restarter ?? const AndroidAppRestarter(),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final updates = this.updates;
    return ListenableBuilder(
      listenable: updates ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) {
        final ready = updates?.state == AppUpdateState.restartRequired;
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: ready
              ? FilledButton.icon(
                  onPressed: () => _open(context),
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Update ready'),
                )
              : OutlinedButton.icon(
                  onPressed: () => _open(context),
                  icon: const Icon(Icons.system_update_alt),
                  label: const Text('Check for updates'),
                ),
        );
      },
    );
  }
}
