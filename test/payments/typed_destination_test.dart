import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/payments/send_channel.dart';

void main() {
  test('one box: phone numbers, merchant codes and bank accounts', () {
    expect(typedDestinationKind(''), isNull);
    expect(typedDestinationKind('0788123456'), DestinationKind.phone);
    expect(typedDestinationKind('+250 728 123 456'), DestinationKind.phone);
    expect(typedDestinationKind('788123456'), DestinationKind.phone);
    // Mistyped numbers stay numbers, never a bank account.
    expect(typedDestinationKind('0788'), DestinationKind.phone);
    expect(typedDestinationKind('078812345678'), DestinationKind.phone);
    expect(typedDestinationKind('250788'), DestinationKind.phone);
    expect(typedDestinationKind('000123'), DestinationKind.merchantCode);
    expect(typedDestinationKind('12345678'), DestinationKind.merchantCode);
    expect(typedDestinationKind('123456789'), DestinationKind.bankAccount);
    expect(typedDestinationKind('4001234567890'), DestinationKind.bankAccount);
    expect(typedDestinationKind('12ab'), isNull);
  });
}
