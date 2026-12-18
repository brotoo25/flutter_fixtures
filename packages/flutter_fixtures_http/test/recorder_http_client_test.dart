import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:flutter_fixtures_http/flutter_fixtures_http.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'helpers.dart';

class _Redirected extends http.StreamedResponse
    implements http.BaseResponseWithUrl {
  _Redirected(http.BaseRequest request)
      : url = request.url.resolve('/redirected'),
        super(http.ByteStream.fromBytes([42]), 200, request: request);

  @override
  final Uri url;
}

class _Inner extends http.BaseClient {
  int closes = 0;
  int hits = 0;
  late http.StreamedResponse lastResponse;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    hits++;
    await request.finalize().drain<void>();
    return lastResponse = _Redirected(request);
  }

  @override
  void close() => closes++;
}

void main() {
  final url = Uri.parse('https://live.test/jobs?tag=b&name=a%26z&tag=a');
  final otherHost =
      Uri.parse('https://offline.test/jobs?tag=a&tag=b&name=a%26z');
  late FixtureRecorder recorder;

  setUp(() {
    recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
    addTearDown(recorder.dispose);
  });

  RecorderHttpClient wrap(http.Client inner, {bool strict = false}) {
    final client = RecorderHttpClient(
      recorder: recorder,
      inner: inner,
      onReplayMiss:
          strict ? ReplayMissBehavior.reject : ReplayMissBehavior.forward,
    );
    addTearDown(client.close);
    return client;
  }

  test('idle forwards original request and response without reading the body',
      () async {
    final inner = _Inner();
    final client = wrap(inner);
    final request = http.Request('GET', url);
    final response = await client.send(request);
    expect(response, same(inner.lastResponse));
    expect(response.request, same(request));
    expect(HttpResponseOrigin.of(response), isA<HttpLiveOrigin>());
    recorder.startRecording();
    expect(await response.stream.toBytes(), [42]);
    expect(recorder.recordedCount, 0);
  });

  test('recording and replay preserve the final redirect URL', () async {
    final client = wrap(_Inner());
    recorder.startRecording();
    final response = await client.send(http.Request('GET', url));
    expect(
        (response as http.BaseResponseWithUrl).url, url.resolve('/redirected'));
    await response.stream.drain<void>();
    recorder.startReplayOf((await recorder.stopRecording())!);
    final replay = await client.send(http.Request('GET', url));
    expect(
        (replay as http.BaseResponseWithUrl).url, url.resolve('/redirected'));
    expect(await replay.stream.toBytes(), [42]);
  });

  test('HEAD replays resource length without sending a response body',
      () async {
    final client = wrap(MockClient.streaming((request, body) async {
      await body.drain<void>();
      return http.StreamedResponse(http.ByteStream.fromBytes([]), 200,
          contentLength: 42, headers: {'content-length': '42'});
    }));
    recorder.startRecording();
    await client.head(url);
    recorder.startReplayOf((await recorder.stopRecording())!);
    final head = await client.send(http.Request('HEAD', url));
    expect(head.headers['content-length'], '42');
    expect(head.contentLength, 42);
    expect(await head.stream.toBytes(), isEmpty);
  });

  test('close owns the inner client by default and can leave a shared one open',
      () async {
    final inner = _Inner();
    final borrowed = RecorderHttpClient(
      recorder: recorder,
      inner: inner,
      closeInner: false,
    )..close();
    expect(inner.closes, 0);
    await expectLater(borrowed.get(url), throwsA(isA<http.ClientException>()));
    final client = wrap(inner);
    await client.get(url);
    client.close();
    client.close();
    expect(inner.closes, 1);
    await expectLater(client.get(url), throwsA(isA<http.ClientException>()));
    expect(inner.hits, 1);
    recorder.startRecording();
    expect(recorder.isRecording, isTrue);
  });

  test('file store preserves HTTP bodies, headers, metadata and key order',
      () async {
    final dir = await Directory.systemTemp.createTemp('fixtures-http-');
    addTearDown(() => dir.delete(recursive: true));
    final writer = FixtureRecorder(store: FileRecordingSessionStore(dir.path));
    addTearDown(writer.dispose);
    final responses = [
      http.Response('{ "name": "Zoë" }\n', 422,
          headers: {
            'content-type': 'application/json',
            'X-Trace': 'abc',
            'Content-Length': '999'
          },
          reasonPhrase: 'Invalid',
          persistentConnection: false),
      http.Response('café', 200,
          headers: {'content-type': 'text/plain; charset=iso-8859-1'}),
      http.Response('["café"]', 200,
          headers: {'content-type': 'application/problem+json'}),
      http.Response.bytes([0, 255, 254, 1], 206,
          headers: {
            'content-type': 'application/octet-stream',
            'content-length': '4'
          }),
      http.Response('', 204),
      http.Response('[1,2,3]', 200,
          headers: {'content-type': 'application/json'}),
      http.Response('null', 200, headers: {'content-type': 'application/json'}),
      http.Response('"hello"', 200,
          headers: {'content-type': 'application/json'}),
      http.Response(r'{"escaped":"\u2603"}', 200,
          headers: {'content-type': 'application/json; charset=us-ascii'}),
      http.Response('1e999', 200,
          headers: {'content-type': 'application/json'}),
      http.Response.bytes([0xff], 200,
          headers: {'content-type': 'application/json'}),
      http.Response.bytes([0xef, 0xbb, 0xbf, 0x61], 200),
      http.Response('redirect', 302,
          isRedirect: true, headers: {'location': '/next'}),
    ];
    int hits = 0;
    final client = RecorderHttpClient(
      recorder: writer,
      inner: MockClient((request) async {
        expect(request.headers['x-request'], 'abc');
        expect(jsonDecode(request.body), {'job': 1});
        return responses[hits++];
      }),
    );
    addTearDown(client.close);

    writer.startRecording(name: 'Jobs');
    for (final expected in responses) {
      final live = await client.post(url,
          headers: {'x-request': 'abc', 'content-type': 'application/json'},
          body: '{"job":1}');
      expect(live.bodyBytes, expected.bodyBytes);
    }
    final saved = (await writer.stopRecording())!;
    final reader = FixtureRecorder(store: FileRecordingSessionStore(dir.path));
    addTearDown(reader.dispose);
    final session = await reader.startReplay(saved.id);
    final first = session.interactions.first;
    expect(first.request.source, RecordedSources.http);
    expect(first.request.operation, 'POST');
    expect(first.request.target, '/jobs?name=a%26z&tag=a&tag=b');
    expect(first.request.payload, {'job': 1});
    expect((first.response as Map)['body'], {'name': 'Zoë'});
    expect((first.response as Map)['headers']['x-trace'], ['abc']);
    final inner = _Inner();
    final offline = RecorderHttpClient(
        recorder: reader,
        inner: inner,
        onReplayMiss: ReplayMissBehavior.reject);
    addTearDown(offline.close);
    for (final expected in responses) {
      final replay = await offline.post(otherHost, body: 'different');
      expect(replay.statusCode, expected.statusCode);
      expect(replay.reasonPhrase, expected.reasonPhrase);
      expect(replay.isRedirect, expected.isRedirect);
      expect(replay.persistentConnection, expected.persistentConnection);
      expect(replay.bodyBytes, expected.bodyBytes);
      expect(replay.headers['content-type'], expected.headers['content-type']);
      expect(replay.headers['content-length'],
          expected.statusCode == 206 ? '4' : null);
      expect(replay.request?.url, otherHost);
      if (expected.statusCode == 422) {
        expect(replay.headers['x-trace'], 'abc');
        final origin = HttpResponseOrigin.of(replay) as HttpReplayOrigin;
        expect(origin.recordedAt, first.recordedAt);
      }
    }
    expect(reader.replayedCount, responses.length);
    await expectLater(
        offline.post(otherHost),
        throwsA(isA<HttpReplayMiss>()
            .having((e) => e.uri, 'uri', otherHost)
            .having((e) => e.message, 'message', contains('Jobs'))));
    expect(inner.hits, 0);
    expect(hits, responses.length);

    (first.response as Map)['body'] = {'name': 'Edited'};
    reader.restartReplay();
    expect(
        jsonDecode((await offline.post(otherHost)).body), {'name': 'Edited'});
  });

  test('fixture capture and replay beat the source until a forward miss',
      () async {
    final source = single({'from': 'fixture'}, status: 404);
    final client = wrap(FixtureHttpClient(
        pipeline: FixturePipeline(
      source: source,
      selector: DataSelectorType.pick,
    )));
    recorder.startRecording();
    final original = await client.get(url);
    expect(HttpResponseOrigin.of(original), isA<HttpFixtureOrigin>());
    final session = (await recorder.stopRecording())!;
    recorder.startReplayOf(session);

    final replay = await client.get(otherHost);
    expect(replay.body, original.body);
    expect(replay.statusCode, 404);
    expect(replay.headers[HttpFixtureHeaders.document], 'ok');
    expect(HttpResponseOrigin.of(replay), isA<HttpReplayOrigin>());
    expect(source.requests, hasLength(1));
    final fallback = await client.get(url);
    expect(HttpResponseOrigin.of(fallback), isA<HttpFixtureOrigin>());
    expect(source.requests, hasLength(2));
    recorder.restartReplay();
    await expectLater(client.read(url), throwsA(isA<http.ClientException>()));
    expect(source.requests, hasLength(2));
  });

  test('forward, replay and reject each finalize a streamed upload once',
      () async {
    var hits = 0;
    final client = wrap(MockClient.streaming((request, stream) async {
      hits++;
      expect(request, isA<http.StreamedRequest>());
      expect(await stream.toBytes(), [1, 2, 3]);
      return http.StreamedResponse(http.ByteStream.fromBytes([42]), 201);
    }), strict: true);

    Future<http.StreamedResponse> upload() async {
      final request = http.StreamedRequest('post', url);
      request.sink.add([1]);
      request.sink.add([2, 3]);
      unawaited(request.sink.close());
      try {
        return await client.send(request);
      } finally {
        expect(request.finalized, isTrue);
        await request.sink.done;
      }
    }

    recorder.startRecording();
    expect(await (await upload()).stream.toBytes(), [42]);
    final session = (await recorder.stopRecording())!;
    expect(session.interactions.single.request.payload, isNull);
    recorder.startReplayOf(session);
    final used = http.Request('POST', url)..finalize();
    await expectLater(client.send(used), throwsStateError);
    final broken = http.StreamedRequest('POST', url);
    final failure = StateError('upload failed');
    final result = expectLater(client.send(broken), throwsA(same(failure)));
    broken.sink.addError(failure);
    await broken.sink.close();
    await result;
    expect(recorder.replayedCount, 0);
    final replay = await upload();
    expect(await replay.stream.toBytes(), [42]);
    expect(() => replay.stream.listen(null), throwsStateError);
    await expectLater(upload(), throwsA(isA<HttpReplayMiss>()));
    expect(hits, 1);
  });

  test('multipart uploads reach the inner client and stay JSON-safe', () async {
    final client = wrap(MockClient((request) async {
      expect(request.body, contains('test-data'));
      return http.Response('ok', 200);
    }));
    recorder.startRecording();
    final upload = http.MultipartRequest('POST', url)
      ..files.add(http.MultipartFile.fromString('data', 'test-data'));
    await (await client.send(upload)).stream.drain<void>();
    final session = (await recorder.stopRecording())!;
    expect(session.interactions.single.request.payload, isNull);
    expect(jsonEncode(session.toJson()), contains('ok'));
  });

  group('streaming responses', () {
    late StreamController<List<int>> controller;
    late RecorderHttpClient client;

    setUp(() {
      controller = StreamController<List<int>>();
      client = wrap(MockClient.streaming((request, body) async {
        await body.drain<void>();
        return http.StreamedResponse(controller.stream, 206,
            request: request,
            headers: {'x-test': 'yes'},
            contentLength: 3,
            reasonPhrase: 'Partial',
            persistentConnection: false);
      }));
      recorder.startRecording();
    });

    test('streams chunks before completion and snapshots bytes before delivery',
        () async {
      final request = http.Request('GET', url);
      final response = await client.send(request);
      expect(response.contentLength, 3);
      expect(response.headers['x-test'], 'yes');
      expect(response.request, same(request));
      expect(response.reasonPhrase, 'Partial');
      expect(response.persistentConnection, isFalse);
      expect(controller.hasListener, isFalse);

      final chunks = <List<int>>[];
      final firstChunk = Completer<void>();
      final subscription = response.stream.listen((chunk) {
        chunks.add(chunk);
        if (chunks.length == 1) firstChunk.complete();
      });
      controller.add([1, 2]);
      await firstChunk.future;
      expect(chunks.single, [1, 2]);
      chunks.single[0] = 99;
      subscription.pause();
      expect(controller.isPaused, isTrue);
      expect(recorder.recordedCount, 0);
      controller.add([3]);
      subscription.resume();
      await controller.close();
      expect(chunks.last, [3]);
      final session = (await recorder.stopRecording())!;
      recorder.startReplayOf(session);
      expect(await client.readBytes(url), [1, 2, 3]);
    });

    test('a stream error followed by done cannot record partial data',
        () async {
      final response = await client.send(http.Request('GET', url));
      final error = StateError('download failed');
      final check = expectLater(
          response.stream,
          emitsInOrder([
            [1],
            emitsError(same(error)),
            emitsDone,
          ]));
      controller.add([1]);
      controller.addError(error);
      await controller.close();
      await check;
      expect(await recorder.stopRecording(), isNull);
    });

    test('downstream cancellation cancels the original and skips recording',
        () async {
      final response = await client.send(http.Request('GET', url));
      controller.add([1]);
      expect(await response.stream.first, [1]);
      expect(controller.hasListener, isFalse);
      await controller.close();
      expect(await recorder.stopRecording(), isNull);
    });

    test('a late stream cannot write into the next recording', () async {
      final response = await client.send(http.Request('GET', url));
      final bytes = response.stream.toBytes();
      controller.add([1, 2]);
      expect(await recorder.stopRecording(), isNull);
      recorder.startRecording();
      controller.add([3]);
      await controller.close();
      expect(await bytes, [1, 2, 3]);
      expect(await recorder.stopRecording(), isNull);
    });
  });

  test('transport errors and fixture misses leave no recording', () async {
    final error = http.ClientException('connection reset', url);
    final client = wrap(MockClient((request) async => throw error));
    final fixture = wrap(FixtureHttpClient(
      pipeline: FixturePipeline(
          source: Source(null), selector: DataSelectorType.pick),
    ));
    recorder.startRecording();
    await expectLater(client.get(url), throwsA(same(error)));
    await expectLater(fixture.get(url), throwsA(isA<FixtureNotFound>()));
    expect(await recorder.stopRecording(), isNull);
  });
}
