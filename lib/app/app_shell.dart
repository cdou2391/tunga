import 'package:flutter/material.dart';

import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/send_money_screen.dart';
import '../transactions/activities_screen.dart';
import 'more_screen.dart';
import 'placeholder_screen.dart';

/// The app's main tabs, with the bottom navigation bar.
///
/// Each tab keeps its place when another is open. The app opens on Pay. Home and
/// Insights are placeholders until they're built.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.ledger, required this.payments});

  final Ledger ledger;
  final PaymentOrchestrator payments;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const int _payIndex = 1;

  int _index = _payIndex;

  /// Goes up on every tab change, so a tab shows what other tabs changed.
  int _refreshCount = 0;

  @override
  void initState() {
    super.initState();
    // A payment may have been interrupted when the app last stopped.
    widget.payments.recover();
  }

  void _select(int index) {
    if (index == _index) return;
    setState(() {
      _index = index;
      _refreshCount++;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Back returns to Pay before it leaves the app.
      canPop: _index == _payIndex,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(_payIndex);
      },
      child: Scaffold(
        // Each tab has its own scaffold, which makes room for the keyboard.
        resizeToAvoidBottomInset: false,
        body: IndexedStack(
          index: _index,
          children: [
            const PlaceholderScreen(
              title: 'Home',
              icon: Icons.home_outlined,
              heading: 'Home is coming',
              message:
                  'For now, send money from Pay, and find your accounts in '
                  'More.',
            ),
            SendMoneyScreen(
              ledger: widget.ledger,
              payments: widget.payments,
              refreshCount: _refreshCount,
            ),
            const PlaceholderScreen(
              title: 'Insights',
              icon: Icons.bar_chart,
              heading: 'Insights are coming',
              message:
                  'Ranga will show your spending and income here once this is '
                  'built.',
            ),
            ActivitiesScreen(
              ledger: widget.ledger,
              payments: widget.payments,
              refreshCount: _refreshCount,
            ),
            MoreScreen(ledger: widget.ledger, payments: widget.payments),
          ],
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Divider(),
            NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: _select,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.send_outlined),
                  selectedIcon: Icon(Icons.send),
                  label: 'Pay',
                ),
                NavigationDestination(
                  icon: Icon(Icons.bar_chart_outlined),
                  selectedIcon: Icon(Icons.bar_chart),
                  label: 'Insights',
                ),
                NavigationDestination(
                  icon: Icon(Icons.schedule_outlined),
                  selectedIcon: Icon(Icons.schedule),
                  label: 'Activities',
                ),
                NavigationDestination(
                  icon: Icon(Icons.arrow_upward),
                  label: 'More',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
