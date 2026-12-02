import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// A source with canned answers and counted calls.
class FakeSource implements HttpFixtureSource {
  FixtureCollection? collection;
  final Object? payload;
  int resolveCalls = 0;
  int dataCalls = 0;

  FakeSource({this.collection, this.payload});

  @override
  Future<FixtureCollection?> resolve(HttpFixtureRequest request) async {
    resolveCalls++;
    return collection;
  }

  @override
  Future<Object?> data(FixtureDocument document) async {
    dataCalls++;
    return payload;
  }
}

FixtureCollection collection(String description) {
  return FixtureCollection(
    description: description,
    items: [
      FixtureDocument(
        identifier: 'doc-$description',
        description: '200 OK',
        defaultOption: true,
        data: null,
      ),
    ],
  );
}

const request = HttpFixtureRequest(method: 'GET', path: '/users');

FixturePipeline<HttpFixtureRequest> pipelineOver(
  List<HttpFixtureSource> sources,
) {
  return FixturePipeline(
    sources: sources,
    selector: DataSelectorType.defaultValue,
  );
}

void main() {
  group('FixturePipeline source precedence', () {
    test('the first source that resolves wins', () async {
      final first = FakeSource(collection: collection('first'));
      final second = FakeSource(collection: collection('second'));

      final outcome = await pipelineOver([first, second]).serve(request);

      expect((outcome as FixtureServed).document.identifier, 'doc-first');
      expect(second.resolveCalls, 0);
    });

    test('falls through non-resolving sources in order', () async {
      final empty = FakeSource();
      final winner = FakeSource(collection: collection('winner'));

      final outcome = await pipelineOver([empty, winner]).serve(request);

      expect((outcome as FixtureServed).document.identifier, 'doc-winner');
      expect(empty.resolveCalls, 1);
    });

    test('is not found when no source has a fixture', () async {
      final outcome =
          await pipelineOver([FakeSource(), FakeSource()]).serve(request);
      expect(outcome, isA<FixtureNotFound>());
    });

    test('the resolving source provides the payload, not earlier sources',
        () async {
      final empty = FakeSource(payload: 'wrong');
      final winner = FakeSource(
        collection: collection('winner'),
        payload: 'right',
      );

      final outcome = await pipelineOver([empty, winner]).serve(request);

      expect((outcome as FixtureServed).payload, 'right');
      expect(empty.dataCalls, 0);
    });

    test('an empty collection from an earlier source ends the search',
        () async {
      final empty = FakeSource(
        collection: FixtureCollection(description: 'empty', items: []),
      );
      final later = FakeSource(collection: collection('later'));

      final outcome = await pipelineOver([empty, later]).serve(request);

      expect(outcome, isA<FixtureEmpty>());
      expect(later.resolveCalls, 0);
    });

    test(
        'a document instance shared by two sources is served by whichever '
        'resolved the request', () async {
      final shared = collection('shared');
      final first = FakeSource(collection: shared, payload: 'from first');
      final second = FakeSource(collection: shared, payload: 'from second');
      final pipeline = pipelineOver([first, second]);

      final viaFirst = await pipeline.serve(request);
      first.collection = null;
      final viaSecond = await pipeline.serve(request);

      expect((viaFirst as FixtureServed).payload, 'from first');
      expect((viaSecond as FixtureServed).payload, 'from second');
    });

    test('a single source is the one-element case', () async {
      final only = FakeSource(collection: collection('only'), payload: 'p');
      final pipeline = FixturePipeline(
        source: only,
        selector: DataSelectorType.defaultValue,
      );

      expect(pipeline.sources, [only]);
      expect(((await pipeline.serve(request)) as FixtureServed).payload, 'p');
    });

    test('requires exactly one of source and sources', () {
      expect(
        () => FixturePipeline<HttpFixtureRequest>(
          selector: DataSelectorType.defaultValue,
        ),
        throwsArgumentError,
      );
      expect(
        () => FixturePipeline(
          source: FakeSource(),
          sources: [FakeSource()],
          selector: DataSelectorType.defaultValue,
        ),
        throwsArgumentError,
      );
    });
  });
}
