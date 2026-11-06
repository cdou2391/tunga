import 'package:flutter/services.dart';

import '../../beneficiaries/beneficiary_types.dart';
import '../payment_rail.dart';
import '../send_channel.dart';
import 'mtn_messages.dart';
import 'ussd_profiles.dart';

/// Opens a USSD code on the phone.
abstract class UssdDialer {
  /// Whether the code was opened. False means it certainly didn't open.
  Future<bool> open(String code);
}

/// Dials the code directly, so the person only sees the provider's PIN prompt.
/// Android asks for the Phone permission the first time, and this reports that
/// the code couldn't open if that's refused.
class AndroidUssdDialer implements UssdDialer {
  const AndroidUssdDialer();

  static const MethodChannel _channel = MethodChannel(
    'tech.corecrest.ranga/ussd',
  );

  @override
  Future<bool> open(String code) async =>
      await _channel.invokeMethod<bool>('open', {'code': code}) ?? false;
}

/// Pays through a provider's USSD menu.
///
/// Opening the code says nothing about how the payment ended, so this can only
/// ever report that it started or that it couldn't start. The result comes from
/// the person or a provider's message.
class UssdRail extends PaymentRail {
  const UssdRail(this._dialer, {this.profiles = ussdProfiles});

  final UssdDialer _dialer;
  final List<UssdProfile> profiles;

  /// USSD codes take whole francs.
  static const String _currency = 'RWF';

  @override
  String get id => 'ussd';

  UssdProfile? _profileFor(String provider) {
    for (final profile in profiles) {
      if (profile.provider == provider) return profile;
    }
    return null;
  }

  @override
  RailEligibility check(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) {
    final profile = _profileFor(provider);
    if (profile == null) {
      return RailEligibility.no('ranga can\'t pay through $provider yet.');
    }
    if (currency != _currency) {
      return const RailEligibility.no('USSD payments must be in RWF.');
    }
    if (request.destinationKind == DestinationKind.merchantCode &&
        request.destinationProvider != null &&
        request.destinationProvider != provider) {
      return RailEligibility.no('ranga can only pay $provider merchant codes.');
    }
    final code = profile.codeFor(
      kind: request.destinationKind,
      identifier: request.destinationIdentifier,
      amount: request.amountMinor,
    );
    return code == null
        ? const RailEligibility.no('ranga can\'t pay this number through USSD.')
        : const RailEligibility.yes();
  }

  @override
  String describeMethod(String provider, PaymentRequest request) =>
      SendChannel.of(request.destinationKind, request.destinationIdentifier) ==
          SendChannel.ekash
      ? 'eKash via USSD'
      : '$provider via USSD';

  @override
  String? describeAction(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) => _profileFor(provider)?.codeFor(
    kind: request.destinationKind,
    identifier: request.destinationIdentifier,
    amount: request.amountMinor,
  );

  @override
  int? feeFor(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) => _profileFor(provider)?.feeFor(
    kind: request.destinationKind,
    identifier: request.destinationIdentifier,
    amount: request.amountMinor,
  );

  @override
  RailMessage? readMessage(String message) => readMtnMessage(message);

  /// So far, the messages for money sent to a MoMo number, a bank account, or a
  /// merchant, and for buying airtime.
  @override
  bool readsMessageAbout(PaymentIntent intent) =>
      intent.destinationKind == DestinationKind.bankAccount ||
      intent.destinationKind == DestinationKind.merchantCode ||
      intent.destinationKind == DestinationKind.airtime ||
      SendChannel.of(intent.destinationKind, intent.destinationIdentifier) ==
          SendChannel.momo;

  @override
  Future<SendResult> send(
    PaymentIntent intent, {
    required int attemptNumber,
  }) async {
    final code = _profileFor(intent.provider)?.codeFor(
      kind: intent.destinationKind,
      identifier: intent.destinationIdentifier,
      amount: intent.amountMinor,
    );
    if (code == null) return const SendResult(SendOutcome.failed);
    return SendResult(
      await _dialer.open(code) ? SendOutcome.started : SendOutcome.failed,
    );
  }
}
