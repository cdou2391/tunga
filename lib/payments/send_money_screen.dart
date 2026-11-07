import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../profile/user_profile.dart';
import '../theme/ranga_theme.dart';
import '../widgets/person_avatar.dart';
import '../widgets/provider_logo.dart';
import 'payment_keypad.dart';
import 'payment_orchestrator.dart';
import 'payment_rail.dart';
import 'payment_review_screen.dart';
import 'payment_status.dart';
import 'payment_status_screen.dart';
import 'send_channel.dart';

const List<int> _suggestedAmounts = [5000, 10000, 25000, 50000];

/// A local number has 10 digits, and a merchant code has no fixed length, so it
/// only stops where it would no longer fit. An amount stops at 999,999,999.
const int _numberLength = 10;
const int _merchantCodeLength = 30;
const List<int> _airtimeAmounts = [500, 1000, 2000, 5000];
const String _airtimeCategory = 'Airtime and internet';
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
    this.isPaying = false,
    this.startBeneficiary,
    this.startsAirtime = false,
    this.profileStore = const SecureProfileStore(),
    this.startCount = 0,
    this.sourceAccountId,
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;

  /// The account to pay from, when opened from one.
  final String? sourceAccountId;

  /// Who to start with, when opened from a beneficiary.
  final Beneficiary? beneficiary;

  /// When this changes, the screen loads its data again.
  final int refreshCount;

  /// When [startCount] changes, the screen switches to [startBeneficiary], or
  /// without one, to this kind of payment.
  final bool isPaying;
  final Beneficiary? startBeneficiary;

  /// Whether [startCount] changing opens on buying airtime.
  final bool startsAirtime;

  /// Where the person's own number comes from, to show for their airtime.
  final ProfileStore profileStore;
  final int startCount;

  @override
  State<SendMoneyScreen> createState() => _SendMoneyScreenState();
}

class _SendMoneyScreenState extends State<SendMoneyScreen> {
  // What's typed. A key changes only these, so only what shows them builds
  // again, not the whole screen.
  final _typedNumber = ValueNotifier<String>('');
  final _typedAmount = ValueNotifier<String>('');
  String get _number => _typedNumber.value;
  set _number(String value) => _typedNumber.value = value;
  String get _amount => _typedAmount.value;
  set _amount(String value) => _typedAmount.value = value;
  _Target _target = _Target.number;
  Beneficiary? _beneficiary;
  String? _sourceId;
  String? _categoryId;
  String? _recipientError;
  String? _amountError;
  SendChannel _channel = SendChannel.momo;
  bool _isPaying = false;
  bool _isAirtime = false;
  bool _isAirtimeForSelf = true;

  /// As it's normally typed, or null if there's no profile.
  String? _ownNumber;
  List<TrackedAccount> _sources = const [];
  List<PaymentIntent> _waiting = const [];
  List<LedgerCategory> _categories = const [];

  @override
  void initState() {
    super.initState();
    _isPaying = widget.isPaying;
    _sourceId = widget.sourceAccountId;
    _load();
    _loadOwnNumber();
    _beneficiary = widget.beneficiary;
    if (_beneficiary != null) {
      _target = _Target.amount;
      _matchBeneficiary(_beneficiary!);
    }
  }

  @override
  void dispose() {
    _typedNumber.dispose();
    _typedAmount.dispose();
    super.dispose();
  }

  /// Sets what kind of payment this is from who's being paid.
  void _matchBeneficiary(Beneficiary beneficiary) {
    _isPaying = beneficiary.kind == DestinationKind.merchantCode;
    _channel =
        SendChannel.of(beneficiary.kind, beneficiary.identifier) ?? _channel;
  }

  /// What's been typed, in its stored form, or null if it isn't complete.
  String? get _typedDestination => _isAirtime && _isAirtimeForSelf
      ? airtimeForSelf
      : normalizeDestination(
          _isMerchant ? DestinationKind.merchantCode : DestinationKind.phone,
          _number,
        );

  bool get _isMerchant => _isPaying && !_isAirtime;

  /// Whether there's a number for the keypad to type. Airtime for yourself goes
  /// to your own.
  bool get _hasRecipient => !(_isAirtime && _isAirtimeForSelf);

