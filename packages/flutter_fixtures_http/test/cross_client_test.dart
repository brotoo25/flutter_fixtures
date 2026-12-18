import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:flutter_fixtures_dio/flutter_fixtures_dio.dart';
import 'package:flutter_fixtures_http/flutter_fixtures_http.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';
import 'package:flutter_fixtures_sqflite/flutter_fixtures_sqflite.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'helpers.dart';

void main() {
  late FixtureRecorder recorder;
  late Dio dio;
  final url = Uri.parse('https://alt.test/profile?tag=a&tag=b&q=x%26y');
  const path = '/profile?q=x%26y&tag=b&tag=a';

  setUp(() {
    recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
    addTearDown(recorder.dispose);
    dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..interceptors.add(RecorderInterceptor(
        recorder: recorder,
        onReplayMiss: ReplayMissBehavior.reject,
      ));
    addTearDown(dio.close);
  });

  Future<void> replaySaved() async {
    final saved = (await recorder.stopRecording())!;
    recorder.startReplayOf(
        RecordingSession.fromJson(jsonDecode(jsonEncode(saved.toJson()))));
  }

  test('Dio, package:http and sqflite can record and replay a single session',
      () async {
    final source = Source(FixtureCollection(description: 'profile', items: [
      FixtureDocument(
          identifier: 'sam',
          description: '200 OK',
          defaultOption: true,
          headers: {'X-Trace': 'from-dio', 'Content-Type': 'application/json'},
          data: 'Sam'),
    ]));
    dio.interceptors.add(FixturesInterceptor(
        pipeline: FixturePipeline(
      source: source,
      selector: DataSelectorType.defaultValue,
    )));
    int hits = 0;
    final client = RecorderHttpClient(
      recorder: recorder,
      inner: MockClient((request) async {
        hits++;
        return http.Response('{"message":"Offline"}', 503, headers: {
          'content-type': 'application/json',
          'retry-after': '30',
        });
      }),
    );
    addTearDown(client.close);
    final assets = Assets({
      'assets/fixtures/database/query_profile.json':
          '{"values":[{"identifier":"sam","description":"Saved","data":[{"id":1}]}]}'
    });
    final db = RecorderDatabaseAdapter(
      inner: FixtureDatabaseAdapter(
          pipeline: FixturePipeline(
        source: SqfliteFileFixtureSource(assetLoader: assets),
        selector: DataSelectorType.pick,
      )),
      recorder: recorder,
    );
    addTearDown(db.close);

    recorder.startRecording();
    expect((await dio.get<String>(path)).data, 'Sam');
    final rows = await db.query('profile');
    expect(rows.single['id'], 1);
    expect((await client.get(url)).statusCode, 503);
    await replaySaved();
    final interactions = recorder.replaySession!.interactions;
    expect(
        interactions.map((e) => e.request.source), ['http', 'sqlite', 'http']);
    expect(RecordedRequest.defaultKey(interactions.first.request),
        RecordedRequest.defaultKey(interactions.last.request));

    // The same HTTP key consumes the same sequence across clients.
    final first = await client.get(url);
    expect(HttpResponseOrigin.of(first), isA<HttpReplayOrigin>());
    expect(first.headers['x-trace'], 'from-dio');
    expect(first.headers[HttpFixtureHeaders.document], 'sam');
    expect(jsonDecode(first.body), 'Sam');

    await expectLater(
        dio.get(path),
        throwsA(isA<DioException>()
            .having((e) => e.type, 'type', DioExceptionType.badResponse)
            .having((e) => e.response?.statusCode, 'status', 503)
            .having((e) => e.response?.data, 'body', {'message': 'Offline'})
            .having(
                (e) => e.response?.headers.value('retry-after'), 'header', '30')
            .having((e) => ResponseOrigin.of(e.response!), 'origin',
                isA<ReplayOrigin>())));
    expect(await db.query('profile'), rows);
    expect(recorder.replayServeOrder, [1, 3, 2]);
    recorder.restartReplay();
    expect((await dio.get<String>(path)).data, 'Sam');
    expect(assets.paths, hasLength(1));
    expect(source.requests, hasLength(1));
    expect(hits, 1);
  });

  test('Dio recordings preserve text, JSON arrays, binary and empty bodies',
      () async {
    final bodies = <Object?>[
      'café 🌍',
      [1, 2, 3],
      Uint8List.fromList([0, 255]),
      null,
      'café',
    ];
    int index = 0;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      final body = bodies[index++];
      handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: body,
            headers: Headers.fromMap({
              'X-Values': ['a', 'b'],
              'Content-Length': ['999'],
              if (body == 'café') 'content-type': ['application/problem+json'],
            }),
          ),
          true);
    }));
    recorder.startRecording();
    for (final _ in bodies) {
      await dio.get(path);
    }
    await replaySaved();

    final client = RecorderHttpClient(
        recorder: recorder,
        inner: MockClient((_) async => fail('unexpected live HTTP request')));
    addTearDown(client.close);
    final text = await client.get(url);
    expect(text.body, 'café 🌍');
    expect(text.headers['x-values'], 'a, b');
    expect(text.headers, isNot(contains('content-length')));
    expect(await client.read(url), '[1,2,3]');
    expect(await client.readBytes(url), [0, 255]);
    expect(await client.readBytes(url), isEmpty);
    expect(jsonDecode(await client.read(url)), 'café');
  });

  test('Dio response modes preserve the original JSON formatting', () async {
    const raw = '{ "message": "Kia ora 🌏" }\n';
    final client = RecorderHttpClient(
      recorder: recorder,
      inner: MockClient((_) async => http.Response(raw, 200,
          headers: {'content-type': 'application/json'})),
    );
    addTearDown(client.close);
    recorder.startRecording();
    await client.get(url);
    await replaySaved();

    expect((await dio.get<String>(path)).data, raw);
    recorder.restartReplay();
    final bytes = await dio.get<Uint8List>(path,
        options: Options(responseType: ResponseType.bytes));
    expect(bytes.data, utf8.encode(raw));
    recorder.restartReplay();
    final stream = await dio.get<ResponseBody>(path,
        options: Options(responseType: ResponseType.stream));
    expect(await stream.data!.stream.single, utf8.encode(raw));
  });

  test('package:http recordings provide decoded data to Dio', () async {
    const lines = '{"name":"Zoë"}\n{"name":"Sam"}\n';
    final client = RecorderHttpClient(
      recorder: recorder,
      inner: MockClient((request) async => switch (request.url.path) {
            '/binary' => http.Response.bytes([0, 255], 200,
                headers: {'content-type': 'application/octet-stream'}),
            '/empty' => http.Response.bytes([], 204,
                headers: {'content-type': 'application/octet-stream'}),
            '/json' => http.Response('[1,2,3]', 200,
                headers: {'content-type': 'application/json'}),
            '/feed' => http.Response.bytes(utf8.encode(lines), 200,
                headers: {'content-type': 'application/x-ndjson'}),
            '/xml' => http.Response('<ok/>', 200,
                headers: {'content-type': 'application/xml'}),
            _ => http.Response('plain', 200, headers: {
                'set-cookie': 'a=1; Expires=Thu, 01 Jan 2026 00:00:00 GMT, b=2',
                'date': 'Thu, 01 Jan 2026 00:00:00 GMT',
              }),
          }),
    );
    addTearDown(client.close);
    recorder.startRecording();
    for (final route in [
      '/binary',
      '/empty',
      '/json',
      '/feed',
      '/xml',
      '/text'
    ]) {
      await client.get(url.resolve(route));
    }
    await replaySaved();
    final bytes = await dio.get<List<int>>('/binary',
        options: Options(responseType: ResponseType.bytes));
    expect(bytes.data, [0, 255]);
    expect((await dio.get<Map<String, dynamic>>('/empty')).data, isNull);
    expect((await dio.get('/json')).data, [1, 2, 3]);
    expect((await dio.get('/feed')).data, lines);
    expect((await dio.get('/xml')).data, '<ok/>');
    final text = await dio.get('/text');
    expect(text.data, 'plain');
    expect(text.headers['set-cookie'],
        ['a=1; Expires=Thu, 01 Jan 2026 00:00:00 GMT', 'b=2']);
    expect(text.headers.value('date'), 'Thu, 01 Jan 2026 00:00:00 GMT');
  });
}
