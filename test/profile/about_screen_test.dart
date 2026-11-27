import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/profile/about_screen.dart';
import 'package:tunga/profile/web_links.dart';
import 'package:tunga/theme/tunga_theme.dart';

class _Links implements WebLinks {
  _Links({this.opens = true});

  final bool opens;
  final opened = <String>[];

  @override
  Future<bool> open(String url) async {
    opened.add(url);
    return opens;
  }
}

void main() {
  Future<void> pump(WidgetTester tester, WebLinks links) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: AboutScreen(version: '1.0.0', links: links),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Privacy policy'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Privacy policy opens the published page', (tester) async {
    final links = _Links();
    await pump(tester, links);

    await tester.tap(find.text('Privacy policy'));
    await tester.pumpAndSettle();

    expect(links.opened, ['https://tunga.corecrest.tech/privacy-policy/']);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('when it can\'t open, it says where the policy is', (
    tester,
  ) async {
    await pump(tester, _Links(opens: false));

    await tester.tap(find.text('Privacy policy'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('tunga.corecrest.tech/privacy-policy'),
      findsOne,
    );
  });
}
