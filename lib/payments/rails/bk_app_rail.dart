import 'package:flutter/services.dart';

import '../../beneficiaries/beneficiary_types.dart';
import '../../ledger/wallet_funding.dart';
import '../payment_rail.dart';
import 'bk_link.dart';
import 'im_bank_messages.dart';
import 'mtn_messages.dart';

/// How opening BK Mobile went. Only [opened] means it opened, and even then
/// nothing has been paid: the person confirms in BK Mobile, or doesn't.
enum BkAppLaunch {
  opened('OPENED'),

  /// BK Mobile isn't on this phone.
  missing('MISSING'),

  /// An app is there under BK Mobile's name, but isn't signed by Bank of
  /// Kigali, so it wasn't opened.
  untrusted('UNTRUSTED'),

  /// Android couldn't open it.
  failed('FAILED');

  const BkAppLaunch(this.wire);

  final String wire;

  static BkAppLaunch fromWire(String? wire) =>
      values.where((value) => value.wire == wire).firstOrNull ?? failed;
}

/// Opens BK Mobile at a transfer.
abstract interface class BkAppLauncher {
  Future<BkAppLaunch> open(BkTransferLink link);
}

/// Opens only Bank of Kigali's own BK Mobile, checked by its signature, never
/// whatever else says it handles BK's links.
class AndroidBkAppLauncher implements BkAppLauncher {
  const AndroidBkAppLauncher();

  static const MethodChannel _channel = MethodChannel(
    'tech.corecrest.tunga/bk_app',
  );

  @override
  Future<BkAppLaunch> open(BkTransferLink link) async {
    try {
      return BkAppLaunch.fromWire(
        await _channel.invokeMethod<String>('open', {'uri': link.uri}),
      );
    } on PlatformException {
      return BkAppLaunch.failed;
    }
  }
}

/// Pays from a Bank of Kigali account by opening BK Mobile with the transfer
/// filled in: the account, and the amount. BK Mobile looks up the name, asks
/// for a reason, and takes the PIN; tunga never sees any of it.
///
/// Opening BK Mobile says nothing about how the payment ended, so like USSD
/// this only ever reports that it started or that it couldn't start. The
/// result comes from the person or Bank of Kigali's text.
///
/// For now it pays other BK accounts only: BK's links name no other bank.
class BkAppRail extends PaymentRail {
  const BkAppRail(this._launcher);

  final BkAppLauncher _launcher;

  static const String _currency = 'RWF';

  @override
  String get id => 'bk-app';

  BkTransferLink? _linkFor(String identifier, int amount) =>
      BkTransferLink.of(identifier, amount: amount);

  @override
  RailEligibility check(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) {
    if (provider != bkPaymentProvider) {
      return RailEligibility.no('tunga can\'t pay through $provider yet.');
    }
    if (currency != _currency) {
      return const RailEligibility.no('BK Mobile transfers must be in RWF.');
    }
    if (request.destinationKind != DestinationKind.bankAccount ||
        (request.destinationProvider != null &&
            request.destinationProvider != bkPaymentProvider)) {
      return const RailEligibility.no(
        'From Bank of Kigali, tunga can only pay other BK accounts.',
      );
    }
    if (!isBkAccountNumber(request.destinationIdentifier)) {
      return const RailEligibility.no(
        'A Bank of Kigali account number has 15 digits.',
      );
    }
    return _linkFor(request.destinationIdentifier, request.amountMinor) == null
        ? const RailEligibility.no('BK Mobile can\'t take this amount.')
        : const RailEligibility.yes();
  }

  @override
  String describeMethod(String provider, PaymentRequest request) => 'BK Mobile';

  @override
  String? describeAction(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) => 'Opens with the account and amount filled in';

  /// Bank of Kigali charges nothing to transfer between BK accounts, as the
  /// person who uses it says. Its text, if it says otherwise, is what's kept.
  @override
  int? feeFor(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) =>
      check(request, provider: provider, currency: currency).canPay ? 0 : null;

  @override
  Future<SendResult> send(
    PaymentIntent intent, {
    required int attemptNumber,
  }) async {
    final link = _linkFor(intent.destinationIdentifier, intent.amountMinor);
    if (link == null) return const SendResult(SendOutcome.failed);
    final launch = await _launcher.open(link);
    return launch == BkAppLaunch.opened
        ? const SendResult(SendOutcome.started)
        : SendResult(SendOutcome.failed, details: launch.wire);
  }

  /// Bank of Kigali's texts about money leaving an account in francs: the
  /// transfer text, which names the account paid, and the alert, which names
  /// only the account it left.
  @override
  RailMessage? readMessage(String message) {
    final movement = readMoneyMovement(message);
    if (movement == null ||
        !movement.isFromBank ||
        !movement.isOutgoing ||
        movement.currency != _currency ||
        movement.isBill ||
        movement.isCashWithdrawal ||
        movement.source == 'card alert' ||
        movement.source == imBankSource ||
        // BK Pay, to a business, never a BK account.
        (movement.source == 'bank transfer' &&
            movement.counterpartyName != null)) {
      return null;
    }
    return RailMessage(
      state: ProviderState.completed,
      amountMinor: movement.amount,
      destinationIdentifier: movement.counterpartyNumber,
      occurredAt: movement.occurredAt,
      // The day-only notification doesn't give the charge.
      feeMinor: movement.isDayOnly ? null : movement.fee,
      providerReference: 'bk-${movement.reference}',
      sourceIdentifier: movement.ownNumber,
      isDayOnly: movement.isDayOnly,
    );
  }

  @override
  bool readsMessageAbout(PaymentIntent intent) =>
      intent.destinationKind == DestinationKind.bankAccount;

  @override
  RailWords get words => const RailWords(
    notStarted: 'BK Mobile not opened yet',
    finish:
        'In BK Mobile, add a reason, check the name and amount, then confirm '
        'with your PIN.',
    again: 'Open BK Mobile again',
    againTitle: 'Open BK Mobile again?',
    againConfirm: 'It didn\'t go, open it again',
    resend: 'Open BK Mobile again',
    couldNotStart: 'tunga couldn\'t open BK Mobile.',
    noMessage:
        'Check that Bank of Kigali texts this phone, or answer yourself.',
    confirm: 'Continue to BK Mobile',
    beforeConfirm:
        'BK Mobile opens with this filled in. Add a reason, check the name '
        'and amount, then confirm there. tunga never sees your PIN.',
  );

  @override
  String? whyNotStarted(String? details) =>
      switch (BkAppLaunch.fromWire(details)) {
        BkAppLaunch.missing =>
          'BK Mobile isn\'t on this phone. Install it from Google Play, then '
              'try again.',
        BkAppLaunch.untrusted =>
          'The BK Mobile on this phone isn\'t Bank of Kigali\'s own app, so '
              'tunga didn\'t open it.',
        _ => null,
      };
}
