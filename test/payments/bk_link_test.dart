import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/payments/rails/bk_link.dart';

void main() {
  // Made up, in the format of BK's own codes. Never a real account.
  const account = '000400000000001';
  const open = 'bkmobile://pay/transfer/$account';
  const asking = 'bkmobile://pay/transfer/$account?amount=10000&currency=RWF';

  group('reading', () {
    test('a code that leaves the amount to the payer', () {
      final link = BkTransferLink.parse(open)!;

      expect(link.account, account);
      expect(link.amount, isNull);
    });

    test('a code that asks for an amount', () {
      final link = BkTransferLink.parse(asking)!;

      expect(link.account, account);
      expect(link.amount, 10000);
    });

    test('keeps every leading zero', () {
      expect(
        BkTransferLink.parse('bkmobile://pay/transfer/000000000000007')!
            .account,
        '000000000000007',
      );
    });

    test('takes the amount and currency in either order', () {
      expect(
        BkTransferLink.parse(
          'bkmobile://pay/transfer/$account?currency=RWF&amount=10000',
        ),
        BkTransferLink.parse(asking),
      );
    });

    test('space around a pasted link is fine', () {
      expect(BkTransferLink.parse('  $asking\n'), BkTransferLink.parse(asking));
    });

    test('refuses anything else, rather than guessing', () {
      for (final other in [
        '',
        account,
        'https://pay/transfer/$account',
        'bkmobile://send/transfer/$account',
        'bkmobile://pay/send/$account',
        'bkmobile://pay/transfer/$account/',
        'bkmobile://pay/transfer/$account/1',
        'bkmobile://pay/transfer',
        'bkmobile://pay/transfer/',
        'bkmobile://pay:80/transfer/$account',
        'bkmobile://user@pay/transfer/$account',
        '$open#top',
        '$open?',
        '$open?amount=10000',
        '$open?currency=RWF',
        '$open?amount=&currency=RWF',
        '$open?amount=10000&currency=',
        '$open?amount=10000&currency=USD',
        '$open?amount=10000&currency=rwf',
        '$open?amount=10000&currency=RWF&amount=10000',
        '$open?amount=10000&currency=RWF&currency=RWF',
        '$open?amount=10000&currency=RWF&reference=x',
        '$open?amount=10000&currency=RWF&',
        '$open?amount=0&currency=RWF',
        '$open?amount=-5&currency=RWF',
        '$open?amount=010&currency=RWF',
        '$open?amount=100.50&currency=RWF',
        '$open?amount=1e5&currency=RWF',
        '$open?amount=10,000&currency=RWF',
        '$open?amount=RWF10000&currency=RWF',
        '$open?amount=1000000000&currency=RWF',
        '$open?amount=99999999999999999999&currency=RWF',
        '$open?amount%3D10000&currency=RWF',
        'bkmobile://pay/transfer/%30$account',
        'bkmobile://pay/transfer/00040000 0000001',
        'bkmobile://pay/transfer/$account\n?amount=1&currency=RWF',
        'bkmobile://pay/transfer/00040000000000',
        'bkmobile://pay/transfer/0004000000000011',
        'bkmobile://pay/transfer/00040000000000A',
        'bkmobile://pay/transfer/${'0' * 600}',
      ]) {
        expect(BkTransferLink.parse(other), isNull, reason: other);
      }
    });
  });

  group('building', () {
    test('both of BK\'s forms, exactly', () {
      expect(BkTransferLink.of(account)!.uri, open);
      expect(BkTransferLink.of(account, amount: 10000)!.uri, asking);
    });

    test('a code without an amount, once one is entered, asks for it', () {
      expect(BkTransferLink.parse(open)!.withAmount(10000).uri, asking);
    });

    test('reads back what it builds', () {
      for (final link in [
        BkTransferLink.of(account)!,
        BkTransferLink.of(account, amount: 1)!,
        BkTransferLink.of(account, amount: 999999999)!,
      ]) {
        expect(BkTransferLink.parse(link.uri), link);
      }
    });

    test('refuses an account or amount BK wouldn\'t take', () {
      expect(BkTransferLink.of('12345'), isNull);
      expect(BkTransferLink.of('00040000000000x'), isNull);
      expect(BkTransferLink.of(account, amount: 0), isNull);
      expect(BkTransferLink.of(account, amount: -1), isNull);
      expect(BkTransferLink.of(account, amount: 1000000000), isNull);
    });

    test('never shows the whole account in its description', () {
      expect(BkTransferLink.of(account).toString(), isNot(contains(account)));
    });
  });

  test('the account in fours, as BK Mobile shows it', () {
    expect(formatBkAccount(account), '0004 0000 0000 001');
    expect(formatBkAccount('0004'), '0004');
    expect(formatBkAccount('00040'), '0004 0');
  });
}
