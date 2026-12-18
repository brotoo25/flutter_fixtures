import 'package:example/http_example.dart';
import 'package:example/main.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// The progress indicator behind an open picker animates continuously.
Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  // Each widget test has its own fake clock. Avoid reusing the cached
  // asset Future from a previous test's zone.
  setUp(() => rootBundle.evict('assets/fixtures/POST_login.json'));

  testWidgets(
    'record a failed login, replay it, then reject an extra request',
    (tester) async {
      await tester.pumpWidget(const MyApp());

      await tap(tester, find.text('Try package:http'));
      await tap(tester, find.text('POST /login'));
      await tap(tester, find.text('Cancel'));
      expect(find.text('Selection cancelled.'), findsOneWidget);

      await tap(tester, find.byTooltip('Start recording'));
      await tap(tester, find.text('POST /login'));
      await tap(tester, find.text('Failure - 400'));
      await tap(tester, find.text('Select'));
      await tester.pumpAndSettle();
      expect(find.textContaining('400 · Fixture · Failure'), findsOneWidget);
      expect(find.text('Recording · 1'), findsOneWidget);

      await tap(tester, find.byTooltip('Stop recording'));
      await tester.enterText(find.byType(TextField), 'Failed login');
      await tap(tester, find.text('Save'));
      await tap(tester, find.byTooltip('Recorded sessions'));
      await tap(tester, find.text('Failed login'));
      await tap(tester, find.text('POST /login'));
      expect(find.textContaining('400 · Replay'), findsOneWidget);
      expect(
        find.textContaining('Invalid username or password'),
        findsOneWidget,
      );
      await tap(tester, find.text('POST /login'));
      expect(find.textContaining('No login left'), findsOneWidget);
      expect(find.text('Login Request'), findsNothing);
    },
  );

  testWidgets('remembered login choices skip the next picker', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HttpExamplePage()));
    await tap(tester, find.text('POST /login'));
    await tap(tester, find.text('Remember'));
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    expect(find.textContaining('200 · Fixture · Success'), findsOneWidget);

    await tester.tap(find.text('POST /login'));
    await tester.pumpAndSettle();
    expect(find.text('Login Request'), findsNothing);
    expect(find.textContaining('200 · Fixture · Success'), findsOneWidget);
  });
}
