import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../widgets/haptics.dart';
import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../categories/category_keys.dart';
import '../contacts/contact_picker.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../ledger/wallet_funding.dart';
import '../places/merchant_places.dart';
import '../profile/user_profile.dart';
import '../theme/tunga_theme.dart';
import '../widgets/person_avatar.dart';
import '../widgets/provider_logo.dart';
import 'payment_keypad.dart';
import 'payment_orchestrator.dart';
import 'payment_rail.dart';
import 'merchant_qr.dart';
import 'payment_review_screen.dart';
import 'payment_status.dart';
import 'payment_status_screen.dart';
import 'rails/bk_link.dart';
import 'send_channel.dart';
import '../app/app_menu.dart';
import '../budgets/budget_types.dart';

const List<int> _suggestedAmounts = [5000, 10000, 25000, 50000];

/// A local number has 10 digits, and a merchant code has no fixed length, so it
/// only stops where it would no longer fit. An amount stops at 999,999,999.
const int _numberLength = 10;
const int _merchantCodeLength = 30;

/// A Bank of Kigali account number, as BK Mobile takes one.
const int _bkAccountLength = 15;

/// The longest bank account number, for the one box sending from MoMo.
const int _accountLength = 20;
const List<int> _airtimeAmounts = [500, 1000, 2000, 5000];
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
    this.shownCount = 0,
    this.isPaying = false,
    this.startBeneficiary,
    this.startsAirtime = false,
    this.startsScan = false,
    this.profileStore = const SecureProfileStore(),
    this.contacts = const AndroidContactPicker(),
    this.scanner = const AndroidQrScanner(),
    this.startCount = 0,
    this.sourceAccountId,
    this.planned,
  });

  /// A planned payment to pay: its amount and category to start with, and the
  /// occurrence the payment settles.
  final PlannedPay? planned;

  final Ledger ledger;
  final PaymentOrchestrator payments;

  /// The account to pay from, when opened from one.
  final String? sourceAccountId;

  /// Who to start with, when opened from a beneficiary.
  final Beneficiary? beneficiary;

  /// When this changes, the screen loads its data again.
  final int refreshCount;

  /// Changes each time Pay is shown, to look for merchants nearby again.
  final int shownCount;

  /// When [startCount] changes, the screen switches to [startBeneficiary], or
  /// without one, to this kind of payment.
  final bool isPaying;
  final Beneficiary? startBeneficiary;

  /// Whether [startCount] changing opens on buying airtime.
  final bool startsAirtime;

  /// Whether [startCount] changing opens the scanner, to pay a merchant.
  final bool startsScan;

  /// Where the person's own number comes from, to show for their airtime.
  final ProfileStore profileStore;

  /// Where a number can be picked from instead of typed.
  final ContactPicker contacts;

  /// Scans a merchant's QR code instead of typing its code.
  final QrScanner scanner;
  final int startCount;

  @override
  State<SendMoneyScreen> createState() => _SendMoneyScreenState();
}

/// What paying a planned payment starts with.
class PlannedPay {
  const PlannedPay({
    required this.planId,
    required this.dueOn,
    required this.amountMinor,
    this.categoryId,
  });

  final String planId;
  final DateTime dueOn;
  final int amountMinor;
  final String? categoryId;
}

