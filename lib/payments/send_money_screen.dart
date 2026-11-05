import 'package:flutter/material.dart';

import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/ranga_dropdown_field.dart';
import 'payment_keypad.dart';
import 'payment_orchestrator.dart';
import 'payment_rail.dart';
import 'payment_review_screen.dart';
import 'payment_status.dart';
import 'payment_status_screen.dart';

const List<int> _suggestedAmounts = [5000, 10000, 25000, 50000];

/// A local number has 10 digits. An amount stops at 999,999,999.
const int _numberLength = 10;
const int _maxAmountDigits = 9;

/// What the keypad is typing into.
enum _Target { number, amount }

/// The first step of a payment: who to pay and how much.
///
/// There are no text fields here, so the phone's keyboard never opens. Everything
/// is typed on [PaymentKeypad].
class SendMoneyScreen extends StatefulWidget {
  const SendMoneyScreen({
    super.key,
    required this.ledger,
    required this.payments,
    this.beneficiary,
    this.refreshCount = 0,
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;

  /// Who to start with, when opened from a beneficiary.
  final Beneficiary? beneficiary;

  /// When this changes, the screen loads its data again.
  final int refreshCount;

  @override
  State<SendMoneyScreen> createState() => _SendMoneyScreenState();
}

class _SendMoneyScreenState extends State<SendMoneyScreen> {
  String _number = '';
  String _amount = '';
  _Target _target = _Target.number;
  Beneficiary? _beneficiary;
  String? _sourceId;
  String? _categoryId;
  final _categoryMenu = MenuController();
  String? _recipientError;
  String? _amountError;
  List<TrackedAccount> _sources = const [];
  List<PaymentIntent> _waiting = const [];

  @override
  void initState() {
    super.initState();
    _load();
    _beneficiary = widget.beneficiary;
    if (_beneficiary != null) _target = _Target.amount;
  }

  @override
  void didUpdateWidget(SendMoneyScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshCount != widget.refreshCount) {
      // A menu left open would otherwise stay over the next tab.
      _categoryMenu.close();
      _load();
    }
  }

  void _load() {
    _sources = [
      for (final account in widget.ledger.accounts())
        if (account.fundingProvider != null) account,
    ];
    if (!_sources.any((account) => account.id == _sourceId)) {
      _sourceId =
          _sources.where((account) => account.isFavorite).firstOrNull?.id ??
          _sources.firstOrNull?.id;
    }
    _waiting = widget.payments.waiting();
  }

  TrackedAccount get _source =>
      _sources.firstWhere((account) => account.id == _sourceId);

  void _onDigit(String digit) {
    setState(() {
      if (_target == _Target.number) {
        _recipientError = null;
        if (_number.length < _numberLength) _number += digit;
        // A complete number moves on to the amount by itself.
        if (normalizeRwandaPhone(_number) != null) _target = _Target.amount;
      } else {
        _amountError = null;
        if (_amount.isEmpty && digit == '0') return;
        if (_amount.length < _maxAmountDigits) _amount += digit;
      }
    });
  }

  void _onDelete() {
    setState(() {
      if (_target == _Target.number) {
        if (_number.isNotEmpty) {
          _number = _number.substring(0, _number.length - 1);
        }
      } else if (_amount.isNotEmpty) {
        _amount = _amount.substring(0, _amount.length - 1);
      } else if (_beneficiary == null) {
        // Deleting past the start of the amount goes back to the number.
        _target = _Target.number;
      }
    });
  }

  void _onNext() {
    if (_target == _Target.number) {
      setState(() {
        if (normalizeRwandaPhone(_number) == null) {
          _recipientError =
              'Enter a Rwandan mobile number, such as 0788 123 456.';
        } else {
          _target = _Target.amount;
        }
      });
    } else {
      _continue();
    }
  }

  void _typeNumber() => setState(() {
    _beneficiary = null;
    _recipientError = null;
    _target = _Target.number;
  });

  Future<void> _chooseBeneficiary() async {
    final chosen = await Navigator.of(context).push<Beneficiary>(
      MaterialPageRoute(
        builder: (_) =>
            BeneficiariesScreen(ledger: widget.ledger, isPicking: true),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _beneficiary = chosen;
      _number = '';
      _recipientError = null;
      _target = _Target.amount;
    });
  }

  Future<void> _chooseSource() async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: RangaColors.surface,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final account in _sources)
              ListTile(
                leading: Icon(account.type.icon, color: RangaColors.primary),
                title: Text(account.name),
                subtitle: Text(_balanceLine(account)),
                selected: account.id == _sourceId,
                onTap: () => Navigator.of(context).pop(account.id),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) setState(() => _sourceId = chosen);
  }

  /// Ranga only knows what it has tracked, not what the wallet really holds.
  String _balanceLine(TrackedAccount account) =>
      'Tracked balance ${formatMoney(account.balanceMinor, account.currency)}';

  Future<void> _continue() async {
    final beneficiary = _beneficiary;
    final source = _source;
    final destination =
        beneficiary?.identifier ?? normalizeRwandaPhone(_number);
    final amount = parseAmount(_amount, source.currency);
    setState(() {
      _recipientError = destination == null
          ? 'Enter a Rwandan mobile number, such as 0788 123 456.'
          : null;
      _amountError = amount == null || amount == 0
          ? 'Enter an amount above zero.'
          : null;
      if (destination == null) _target = _Target.number;
    });
    if (destination == null || amount == null || amount == 0) return;

    final request = PaymentRequest(
      sourceAccountId: source.id,
      destinationKind: beneficiary?.kind ?? DestinationKind.phone,
      destinationIdentifier: destination,
      amountMinor: amount,
      beneficiaryId: beneficiary?.id,
      recipientName: beneficiary?.displayName,
      categoryId: _categoryId,
    );
    final PaymentPreview preview;
    try {
      preview = widget.payments.preview(request);
    } on PaymentException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PaymentReviewScreen(
          ledger: widget.ledger,
          payments: widget.payments,
          request: request,
          preview: preview,
          source: source,
          onSubmitted: _clear,
        ),
      ),
    );
    if (mounted) setState(_load);
  }

  void _clear() {
    _categoryId = null;
    _number = '';
    _amount = '';
    _beneficiary = null;
    _recipientError = null;
    _amountError = null;
    _target = _Target.number;
  }

  Future<void> _openStatus(PaymentIntent intent) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            PaymentStatusScreen(payments: widget.payments, intentId: intent.id),
      ),
    );
    if (mounted) setState(_load);
  }

  Future<void> _openWaiting() async {
    if (_waiting.length == 1) return _openStatus(_waiting.single);
    final chosen = await showModalBottomSheet<PaymentIntent>(
      context: context,
      backgroundColor: RangaColors.surface,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final payment in _waiting)
              ListTile(
                leading: const Icon(
                  Icons.hourglass_empty,
                  color: RangaColors.primary,
                ),
                title: Text(formatMoney(payment.amountMinor, payment.currency)),
                subtitle: Text(
                  payment.recipientName ??
                      formatDestination(payment.destinationIdentifier),
                ),
                onTap: () => Navigator.of(context).pop(payment),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) await _openStatus(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Pay is the first screen, so as a tab there's nothing to go back to.
    final appBar = widget.beneficiary == null
        ? AppBar(
            title: Text(
              'Pay',
              style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          )
        : AppBar(
            leadingWidth: 64,
            leading: Center(
              child: BackButton(
                style: IconButton.styleFrom(
                  backgroundColor: RangaColors.darkEvergreen,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
            titleSpacing: 0,
            title: Text(
              'Pay',
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
          );
    if (_sources.isEmpty) {
      return Scaffold(
        appBar: appBar,
        body: const SafeArea(child: _NoSource()),
      );
    }
    final source = _source;
    final categories = widget.ledger.categories(LedgerAccountKind.expense);
    const gap = SizedBox(height: RangaSpacing.base);
    final screen = Scaffold(
      appBar: appBar,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  RangaSpacing.screen,
                  RangaSpacing.fine,
                  RangaSpacing.screen,
                  RangaSpacing.base,
                ),
                children: [
                  if (_waiting.isNotEmpty) ...[
                    _WaitingRow(count: _waiting.length, onTap: _openWaiting),
                    gap,
                  ],
                  _RecipientCard(
                    beneficiary: _beneficiary,
                    number: _number,
                    isActive: _target == _Target.number,
                    onTapBody: _typeNumber,
                    onChoose: _chooseBeneficiary,
                  ),
                  if (_recipientError != null) _ErrorLine(_recipientError!),
                  const SizedBox(height: RangaSpacing.base + 4),
                  Text(
                    'Amount / ${source.currency}',
                    style: text.labelLarge?.copyWith(
                      color: RangaColors.secondaryText,
                    ),
                  ),
                  _AmountDisplay(
                    amount: _amount,
                    currency: source.currency,
                    isActive: _target == _Target.amount,
                    onTap: () => setState(() => _target = _Target.amount),
                  ),
                  if (_amountError != null) _ErrorLine(_amountError!),
                  gap,
                  _SuggestedAmounts(
                    current: _amount,
                    currency: source.currency,
                    onSelected: (amount) => setState(() {
                      _amount = '$amount';
                      _amountError = null;
                      if (_beneficiary != null ||
                          normalizeRwandaPhone(_number) != null) {
                        _target = _Target.amount;
                      }
                    }),
                  ),
                  const SizedBox(height: RangaSpacing.base + 4),
                  Text(
                    'From account',
                    style: text.labelLarge?.copyWith(
                      color: RangaColors.secondaryText,
                    ),
                  ),
                  const SizedBox(height: RangaSpacing.fine),
                  _SourceCard(
                    account: source,
                    balance: _balanceLine(source),
                    onTap: _sources.length > 1 ? _chooseSource : null,
                  ),
                  const SizedBox(height: RangaSpacing.base + 4),
                  RangaDropdownField<String>(
                    label: 'Category',
                    menuController: _categoryMenu,
                    value: _categoryId ?? categories.last.id,
                    entries: {
                      for (final category in categories)
                        category.id: category.name,
                    },
                    onSelected: (value) => setState(() => _categoryId = value),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                RangaSpacing.screen,
                RangaSpacing.base,
                RangaSpacing.screen,
                RangaSpacing.base,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PaymentKeypad(
                    onDigit: _onDigit,
                    onDelete: _onDelete,
                    onNext: _onNext,
                  ),
                  FilledButton(
                    onPressed: _continue,
                    style: FilledButton.styleFrom(
                      backgroundColor: RangaColors.darkEvergreen,
                    ),
                    child: const Text('Continue'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    // Opened from a beneficiary, Back would otherwise lose what was typed. As a
    // tab, Back leaves the screen and everything typed is kept.
    return widget.beneficiary == null
        ? screen
        : MenuBackGuard(menus: [_categoryMenu], child: screen);
  }
}

class _RecipientCard extends StatelessWidget {
  const _RecipientCard({
    required this.beneficiary,
    required this.number,
    required this.isActive,
    required this.onTapBody,
    required this.onChoose,
  });

  final Beneficiary? beneficiary;
  final String number;
  final bool isActive;
  final VoidCallback onTapBody;
  final VoidCallback onChoose;

  /// A number as it's typed, such as `0788 123 456`.
  String get _typed {
    if (number.length <= 4) return number;
    if (number.length <= 7) {
      return '${number.substring(0, 4)} ${number.substring(4)}';
    }
    return '${number.substring(0, 4)} ${number.substring(4, 7)} '
        '${number.substring(7)}';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final saved = beneficiary;
    final titleStyle = text.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    return Container(
      decoration: BoxDecoration(
        color: RangaColors.surface,
        borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
        border: Border.all(
          color: isActive ? RangaColors.primary : RangaColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('recipient-body'),
                onTap: onTapBody,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: RangaColors.iconTint,
                        child: saved == null
                            ? const Icon(
                                Icons.phone_outlined,
                                color: RangaColors.primary,
                              )
                            : Text(
                                saved.initials,
                                style: text.titleMedium?.copyWith(
                                  color: RangaColors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (saved != null) ...[
                              Text(saved.displayName, style: titleStyle),
                              Text(
                                '${saved.provider} • '
                                '${formatDestination(saved.identifier)}',
                                style: text.bodySmall?.copyWith(
                                  color: RangaColors.secondaryText,
                                ),
                              ),
                            ] else ...[
                              Text(
                                'Destination number',
                                style: text.bodySmall?.copyWith(
                                  color: RangaColors.secondaryText,
                                ),
                              ),
                              Text(
                                number.isEmpty ? '07X XXX XXXX' : _typed,
                                style: titleStyle?.copyWith(
                                  color: number.isEmpty
                                      ? RangaColors.secondaryText
                                      : RangaColors.text,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          TextButton.icon(
            onPressed: onChoose,
            iconAlignment: IconAlignment.end,
            icon: Icon(saved == null ? Icons.people_outline : Icons.north_east),
            label: Text(saved == null ? 'Saved' : 'Change'),
          ),
        ],
      ),
    );
  }
}

class _AmountDisplay extends StatelessWidget {
  const _AmountDisplay({
    required this.amount,
    required this.currency,
    required this.isActive,
    required this.onTap,
  });

  final String amount;
  final String currency;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.displaySmall?.copyWith(
      fontWeight: FontWeight.w800,
      color: amount.isEmpty ? RangaColors.secondaryText : RangaColors.text,
    );
    final shown = amount.isEmpty
        ? '0'
        : formatAmount(int.parse(amount), currency);
    return InkWell(
      key: const ValueKey('amount-display'),
      borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: RangaSpacing.fine),
        // Shrinks rather than overflowing with a long amount or large text.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(shown, style: style),
              const SizedBox(width: RangaSpacing.fine),
              Container(
                width: 3,
                height: 44,
                color: isActive ? RangaColors.primary : Colors.transparent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestedAmounts extends StatelessWidget {
  const _SuggestedAmounts({
    required this.current,
    required this.currency,
    required this.onSelected,
  });

  final String current;
  final String currency;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        for (final (index, amount) in _suggestedAmounts.indexed) ...[
          if (index > 0) const SizedBox(width: RangaSpacing.base),
          Expanded(
            child: Semantics(
              button: true,
              selected: current == '$amount',
              child: Material(
                color: current == '$amount'
                    ? RangaColors.iconTint
                    : RangaColors.background,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: current == '$amount'
                        ? RangaColors.primary
                        : RangaColors.border,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onSelected(amount),
                  child: SizedBox(
                    height: 44,
                    child: Center(
                      // Shrinks rather than breaking the number at large text.
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: RangaSpacing.fine,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            formatAmount(amount, currency),
                            style: text.labelLarge?.copyWith(
                              color: current == '$amount'
                                  ? RangaColors.primary
                                  : RangaColors.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.account,
    required this.balance,
    required this.onTap,
  });

  final TrackedAccount account;
  final String balance;

  /// Opens the choice of wallets, when there's more than one.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: RangaColors.darkEvergreen,
                  borderRadius: BorderRadius.circular(RangaSpacing.base + 2),
                ),
                child: Icon(account.type.icon, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.name,
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      balance,
                      style: text.bodySmall?.copyWith(
                        color: RangaColors.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null) const Icon(Icons.keyboard_arrow_down),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: RangaSpacing.fine),
    child: Text(
      message,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: RangaColors.error),
    ),
  );
}

class _WaitingRow extends StatelessWidget {
  const _WaitingRow({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: RangaColors.warningSurface,
      borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const Icon(Icons.hourglass_empty, color: RangaColors.warningText),
              const SizedBox(width: RangaSpacing.base),
              Expanded(
                child: Text(
                  count == 1
                      ? '1 payment needs your answer'
                      : '$count payments need your answer',
                  style: const TextStyle(color: RangaColors.warningText),
                ),
              ),
              const Icon(Icons.chevron_right, color: RangaColors.warningText),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoSource extends StatelessWidget {
  const _NoSource();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(RangaSpacing.screen),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.smartphone_outlined,
              size: 48,
              color: RangaColors.primary,
            ),
            const SizedBox(height: RangaSpacing.screen),
            Text(
              'Add an MTN MoMo wallet first',
              style: text.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: RangaSpacing.base),
            const Text(
              'Ranga sends money from an MTN MoMo wallet in RWF. Add one in '
              'More, under Accounts.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
