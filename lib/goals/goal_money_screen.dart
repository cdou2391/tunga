import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../accounts/account_labels.dart';
import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../planned/due_dates.dart';
import '../theme/tunga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/hidden_amount.dart';
import '../widgets/tunga_dropdown_field.dart';
import 'goal_calculations.dart';
import 'goal_types.dart';
import 'goal_widgets.dart';

/// What's being done with a goal's money.
enum GoalMoney {
  reserve('Reserve money', 'Reserve', 'The money stays in the account.'),
  release('Release', 'Release', 'The money stays in the account.'),
  move('Move', 'Move', 'This doesn\'t transfer money.'),
  use('Use money', 'Save', 'This doesn\'t record a payment.');

  const GoalMoney(this.title, this.action, this.note);

  final String title;
  final String action;
  final String note;
}

/// Reserves, releases, moves or uses money for one goal.
class GoalMoneyScreen extends StatefulWidget {
  const GoalMoneyScreen({
    super.key,
    required this.ledger,
    required this.goalId,
    required this.kind,
    this.privacyStore = const SecureBalancePrivacyStore(),
  });

  final Ledger ledger;
  final String goalId;
  final GoalMoney kind;
  final BalancePrivacyStore privacyStore;

  @override
  State<GoalMoneyScreen> createState() => _GoalMoneyScreenState();
}

class _GoalMoneyScreenState extends State<GoalMoneyScreen> with HidesAmounts {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _fromMenu = MenuController();
  final _toMenu = MenuController();

  // One per visit, so a double tap can't do it twice.
  final String _operationId = const Uuid().v7();
  late GoalsSnapshot _snapshot;
  late GoalProgress _progress;
  List<AccountFunding> _eligible = const [];
  String? _fromId;
  String? _toId;
  GoalPayment? _payment;
  bool _saving = false;

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  GoalMoney get _kind => widget.kind;

