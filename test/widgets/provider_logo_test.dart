import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/widgets/provider_logo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every logo is really in the app', () async {
    expect(allLogoAssets, hasLength(5));
    for (final asset in allLogoAssets) {
      final data = await rootBundle.load(asset);
      expect(data.lengthInBytes, greaterThan(0), reason: asset);
    }
  });

  test('a provider without a logo has none', () {
    expect(logoAssetFor('MTN MoMo'), isNotNull);
    expect(logoAssetFor('Ecobank'), isNull);
    expect(logoAssetFor('A bank someone typed'), isNull);
    expect(logoAssetFor(null), isNull);
  });

  test('a dropdown only gets logos that exist', () {
    expect(providerLogos(['MTN MoMo', 'Ecobank']).keys, ['MTN MoMo']);
  });

  testWidgets('shows at the size asked for', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: ProviderLogo(provider: 'BPR Bank', size: 30)),
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    expect(tester.getSize(find.byType(ProviderLogo)), const Size(30, 30));
  });
}
