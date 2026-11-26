import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/notifications/service_notice_book.dart';
import 'package:tunga/notifications/service_notices_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';
import 'service_notices_test.dart' show maintenanceNotice;

void main() {
  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('notices stay readable, dark=$dark scale=$scale', (
        tester,
      ) async {
        final database = TestDatabase();
        addTearDown(database.dispose);
        final book = Ledger(database.db).serviceNotices;
        book.record(
          ServiceNoticeMessage(
            sender: 'MoMo',
            body: maintenanceNotice,
            receivedAt: DateTime.utc(2026, 11, 9, 14),
          ),
        );
        book.record(
          ServiceNoticeMessage(
            sender: 'MoMo',
            body: 'MoMo services have been restored.',
            receivedAt: DateTime.utc(2026, 11, 12),
          ),
        );
        TungaColors.use(dark ? darkPalette : lightPalette);
        addTearDown(() => TungaColors.use(lightPalette));
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTungaTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: ServiceNoticesScreen(notices: book),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Mark all read'));
        await tester.pumpAndSettle();
        expect(book.unreadCount, 0);
        final maintenance = find.text(maintenanceNotice);
        await tester.ensureVisible(maintenance);
        await tester.pumpAndSettle();
        await tester.tap(maintenance);
        await tester.pumpAndSettle();
        expect(
          tester.widget<SelectableText>(find.byType(SelectableText)).data,
          maintenanceNotice,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}
