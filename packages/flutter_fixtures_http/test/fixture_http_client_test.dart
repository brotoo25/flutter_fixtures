import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:flutter_fixtures_http/flutter_fixtures_http.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'helpers.dart';

class _Picker implements DataSelectorView {
  int picks = 0;
  bool cancel = false;

  @override
  Future<FixtureChoice?> pick(FixtureCollection fixture) async {
    picks++;
    return cancel
        ? null
        : FixtureChoice(document: fixture.items.last, remember: true);
  }
}

FixtureHttpClient clientFor(HttpFixtureSource source) {
  final client = FixtureHttpClient(
    pipeline: FixturePipeline(
        source: source, selector: DataSelectorType.defaultValue),
  );
  addTearDown(client.close);
  return client;
}

void main() {
  final url = Uri.parse('https://example.test/jobs?tag=b&name=a%26z&tag=a');

  test('all BaseClient methods use core normalization and the same pipeline',
      () async {
    final source = single({'status': 'prêt'});
    final http.Client client = clientFor(source);
    final response = await client.get(url);
    expect(response.request?.url, url);
    expect(response.headers['content-type'], contains('application/json'));
    expect(jsonDecode(response.body), {'status': 'prêt'});
    expect(response.contentLength, utf8.encode(response.body).length);
    expect((await client.post(url, body: {'name': 'Sam'})).statusCode, 200);
    await client.put(url, body: 'hello');
    await client.patch(url, body: [1, 2]);
    await client.delete(url);
    expect((await client.head(url)).bodyBytes, isEmpty);
    expect(await client.read(url), response.body);
    expect(await client.readBytes(url), response.bodyBytes);

    expect(source.requests.map((r) => r.method),
        ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'GET', 'GET']);
    final first = source.requests.first;
    expect(first.path, '/jobs');
    expect(first.queryParameters, {
      'tag': ['b', 'a'],
      'name': 'a&z'
    });
  });

  test('custom, file and OpenAPI sources are consulted in order', () async {
    final assets = Assets({
      'assets/fixtures/GET_jobs_a&z_b-a.json': '''
        {"values":[{"identifier":"busy","description":"Queue full",
          "status":429,"headers":{"Retry-After":"10","content-length":"999",
            "X-Fixture-Replayed":"spoofed"},"dataPath":"busy.json"}]}
        ''',
      'assets/fixtures/busy.json': '{"message":"Busy"}',
      'spec.json': '''
        {"openapi":"3.0.0","paths":{
          "/jobs":{"get":{"responses":{"200":{"description":"Ignored"}}}},
          "/jobs/{id}":{"get":{"responses":{"200":{"description":"OK",
            "content":{"application/json":{"example":"ready"}}}}}}
        }}
        ''',
    });
    final custom = Source(null);
    final pipeline = FixturePipeline<HttpFixtureRequest>(
      sources: [
        custom,
        HttpFileFixtureSource(assetLoader: assets),
        OpenApiFixtureSource(specPath: 'spec.json', assetLoader: assets),
      ],
      selector: DataSelectorType.defaultValue,
    );
    final client = FixtureHttpClient(pipeline: pipeline);
    addTearDown(client.close);

    final response = await client.get(url);
    expect(response.statusCode, 429);
    expect(jsonDecode(response.body), {'message': 'Busy'});
    expect(response.headers['retry-after'], '10');
    expect(response.headers, isNot(contains('content-length')));
    final origin = HttpResponseOrigin.of(response) as HttpFixtureOrigin;
    expect(origin.document, 'busy');
    expect(origin.filePath, 'busy.json');
    expect(custom.loads, 0);
    expect(assets.paths, isNot(contains('spec.json')));

    final generated = await client.get(url.resolve('/jobs/3'));
    expect(generated.headers['content-type'], 'application/json');
    expect(jsonDecode(generated.body), 'ready');
    expect(
        (HttpResponseOrigin.of(generated) as HttpFixtureOrigin).document, 'OK');
    expect(custom.requests, hasLength(2));
    expect(assets.paths.last, 'spec.json');
  });

  test('UTF-8 text, JSON arrays, bytes and empty responses stay distinct',
      () async {
    final text = await clientFor(single('Kia ora 🌏')).get(url);
    expect(text.body, 'Kia ora 🌏');
    expect(text.headers['content-type'], contains('text/plain'));
    expect(await clientFor(single([1, 2, 3])).read(url), '[1,2,3]');
    expect(await clientFor(single(false)).read(url), 'false');
    final binary =
        await clientFor(single(Uint8List.fromList([0, 255, 1]))).get(url);
    expect(binary.headers['content-type'], 'application/octet-stream');
    expect(binary.bodyBytes, [0, 255, 1]);
    expect(await clientFor(single(null)).readBytes(url), isEmpty);
    expect((await clientFor(single('ignored', status: 204)).get(url)).body, '');
  });

  test('a file can declare an array as bytes and invalid bytes fail loudly',
      () async {
    final files = Assets({
      for (final entry in {'good': '[0,255]', 'bad': '[-1,300]'}.entries)
        'assets/fixtures/GET_${entry.key}.json': '''
          {"values":[{"identifier":"file","description":"200",
          "headers":{"Content-Type":"application/octet-stream"},
          "data":${entry.value}}]}''',
    });
    final client = clientFor(HttpFileFixtureSource(assetLoader: files));
    expect(await client.readBytes(url.resolve('/good')), [0, 255]);
    await expectLater(
        client.readBytes(url.resolve('/bad')), throwsFormatException);
  });

  test('a non-2xx status is a response and read still rejects errors',
      () async {
    final client = clientFor(single('Gone', status: 410));
    expect((await client.get(url)).statusCode, 410);
    await expectLater(client.read(url), throwsA(isA<http.ClientException>()));
  });

  test('send consumes the upload once and returns a single-use byte stream',
      () async {
    final source = single('ok');
    final client = clientFor(source);
    final request = http.StreamedRequest('custom', url);
    final pending = client.send(request);
    request.sink.add([1, 2]);
    await request.sink.close();
    final response = await pending;
    expect(source.requests.single.method, 'CUSTOM');
    expect(response.request, same(request));
    expect(HttpResponseOrigin.of(response), isA<HttpFixtureOrigin>());
    expect(await response.stream.bytesToString(), 'ok');
    expect(() => response.stream.listen(null), throwsStateError);
    await expectLater(client.send(request), throwsStateError);
    expect(source.loads, 1);
  });

  test('upload errors propagate before any source is consulted', () async {
    final source = single('unreachable');
    final request = http.StreamedRequest('PUT', url);
    final error = StateError('upload interrupted');
    final result =
        expectLater(clientFor(source).send(request), throwsA(same(error)));
    request.sink.addError(error);
    await request.sink.close();
    await result;
    expect(source.requests, isEmpty);
  });

  testWidgets('pick, remember, clear, cancel and delay belong to the pipeline',
      (tester) async {
    final picker = _Picker();
    final source = Source(FixtureCollection(
      description: 'Pick',
      items: [doc('ok', 200), doc('error', 503, 'Offline')],
    ));
    final pipeline = FixturePipeline(
      source: source,
      selector: DataSelectorType.pick,
      view: picker,
      delay: DataSelectorDelay.fast,
    );
    final client = FixtureHttpClient(pipeline: pipeline);
    addTearDown(client.close);
    final first = client.get(url);
    await tester.pump();
    expect(picker.picks, 1);
    expect(source.loads, 0);
    await tester.pump(DataSelectorDelay.fast);
    expect((await first).statusCode, 503);
    final second = client.get(url);
    await tester.pump();
    await tester.pump(DataSelectorDelay.fast);
    expect((await second).body, 'Offline');
    expect(picker.picks, 1);
    pipeline.clearRememberedSelections();
    picker.cancel = true;
    await expectLater(client.get(url), throwsA(isA<FixtureCancelled>()));
    expect(picker.picks, 2);
    expect(source.loads, 2);
  });

  test('typed misses, invalid status and malformed assets never fall through',
      () async {
    await expectLater(
        clientFor(Source(null)).get(url), throwsA(isA<FixtureNotFound>()));
    final empty = Source(FixtureCollection(description: 'Empty', items: []));
    await expectLater(clientFor(empty).get(url), throwsA(isA<FixtureEmpty>()));
    for (final status in [null, 99, 600]) {
      final bad = Source(FixtureCollection.fromJson({
        'values': [
          {'identifier': 'bad', 'description': 'Invalid', 'status': status}
        ]
      }));
      await expectLater(clientFor(bad).get(url), throwsFormatException);
    }
    final fallback = single('unexpected');
    final client = FixtureHttpClient(
      pipeline: FixturePipeline<HttpFixtureRequest>(
        sources: [
          HttpFileFixtureSource(
              assetLoader: Assets({'assets/fixtures/GET_jobs.json': '{'})),
          fallback,
        ],
        selector: DataSelectorType.random,
      ),
    );
    addTearDown(client.close);
    await expectLater(client.get(url), throwsFormatException);
    expect(fallback.requests, isEmpty);
  });

  test('close is idempotent and prevents further fixture lookups', () async {
    final source = single(1);
    final client = clientFor(source)
      ..close()
      ..close();
    await expectLater(client.get(url), throwsA(isA<http.ClientException>()));
    expect(source.requests, isEmpty);
  });
}
