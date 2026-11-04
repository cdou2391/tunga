import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/main.dart';

void main() {
  testWidgets('shows the Ranga wordmark', (tester) async {
    await tester.pumpWidget(const RangaApp());

    expect(find.text('Ranga'), findsOneWidget);
  });
}
