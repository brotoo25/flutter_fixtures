import 'package:dio/dio.dart';
import 'package:example/hive_ce_example.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_fixtures/flutter_fixtures.dart';
import 'package:flutter_fixtures_hive_ce/flutter_fixtures_hive_ce.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';
import 'package:flutter_fixtures_sqflite/flutter_fixtures_sqflite.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Bundle strings cache futures in the requesting test's async zone.
  tearDown(rootBundle.clear);

  testWidgets('picker cancellation, memory and switching to a real box', (
    tester,
  ) async {
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const HiveCeExample());
    await tap('Read favorite');
    await tap('Forest - Kauri track');
    await tap('Remember');
    await tap('Select');
    expect(find.text('Kauri track'), findsOneWidget);
    await tap('Read favorite');
    expect(find.text('Favorite walk'), findsNothing);
    expect(find.text('Kauri track'), findsOneWidget);

    await tap('Forget selection');
    await tap('Read favorite');
    expect(find.text('Favorite walk'), findsOneWidget);
    await tap('Cancel');
    expect(find.text('Selection cancelled'), findsOneWidget);
    await tap('Add Coastal trail');
    expect(find.text('Coastal trail saved under key 8'), findsOneWidget);
    await tap('List walks');
    expect(find.textContaining('7 · Harbour path'), findsOneWidget);
    expect(Hive.isBoxOpen('walks'), isFalse);

    await tap('Hive CE');
    await tap('List walks');
    expect(find.text('No saved walks'), findsOneWidget);
    await tap('Add Coastal trail');
    await tap('List walks');
    expect(find.text('0 · Coastal trail'), findsOneWidget);
    await tap('Fixtures');
    await tap('List walks');
    expect(find.textContaining('7 · Harbour path'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(Hive.isBoxOpen('walks'), isFalse);
  });

  testWidgets('replay a saved pick and add without touching the real box', (
    tester,
  ) async {
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const HiveCeExample());
    await tap(find.byTooltip('Start recording'));
    await tap(find.text('Read favorite'));
    await tap(find.text('Select'));
    await tap(find.text('Add Coastal trail'));
    expect(find.text('Recording · 2'), findsOneWidget);
    await tap(find.byTooltip('Stop recording'));
    await tester.enterText(find.byType(TextField), 'Walks');
    await tap(find.text('Save'));
    await tap(find.text('Hive CE'));
    await tap(find.byTooltip('Recorded sessions'));
    await tap(find.text('Walks'));
    await tap(find.text('Read favorite'));
    expect(find.text('Waterfront loop'), findsOneWidget);
    await tap(find.text('Add Coastal trail'));
    expect(find.text('Coastal trail saved under key 8'), findsOneWidget);
    await tap(find.byTooltip('Stop replay'));
    await tap(find.text('List walks'));
    expect(find.text('No saved walks'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('one offline session serves Dio, SQLite and Hive CE assets', () async {
    final recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
    addTearDown(recorder.dispose);
    const strict = ReplayMissBehavior.reject;
    final dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'));
    addTearDown(dio.close);
    dio.interceptors.addAll([
      RecorderInterceptor(recorder: recorder, onReplayMiss: strict),
      FixturesInterceptor(
        pipeline: FixturePipeline(
          source: HttpFileFixtureSource(),
          selector: DataSelectorType.defaultValue,
        ),
      ),
    ]);
    final db = RecorderDatabaseAdapter(
      recorder: recorder,
      onReplayMiss: strict,
      inner: FixtureDatabaseAdapter(
        pipeline: FixturePipeline(
          source: SqfliteFileFixtureSource(),
          selector: DataSelectorType.defaultValue,
        ),
      ),
    );
    final box = RecorderHiveBoxAdapter(
      recorder: recorder,
      onReplayMiss: strict,
      inner: FixtureHiveBoxAdapter<String>(
        name: 'walks',
        pipeline: FixturePipeline(
          source: HiveFileFixtureSource(),
          selector: DataSelectorType.defaultValue,
        ),
      ),
    );
    recorder.startRecording();
    expect((await dio.get('/health')).data['status'], 'healthy');
    final rows = await db.query('users');
    expect(rows, isNotEmpty);
    expect(await box.get('favorite'), 'Waterfront loop');
    final session = (await recorder.stopRecording())!;
    expect(session.interactions.map((i) => i.request.source), [
      'http',
      'sqlite',
      'hive_ce',
    ]);

    await box.close();
    await recorder.startReplay(session.id);
    expect(await box.get('favorite'), 'Waterfront loop');
    expect(await db.query('users'), rows);
    expect(ResponseOrigin.of(await dio.get('/health')), isA<ReplayOrigin>());
    expect(recorder.replayServeOrder, [3, 2, 1]);
  });
}
