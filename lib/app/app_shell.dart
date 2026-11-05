import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart';
import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/send_money_screen.dart';
import '../transactions/activities_screen.dart';
import 'more_screen.dart';

/// The app's main tabs, with the bottom navigation bar.
///
/// Each tab keeps its place when another is open. Home shows the accounts
/// until the payments-first Home is built.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.ledger, required this.payments});

  final Ledger ledger;
  final PaymentOrchestrator payments;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const int _homeIndex = 0;

  int _index = _homeIndex;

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
      // Back returns to Home before it leaves the app.
      canPop: _index == _homeIndex,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(_homeIndex);
      },
      child: Scaffold(
        // Each tab has its own scaffold, which makes room for the keyboard.
        resizeToAvoidBottomInset: false,
        body: IndexedStack(
          index: _index,
          children: [
            AccountsScreen(ledger: widget.ledger, refreshCount: _refreshCount),
            SendMoneyScreen(
              ledger: widget.ledger,
              payments: widget.payments,
              refreshCount: _refreshCount,
            ),
            ActivitiesScreen(
              ledger: widget.ledger,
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