  Future<void> _loadOwnNumber() async {
    String? number;
    try {
      final phone = (await widget.profileStore.read())?.phone;
      if (phone != null) number = '0${phone.substring(3)}';
    } on Exception {
      // The field says it's their number, without showing it.
    }
    if (mounted && number != _ownNumber) setState(() => _ownNumber = number);
  }

  void _chooseAirtime(bool isAirtime) =>
      setState(() => _switchToAirtime(isAirtime));

  void _switchToAirtime(bool isAirtime) {
    if (isAirtime == _isAirtime) return;
    if (isAirtime) _loadOwnNumber();
    _isAirtime = isAirtime;
    _isAirtimeForSelf = true;
    _beneficiary = null;
    _number = '';
    _recipientError = null;
    _target = isAirtime ? _Target.amount : _Target.number;
    if (isAirtime && _categoryId == null) {
      _categoryId = widget.ledger
          .categories(LedgerAccountKind.expense)
          .where((category) => category.name == _airtimeCategory)
          .firstOrNull
          ?.id;
    }
  }

  void _chooseAirtimeForSelf(bool isForSelf) => setState(() {
    _isAirtimeForSelf = isForSelf;
    _number = '';
    _recipientError = null;
    _target = isForSelf ? _Target.amount : _Target.number;
  });

  String get _destinationHint => _isMerchant
      ? 'Enter the merchant code, using digits only.'
      : 'Enter a Rwandan mobile number, such as 0788 123 456.';

  /// What was typed was for the other kind, so it doesn't carry over.
  void _choosePaying(bool isPaying) => setState(() => _switchTo(isPaying));

  void _switchTo(bool isPaying) {
    if (isPaying == _isPaying) return;
    _isPaying = isPaying;
    _isAirtime = false;
    _beneficiary = null;
    _number = '';
    _recipientError = null;
    _target = _Target.number;
  }

