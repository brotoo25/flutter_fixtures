// The dialog must keep working in apps that have not moved to
// package:material_ui yet, so this test hosts it in the Material library
// bundled with the Flutter SDK. Delete it once Flutter removes that library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:flutter_fixtures_ui/flutter_fixtures_ui.dart';

void main() {
  testWidgets('picks a fixture inside a package:flutter/material.dart app', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      legacy.MaterialApp(
        navigatorKey: navigatorKey,
        home: const legacy.Scaffold(body: SizedBox.shrink()),
      ),
    );
    final view = FixturesDialogView(
      contextProvider: () => navigatorKey.currentContext!,
    );

    final choice = view.pick(
      FixtureCollection(
        description: 'Test Collection',
        items: [
          FixtureDocument(
            identifier: 'Success',
            description: '200',
            defaultOption: true,
            data: {'result': 'success'},
          ),
          FixtureDocument(
            identifier: 'Error',
            description: '400',
            defaultOption: false,
            data: {'error': 'Bad request'},
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Test Collection'), findsOneWidget);

    await tester.tap(find.text('Error - 400'));
    await tester.tap(find.text('Remember'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();

    final result = await choice;
    expect(result?.document.identifier, 'Error');
    expect(result?.remember, isTrue);
    expect(find.text('Test Collection'), findsNothing);
  });
  testWidgets('keeps a right-to-left app right-to-left', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      legacy.MaterialApp(
        navigatorKey: navigatorKey,
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: const legacy.Scaffold(body: SizedBox.shrink()),
      ),
    );
    final view = FixturesDialogView(
      contextProvider: () => navigatorKey.currentContext!,
    );

    view.pick(
      FixtureCollection(
        description: 'Test Collection',
        items: [
          FixtureDocument(
            identifier: 'Success',
            description: '200',
            defaultOption: true,
            data: {'result': 'success'},
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(
      Directionality.of(tester.element(find.text('Test Collection'))),
      TextDirection.rtl,
    );
  });
}
