import 'package:flutter/services.dart';

import '../../beneficiaries/beneficiary_types.dart';
import '../payment_rail.dart';
import '../send_channel.dart';
import 'airtel_messages.dart';
import 'mtn_messages.dart';
import 'ussd_profiles.dart';

/// Opens a USSD code on the phone.
abstract class UssdDialer {
  /// Whether the code was opened. False means it certainly didn't open.
  Future<bool> open(String code);
}

/// How dialling through a wallet's own SIM went.
enum SimDial {
  opened('opened'),
  failed('failed'),

  /// No SIM in the phone is on the wallet's network, so nothing was dialled.
  noSim('no_sim'),

  /// Its SIM is there, but Android wouldn't let tunga call through it.
  noChoice('no_choice');

  const SimDial(this.wire);

  final String wire;

  static SimDial fromWire(String? wire) => values.firstWhere(
    (value) => value.wire == wire,
    orElse: () => SimDial.failed,
  );
}

/// A dialer that can choose the SIM, so a wallet's code goes through the SIM
/// on its network whatever SIM the person chose for calls.
abstract class SimDialer {
  /// Opens [code] through the SIM on [network]'s network, such as `MTN MoMo`.
  Future<SimDial> openOn(String code, {required String network});
}

/// Dials the code directly, so the person only sees the provider's PIN prompt.
/// Android asks for the Phone permission the first time, and this reports that
/// the code couldn't open if that's refused. With two SIMs, it dials through
/// the one on the wallet's network.
class AndroidUssdDialer implements UssdDialer, SimDialer {
  const AndroidUssdDialer();

  static const MethodChannel _channel = MethodChannel(
    'tech.corecrest.tunga/ussd',
  );

  @override
  Future<bool> open(String code) async =>
      await _channel.invokeMethod<bool>('open', {'code': code}) ?? false;

  @override
  Future<SimDial> openOn(String code, {required String network}) async =>
      SimDial.fromWire(
        await _channel.invokeMethod<String>('openOn', {
          'code': code,
          'network': network,
        }),
      );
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
      return RailEligibility.no('tunga can\'t pay through $provider yet.');
    }
    if (currency != _currency) {
      return const RailEligibility.no('USSD payments must be in RWF.');
    }
    if (request.destinationKind == DestinationKind.merchantCode &&
        request.destinationProvider != null &&
        request.destinationProvider != provider) {
      return RailEligibility.no('tunga can only pay $provider merchant codes.');
    }
    final code = profile.codeFor(
      kind: request.destinationKind,
      identifier: request.destinationIdentifier,
      amount: request.amountMinor,
    );
    return code == null
        ? const RailEligibility.no('tunga can\'t pay this number through USSD.')
        : const RailEligibility.yes();
  }

  @override
  String describeMethod(String provider, PaymentRequest request) =>
      SendChannel.of(
            request.destinationKind,
            request.destinationIdentifier,
            from: provider,
          ) ==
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

  /// MTN asks for the PIN twice for a tax, showing RRA's amount between.
  @override
  RailWords wordsFor(DestinationKind kind) => kind == DestinationKind.tax
      ? const RailWords(
          finish:
              'Enter your PIN, check the amount matches, then enter your PIN '
              'again to pay.',
        )
      : words;

  @override
  RailMessage? readMessage(String message) =>
      readMtnMessage(message) ??
      readAirtelArrival(message) ??
      readAirtelSent(message);

  /// The messages for money sent to a number, whether through Momo or eKash,
  /// to a bank account or a merchant, and for buying airtime.
  @override
  bool readsMessageAbout(PaymentIntent intent) =>
      intent.destinationKind == DestinationKind.bankAccount ||
      intent.destinationKind == DestinationKind.merchantCode ||
      intent.destinationKind == DestinationKind.airtime ||
      intent.destinationKind == DestinationKind.tax ||
      SendChannel.of(
            intent.destinationKind,
            intent.destinationIdentifier,
            from: intent.provider,
          ) !=
          null;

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
    final dialer = _dialer;
    if (dialer is SimDialer) {
      final dialled = await (dialer as SimDialer).openOn(
        code,
        network: intent.provider,
      );
      return dialled == SimDial.opened
          ? const SendResult(SendOutcome.started)
          : SendResult(SendOutcome.failed, details: dialled.wire);
    }
    return SendResult(
      await _dialer.open(code) ? SendOutcome.started : SendOutcome.failed,
    );
  }

  @override
  String? whyNotStarted(String? details) => switch (SimDial.fromWire(details)) {
    _ when details == null => null,
    SimDial.noSim =>
      'There\'s no SIM for this wallet in the phone, or it\'s switched off, '
          'so tunga didn\'t dial. Put it in or turn it on, then try again.',
    SimDial.noChoice =>
      'tunga couldn\'t choose this wallet\'s SIM. Set it as the SIM for '
          'calls in the phone\'s settings, then try again.',
    _ => null,
  };
}
