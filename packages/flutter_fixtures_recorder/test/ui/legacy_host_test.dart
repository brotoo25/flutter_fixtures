// The recorder UI must keep working in apps that have not moved to
// package:material_ui yet, so these tests host it in the Material library
// bundled with the Flutter SDK. Delete them once Flutter removes that library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy;
import 'package:flutter/widgets.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show TextField;

RecordedInteraction interaction() {
  return RecordedInteraction(
    request: RecordedRequest(
      source: 'http',
      operation: 'GET',
      target: '/users',
    ),
    recordedAt: DateTime(2026, 8, 28),
  );
}

Widget app(FixtureRecorder recorder) {
  return legacy.MaterialApp(
    home: legacy.Scaffold(body: RecorderToolbar(recorder: recorder)),
  );
}

void main() {
  late FixtureRecorder recorder;

  setUp(() {
    recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
  });

  testWidgets('toolbar starts a recording', (tester) async {
    await tester.pumpWidget(app(recorder));

    await tester.tap(find.byTooltip('Start recording'));
    await tester.pump();

    expect(find.text('Recording · 0'), findsOneWidget);
  });

  testWidgets('stopping an empty recording shows a notice that goes away', (
    tester,
  ) async {
    recorder.startRecording();
    await tester.pumpWidget(app(recorder));

    await tester.tap(find.byTooltip('Stop recording'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing recorded.'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(find.text('Nothing recorded.'), findsNothing);
  });

  testWidgets('stopping with traffic prompts for a name and saves', (
    tester,
  ) async {
    recorder.startRecording();
    recorder.record(() => interaction());
    await tester.pumpWidget(app(recorder));

    await tester.tap(find.byTooltip('Stop recording'));
    await tester.pumpAndSettle();
    expect(find.text('Save recording'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'My demo');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect((await recorder.sessions()).single.name, 'My demo');
    expect(find.text('Saved "My demo".'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('sessions sheet lists a session and replays it on tap', (
    tester,
  ) async {
    recorder.startRecording();
    recorder.record(() => interaction());
    await recorder.stopRecording(name: 'Checkout');
    await tester.pumpWidget(app(recorder));

    await tester.tap(find.byTooltip('Recorded sessions'));
    await tester.pumpAndSettle();
    expect(find.text('Checkout'), findsOneWidget);

    await tester.tap(find.text('Checkout'));
    await tester.pumpAndSettle();

    expect(recorder.isReplaying, isTrue);
    expect(find.text('Replaying "Checkout"'), findsOneWidget);
  });
}
