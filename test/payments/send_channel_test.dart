import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/payments/send_channel.dart';

void main() {
  SendChannel? of(String number, String? from) =>
      SendChannel.of(DestinationKind.phone, number, from: from);

  test('from MoMo, Momo reaches MTN and eKash the rest', () {
    expect(of('250788123456', 'MTN MoMo'), SendChannel.momo);
    expect(of('250728123456', 'MTN MoMo'), SendChannel.ekash);
    expect(of('250788123456', null), SendChannel.momo);
    expect(SendChannel.momo.labelFor('MTN MoMo'), 'Momo');
  });

  test('from Airtel Money, Airtel reaches Airtel and eKash the rest', () {
    expect(of('250728123456', 'Airtel Money'), SendChannel.momo);
    expect(of('250788123456', 'Airtel Money'), SendChannel.ekash);
    expect(SendChannel.momo.labelFor('Airtel Money'), 'Airtel');
    expect(SendChannel.ekash.labelFor('Airtel Money'), 'eKash');
    expect(
      SendChannel.momo.mismatchFor('Airtel Money'),
      'Airtel only sends to Airtel numbers. Choose eKash.',
    );
    expect(
      SendChannel.ekash.mismatchFor('Airtel Money'),
      'eKash doesn\'t send to Airtel numbers. Choose Airtel.',
    );
  });

  test('a bank account is always eKash', () {
    expect(
      SendChannel.of(
        DestinationKind.bankAccount,
        '000400012345678',
        from: 'Airtel Money',
      ),
      SendChannel.ekash,
    );
  });
}
