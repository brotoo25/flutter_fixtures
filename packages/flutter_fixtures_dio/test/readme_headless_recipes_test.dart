// The "Headless use" recipes from the READMEs, adapted to run with
// in-memory fixtures and no files or network.
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:flutter_fixtures_dio/flutter_fixtures_dio.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fixture files held in memory, so the test needs no asset bundle.
class _MapAssetLoader implements FixtureAssetLoader {
  _MapAssetLoader(this.files);

  final Map<String, String> files;

  @override
  Future<String> load(String path) async =>
      files[path] ?? (throw StateError('No fixture at $path'));
}

final _fixtures = _MapAssetLoader({
  'assets/fixtures/GET_users.json': jsonEncode({
    'description': 'Users List',
    'values': [
      {
        'identifier': 'Success',
        'description': '200',
        'default': true,
        'data': {
          'users': [
            {'id': 1, 'name': 'Alice'},
          ],
        },
      },
      {
        'identifier': 'Empty',
        'description': '200',
        'data': {'users': []},
      },
      {
        'identifier': 'Error',
        'description': '500',
        'data': {'error': 'Internal Server Error'},
      },
    ],
  }),
});

void main() {
  Dio dioWith(List<Interceptor> interceptors) =>
      Dio(BaseOptions(baseUrl: 'https://api.example.com'))
        ..interceptors.addAll(interceptors);

  test('default responses, no dialog', () async {
    final dio = dioWith([
      FixturesInterceptor(
        pipeline: FixturePipeline(
          source: HttpFileFixtureSource(assetLoader: _fixtures),
          selector: DataSelectorType.defaultValue,
        ),
      ),
    ]);

    final response = await dio.get('/users');

    expect(response.data['users'], hasLength(1));
  });

  test('a recorded session replays with no UI and no network', () async {
    final recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
    final dio = dioWith([
      RecorderInterceptor(
        recorder: recorder,
        onReplayMiss: ReplayMissBehavior.reject,
      ),
      FixturesInterceptor(
        pipeline: FixturePipeline(
          source: HttpFileFixtureSource(assetLoader: _fixtures),
          selector: DataSelectorType.defaultValue,
        ),
      ),
    ]);

    recorder.startRecording();
    await dio.get('/users');
    final session = await recorder.stopRecording(name: 'Users');

    // A session is plain JSON: commit it next to the test and load it back.
    final saved = jsonEncode(session!.toJson());

    recorder.startReplayOf(RecordingSession.fromJson(jsonDecode(saved)));
    final replayed = await dio.get('/users');

    expect(replayed.data['users'], hasLength(1));
    expect(ResponseOrigin.of(replayed), isA<ReplayOrigin>());
    // The session held one response; a second request is a miss, rejected.
    await expectLater(dio.get('/users'), throwsA(isA<DioException>()));
  });
}