class _SendMoneyScreenState extends State<SendMoneyScreen>
    with SingleTickerProviderStateMixin {
  String _number = '';
  String _amount = '';
  _Target _target = _Target.number;
  Beneficiary? _beneficiary;

  /// The contact a number was picked from, while that number is still typed.
  ({String name, String number})? _contact;
  String? _sourceId;
  String? _categoryId;

  /// How often each category was spent on this past month, read once so the
  /// pills don't move while Pay is open.
  late final Map<String, int> _categoryUse = widget.ledger.categoryUse();
  String? _recipientError;
  String? _amountError;
  SendChannel _channel = SendChannel.momo;
  bool _isPaying = false;
  bool _isAirtime = false;
  bool _isAirtimeForSelf = true;

  /// Paying Rwanda Revenue by a Doc ID, which only MTN MoMo can.
  bool _isTax = false;

  /// What a scanned BK code asks for, in whole francs. While it's set, the
  /// amount is the code's and can't be typed over.
  int? _requestedAmount;

  /// As it's normally typed, or null if there's no profile.
  String? _ownNumber;
  List<TrackedAccount> _sources = const [];

  /// Merchants paid near here, found when Pay opens on Merchant.
  List<NearbyMerchant> _nearby = const [];
  DateTime? _lookedNearbyAt;
  bool _isLookingNearby = false;
  List<PaymentIntent> _waiting = const [];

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
    _findNearby();
    _planned = widget.planned;
    if (_planned case final planned?) {
      _amount = _plainAmount(planned.amountMinor, _source.currency);
      _categoryId = planned.categoryId;
    }
  }

  /// The planned occurrence this pays, until it's been paid.
  PlannedPay? _planned;

  /// [minor] as the keypad types it, without separators.
  String _plainAmount(int minor, String currency) =>
      formatAmount(minor, currency).replaceAll(',', '');

  /// Sets what kind of payment this is from who's being paid.
  void _matchBeneficiary(Beneficiary beneficiary) {
    _isPaying = beneficiary.kind == DestinationKind.merchantCode;
    _channel =
        SendChannel.of(
          beneficiary.kind,
          beneficiary.identifier,
          from: _sourceProvider,
        ) ??
        _channel;
    // The category their latest payments agree on, unless one was chosen.
    final habit = widget.ledger.categoryHabits.forBeneficiary(beneficiary.id);
    if (_categoryId == null || _categoryId == _habitCategoryId) {
      _categoryId = habit;
    }
    _habitCategoryId = habit;
  }

  /// The category picked from habit for who's being paid, if any.
  String? _habitCategoryId;

  /// The budget of the category last looked up, so typing doesn't look it
  /// up again.
  (String, BudgetCycle?)? _budgetOf;

  /// A gentle word when the chosen category's budget is over its limit, or
  /// this payment would take it over. It never stops the payment.
  String? _budgetNote(String currency) {
    final categoryId = _categoryId;
    if (categoryId == null) return null;
    if (_budgetOf?.$1 != categoryId) {
      _budgetOf = (categoryId, widget.ledger.budgets.forCategory(categoryId));
    }
    final cycle = _budgetOf!.$2;
    final spent = cycle?.spentMinor;
    if (cycle == null || spent == null) return null;
    final name = cycle.budget.name;
    final limit = cycle.limitMinor;
    if (spent > limit) {
      return '$name is ${formatMoney(spent - limit, cycle.budget.currency)} '
          'over budget this month';
    }
    // Only an amount in the budget's own currency adds up against it.
    if (currency != cycle.budget.currency) return null;
    final after = spent + (parseAmount(_amount, currency) ?? 0);
    if (after <= limit) return null;
    return 'This takes $name ${formatMoney(after - limit, currency)} '
        'over budget';
  }

  /// What's been typed, in its stored form, or null if it isn't complete.
  String? get _typedDestination => _isBk
      ? (isBkAccountNumber(_number) ? _number : null)
      : _isAirtime && _isAirtimeForSelf
      ? airtimeForSelf
      : normalizeDestination(_typedKind, _number);

  bool get _isMerchant => _isPaying && !_isAirtime && !_isTax && !_isBk;

  /// Whether the account paying can pay a tax: only MTN MoMo has the code.
  bool get _canPayTax => _sourceProvider == 'MTN MoMo';

  /// Whether one box takes a number, a merchant code or an account, and tunga
  /// works out which, and the way to send: when sending from MTN MoMo.
  bool get _isOneBox => !_isPaying && !_isBk && _sourceProvider == 'MTN MoMo';

  /// What's typed is for.
  DestinationKind get _typedKind => _isOneBox
      ? typedDestinationKind(_number) ?? DestinationKind.phone
      : _isTax
      ? DestinationKind.tax
      : _isMerchant
      ? DestinationKind.merchantCode
      : DestinationKind.phone;

  /// Where what's typed goes and how, once it's complete, in the one box.
  String? get _route {
    if (!_isOneBox || _beneficiary != null) return null;
    final destination = _typedDestination;
    if (destination == null) return null;
    return switch (_typedKind) {
      DestinationKind.merchantCode => 'Merchant code · MoMo Pay',
      DestinationKind.bankAccount => 'Bank account · eKash',
      _ => switch (providerForPhone(destination)) {
        'MTN MoMo' => 'MTN number · Momo',
        'Airtel Money' => 'Airtel number · eKash',
        _ => null,
      },
    };
  }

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

  void _chooseAirtime(bool isAirtime) {
    setState(() => _switchToAirtime(isAirtime));
    _findNearby();
  }

  /// Merchants paid near where the phone is, when places are on. One usable
  /// reading does for two minutes; with none, or one too rough, it looks
  /// again next time.
  Future<void> _findNearby() async {
    final reader = widget.payments.placeReader;
    final places = widget.ledger.places;
    final looked = _lookedNearbyAt;
    if (!_isMerchant ||
        _isLookingNearby ||
        reader == null ||
        !places.isOn ||
        looked != null &&
            DateTime.now().difference(looked) < const Duration(minutes: 2)) {
      return;
    }
    _isLookingNearby = true;
    List<NearbyMerchant> nearby;
    try {
      final here = await reader.read();
      if (here != null && MerchantPlaces.isUsable(here)) {
        _lookedNearbyAt = DateTime.now();
      }
      nearby = here == null ? const [] : places.near(here);
    } catch (_) {
      nearby = const [];
    } finally {
      _isLookingNearby = false;
    }
    if (mounted) setState(() => _nearby = nearby);
  }

  /// Shown only until a merchant is chosen or a code typed.
  List<NearbyMerchant> get _nearbyShown =>
      _isMerchant && _beneficiary == null && _number.isEmpty
      ? _nearby
      : const [];

  void _chooseNearby(NearbyMerchant merchant) => _chooseMerchant(merchant.code);

  /// Fills in a merchant code, or the beneficiary it's saved for.
  void _chooseMerchant(String code) => setState(() {
    _recipientError = null;
    _target = _Target.amount;
    final saved = widget.ledger.beneficiaries
        .active(search: code)
        .where(
          (beneficiary) => beneficiary.destinations.any(
            (destination) =>
                destination.kind == DestinationKind.merchantCode &&
                destination.identifier == code,
          ),
        )
        .firstOrNull;
    if (saved == null) {
      _number = code;
      return;
    }
    final destination = saved.destinations.firstWhere(
      (destination) =>
          destination.kind == DestinationKind.merchantCode &&
          destination.identifier == code,
    );
    _beneficiary = saved.withDestination(destination);
    _number = '';
    _matchBeneficiary(_beneficiary!);
  });

  void _switchToAirtime(bool isAirtime) {
    if (isAirtime == _isAirtime && !_isTax) return;
    if (isAirtime) _loadOwnNumber();
    _isTax = false;
    _isAirtime = isAirtime;
    _isAirtimeForSelf = true;
    _beneficiary = null;
    _number = '';
    _recipientError = null;
    _target = isAirtime ? _Target.amount : _Target.number;
    if (isAirtime && _categoryId == null) {
      _categoryId = widget.ledger
          .categories(LedgerAccountKind.expense)
          .where((category) => category.id == airtimeCategoryId)
          .firstOrNull
          ?.id;
    }
  }

  void _chooseTax() {
    setState(() {
      _isAirtime = false;
      _isAirtimeForSelf = true;
      _isTax = true;
      _beneficiary = null;
      _number = '';
      _contact = null;
      _recipientError = null;
      _target = _Target.number;
      _categoryId ??= widget.ledger
          .categories(LedgerAccountKind.expense)
          .where((category) => isTaxesCategory(category.id, category.name))
          .firstOrNull
          ?.id;
    });
    _findNearby();
  }

  void _chooseAirtimeForSelf(bool isForSelf) => setState(() {
    _isAirtimeForSelf = isForSelf;
    _number = '';
    _recipientError = null;
    _target = isForSelf ? _Target.amount : _Target.number;
  });

  String get _destinationHint => _isBk
      ? 'Enter the 15-digit Bank of Kigali account number.'
      : _isTax
      ? 'Enter the RRA Doc ID, using digits only.'
      : _isOneBox
      ? 'Enter a phone number, merchant code or account number.'
      : _isMerchant
      ? 'Enter the merchant code, using digits only.'
      : 'Enter a Rwandan mobile number, such as 0788 123 456.';

  /// Whether this pays from a Bank of Kigali account, through BK Mobile, to
  /// another BK account.
  bool get _isBk =>
      _sources.isNotEmpty && _source.fundingProvider == bkPaymentProvider;

  /// What Send money or Pay shows above the amount: the kind of payment, and
  /// where it's from and to.
  Widget _kindForm(
    TrackedAccount source,
    Widget Function(Widget child) blockable,
  ) {
    const gap = SizedBox(height: TungaSpacing.base);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_isBk) ...[
          gap,
          blockable(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isPaying)
                  _PayChoice(
                    isAirtime: _isAirtime,
                    isTax: _isTax,
                    onChanged: _chooseAirtime,
                    onTax: _canPayTax ? _chooseTax : null,
                  )
                else if (!_isOneBox)
                  _ChannelChoice(
                    provider: _sourceProvider,
                    selected: _channel,
                    onSelected: (channel) => setState(() {
                      _channel = channel;
                      _recipientError = null;
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: TungaSpacing.base + 4),
        ],
        if (_isAirtime) ...[
          blockable(
            _AirtimeForChoice(
              isForSelf: _isAirtimeForSelf,
              onChanged: _chooseAirtimeForSelf,
            ),
          ),
          gap,
        ],
        // Where the money comes from and where it goes, as one card.
        Container(
          decoration: BoxDecoration(
            color: TungaColors.card,
            borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
            border: Border.all(color: TungaColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _SourceRow(
                account: source,
                balance: _balanceLine(source),
                onTap: _payableSources.any((a) => a.id != _sourceId)
                    ? _chooseSource
                    : null,
              ),
              Divider(color: TungaColors.border),
              blockable(
                _RecipientRow(
                  isReadOnly: !_hasRecipient,
                  beneficiary: _beneficiary,
                  isPaying: _isMerchant,
                  isTax: _isTax,
                  isBankAccount: _isBk,
                  oneBoxKind: _isOneBox && _number.isNotEmpty
                      ? _typedKind
                      : null,
                  isOneBox: _isOneBox,
                  route: _isTax && _number.isNotEmpty
                      ? 'Rwanda Revenue · MoMo'
                      : _route,
                  number: _hasRecipient ? _number : _ownNumber ?? '',
                  isActive: _target == _Target.number,
                  onTapBody: _typeNumber,
                  onLongPressBody: _offerPaste,
                  onChoose: _chooseBeneficiary,
                  contactName: _contactName,
                  onContacts: _isMerchant || _isBk || _isTax
                      ? null
                      : _pickContact,
                  onScan: _isMerchant || _isBk ? _scan : null,
                ),
              ),
            ],
          ),
        ),
        if (_nearbyShown.isNotEmpty)
          blockable(
            _NearbyMerchants(merchants: _nearbyShown, onChoose: _chooseNearby),
          ),
      ],
    );
  }

  /// Builds with [isPaying] as just switched to, nothing yet typed, for the
  /// side that slides in or out.
  Widget _previewOf(bool isPaying, Widget Function() build) {
    final kept = (
      _isPaying,
      _isAirtime,
      _beneficiary,
      _number,
      _recipientError,
      _target,
      _isTax,
    );
    _isPaying = isPaying;
    _isAirtime = false;
    _isTax = false;
    _beneficiary = null;
    _number = '';
    _recipientError = null;
    _target = _Target.number;
    try {
      return ExcludeSemantics(child: IgnorePointer(child: build()));
    } finally {
      _isPaying = kept.$1;
      _isAirtime = kept.$2;
      _beneficiary = kept.$3;
      _number = kept.$4;
      _recipientError = kept.$5;
      _target = kept.$6;
      _isTax = kept.$7;
    }
  }

  /// Said when the amount a BK code asks for is typed over.
  String get _lockedAmount =>
      'This code asks for '
      '${formatMoney(_requestedAmount!, _source.currency)}. To pay a '
      'different amount, enter the account yourself.';

  /// How fast a sideways swipe must be, in pixels a second, to switch
  /// between Send money and Pay whatever its length.
  static const double _swipeSpeed = 300;

  /// Where Send money and Pay are while they slide: 0 shows Send money, 1
  /// Pay. At rest only the one chosen is built.
  late final AnimationController _slide = AnimationController(vsync: this);
  bool _isSliding = false;

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  /// What was typed was for the other kind, so it doesn't carry over. Slides
  /// across from where it is, as Insights' tabs do.
  void _choosePaying(bool isPaying) {
    final from = _isSliding ? _slide.value : (_isPaying ? 1.0 : 0.0);
    setState(() => _switchTo(isPaying));
    _settle(from);
    _findNearby();
  }

  /// Slides from [from] to the kind chosen.
  void _settle(double from) {
    final to = _isPaying ? 1.0 : 0.0;
    if (from == to || MediaQuery.disableAnimationsOf(context)) {
      setState(() => _isSliding = false);
      return;
    }
    _isSliding = true;
    _slide.value = from;
    // The rest of the way in the time Insights takes for all of it.
    final ms = (340 * (to - from).abs()).round().clamp(120, 340);
    _slide
        .animateTo(
          to,
          duration: Duration(milliseconds: ms),
          curve: Curves.easeOutCubic,
        )
        .whenCompleteOrCancel(() {
          if (mounted && !_slide.isAnimating && _slide.value == to) {
            setState(() => _isSliding = false);
          }
        });
  }

  void _dragStart(DragStartDetails _) {
    if (!_isSliding) _slide.value = _isPaying ? 1 : 0;
    _slide.stop();
    setState(() => _isSliding = true);
  }

  /// Follows the finger: a screen's width is the whole way across.
  void _dragUpdate(DragUpdateDetails details) {
    final width = MediaQuery.sizeOf(context).width;
    _slide.value = (_slide.value - details.primaryDelta! / width).clamp(0, 1);
  }

  /// A quick swipe goes its way; a slow one goes to the nearer side.
  void _dragEnd(DragEndDetails details) {
    final speed = details.primaryVelocity ?? 0;
    final toPay = speed.abs() >= _swipeSpeed ? speed < 0 : _slide.value > 0.5;
    if (toPay != _isPaying) {
      _choosePaying(toPay);
    } else {
      _settle(_slide.value);
    }
  }

  void _switchTo(bool isPaying) {
    if (isPaying == _isPaying) return;
    _isPaying = isPaying;
    _isAirtime = false;
    _isTax = false;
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
    // Shown again, perhaps somewhere else.
    if (oldWidget.shownCount != widget.shownCount) _findNearby();
    if (oldWidget.startCount != widget.startCount) {
      final beneficiary = widget.startBeneficiary;
      if (beneficiary == null) {
        _switchTo(widget.isPaying);
        _switchToAirtime(widget.startsAirtime);
        _findNearby();
        if (widget.startsScan) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _scan();
          });
        }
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
    _budgetOf = null;
    _sources = widget.ledger.accounts();
    if (!_sources.any((account) => account.id == _sourceId)) {
      // Start on an account that can pay, the favorite if it's one of them.
      final payable = _sources.where(
        (account) => account.fundingProvider != null,
      );
      _sourceId =
          payable.where((account) => account.isFavorite).firstOrNull?.id ??
          payable
              .where((a) => a.fundingProvider == supportedPaymentProvider)
              .firstOrNull
              ?.id ??
          payable.firstOrNull?.id ??
          _sources.where((account) => account.isFavorite).firstOrNull?.id ??
          _sources.firstOrNull?.id;
    }
    _waiting = widget.payments.waiting();
  }

  TrackedAccount get _source =>
      _sources.firstWhere((account) => account.id == _sourceId);

  /// The accounts tunga can pay from: the only ones offered to switch to.
  Iterable<TrackedAccount> get _payableSources =>
      _sources.where((account) => account.fundingProvider != null);

  /// The wallet provider being paid from, which decides what Momo and eKash
  /// reach, or null before there's one.
  String? get _sourceProvider =>
      _sources.where((a) => a.id == _sourceId).firstOrNull?.fundingProvider;

  static const _haptics = Haptics();

  /// A light tap for a key taken, two quick buzzes for one refused.
  void _feel({required bool taken}) =>
      taken ? _haptics.keyTaken() : _haptics.keyRefused();

  void _onDigit(String digit) {
    var taken = true;
    setState(() {
      if (_target == _Target.number) {
        _recipientError = null;
        final limit = _isBk
            ? _bkAccountLength
            : _isOneBox
            ? _accountLength
            : _isMerchant || _isTax
            ? _merchantCodeLength
            : _numberLength;
        if (_number.length < limit) {
          _number += digit;
        } else {
          taken = false;
        }
        if (_isBk) {
          if (isBkAccountNumber(_number)) _target = _Target.amount;
          return;
        }
        // A complete number moves on to the amount by itself, on the channel
        // that reaches it. A merchant code can be any length, so it waits.
        // In the one box, only a number typed in full, from its 0 or 250,
        // so a long account number isn't taken for one on the way.
        final isWholeNumber =
            !_isOneBox ||
            (_number.startsWith('0') && _number.length == 10) ||
            (_number.startsWith('250') && _number.length == 12);
        final phone = _isMerchant || _isTax || !isWholeNumber
            ? null
            : normalizeRwandaPhone(_number);
        if (phone != null) {
          _target = _Target.amount;
          if (!_isPaying) {
            _channel =
                SendChannel.of(
                  DestinationKind.phone,
                  phone,
                  from: _sourceProvider,
                ) ??
                _channel;
          }
        }
      } else {
        if (_requestedAmount != null) {
          _amountError = _lockedAmount;
          taken = false;
          return;
        }
        _amountError = null;
        // No more decimals than the currency has.
        final point = _amount.indexOf('.');
        final decimals = currencyFor(_source.currency).decimals;
        final whole = point >= 0 ? point : _amount.length;
        if ((_amount.isEmpty && digit == '0') ||
            (point >= 0 && _amount.length - point - 1 >= decimals) ||
            (point < 0 && whole >= _maxAmountDigits)) {
          taken = false;
          return;
        }
        _amount += digit;
      }
    });
    _feel(taken: taken);
  }

  /// Starts the decimals, for a currency that has them.
  void _onDecimal() {
    if (_target != _Target.amount || _amount.contains('.')) {
      _feel(taken: false);
      return;
    }
    if (_requestedAmount != null) {
      setState(() => _amountError = _lockedAmount);
      _feel(taken: false);
      return;
    }
    setState(() => _amount = _amount.isEmpty ? '0.' : '$_amount.');
    _feel(taken: true);
  }

  void _onDelete() {
    // A code's amount can't be deleted; anything else can.
    _feel(taken: _target == _Target.number || _requestedAmount == null);
    setState(() {
      if (_target == _Target.number) {
        if (_number.isNotEmpty) {
          _number = _number.substring(0, _number.length - 1);
        }
      } else if (_requestedAmount != null) {
        _amountError = _lockedAmount;
      } else if (_amount.isNotEmpty) {
        _amount = _amount.substring(0, _amount.length - 1);
      } else if (_beneficiary == null && _hasRecipient) {
        // Deleting past the start of the amount goes back to the number.
        _target = _Target.number;
      }
    });
  }

  /// The keypad's arrow: on to the amount, or on to review once there's a
  /// number and an amount.
  void _onNext() {
    if (_target == _Target.number &&
        (_typedDestination == null || _amount.isEmpty)) {
      _feel(taken: _typedDestination != null);
      setState(() {
        if (_typedDestination == null) {
          _recipientError = _destinationHint;
        } else {
          _target = _Target.amount;
        }
      });
    } else {
      _continue(fromKeypad: true);
    }
  }

  void _typeNumber() => setState(() {
    _beneficiary = null;
    _recipientError = null;
    _unlockAmount();
    _target = _Target.number;
  });

  /// A code's amount goes with its account: entering another one frees it.
  void _unlockAmount() {
    if (_requestedAmount == null) return;
    _requestedAmount = null;
    _amount = '';
    _amountError = null;
  }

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
    if (BkTransferLink.parse(text) case final link?) {
      _payBkLink(link);
      return;
    }
    setState(() {
      _unlockAmount();
      final destination = _destinationFromPaste(text);
      if (destination == null) {
        _recipientError = _destinationHint;
        return;
      }
      _beneficiary = null;
      _recipientError = null;
      _number = destination;
      if (_isBk) {
        _target = _Target.amount;
      } else if (_isMerchant ||
          _isTax ||
          (_isOneBox && _typedKind == DestinationKind.merchantCode)) {
        _target = _Target.number;
      } else if (_isOneBox && _typedKind == DestinationKind.bankAccount) {
        _target = _Target.amount;
      } else {
        _target = _Target.amount;
        final phone = normalizeRwandaPhone(destination)!;
        _channel =
            SendChannel.of(
              DestinationKind.phone,
              phone,
              from: _sourceProvider,
            ) ??
            _channel;
      }
    });
  }

  /// [text] in the form the keypad types it, or null if it isn't a destination
  /// of the current kind. Spaces, dashes, and a country code are all fine.
  String? _destinationFromPaste(String text) {
    if (_isBk) {
      final digits = text.replaceAll(RegExp(r'[\s\-]'), '');
      return isBkAccountNumber(digits) ? digits : null;
    }
    if (_isMerchant || _isTax) {
      final digits = text.replaceAll(RegExp(r'[\s\-]'), '');
      final isCode =
          RegExp(r'^\d+$').hasMatch(digits) &&
          digits.length <= _merchantCodeLength;
      return isCode ? digits : null;
    }
    final phone = normalizeRwandaPhone(text);
    // A stored number starts with 250, where a typed one starts with 0.
    if (phone != null) return '0${phone.substring(3)}';
    if (!_isOneBox) return null;
    final digits = text.replaceAll(RegExp(r'[\s\-]'), '');
    return switch (typedDestinationKind(digits)) {
      DestinationKind.merchantCode || DestinationKind.bankAccount
          when digits.length <= _accountLength =>
        normalizeDestination(typedDestinationKind(digits)!, digits),
      _ => null,
    };
  }

  /// The name of the contact the typed number came from, if it did.
  String? get _contactName =>
      _beneficiary == null && _contact?.number == _number
      ? _contact!.name
      : null;

  /// Fills in a number from the phone's contacts, or whoever it's saved for.
  Future<void> _pickContact() async {
    final PickedContact? picked;
    try {
      picked = await widget.contacts.pick();
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't open contacts.")),
        );
      }
      return;
    }
    if (picked == null || !mounted) return;
    final phone = normalizeRwandaPhone(picked.number);
    final saved = phone == null || _isAirtime
        ? null
        : widget.ledger.beneficiaries.withPhone(phone);
    setState(() {
      if (phone == null) {
        // A contact is only ever a phone number.
        _recipientError = _isOneBox
            ? 'Enter a Rwandan mobile number, such as 0788 123 456.'
            : _destinationHint;
        return;
      }
      _recipientError = null;
      _target = _Target.amount;
      if (saved != null) {
        _beneficiary = saved;
        _number = '';
        _matchBeneficiary(saved);
        return;
      }
      _beneficiary = null;
      _number = '0${phone.substring(3)}';
      final name = picked!.name;
      _contact = name == null ? null : (name: name, number: _number);
      if (!_isAirtime) {
        _channel =
            SendChannel.of(
              DestinationKind.phone,
              phone,
              from: _sourceProvider,
            ) ??
            _channel;
      }
    });
  }

  /// Fills in a merchant's code from their MoMo Pay QR code, or a BK account
  /// from a BK code, switching to an account that can pay it if needed.
  Future<void> _scan() async {
    void tell(String message) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    final String? scanned;
    try {
      scanned = await widget.scanner.scan(context);
    } on ScanException catch (error) {
      if (mounted) {
        tell(switch (error.problem) {
          ScanProblem.cameraDenied => 'Allow the camera to scan.',
          ScanProblem.cameraBlocked =>
            "Allow the camera for tunga in your phone's settings.",
          ScanProblem.unavailable => "Couldn't open the scanner.",
        });
      }
      return;
    }
    if (scanned == null || !mounted) return;
    if (BkTransferLink.parse(scanned) case final link?) {
      _payBkLink(link);
      return;
    }
    final code = merchantCodeFromQr(scanned);
    if (code == null) {
      tell('Not a MoMo Pay or BK code.');
      return;
    }
    if (_isBk || !_isPaying) {
      final momo = _payableThrough(supportedPaymentProvider);
      if (momo == null) {
        tell('To pay a MoMo Pay code, add your MTN MoMo account first.');
        return;
      }
      setState(() {
        _switchSource(momo.id);
        _switchTo(true);
      });
    }
    _chooseMerchant(code);
  }

  /// An account that pays through [provider], the favorite if there are
  /// several: the one on screen if it does.
  TrackedAccount? _payableThrough(String provider) {
    final payable = _sources.where((a) => a.fundingProvider == provider);
    return payable.where((a) => a.id == _sourceId).firstOrNull ??
        payable.where((a) => a.isFavorite).firstOrNull ??
        payable.firstOrNull;
  }

  /// Pays the BK account a code or pasted link names, from a BK account. A
  /// code that asks for an amount sets it, and it can't be typed over.
  void _payBkLink(BkTransferLink link) {
    final bk = _payableThrough(bkPaymentProvider);
    if (bk == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'To pay a BK code, add your Bank of Kigali account first.',
            ),
          ),
        );
      return;
    }
    final saved = widget.ledger.beneficiaries
        .active(search: link.account)
        .expand(
          (beneficiary) => beneficiary.destinations
              .where(
                (destination) =>
                    destination.kind == DestinationKind.bankAccount &&
                    destination.identifier == link.account,
              )
              .map(beneficiary.withDestination),
        )
        .firstOrNull;
    setState(() {
      _switchSource(bk.id);
      _recipientError = null;
      _amountError = null;
      _contact = null;
      if (saved == null) {
        _beneficiary = null;
        _number = link.account;
      } else {
        _beneficiary = saved;
        _number = '';
        _matchBeneficiary(saved);
      }
      final wasLocked = _requestedAmount != null;
      _requestedAmount = link.amount;
      if (link.amount case final amount?) {
        _amount = '$amount';
      } else if (wasLocked) {
        _amount = '';
      }
      _target = _Target.amount;
    });
  }

  /// Pays from [id]. A BK account and a MoMo wallet pay different kinds of
  /// recipient, so moving between them starts the recipient afresh.
  void _switchSource(String id) {
    if (id == _sourceId) return;
    final wasBk = _isBk;
    _sourceId = id;
    // Only MTN MoMo pays a tax, so another wallet starts on Merchant.
    if (_isTax && !_canPayTax) {
      _isTax = false;
      _number = '';
      _recipientError = null;
      _target = _Target.number;
    }
    if (wasBk == _isBk) {
      // From MoMo to Airtel Money, the same number may need the other channel.
      final phone = _isPaying ? null : normalizeRwandaPhone(_number);
      if (!_isBk && phone != null) {
        _channel =
            SendChannel.of(
              DestinationKind.phone,
              phone,
              from: _sourceProvider,
            ) ??
            _channel;
      }
      return;
    }
    _beneficiary = null;
    _number = '';
    _contact = null;
    _recipientError = null;
    _unlockAmount();
    _isPaying = false;
    _isAirtime = false;
    _isTax = false;
    _channel = SendChannel.momo;
    _target = _Target.number;
  }

  Future<void> _chooseBeneficiary() async {
    final chosen = await Navigator.of(context).push<Beneficiary>(
      MaterialPageRoute(
        builder: (_) =>
            BeneficiariesScreen(ledger: widget.ledger, isPicking: true),
      ),
    );
    if (chosen == null || !mounted) return;
    if (_isBk) {
      setState(() {
        if (chosen.kind != DestinationKind.bankAccount ||
            !isBkAccountNumber(chosen.identifier) ||
            chosen.provider != bkPaymentProvider) {
          _recipientError =
              'From Bank of Kigali, choose someone saved with a BK account.';
          return;
        }
        _unlockAmount();
        _beneficiary = chosen;
        _number = '';
        _recipientError = null;
        _target = _Target.amount;
        _matchBeneficiary(chosen);
      });
      return;
    }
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
      _unlockAmount();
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
      backgroundColor: TungaColors.surface,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final account in _payableSources)
              ListTile(
                leading: logoAssetFor(account.institution) == null
                    ? Icon(account.type.icon, color: TungaColors.primary)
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
    if (chosen != null && mounted) setState(() => _switchSource(chosen));
  }

  /// tunga only knows what it has tracked, not what the wallet really holds.
  String _balanceLine(TrackedAccount account) =>
      'Balance ${formatMoney(account.balanceMinor, account.currency)}';

  String _overBalance(TrackedAccount account) =>
      'More than the balance of '
      '${formatMoney(account.balanceMinor, account.currency)}.';

  /// From the keypad's arrow, the key feels taken or refused.
  Future<void> _continue({bool fromKeypad = false}) async {
    final beneficiary = _beneficiary;
    final source = _source;
    final destination = beneficiary?.identifier ?? _typedDestination;
    final amount = parseAmount(_amount, source.currency);
    final kind =
        beneficiary?.kind ??
        (_isBk
            ? DestinationKind.bankAccount
            : _isAirtime
            ? DestinationKind.airtime
            : _typedKind);
    final needed = destination == null || _isBk
        ? null
        : SendChannel.of(kind, destination, from: source.fundingProvider);
    // In the one box, the way to send follows from what's typed.
    if (_isOneBox && needed != null) _channel = needed;
    final isWrongChannel = needed != null && needed != _channel;
    final isOverBalance = amount != null && amount > source.balanceMinor;
    setState(() {
      _recipientError = destination == null
          ? _destinationHint
          : isWrongChannel
          ? _channel.mismatchFor(source.fundingProvider)
          : null;
      _amountError = amount == null || amount == 0
          ? 'Enter an amount above zero.'
          : isOverBalance
          ? _overBalance(source)
          : null;
      if (destination == null) _target = _Target.number;
    });
    final isRefused =
        destination == null ||
        isWrongChannel ||
        amount == null ||
        amount == 0 ||
        isOverBalance;
    if (fromKeypad) _feel(taken: !isRefused);
    if (isRefused) return;

    final request = PaymentRequest(
      sourceAccountId: source.id,
      destinationKind: kind,
      destinationIdentifier: destination,
      amountMinor: amount,
      beneficiaryId: beneficiary?.id,
      recipientName: _isAirtime
          ? 'Airtime'
          : _isTax
          ? 'Rwanda Revenue'
          : beneficiary?.displayName ?? _contactName,
      destinationProvider:
          beneficiary?.provider ?? (_isBk ? bkPaymentProvider : null),
      categoryId: _categoryId,
      plannedPlanId: _planned?.planId,
      plannedDueOn: _planned?.dueOn,
    );
    final PaymentPreview preview;
    try {
      preview = widget.payments.preview(request);
    } on PaymentException catch (error) {
      if (error.code == PaymentErrorCode.sameAccount) {
        setState(() {
          _recipientError = error.message;
          if (beneficiary == null) _target = _Target.number;
        });
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }
    // Only the last digits are known, so it may be someone else's.
    if (preview.maySourceItself case final digits?) {
      final isSomeoneElse = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Paying your own account?'),
          content: Text(
            'This ends in $digits, like ${source.name}, the account you\'re '
            'paying from.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Go back'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('It\'s someone else\'s'),
            ),
          ],
        ),
      );
      if (isSomeoneElse != true || !mounted) return;
    }
    // The fee comes out of the same account, so it has to fit too.
    final fee = preview.feeMinor ?? 0;
    if (amount + fee > source.balanceMinor) {
      setState(() {
        _amountError =
            'With the ${formatMoney(fee, source.currency)} fee, that\'s more '
            'than the balance.';
        _target = _Target.amount;
      });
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
          // The form shows it on going back to edit; this screen rebuilds then.
          onCategoryChanged: (id) => _categoryId = id,
        ),
      ),
    );
    if (mounted) setState(_load);
  }

  void _clear() {
    _planned = null;
    _categoryId = null;
    _budgetOf = null;
    _habitCategoryId = null;
    _number = '';
    _amount = '';
    _beneficiary = null;
    _contact = null;
    _recipientError = null;
    _amountError = null;
    _target = _Target.number;
    _channel = SendChannel.momo;
    _isPaying = false;
    _isAirtime = false;
    _isAirtimeForSelf = true;
    _isTax = false;
    _requestedAmount = null;
  }

  Future<void> _openStatus(PaymentIntent intent) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PaymentStatusScreen(
          payments: widget.payments,
          intentId: intent.id,
          ledger: widget.ledger,
        ),
      ),
    );
    if (mounted) setState(_load);
  }

  Future<void> _openWaiting() async {
    if (_waiting.length == 1) return _openStatus(_waiting.single);
    final chosen = await showModalBottomSheet<PaymentIntent>(
      context: context,
      backgroundColor: TungaColors.surface,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final payment in _waiting)
              ListTile(
                leading: Icon(
                  Icons.hourglass_empty,
                  color: TungaColors.primary,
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
    final menu = menuButton(context);
    final appBar = widget.beneficiary == null && widget.planned == null
        ? AppBar(
            leading: menu,
            leadingWidth: menu == null ? null : menuButtonWidth,
            titleSpacing: menu == null ? TungaSpacing.gutter : 12,
            title: Text('Pay', style: TungaText.screenTitle),
          )
        : AppBar(
            leadingWidth: 64,
            leading: Center(
              child: BackButton(
                style: IconButton.styleFrom(
                  backgroundColor: TungaColors.darkEvergreen,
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
    // The most used first; the rest keep their order.
    final byName = widget.ledger.categories(LedgerAccountKind.expense);
    int uses(LedgerCategory category) => _categoryUse[category.id] ?? 0;
    final categories = [
      for (final (_, category)
          in byName.indexed.toList()..sort(
            (a, b) => uses(b.$2) != uses(a.$2)
                ? uses(b.$2).compareTo(uses(a.$2))
                : a.$1.compareTo(b.$1),
          ))
        category,
    ];
    if (_categoryId != null && !categories.any((c) => c.id == _categoryId)) {
      _categoryId = null;
    }
    const gap = SizedBox(height: TungaSpacing.base);
    // Above the keypad, outside the list, so it's always in view.
    final note = _budgetNote(source.currency);
    // Everything but the choice of account, when that account can't pay yet.
    Widget blockable(Widget child) => canPay
        ? child
        : ExcludeSemantics(
            child: IgnorePointer(child: Opacity(opacity: 0.4, child: child)),
          );
    // From BK there's only one kind, and an account that can't pay can't
    // switch.
    final canSlide = !_isBk && canPay;
    final screen = Scaffold(
      appBar: appBar,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              // A swipe switches between Send money and Pay, as the tabs do:
              // left to Pay, right back to Send money.
              child: GestureDetector(
                onHorizontalDragStart: canSlide ? _dragStart : null,
                onHorizontalDragUpdate: canSlide ? _dragUpdate : null,
                onHorizontalDragEnd: canSlide ? _dragEnd : null,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    TungaSpacing.gutter,
                    TungaSpacing.fine,
                    TungaSpacing.gutter,
                    TungaSpacing.base,
                  ),
                  children: [
                    if (_waiting.isNotEmpty) ...[
                      _WaitingRow(count: _waiting.length, onTap: _openWaiting),
                      gap,
                    ],
                    // From BK there's one kind: a transfer to a BK account.
                    if (!_isBk)
                      blockable(
                        // The highlight slides along with the form.
                        AnimatedBuilder(
                          animation: _slide,
                          builder: (context, _) => _PaymentTypeBar(
                            position: _isSliding
                                ? _slide.value
                                : _isPaying
                                ? 1
                                : 0,
                            onChanged: _choosePaying,
                          ),
                        ),
                      ),
                    // What differs between Send money and Pay slides; the
                    // amount and keypad below stay, as they carry over.
                    AnimatedBuilder(
                      animation: _slide,
                      builder: (context, _) {
                        if (!_isSliding) return _kindForm(source, blockable);
                        final other = _previewOf(
                          !_isPaying,
                          () => _kindForm(source, blockable),
                        );
                        final current = _kindForm(source, blockable);
                        return _SlidePair(
                          position: _slide.value,
                          distance: MediaQuery.sizeOf(context).width,
                          children: [
                            KeyedSubtree(
                              key: const ValueKey('send'),
                              child: _isPaying ? other : current,
                            ),
                            KeyedSubtree(
                              key: const ValueKey('pay'),
                              child: _isPaying ? current : other,
                            ),
                          ],
                        );
                      },
                    ),
                    if (!canPay)
                      Padding(
                        padding: const EdgeInsets.only(top: TungaSpacing.fine),
                        child: Text(
                          'Paying from this account is coming soon.',
                          style: TungaText.caption.copyWith(
                            color: TungaColors.warningText,
                          ),
                        ),
                      ),
                    blockable(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_recipientError != null && _hasRecipient)
                            _ErrorLine(_recipientError!),
                          const SizedBox(height: TungaSpacing.screen),
                          _AmountDisplay(
                            amount: _amount,
                            currency: source.currency,
                            isActive: _target == _Target.amount,
                            onTap: () =>
                                setState(() => _target = _Target.amount),
                          ),
                          if (_amountError != null)
                            _ErrorLine(_amountError!)
                          else if (_requestedAmount != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: TungaSpacing.fine,
                              ),
                              child: Text(
                                'The amount this code asks for.',
                                style: TungaText.caption,
                              ),
                            ),
                          gap,
                          if (_requestedAmount == null)
                            _SuggestedAmounts(
                              amounts: _isAirtime
                                  ? _airtimeAmounts
                                  : _suggestedAmounts,
                              current: _amount,
                              currency: source.currency,
                              onSelected: (amount) => setState(() {
                                // In the currency's own form, such as 12.50.
                                _amount = formatAmount(
                                  amount,
                                  source.currency,
                                ).replaceAll(',', '');
                                _amountError = null;
                                if (_beneficiary != null ||
                                    _typedDestination != null) {
                                  _target = _Target.amount;
                                }
                              }),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: TungaSpacing.base + 2),
                    blockable(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _CategoryPills(
                            // With none chosen, it's recorded as uncategorized.
                            categories: categories
                                .where(
                                  (c) =>
                                      c.id != 'category:uncategorized_expense',
                                )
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
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TungaSpacing.gutter,
                TungaSpacing.base,
                TungaSpacing.gutter,
                TungaSpacing.base,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (note != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: TungaSpacing.base),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 16,
                            color: TungaColors.warningText,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              note,
                              style: TungaText.bodySmall.copyWith(
                                color: TungaColors.warningText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  blockable(
                    PaymentKeypad(
                      onDigit: _onDigit,
                      onDelete: _onDelete,
                      onNext: _onNext,
                      onDecimal: currencyFor(source.currency).decimals > 0
                          ? _onDecimal
                          : null,
                    ),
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
  const _PaymentTypeBar({required this.position, required this.onChanged});

  /// 0 with Send money chosen, 1 with Pay, and between while they slide: the
  /// highlight slides with them.
  final double position;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    // The space around each pill answers taps too, so each side answers at
    // 48dp while it looks 44dp tall.
    Widget segment(
      String label, {
      required double nearness,
      required VoidCallback onTap,
    }) => Expanded(
      child: MergeSemantics(
        child: Semantics(
          button: true,
          selected: nearness > 0.5,
          onTap: onTap,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Material(
                type: MaterialType.transparency,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('payment-type-$label'),
                  excludeFromSemantics: true,
                  onTap: onTap,
                  child: Container(
                    height: TungaSpacing.tapTarget,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: TungaSpacing.fine,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: TungaText.chip.copyWith(
                          color: Color.lerp(
                            TungaColors.secondaryText,
                            TungaColors.text,
                            nearness,
                          ),
                          fontWeight: FontWeight.lerp(
                            FontWeight.w500,
                            FontWeight.w600,
                            nearness,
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
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: TungaColors.card,
        borderRadius: BorderRadius.circular(TungaSpacing.touchTarget / 2),
        border: Border.all(color: TungaColors.border),
      ),
      child: Stack(
        children: [
          // One highlight, under whichever side it's at. The chosen side is
          // outlined, not only shaded.
          Positioned.fill(
            child: Align(
              alignment: Alignment(position * 2 - 1, 0),
              child: FractionallySizedBox(
                widthFactor: 0.5,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: DecoratedBox(
                    key: const ValueKey('payment-type-highlight'),
                    decoration: ShapeDecoration(
                      color: TungaColors.segmentSelected,
                      shape: StadiumBorder(
                        side: BorderSide(color: TungaColors.primary),
                      ),
                    ),
                    child: const SizedBox(height: TungaSpacing.tapTarget),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              segment(
                'Send money',
                nearness: 1 - position,
                onTap: () => onChanged(false),
              ),
              segment('Pay', nearness: position, onTap: () => onChanged(true)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Which of a wallet's two ways of sending to use.
class _ChannelChoice extends StatelessWidget {
  const _ChannelChoice({
    required this.provider,
    required this.selected,
    required this.onSelected,
  });

  /// The provider of the wallet paying, which names the first way.
  final String? provider;
  final SendChannel selected;
  final ValueChanged<SendChannel> onSelected;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: _OptionCard(
          label: SendChannel.momo.labelFor(provider),
          icon: Icons.smartphone_outlined,
          isSelected: selected == SendChannel.momo,
          onTap: () => onSelected(SendChannel.momo),
        ),
      ),
      const SizedBox(width: TungaSpacing.base),
      Expanded(
        child: _OptionCard(
          label: SendChannel.ekash.labelFor(provider),
          icon: Icons.account_balance_outlined,
          isSelected: selected == SendChannel.ekash,
          onTap: () => onSelected(SendChannel.ekash),
        ),
      ),
    ],
  );
}

/// What can be paid: a merchant, airtime, or a tax when the account paying
/// can pay one. Each shows its icon above its name, so three fit a phone.
class _PayChoice extends StatelessWidget {
  const _PayChoice({
    required this.isAirtime,
    required this.isTax,
    required this.onChanged,
    this.onTax,
  });

  final bool isAirtime;
  final bool isTax;
  final ValueChanged<bool> onChanged;

  /// Chooses a tax; null when the account paying can't pay one.
  final VoidCallback? onTax;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(width: TungaSpacing.base);
    return Row(
      children: [
        Expanded(
          child: _PayOption(
            label: 'Merchant',
            icon: Icons.storefront_outlined,
            isSelected: !isAirtime && !isTax,
            onTap: () => onChanged(false),
          ),
        ),
        gap,
        Expanded(
          child: _PayOption(
            label: 'Airtime',
            icon: Icons.phone_android_outlined,
            isSelected: isAirtime && !isTax,
            onTap: () => onChanged(true),
          ),
        ),
        if (onTax != null) ...[
          gap,
          Expanded(
            child: _PayOption(
              label: 'Tax (RRA)',
              icon: Icons.receipt_long_outlined,
              isSelected: isTax,
              onTap: onTax!,
            ),
          ),
        ],
      ],
    );
  }
}

/// One of the things Pay can pay, its icon above its name.
class _PayOption extends StatelessWidget {
  const _PayOption({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: isSelected,
    label: label,
    excludeSemantics: true,
    child: Material(
      color: TungaColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TungaSpacing.smallRadius),
        side: BorderSide(
          color: isSelected ? TungaColors.primary : TungaColors.border,
          width: isSelected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TungaSpacing.tapTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: isSelected
                      ? TungaColors.primary
                      : TungaColors.secondaryText,
                ),
                const SizedBox(height: 4),
                // Shrinks rather than wrapping at large text.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TungaText.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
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
      const SizedBox(width: TungaSpacing.base),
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

/// A choice such as Momo or eKash: selected has an accent outline and a filled
/// accent dot; the others a hairline and an empty ring.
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
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: TungaColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TungaSpacing.smallRadius),
          side: BorderSide(
            color: isSelected ? TungaColors.primary : TungaColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: TungaSpacing.tapTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: isSelected
                        ? TungaColors.softText
                        : TungaColors.secondaryText,
                  ),
                  const SizedBox(width: TungaSpacing.base + 2),
                  Expanded(
                    child: Text(
                      label,
                      style: TungaText.body.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected ? TungaColors.primary : null,
                      border: isSelected
                          ? null
                          : Border.all(
                              color: TungaColors.secondaryText,
                              width: 1.5,
                            ),
                    ),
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

/// The leading square of a row in the From/To card.
class _RowTile extends StatelessWidget {
  const _RowTile({required this.child, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: color ?? TungaColors.iconTint,
      shape: BoxShape.circle,
    ),
    child: child,
  );
}

/// An uppercase label, such as FROM or TO, read out in its normal case.
class _RowLabel extends StatelessWidget {
  const _RowLabel(this.text, {this.isActive = false});

  final String text;
  final bool isActive;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    semanticsLabel: text,
    style: TungaText.overline.copyWith(
      fontSize: 10,
      color: isActive ? TungaColors.primary : TungaColors.secondaryText,
    ),
  );
}

/// Where the money goes: who's being paid, or the number or code being typed.
class _RecipientRow extends StatelessWidget {
  const _RecipientRow({
    required this.beneficiary,
    required this.isPaying,
    required this.number,
    required this.isActive,
    required this.onTapBody,
    required this.onLongPressBody,
    required this.onChoose,
    this.contactName,
    this.onContacts,
    this.onScan,
    this.isReadOnly = false,
    this.isBankAccount = false,
    this.isTax = false,
    this.isOneBox = false,
    this.oneBoxKind,
    this.route,
  });

  final Beneficiary? beneficiary;
  final bool isPaying;

  /// Whether this takes a number, a merchant code or an account alike.
  final bool isOneBox;

  /// What's typed in the one box looks like so far, or null before anything.
  final DestinationKind? oneBoxKind;

  /// Where a complete entry in the one box goes and how, such as
  /// `Airtel number · eKash`.
  final String? route;

  /// Whether this is a Bank of Kigali account number.
  final bool isBankAccount;

  /// Whether this is an RRA Doc ID, which is never saved, so there's no one
  /// to choose.
  final bool isTax;
  final String number;
  final bool isActive;
  final VoidCallback onTapBody;
  final ValueChanged<BuildContext> onLongPressBody;
  final VoidCallback onChoose;

  /// Who the typed number belongs to in the phone's contacts.
  final String? contactName;

  /// Picks a number from the phone's contacts; null when that doesn't apply.
  final VoidCallback? onContacts;

  /// Scans a merchant's QR code; null when that doesn't apply.
  final VoidCallback? onScan;

  /// Whether this only shows the person's own number.
  final bool isReadOnly;

  /// A number as it's typed, such as `0788 123 456`.
  String get _typed {
    if (isBankAccount) return formatBkAccount(number);
    final isNumber = oneBoxKind == null || oneBoxKind == DestinationKind.phone;
    if (isPaying || !isNumber || number.length <= 4) return number;
    if (number.length <= 7) {
      return '${number.substring(0, 4)} ${number.substring(4)}';
    }
    return '${number.substring(0, 4)} ${number.substring(4, 7)} '
        '${number.substring(7)}';
  }

  @override
  Widget build(BuildContext context) {
    final saved = beneficiary;
    final valueStyle = TungaText.body.copyWith(fontWeight: FontWeight.w600);
    return Row(
      children: [
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey('recipient-body'),
              onTap: isReadOnly ? null : onTapBody,
              onLongPress: isReadOnly ? null : () => onLongPressBody(context),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: TungaSpacing.base,
                  ),
                  child: Row(
                    children: [
                      _RowTile(
                        color: saved == null
                            ? null
                            : personColorsOf(saved.displayName).background,
                        child: saved == null
                            ? Icon(
                                isTax
                                    ? Icons.receipt_long_outlined
                                    : isBankAccount ||
                                          oneBoxKind ==
                                              DestinationKind.bankAccount
                                    ? Icons.account_balance_outlined
                                    : isPaying ||
                                          oneBoxKind ==
                                              DestinationKind.merchantCode
                                    ? Icons.storefront_outlined
                                    : Icons.phone_outlined,
                                size: 18,
                                color: TungaColors.primary,
                              )
                            : Center(
                                child: Text(
                                  initialsOf(saved.displayName),
                                  style: TungaText.initials.copyWith(
                                    fontSize: 13,
                                    color: personColorsOf(saved.displayName)
                                        .foreground,
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _RowLabel(
                              isTax
                                  ? 'RRA Doc ID'
                                  : isBankAccount
                                  ? 'To BK account'
                                  : isPaying
                                  ? 'Merchant code'
                                  : isReadOnly
                                  ? 'Your number'
                                  : 'To',
                              isActive: isActive && !isReadOnly,
                            ),
                            const SizedBox(height: 2),
                            if (saved != null) ...[
                              Text(saved.displayName, style: valueStyle),
                              Text(
                                '${saved.provider} • '
                                '${saved.displayDestination}',
                                style: TungaText.caption,
                              ),
                            ] else if (contactName != null) ...[
                              Text(contactName!, style: valueStyle),
                              Text(_typed, style: TungaText.caption),
                            ] else
                              // One line, shrinking a little rather than
                              // making the card taller.
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  maxLines: 1,
                                  number.isEmpty
                                      ? isTax
                                            ? 'Enter Doc ID'
                                            : isBankAccount
                                            ? 'Account number'
                                            : isPaying
                                            ? 'Enter code'
                                            : isReadOnly
                                            ? 'Not added yet'
                                            : isOneBox
                                            ? 'Number, code or account'
                                            : '07X XXX XXXX'
                                      : _typed,
                                  style: valueStyle.copyWith(
                                    color: number.isEmpty
                                        ? TungaColors.tertiaryText
                                        : TungaColors.text,
                                  ),
                                ),
                              ),
                            if (saved == null && route != null)
                              Text(route!, style: TungaText.caption),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (isReadOnly || isTax)
          const SizedBox.shrink()
        else if (saved == null) ...[
          if (onContacts != null)
            IconButton(
              onPressed: onContacts,
              tooltip: 'Contacts',
              color: TungaColors.secondaryText,
              icon: const Icon(Icons.contacts_outlined),
            ),
          if (onScan != null)
            IconButton(
              onPressed: onScan,
              tooltip: isBankAccount ? 'Scan BK code' : 'Scan QR code',
              color: TungaColors.secondaryText,
              icon: const Icon(Icons.qr_code_scanner),
            ),
          IconButton(
            onPressed: onChoose,
            tooltip: 'Saved beneficiaries',
            color: TungaColors.secondaryText,
            icon: const Icon(Icons.people_outline),
          ),
        ] else
          TextButton.icon(
            onPressed: onChoose,
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.north_east, size: 16),
            label: const Text('Change'),
          ),
        const SizedBox(width: TungaSpacing.fine),
      ],
    );
  }
}

/// The amount being typed: an AMOUNT overline, the accent currency, and the
/// figure, faint until something's typed.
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
    final style = TungaText.amount.copyWith(
      color: amount.isEmpty ? TungaColors.tertiaryText : TungaColors.text,
    );
    final shown = amount.isEmpty ? '0' : _typedAmount(amount, currency);
    return InkWell(
      key: const ValueKey('amount-display'),
      borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
      onTap: onTap,
      child: Padding(
        // Room around the amount, so it stands apart from what's above and
        // below it.
        padding: const EdgeInsets.symmetric(vertical: TungaSpacing.screen),
        child: Column(
          children: [
            Text('AMOUNT', semanticsLabel: 'Amount', style: TungaText.overline),
            const SizedBox(height: TungaSpacing.fine),
            // Shrinks rather than overflowing with a long amount or large text.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(currency, style: TungaText.currencyPrefix),
                  const SizedBox(width: TungaSpacing.base),
                  Text(shown, style: style),
                  const SizedBox(width: TungaSpacing.fine),
                  Container(
                    width: 2,
                    height: style.fontSize! * 1.05,
                    color: isActive ? TungaColors.primary : Colors.transparent,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What's been typed, grouped, keeping a point or decimals still being typed,
/// such as `1,250.5`.
String _typedAmount(String typed, String currency) {
  final parts = typed.split('.');
  final whole = formatAmount(
    int.parse(parts.first.isEmpty ? '0' : parts.first),
    'RWF',
  );
  return parts.length == 1 ? whole : '$whole.${parts[1]}';
}

/// Merchants paid near here, to fill in with a tap.
class _NearbyMerchants extends StatelessWidget {
  const _NearbyMerchants({required this.merchants, required this.onChoose});

  final List<NearbyMerchant> merchants;
  final ValueChanged<NearbyMerchant> onChoose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: TungaSpacing.base),
    child: Wrap(
      spacing: TungaSpacing.base,
      runSpacing: TungaSpacing.fine,
      children: [
        for (final merchant in merchants)
          ActionChip(
            key: ValueKey('nearby-${merchant.code}'),
            avatar: Icon(
              Icons.place_outlined,
              size: 18,
              color: TungaColors.primary,
            ),
            label: Text(merchant.name ?? merchant.code),
            tooltip: 'Paid here before',
            onPressed: () => onChoose(merchant),
          ),
      ],
    ),
  );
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
    return Row(
      children: [
        for (final (index, amount) in amounts.indexed) ...[
          if (index > 0) const SizedBox(width: TungaSpacing.base),
          Expanded(
            // Looks 44dp tall, with the space above and below answering too.
            child: MergeSemantics(
              child: Semantics(
                button: true,
                selected: parseAmount(current, currency) == amount,
                onTap: () => onSelected(amount),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: () => onSelected(amount),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Material(
                      color: parseAmount(current, currency) == amount
                          ? TungaColors.raised
                          : Colors.transparent,
                      shape: StadiumBorder(
                        side: BorderSide(
                          color: parseAmount(current, currency) == amount
                              ? TungaColors.primary
                              : TungaColors.border,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        excludeFromSemantics: true,
                        onTap: () => onSelected(amount),
                        child: SizedBox(
                          height: TungaSpacing.tapTarget,
                          child: Center(
                            // Shrinks rather than breaking the number at large
                            // text.
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: TungaSpacing.fine,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  formatAmount(amount, currency),
                                  style: TungaText.chip.copyWith(
                                    color:
                                        parseAmount(current, currency) == amount
                                        ? TungaColors.text
                                        : TungaColors.softText,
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
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Where the money comes from: the account, its balance, and a chevron when
/// there's another to choose.
class _SourceRow extends StatelessWidget {
  const _SourceRow({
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
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: TungaSpacing.base,
            ),
            child: Row(
              children: [
                if (logoAssetFor(account.institution) != null)
                  ProviderLogo(provider: account.institution!, size: 36)
                else
                  _RowTile(
                    child: Icon(
                      account.type.icon,
                      size: 18,
                      color: TungaColors.primary,
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _RowLabel('From'),
                      const SizedBox(height: 2),
                      Text(
                        account.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TungaText.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: TungaSpacing.base),
                // At the far end; shrinks rather than crowd out the name.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      formatMoney(account.balanceMinor, account.currency),
                      semanticsLabel: balance,
                      style: TungaText.bodySmall,
                    ),
                  ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: TungaSpacing.fine),
                  Icon(
                    Icons.keyboard_arrow_down,
                    color: TungaColors.secondaryText,
                  ),
                ],
              ],
            ),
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
    padding: const EdgeInsets.only(top: TungaSpacing.fine),
    child: Text(
      message,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: TungaColors.error),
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
      color: TungaColors.warningSurface,
      borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(Icons.hourglass_empty, color: TungaColors.warningText),
              const SizedBox(width: TungaSpacing.base),
              Expanded(
                child: Text(
                  count == 1
                      ? '1 payment needs your answer'
                      : '$count payments need your answer',
                  style: TextStyle(color: TungaColors.warningText),
                ),
              ),
              Icon(Icons.chevron_right, color: TungaColors.warningText),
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
        padding: const EdgeInsets.all(TungaSpacing.screen),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.smartphone_outlined,
              size: 48,
              color: TungaColors.primary,
            ),
            const SizedBox(height: TungaSpacing.screen),
            Text(
              'Add an MTN MoMo wallet first',
              style: text.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: TungaSpacing.base),
            const Text(
              'In the menu, under Accounts.',
              textAlign: TextAlign.center,
            ),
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
  /// Collapsed, at least this many show when there are that many: on two
  /// rows, or more on a narrow phone or at large text.
  static const int _atLeast = 5;
  static const double _gap = TungaSpacing.base;

  /// What a chip adds around its text: padding and border.
  static const double _pillExtra = 28 + 2;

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
  /// Two rows, or as many more as it takes to show [_atLeast].
  List<LedgerCategory> _thatFit(BuildContext context, double width) {
    final style = TungaText.chip;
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
    List<LedgerCategory> fit(
      List<LedgerCategory> categories,
      double reserve,
      int rows,
    ) {
      final shown = <LedgerCategory>[];
      var row = 1;
      var used = 0.0;
      for (final category in categories) {
        final pill = widthOf(category.name);
        final needed = used == 0 ? pill : used + _gap + pill;
        // The last row keeps room for More.
        final limit = row == rows ? width - reserve : width;
        // A row always shows at least one, shortened if it has to be.
        if (shown.isEmpty && row == rows && needed > limit) {
          shown.add(category);
          break;
        }
        if (needed <= limit) {
          used = needed;
        } else if (row < rows) {
          row++;
          used = pill;
          if (row == rows && pill > width - reserve) break;
        } else {
          break;
        }
        shown.add(category);
      }
      return shown;
    }

    final reserve = widthOf('More') + _gap;
    for (var rows = 2; ; rows++) {
      if (fit(widget.categories, 0, rows).length == widget.categories.length) {
        return widget.categories;
      }
      final natural = fit(widget.categories, reserve, rows);
      // Each row holds at least one, so this ends.
      if (natural.length < _atLeast) continue;
      final hasSelected = natural.any((c) => c.id == widget.selectedId);
      return hasSelected || widget.selectedId == null
          ? natural
          : fit(ordered, reserve, rows);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final fitting = _thatFit(context, constraints.maxWidth);
        final canCollapse = fitting.length < widget.categories.length;
        final shown = _isExpanded ? widget.categories : fitting;
        // Collapsed, a chip never pushes More onto a second row.
        final maxWidth = _isExpanded || !canCollapse
            ? constraints.maxWidth
            : constraints.maxWidth * 0.62;
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final category in shown)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: _Pill(
                  label: category.name,
                  isSelected: category.id == widget.selectedId,
                  onTap: () => widget.onChanged(
                    category.id == widget.selectedId ? null : category.id,
                  ),
                ),
              ),
            if (canCollapse)
              _Pill(
                key: _toggleKey,
                label: _isExpanded ? 'Less' : 'More',
                onTap: _toggle,
              ),
          ],
        );
      },
    );
  }
}

/// A text-only chip. Chosen, it has an accent outline on a raised surface.
class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.label,
    required this.onTap,
    this.isSelected = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: isSelected ? TungaColors.raised : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: isSelected ? TungaColors.primary : TungaColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: TungaSpacing.tapTarget - 4,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TungaText.chip.copyWith(
                    color: isSelected ? TungaColors.text : TungaColors.softText,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Send money and Pay side by side, a screen's width apart, [position] of the
/// way from the first to the second. Its height moves between theirs, so what
/// follows glides rather than jumps.
class _SlidePair extends MultiChildRenderObjectWidget {
  const _SlidePair({
    required this.position,
    required this.distance,
    required super.children,
  });

  final double position;
  final double distance;

  @override
  _RenderSlidePair createRenderObject(BuildContext context) =>
      _RenderSlidePair(position, distance);

  @override
  void updateRenderObject(BuildContext context, _RenderSlidePair pair) {
    pair
      ..position = position
      ..distance = distance;
  }
}

class _SlideParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderSlidePair extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SlideParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SlideParentData> {
  _RenderSlidePair(this._position, this._distance);

  double _position;
  set position(double value) {
    if (value == _position) return;
    _position = value;
    markNeedsLayout();
  }

  double _distance;
  set distance(double value) {
    if (value == _distance) return;
    _distance = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SlideParentData) {
      child.parentData = _SlideParentData();
    }
  }

  @override
  void performLayout() {
    final first = firstChild!;
    final second = childAfter(first)!;
    final width = constraints.maxWidth;
    final each = BoxConstraints.tightFor(width: width);
    first.layout(each, parentUsesSize: true);
    second.layout(each, parentUsesSize: true);
    (first.parentData! as _SlideParentData).offset = Offset(
      -_position * _distance,
      0,
    );
    (second.parentData! as _SlideParentData).offset = Offset(
      (1 - _position) * _distance,
      0,
    );
    final height =
        first.size.height +
        (second.size.height - first.size.height) * _position;
    size = constraints.constrain(Size(width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // Sideways they go off the screen; below, the taller is cut at the
    // height so far, rather than drawn over the amount.
    context.pushClipRect(
      needsCompositing,
      offset,
      Rect.fromLTRB(-_distance, 0, size.width + _distance, size.height),
      defaultPaint,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