  @override
  void initState() {
    super.initState();
    _snapshot = widget.ledger.goals.load();
    _progress = _snapshot.of(widget.goalId)!;
    _eligible = [
      for (final funding in _snapshot.funding.values)
        if (funding.isEligible &&
            funding.account.currency == _progress.goal.currency)
          funding,
    ];
    _fromId = _from.keys.firstOrNull;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  /// The accounts to choose from, and how much each has for this.
  Map<String, (TrackedAccount, int)> get _from => _kind == GoalMoney.reserve
      ? {
          for (final funding in _eligible)
            funding.accountId: (funding.account, funding.unallocatedMinor),
        }
      : {
          for (final allocation in _progress.allocations)
            allocation.account.id: (
              allocation.account,
              allocation.reservedMinor,
            ),
        };

  Map<String, (TrackedAccount, int)> get _to => {
    for (final funding in _eligible)
      if (funding.accountId != _fromId)
        funding.accountId: (funding.account, funding.unallocatedMinor),
  };

  Future<void> _pickPayment() async {
    final from = _fromId;
    if (from == null) return;
    final chosen = await Navigator.of(context).push<GoalPayment>(
      MaterialPageRoute(
        builder: (_) => GoalPaymentPicker(
          ledger: widget.ledger,
          accountId: from,
          currency: _progress.goal.currency,
          privacyStore: widget.privacyStore,
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _payment = chosen;
      // A hidden amount isn't filled in where it would show.
      if (_amount.text.isEmpty && !isHidden) {
        final reserved = _from[from]!.$2;
        _amount.text = formatAmount(
          chosen.paidMinor < reserved ? chosen.paidMinor : reserved,
          _progress.goal.currency,
        );
      }
    });
  }

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final goals = widget.ledger.goals;
    final amount = parseAmount(_amount.text, _progress.goal.currency)!;
    final from = _fromId!;
    try {
      switch (_kind) {
        case GoalMoney.reserve:
          goals.allocate(
            goalId: widget.goalId,
            accountId: from,
            amountMinor: amount,
            operationId: _operationId,
          );
        case GoalMoney.release:
          goals.release(
            goalId: widget.goalId,
            accountId: from,
            amountMinor: amount,
            operationId: _operationId,
          );
        case GoalMoney.move:
          goals.move(
            goalId: widget.goalId,
            fromAccountId: from,
            toAccountId: _toId!,
            amountMinor: amount,
            operationId: _operationId,
          );
        case GoalMoney.use:
          goals.use(
            goalId: widget.goalId,
            accountId: from,
            amountMinor: amount,
            operationId: _operationId,
            transactionId: _payment?.transactionId,
          );
      }
      Navigator.of(context).pop();
    } on GoalException catch (error) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  String _available(int minor, String word) =>
      '${money(minor, _progress.goal.currency)} $word';

  Widget _accountField({
    required String label,
    required Map<String, (TrackedAccount, int)> accounts,
    required String? value,
    required MenuController menu,
    required ValueChanged<String?> onSelected,
  }) => TungaDropdownField<String>(
    label: label,
    menuController: menu,
    value: value,
    entries: {
      for (final MapEntry(key: id, value: (account, _)) in accounts.entries)
        id: account.isArchived ? '${account.name} (archived)' : account.name,
    },
    icons: {
      for (final MapEntry(key: id, value: (account, _)) in accounts.entries)
        id: account.type.icon,
    },
    onSelected: onSelected,
    validator: (value) => value == null ? 'Choose an account.' : null,
  );

  Widget _line(String text) => Padding(
    padding: const EdgeInsets.only(top: TungaSpacing.base),
    child: Text(
      text,
      semanticsLabel: spokenAmount(text),
      style: TungaText.bodySmall,
    ),
  );

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: TungaSpacing.screen);
    final currency = _progress.goal.currency;
    final from = _from;
    final to = _to;
    final word = _kind == GoalMoney.reserve ? 'available' : 'reserved';
    final isBlocked = from.isEmpty || (_kind == GoalMoney.move && to.isEmpty);
    return MenuBackGuard(
      menus: [_fromMenu, _toMenu],
      child: Scaffold(
        appBar: AppBar(title: Text(_kind.title)),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              children: [
                if (from.isEmpty)
                  Text(
                    _kind == GoalMoney.reserve
                        ? 'No account in $currency can hold this goal.'
                        : 'Nothing is reserved.',
                    style: TungaText.bodySmall,
                  )
                else ...[
                  _accountField(
                    label: _kind == GoalMoney.move ? 'From' : 'Account',
                    accounts: from,
                    value: _fromId,
                    menu: _fromMenu,
                    onSelected: (value) => setState(() {
                      _fromId = value;
                      if (_toId == value) _toId = null;
                      _payment = null;
                    }),
                  ),
                  if (from[_fromId] case (_, final minor)?)
                    _line(_available(minor, word)),
                  if (_kind == GoalMoney.move) ...[
                    gap,
                    if (to.isEmpty)
                      Text(
                        'No other account in $currency can hold this goal.',
                        style: TungaText.bodySmall,
                      )
                    else
                      _accountField(
                        label: 'To',
                        accounts: to,
                        value: _toId,
                        menu: _toMenu,
                        onSelected: (value) => setState(() => _toId = value),
                      ),
                    if (to[_toId] case (_, final minor)?)
                      _line(_available(minor, 'available')),
                  ],
                  if (_kind == GoalMoney.use) ...[
                    gap,
                    if (_payment case final payment?)
                      GoalLine(
                        title: paymentTitle(payment),
                        detail: formatDate(payment.occurredAt.toLocal()),
                        amount: money(payment.paidMinor, currency),
                        trailing: IconButton(
                          tooltip: 'Remove payment',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _payment = null),
                        ),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: _pickPayment,
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: const Text('Link a payment (optional)'),
                      ),
                  ],
                  gap,
                  AmountField(
                    label: 'Amount',
                    controller: _amount,
                    currency: currency,
                  ),
                  _line(_kind.note),
                ],
                const SizedBox(height: TungaSpacing.screen * 1.5),
                FilledButton(
                  onPressed: _saving || isBlocked ? null : _save,
                  child: Text(_kind.action),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Who a payment went to, or what it was.
String paymentTitle(GoalPayment payment) =>
    payment.counterpartyName ?? payment.description ?? 'Payment';

/// Chooses the payment reserved money was spent with, from one account.
class GoalPaymentPicker extends StatefulWidget {
  const GoalPaymentPicker({
    super.key,
    required this.ledger,
    required this.accountId,
    required this.currency,
    this.privacyStore = const SecureBalancePrivacyStore(),
  });

  final Ledger ledger;
  final String accountId;
  final String currency;
  final BalancePrivacyStore privacyStore;

  @override
  State<GoalPaymentPicker> createState() => _GoalPaymentPickerState();
}

class _GoalPaymentPickerState extends State<GoalPaymentPicker>
    with HidesAmounts {
  List<GoalPayment> _payments = const [];

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  @override
  void initState() {
    super.initState();
    _payments = widget.ledger.goals.payments(widget.accountId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Choose a payment')),
      body: SafeArea(
        child: _payments.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(TungaSpacing.screen),
                child: Text('No payments to link.', style: TungaText.bodySmall),
              )
            : ListView.separated(
                padding: const EdgeInsets.symmetric(
                  horizontal: TungaSpacing.gutter,
                ),
                itemCount: _payments.length,
                separatorBuilder: (_, _) =>
                    Divider(color: TungaColors.border, height: 1),
                itemBuilder: (context, index) {
                  final payment = _payments[index];
                  return MergeSemantics(
                    child: Semantics(
                      button: true,
                      child: InkWell(
                        onTap: () => Navigator.of(context).pop(payment),
                        child: GoalLine(
                          title: paymentTitle(payment),
                          detail: formatDate(
                            dayOf(payment.occurredAt.toLocal()),
                          ),
                          amount: money(payment.paidMinor, widget.currency),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
