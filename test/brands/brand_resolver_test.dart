import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/brands/brand_icon.dart';
import 'package:tunga/brands/brand_resolver.dart';
import 'package:tunga/brands/brands.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/planned_payments_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/widgets/provider_logo.dart';

import '../support/test_database.dart';

void main() {
  group('the registry', () {
    test('ids are unique and stay in the brand: form', () {
      final ids = [for (final brand in brands) brand.id];
      expect(ids.toSet(), hasLength(ids.length));
      for (final id in ids) {
        expect(id, matches(RegExp(r'^brand:[a-z0-9_]+$')));
      }
    });

    test('aliases are already plain, so they can match', () {
      for (final brand in brands) {
        for (final alias in brand.aliases) {
          expect(plainName(alias), alias, reason: brand.name);
        }
      }
    });

    test('every logo says where it came from', () {
      for (final brand in brands) {
        if (brand.logo != null) {
          expect(brand.assetSource, isNotNull, reason: brand.name);
        }
      }
    });

    test('every logo file is in the app, and a shape has a colour', () {
      for (final brand in brands) {
        final logo = brand.logo;
        if (logo == null) continue;
        expect(File(logo.asset).existsSync(), isTrue, reason: logo.asset);
        if (logo.isGlyph) expect(brand.color, isNotNull, reason: brand.name);
      }
    });

    test('providers keep their logos', () {
      expect(logoAssetFor('Bank of Kigali'), 'assets/logos/bank_of_kigali.png');
      expect(logoAssetFor('MTN MoMo'), 'assets/logos/mtn_momo.png');
      expect(logoAssetFor('Equity Bank'), isNull);
      expect(allLogoAssets, hasLength(5));
    });
  });

  group('a plan\'s name', () {
    String? nameOf(String title) => BrandResolver.forTitle(title)?.name;

    test('in any case, with other words around it', () {
      expect(nameOf('Netflix'), 'Netflix');
      expect(nameOf('netflix premium'), 'Netflix');
      expect(nameOf('Netflix (family)'), 'Netflix');
      expect(nameOf('My NETFLIX plan'), 'Netflix');
    });

    test('by another name it goes by', () {
      expect(nameOf('Amazon Prime'), 'Prime Video');
      expect(nameOf('ChatGPT Plus'), 'ChatGPT');
      expect(nameOf('Office 365'), 'Microsoft 365');
      expect(nameOf('Disney+'), 'Disney+');
      expect(nameOf('Cash Power'), 'REG');
    });

    test('the most specific name wins', () {
      expect(nameOf('YouTube Music'), 'YouTube Music');
      expect(nameOf('YouTube'), 'YouTube Premium');
    });

    test('only whole words, and never a bank or wallet', () {
      expect(nameOf('Rent'), isNull);
      expect(nameOf('Primetime gym'), isNull);
      expect(nameOf('Apple'), isNull);
      expect(nameOf('BK loan'), isNull);
      expect(nameOf('MoMo top up'), isNull);
    });
  });

  group('a counterparty', () {
    String? nameOf(String? name) => BrandResolver.forCounterparty(name)?.name;

    test('is the whole name, or the name and more after it', () {
      expect(nameOf('NETFLIX.COM'), 'Netflix');
      expect(nameOf('WASAC Ltd'), 'WASAC');
      expect(nameOf('Spotify'), 'Spotify');
    });

    test('is not a name somewhere inside it', () {
      expect(nameOf('Jean Netflix Shop'), isNull);
      expect(nameOf('Paid via Spotify'), isNull);
    });

    test('is never the bank or wallet the money went through', () {
      expect(nameOf('Bank of Kigali'), isNull);
      expect(nameOf('MTN MoMo'), isNull);
      expect(nameOf('BK'), isNull);
    });

    test('nothing for nothing', () {
      expect(nameOf(null), isNull);
      expect(nameOf('  '), isNull);
    });
  });

  group('searching', () {
    List<String> names(String query, [PlannedType? type]) => [
      for (final brand in BrandResolver.search(query, type: type)) brand.name,
    ];

    test('by the start of a name or of a word in it', () {
      expect(names('net'), contains('Netflix'));
      expect(names('music'), containsAll(['Apple Music', 'YouTube Music']));
      expect(names(''), isEmpty);
      expect(names('zzz'), isEmpty);
    });

    test('brands for the type chosen come first', () {
      expect(names('d', PlannedType.subscription).first, isNot('WASAC'));
      expect(names('w', PlannedType.bill).first, 'WASAC');
    });

    test('never offers banks or wallets', () {
      expect(names('bank'), isEmpty);
      expect(names('mtn'), isEmpty);
    });
  });

  group('BrandIcon', () {
    Future<void> show(WidgetTester tester, Widget icon) => tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: Center(child: icon),
      ),
    );

    testWidgets('a brand without a logo shows its initial on its colour', (
      tester,
    ) async {
      await show(tester, BrandIcon(brand: BrandResolver.byId('brand:canva')));
      expect(find.text('C'), findsOneWidget);
    });

    testWidgets('a brand with a one-colour shape draws it on its colour', (
      tester,
    ) async {
      await show(tester, BrandIcon(brand: BrandResolver.byId('brand:netflix')));
      expect(find.byType(SvgPicture), findsOneWidget);
      expect(find.text('N'), findsNothing);
    });

    testWidgets('a brand with a logo shows it', (tester) async {
      await show(
        tester,
        BrandIcon(brand: BrandResolver.provider('Bank of Kigali')),
      );
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('without a look of its own, the fallback', (tester) async {
      await show(
        tester,
        BrandIcon(
          brand: BrandResolver.byId('brand:wasac'),
          fallback: const Icon(Icons.water_drop, key: ValueKey('fallback')),
        ),
      );
      expect(find.byKey(const ValueKey('fallback')), findsOneWidget);
    });

    testWidgets('with nothing at all, the name\'s first letter', (
      tester,
    ) async {
      await show(tester, const BrandIcon(name: 'rent'));
      expect(find.text('R'), findsOneWidget);
    });
  });

  group('on Planned payments', () {
    late TestDatabase database;
    late Ledger ledger;
    final now = DateTime.utc(2026, 11, 13, 10);

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db, now: () => now);
    });

    tearDown(() => database.dispose());

    testWidgets('a plan shows its chosen brand, else the one its name says', (
      tester,
    ) async {
      // Made-up plans.
      ledger.plans.add(
        title: 'Films',
        amountMinor: 11000,
        firstDueOn: calendarDay(2026, 11, 20),
        repeat: Repeat.monthly,
        type: PlannedType.subscription,
        brandId: 'brand:netflix',
      );
      ledger.plans.add(
        title: 'Spotify family',
        amountMinor: 8000,
        firstDueOn: calendarDay(2026, 11, 21),
        repeat: Repeat.monthly,
      );
      ledger.plans.add(
        title: 'Rent',
        amountMinor: 150000,
        firstDueOn: calendarDay(2026, 11, 22),
        repeat: Repeat.monthly,
      );
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: PlannedPaymentsScreen(ledger: ledger, now: () => now),
        ),
      );
      await tester.pumpAndSettle();

      final shown = [
        for (final icon in tester.widgetList<BrandIcon>(find.byType(BrandIcon)))
          icon.brand?.name,
      ];
      expect(shown, ['Netflix', 'Spotify', null]);
    });
  });
}