  @override
  void didUpdateWidget(SendMoneyScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshCount != widget.refreshCount) {
      _load();
    }
    if (oldWidget.startCount != widget.startCount) {
      final beneficiary = widget.startBeneficiary;
      if (beneficiary == null) {
        _switchTo(widget.isPaying);
        _switchToAirtime(widget.startsAirtime);
      } else {
        _beneficiary = beneficiary;
        _number = '';
        _recipientError = null;
        _target = _Target.amount;
        _matchBeneficiary(beneficiary);
      }
    }
  }

  void _load() {
    _sources = widget.ledger.accounts();
    if (!_sources.any((account) => account.id == _sourceId)) {
      // Start on an account that can pay, the favorite if it's one of them.
      final payable = _sources.where(
        (account) => account.fundingProvider != null,
      );
      _sourceId =
          payable.where((account) => account.isFavorite).firstOrNull?.id ??
          payable.firstOrNull?.id ??
          _sources.where((account) => account.isFavorite).firstOrNull?.id ??
          _sources.firstOrNull?.id;
    }
    _waiting = widget.payments.waiting();
    // Read here rather than while building, so typing never queries them.
    _categories = widget.ledger.categories(LedgerAccountKind.expense);
  }

  TrackedAccount get _source =>
      _sources.firstWhere((account) => account.id == _sourceId);

  // A key only builds the whole screen again when more than what's typed
  // changes: an error going away, or moving between the number and amount.
  void _onDigit(String digit) {
    if (_target == _Target.number) {
      final limit = _isMerchant ? _merchantCodeLength : _numberLength;
      if (_number.length < limit) _number += digit;
      // A complete number moves on to the amount by itself, on the channel
      // that reaches it. A merchant code can be any length, so it waits.
      final phone = _isMerchant ? null : normalizeRwandaPhone(_number);
      if (phone == null && _recipientError == null) return;
      setState(() {
        _recipientError = null;
        if (phone != null) {
          _target = _Target.amount;
          if (!_isPaying) {
            _channel = SendChannel.of(DestinationKind.phone, phone) ?? _channel;
          }
        }
      });
    } else {
      if (_amountError != null) setState(() => _amountError = null);
      if (_amount.isEmpty && digit == '0') return;
      if (_amount.length < _maxAmountDigits) _amount += digit;
    }
  }

  void _onDelete() {
    if (_target == _Target.number) {
      if (_number.isNotEmpty) {
        _number = _number.substring(0, _number.length - 1);
      }
    } else if (_amount.isNotEmpty) {
      _amount = _amount.substring(0, _amount.length - 1);
    } else if (_beneficiary == null && _hasRecipient) {
      // Deleting past the start of the amount goes back to the number.
      setState(() => _target = _Target.number);
    }
  }

  void _onNext() {
    if (_target == _Target.number) {
      setState(() {
        if (_typedDestination == null) {
          _recipientError = _destinationHint;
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

  /// Offers Paste over the recipient card, and only reads the clipboard if
  /// that's chosen.
  Future<void> _offerPaste(BuildContext card) async {
    final box = card.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final choice = await showMenu<bool>(
      context: context,
      position: RelativeRect.fromRect(
        box.localToGlobal(Offset.zero, ancestor: overlay) & box.size,
        Offset.zero & overlay.size,
      ),
      items: const [PopupMenuItem(value: true, child: Text('Paste'))],
    );
    if (choice != true) return;
    final pasted = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    _paste(pasted?.text ?? '');
  }

  void _paste(String text) {
    setState(() {
      final destination = _destinationFromPaste(text);
      if (destination == null) {
        _recipientError = _destinationHint;
        return;
      }
      _beneficiary = null;
      _recipientError = null;
      _number = destination;
      if (_isMerchant) {
        _target = _Target.number;
      } else {
        _target = _Target.amount;
        final phone = normalizeRwandaPhone(destination)!;
        _channel = SendChannel.of(DestinationKind.phone, phone) ?? _channel;
      }
    });
  }

  /// [text] in the form the keypad types it, or null if it isn't a destination
  /// of the current kind. Spaces, dashes, and a country code are all fine.
  String? _destinationFromPaste(String text) {
    if (_isMerchant) {
      final digits = text.replaceAll(RegExp(r'[\s\-]'), '');
      final isCode =
          RegExp(r'^\d+$').hasMatch(digits) &&
          digits.length <= _merchantCodeLength;
      return isCode ? digits : null;
    }
    final phone = normalizeRwandaPhone(text);
    // A stored number starts with 250, where a typed one starts with 0.
    return phone == null ? null : '0${phone.substring(3)}';
  }

  Future<void> _chooseBeneficiary() async {
    final chosen = await Navigator.of(context).push<Beneficiary>(
      MaterialPageRoute(
        builder: (_) =>
            BeneficiariesScreen(ledger: widget.ledger, isPicking: true),
      ),
    );
    if (chosen == null || !mounted) return;
    if (_isAirtime) {
      setState(() {
        if (chosen.kind == DestinationKind.phone) {
          _number = '0${chosen.identifier.substring(3)}';
          _recipientError = null;
          _target = _Target.amount;
        } else {
          _recipientError = _destinationHint;
        }
      });
      return;
    }
    setState(() {
      _beneficiary = chosen;
      _number = '';
      _recipientError = null;
      _target = _Target.amount;
      _matchBeneficiary(chosen);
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
                leading: logoAssetFor(account.institution) == null
                    ? Icon(account.type.icon, color: RangaColors.primary)
                    : ProviderLogo(provider: account.institution!, size: 36),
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
      'Balance ${formatMoney(account.balanceMinor, account.currency)}';

  Future<void> _continue() async {
    final beneficiary = _beneficiary;
    final source = _source;
    final destination = beneficiary?.identifier ?? _typedDestination;
    final amount = parseAmount(_amount, source.currency);
    final kind =
        beneficiary?.kind ??
        (_isAirtime
            ? DestinationKind.airtime
            : _isMerchant
            ? DestinationKind.merchantCode
            : DestinationKind.phone);
    final needed = destination == null
        ? null
        : SendChannel.of(kind, destination);
    final isWrongChannel = needed != null && needed != _channel;
    setState(() {
      _recipientError = destination == null
          ? _destinationHint
          : isWrongChannel
          ? _channel.mismatch
          : null;
      _amountError = amount == null || amount == 0
          ? 'Enter an amount above zero.'
          : null;
      if (destination == null) _target = _Target.number;
    });
    if (destination == null ||
        isWrongChannel ||
        amount == null ||
        amount == 0) {
      return;
    }

    final request = PaymentRequest(
      sourceAccountId: source.id,
      destinationKind: kind,
      destinationIdentifier: destination,
      amountMinor: amount,
      beneficiaryId: beneficiary?.id,
      recipientName: _isAirtime ? 'Airtime' : beneficiary?.displayName,
      destinationProvider: beneficiary?.provider,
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
    _channel = SendChannel.momo;
    _isPaying = false;
    _isAirtime = false;
    _isAirtimeForSelf = true;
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
                leading: Icon(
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
    final canPay = source.fundingProvider != null;
    final categories = _categories;
    const gap = SizedBox(height: RangaSpacing.base);
    // Everything but the choice of account, when that account can't pay yet.
    Widget blockable(Widget child) => canPay
        ? child
        : ExcludeSemantics(
            child: IgnorePointer(child: Opacity(opacity: 0.4, child: child)),
          );
    final screen = Scaffold(
      appBar: appBar,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  context.sizes.screen,
                  RangaSpacing.fine,
                  context.sizes.screen,
                  RangaSpacing.base,
                ),
                children: [
                  if (_waiting.isNotEmpty) ...[
                    _WaitingRow(count: _waiting.length, onTap: _openWaiting),
                    gap,
                  ],
                  blockable(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _PaymentTypeBar(
                          isPaying: _isPaying,
                          onChanged: _choosePaying,
                        ),
                        gap,
                        if (_isPaying)
                          _PayChoice(
                            isAirtime: _isAirtime,
                            onChanged: _chooseAirtime,
                          )
                        else
                          _ChannelChoice(
                            selected: _channel,
                            onSelected: (channel) => setState(() {
                              _channel = channel;
                              _recipientError = null;
                            }),
                          ),
                      ],
                    ),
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
                  if (!canPay)
                    Padding(
                      padding: const EdgeInsets.only(top: RangaSpacing.fine),
                      child: Text(
                        'Paying from this account is coming soon.',
                        style: text.bodySmall?.copyWith(
                          color: RangaColors.warningText,
                        ),
                      ),
                    ),
                  gap,
                  blockable(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_isAirtime) ...[
                          _AirtimeForChoice(
                            isForSelf: _isAirtimeForSelf,
                            onChanged: _chooseAirtimeForSelf,
                          ),
                          gap,
                        ],
                        ValueListenableBuilder(
                          valueListenable: _typedNumber,
                          builder: (context, number, _) => _RecipientCard(
                            isReadOnly: !_hasRecipient,
                            beneficiary: _beneficiary,
                            isPaying: _isMerchant,
                            number: _hasRecipient ? number : _ownNumber ?? '',
                            isActive: _target == _Target.number,
                            onTapBody: _typeNumber,
                            onLongPressBody: _offerPaste,
                            onChoose: _chooseBeneficiary,
                          ),
                        ),
                        if (_recipientError != null && _hasRecipient)
                          _ErrorLine(_recipientError!),
                        const SizedBox(height: RangaSpacing.base + 4),
                        Text(
                          'Amount / ${source.currency}',
                          style: text.labelLarge?.copyWith(
                            color: RangaColors.secondaryText,
                          ),
                        ),
                        ValueListenableBuilder(
                          valueListenable: _typedAmount,
                          builder: (context, amount, _) => _AmountDisplay(
                            amount: amount,
                            currency: source.currency,
                            isActive: _target == _Target.amount,
                            onTap: () =>
                                setState(() => _target = _Target.amount),
                          ),
                        ),
                        if (_amountError != null) _ErrorLine(_amountError!),
                        gap,
                        ValueListenableBuilder(
                          valueListenable: _typedAmount,
                          builder: (context, typed, _) => _SuggestedAmounts(
                            amounts: _isAirtime
                                ? _airtimeAmounts
                                : _suggestedAmounts,
                            current: typed,
                            currency: source.currency,
                            onSelected: (amount) => setState(() {
                              _amount = '$amount';
                              _amountError = null;
                              if (_beneficiary != null ||
                                  _typedDestination != null) {
                                _target = _Target.amount;
                              }
                            }),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: RangaSpacing.base + 4),
                  blockable(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Category',
                          style: text.labelLarge?.copyWith(
                            color: RangaColors.secondaryText,
                          ),
                        ),
                        const SizedBox(height: RangaSpacing.base),
                        _CategoryPills(
                          // With none chosen, it's recorded as uncategorized.
                          categories: categories
                              .where((c) => c.id != categories.last.id)
                              .toList(),
                          selectedId: _categoryId,
                          onChanged: (id) => setState(() => _categoryId = id),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                context.sizes.screen,
                RangaSpacing.base,
                context.sizes.screen,
                RangaSpacing.base,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  blockable(
                    RepaintBoundary(
                      child: PaymentKeypad(
                        onDigit: _onDigit,
                        onDelete: _onDelete,
                        onNext: _onNext,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: canPay ? _continue : null,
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
    return screen;
  }
}

// Whether this sends money to someone or pays for something.
class _PaymentTypeBar extends StatelessWidget {
  const _PaymentTypeBar({required this.isPaying, required this.onChanged});

  final bool isPaying;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.labelLarge;
    Widget segment(
      String label, {
      required bool isSelected,
      required VoidCallback onTap,
    }) => Expanded(
      child: Semantics(
        button: true,
        selected: isSelected,
        child: Material(
          color: isSelected ? RangaColors.darkEvergreen : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('payment-type-$label'),
            onTap: onTap,
            child: Container(
              height: context.sizes.control - 8,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(
                horizontal: RangaSpacing.fine,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: text?.copyWith(
                    color: isSelected ? Colors.white : RangaColors.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(RangaSpacing.fine),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: RangaColors.border),
      ),
      child: Row(
        children: [
          segment(
            'Send money',
            isSelected: !isPaying,
            onTap: () => onChanged(false),
          ),
          segment('Pay', isSelected: isPaying, onTap: () => onChanged(true)),
        ],
      ),
    );
  }
}

/// Which of MTN MoMo's two ways of sending to use.
class _ChannelChoice extends StatelessWidget {
  const _ChannelChoice({required this.selected, required this.onSelected});

  final SendChannel selected;
  final ValueChanged<SendChannel> onSelected;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: _OptionCard(
          label: SendChannel.momo.label,
          icon: Icons.smartphone_outlined,
          isSelected: selected == SendChannel.momo,
          onTap: () => onSelected(SendChannel.momo),
        ),
      ),
      const SizedBox(width: RangaSpacing.base),
      Expanded(
        child: _OptionCard(
          label: SendChannel.ekash.label,
          icon: Icons.account_balance_outlined,
          isSelected: selected == SendChannel.ekash,
          onTap: () => onSelected(SendChannel.ekash),
        ),
      ),
    ],
  );
}

/// What can be paid. A merchant is the only option so far, so it's half the
/// width, as it will be with another beside it.
class _PayChoice extends StatelessWidget {
  const _PayChoice({required this.isAirtime, required this.onChanged});

  final bool isAirtime;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: _OptionCard(
          label: 'Merchant',
          icon: Icons.storefront_outlined,
          isSelected: !isAirtime,
          onTap: () => onChanged(false),
        ),
      ),
      const SizedBox(width: RangaSpacing.base),
      Expanded(
        child: _OptionCard(
          label: 'Airtime',
          icon: Icons.phone_android_outlined,
          isSelected: isAirtime,
          onTap: () => onChanged(true),
        ),
      ),
    ],
  );
}

/// Who the airtime is for.
class _AirtimeForChoice extends StatelessWidget {
  const _AirtimeForChoice({required this.isForSelf, required this.onChanged});

  final bool isForSelf;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: _OptionCard(
          label: 'For me',
          icon: Icons.person_outline,
          isSelected: isForSelf,
          onTap: () => onChanged(true),
        ),
      ),
      const SizedBox(width: RangaSpacing.base),
      Expanded(
        child: _OptionCard(
          label: 'Someone else',
          icon: Icons.people_outline,
          isSelected: !isForSelf,
          onTap: () => onChanged(false),
        ),
      ),
    ],
  );
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.label,
    required this.icon,
    required this.isSelected,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = isSelected ? RangaColors.primary : RangaColors.secondaryText;
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: isSelected ? RangaColors.iconTint : RangaColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
          side: BorderSide(
            color: isSelected ? RangaColors.primary : RangaColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: context.sizes.control),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: color),
                  const SizedBox(width: RangaSpacing.base),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Icon(
                    isSelected
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: color,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RecipientCard extends StatelessWidget {
  const _RecipientCard({
    required this.beneficiary,
    required this.isPaying,
    required this.number,
    required this.isActive,
    required this.onTapBody,
    required this.onLongPressBody,
    required this.onChoose,
    this.isReadOnly = false,
  });

  final Beneficiary? beneficiary;
  final bool isPaying;
  final String number;
  final bool isActive;
  final VoidCallback onTapBody;
  final ValueChanged<BuildContext> onLongPressBody;
  final VoidCallback onChoose;

  /// Whether this only shows the person's own number.
  final bool isReadOnly;

  /// A number as it's typed, such as `0788 123 456`.
  String get _typed {
    if (isPaying || number.length <= 4) return number;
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
                onTap: isReadOnly ? null : onTapBody,
                onLongPress: isReadOnly ? null : () => onLongPressBody(context),
                child: Padding(
                  padding: EdgeInsets.all(context.sizes.tile),
                  child: Row(
                    children: [
                      saved == null
                          ? CircleAvatar(
                              radius: context.sizes.avatar,
                              backgroundColor: RangaColors.iconTint,
                              child: Icon(
                                isPaying
                                    ? Icons.storefront_outlined
                                    : Icons.phone_outlined,
                                color: RangaColors.primary,
                              ),
                            )
                          : PersonAvatar(name: saved.displayName),
                      SizedBox(width: context.sizes.iconGap),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (saved != null) ...[
                              Text(saved.displayName, style: titleStyle),
                              Text(
                                '${saved.provider} • '
                                '${saved.displayDestination}',
                                style: text.bodyMedium?.copyWith(
                                  color: RangaColors.secondaryText,
                                ),
                              ),
                            ] else ...[
                              Text(
                                isPaying
                                    ? 'Merchant code'
                                    : isReadOnly
                                    ? 'Your number'
                                    : 'Destination number',
                                style: text.bodySmall?.copyWith(
                                  color: RangaColors.secondaryText,
                                ),
                              ),
                              Text(
                                number.isEmpty
                                    ? isPaying
                                          ? 'Enter code'
                                          : isReadOnly
                                          ? 'Not added yet'
                                          : '07X XXX XXXX'
                                    : _typed,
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
          if (isReadOnly)
            const SizedBox.shrink()
          else if (saved == null)
            IconButton(
              onPressed: onChoose,
              tooltip: 'Saved beneficiaries',
              color: RangaColors.primary,
              icon: const Icon(Icons.people_outline),
            )
          else
            TextButton.icon(
              onPressed: onChoose,
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.north_east),
              label: const Text('Change'),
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
    final size = context.sizes.amount;
    final style = Theme.of(context).textTheme.displaySmall?.copyWith(
      fontSize: size,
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
                height: size * 1.1,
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
    required this.amounts,
    required this.current,
    required this.currency,
    required this.onSelected,
  });

  final List<int> amounts;
  final String current;
  final String currency;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        for (final (index, amount) in amounts.indexed) ...[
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
                    height: context.sizes.control,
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

  /// Opens the choice of accounts, when there's more than one.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(context.sizes.tile),
          child: Row(
            children: [
              if (logoAssetFor(account.institution) != null)
                ProviderLogo(provider: account.institution!)
              else
                Container(
                  width: context.sizes.iconBox,
                  height: context.sizes.iconBox,
                  decoration: BoxDecoration(
                    color: RangaColors.darkEvergreen,
                    borderRadius: BorderRadius.circular(
                      RangaSpacing.smallRadius,
                    ),
                  ),
                  child: Icon(account.type.icon, color: Colors.white),
                ),
              SizedBox(width: context.sizes.iconGap),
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
                      style: text.bodyMedium?.copyWith(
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
          padding: EdgeInsets.all(context.sizes.tile),
          child: Row(
            children: [
              Icon(Icons.hourglass_empty, color: RangaColors.warningText),
              const SizedBox(width: RangaSpacing.base),
              Expanded(
                child: Text(
                  count == 1
                      ? '1 payment needs your answer'
                      : '$count payments need your answer',
                  style: TextStyle(color: RangaColors.warningText),
                ),
              ),
              Icon(Icons.chevron_right, color: RangaColors.warningText),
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
        padding: EdgeInsets.all(context.sizes.screen),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.smartphone_outlined,
              size: 48,
              color: RangaColors.primary,
            ),
            SizedBox(height: context.sizes.gap),
            Text(
              'Add an MTN MoMo wallet first',
              style: text.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: RangaSpacing.base),
            const Text('In More, under Accounts.', textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// Categories as pills, in two rows, with More at the end of them if there are
/// others. Tapping the chosen one again clears it.
class _CategoryPills extends StatefulWidget {
  const _CategoryPills({
    required this.categories,
    required this.selectedId,
    required this.onChanged,
  });

  final List<LedgerCategory> categories;
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  @override
  State<_CategoryPills> createState() => _CategoryPillsState();
}

class _CategoryPillsState extends State<_CategoryPills> {
  static const int _collapsedRows = 2;
  static const double _gap = RangaSpacing.base;

  /// What a pill adds around its text: the icon, its gap, padding, and border.
  static const double _pillExtra = 16 + RangaSpacing.fine + 24 + 2;

  bool _isExpanded = false;
  final _toggleKey = GlobalKey();

  /// The keypad leaves little room, so the rest would open out of sight.
  void _toggle() {
    setState(() => _isExpanded = !_isExpanded);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final toggle = _toggleKey.currentContext;
      if (toggle == null || !toggle.mounted) return;
      Scrollable.ensureVisible(
        toggle,
        alignment: 1,
        duration: MediaQuery.disableAnimationsOf(toggle)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  /// The categories that fit in the collapsed rows, leaving room for More if
  /// any are left out. The chosen one always shows.
  List<LedgerCategory> _thatFit(BuildContext context, double width) {
    final style = Theme.of(context).textTheme.labelLarge;
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(String label) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final pill = painter.width + _pillExtra;
      painter.dispose();
      return pill > width ? width : pill;
    }

    final ordered = [
      ...widget.categories.where((c) => c.id == widget.selectedId),
      ...widget.categories.where((c) => c.id != widget.selectedId),
    ];
    // A chosen one that already fits stays in its place.
    List<LedgerCategory> fit(List<LedgerCategory> categories, double reserve) {
      final shown = <LedgerCategory>[];
      var row = 1;
      var used = 0.0;
      for (final category in categories) {
        final pill = widthOf(category.name);
        final needed = used == 0 ? pill : used + _gap + pill;
        // The last row keeps room for More.
        final limit = row == _collapsedRows ? width - reserve : width;
        if (needed <= limit) {
          used = needed;
        } else if (row < _collapsedRows) {
          row++;
          used = pill;
          if (row == _collapsedRows && pill > width - reserve) break;
        } else {
          break;
        }
        shown.add(category);
      }
      return shown;
    }

    if (fit(widget.categories, 0).length == widget.categories.length) {
      return widget.categories;
    }
    final reserve = widthOf('More') + _gap;
    final natural = fit(widget.categories, reserve);
    final hasSelected = natural.any((c) => c.id == widget.selectedId);
    return hasSelected || widget.selectedId == null
        ? natural
        : fit(ordered, reserve);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final fitting = _thatFit(context, constraints.maxWidth);
        final canCollapse = fitting.length < widget.categories.length;
        final shown = _isExpanded ? widget.categories : fitting;
        return Wrap(
          spacing: _gap,
          // Each pill's own touch area makes the space between the rows.
          runSpacing: 0,
          children: [
            for (final category in shown)
              _Pill(
                label: category.name,
                isSelected: category.id == widget.selectedId,
                onTap: () => widget.onChanged(
                  category.id == widget.selectedId ? null : category.id,
                ),
              ),
            if (canCollapse)
              _Pill(
                key: _toggleKey,
                label: _isExpanded ? 'Less' : 'More',
                icon: _isExpanded ? Icons.expand_less : Icons.expand_more,
                onTap: _toggle,
              ),
          ],
        );
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.label,
    required this.onTap,
    this.isSelected = false,
    this.icon = Icons.add,
  });

  final String label;
  final VoidCallback onTap;
  final bool isSelected;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    // A 40 tall pill, in a 48 tall area that takes the tap.
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: (RangaSizes.minTouchTarget - _Pill.height) / 2,
          ),
          child: _pill(context),
        ),
      ),
    );
  }

  static const double height = 40;

  Widget _pill(BuildContext context) {
    return Material(
      color: isSelected ? RangaColors.iconTint : RangaColors.surface,
      shape: StadiumBorder(
        side: BorderSide(
          color: isSelected ? RangaColors.primary : RangaColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: height),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isSelected ? Icons.check_circle : icon,
                size: 16,
                color: RangaColors.primary,
              ),
              const SizedBox(width: RangaSpacing.fine),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
