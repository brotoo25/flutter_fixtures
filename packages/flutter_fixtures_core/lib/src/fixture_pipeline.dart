import 'dart:math' as math;

import 'data_selector_delay.dart';
import 'data_selector_type.dart';
import 'data_selector_view.dart';
import 'fixture_choice.dart';
import 'fixture_collection.dart';
import 'fixture_document.dart';
import 'fixture_source.dart';

/// The result of serving one request through a [FixturePipeline].
///
/// Either a [FixtureServed] (the selected document plus its payload) or a
/// [FixtureMiss] — which is also an [Exception], so adapters that fail on
/// a miss throw the outcome itself and consumers branch on its case
/// instead of parsing a message.
sealed class FixtureOutcome {
  const FixtureOutcome();
}

/// A request the pipeline could not serve. Carries its own message and is
/// throwable, so the case survives into whatever error an adapter raises.
sealed class FixtureMiss extends FixtureOutcome implements Exception {
  const FixtureMiss();

  /// Why the request was not served.
  String get message;

  @override
  String toString() => message;
}

/// No source had a fixture collection for the request.
class FixtureNotFound extends FixtureMiss {
  const FixtureNotFound();

  @override
  String get message => 'No fixture found for request.';
}

/// A collection was found, but it holds no documents to choose from.
class FixtureEmpty extends FixtureMiss {
  const FixtureEmpty();

  @override
  String get message => 'No fixture options found for request.';
}

/// The user dismissed the interactive pick without choosing.
class FixtureCancelled extends FixtureMiss {
  const FixtureCancelled();

  @override
  String get message => 'No fixture selected for request.';
}

/// A document was selected and its payload loaded.
class FixtureServed extends FixtureOutcome {
  const FixtureServed({required this.document, required this.payload});

  /// The selected document.
  final FixtureDocument document;

  /// The document's payload, as materialized by the resolving source.
  final Object? payload;
}

/// A user's choice, with the chosen document's position in the collection
/// as the view was shown it (`-1` if the view answered with a foreign
/// document).
typedef _Pick = ({FixtureChoice choice, int index});

/// The Fixture Pipeline: everything between "here is a request" and "here
/// is the payload to serve", behind one call.
///
/// [serve] runs find → select → load against the pipeline's [sources] and
/// reports a [FixtureOutcome]. Precedence and selection are owned entirely
/// here — sources consulted in order, strategy dispatch
/// ([DataSelectorType]), auto-selecting single-option collections,
/// Selection Memory (choices the user asked to remember), single-flight
/// deduplication of concurrent interactive picks, and the response
/// [delay] — so a transport adapter holds one pipeline and only renders
/// outcomes in its native types.
///
/// Selection Memory lives in the pipeline instance: build one pipeline
/// per lifetime you want choices remembered for (typically once, next to
/// the client it serves), and hand the same instance to the adapter.
/// Building a pipeline per request silently forgets every remembered
/// choice.
///
/// ```dart
/// final pipeline = FixturePipeline(
///   source: HttpFileFixtureSource(),
///   selector: DataSelectorType.pick,
///   view: FixturesDialogView.of(context),
/// );
/// dio.interceptors.add(FixturesInterceptor(pipeline: pipeline));
/// ```
///
/// To layer several sources — fixture files over an OpenAPI spec, say —
/// pass [sources] instead of `source`:
///
/// ```dart
/// FixturePipeline(
///   sources: [
///     HttpFileFixtureSource(),
///     OpenApiFixtureSource(specPath: 'assets/fixtures/openapi.json'),
///   ],
///   selector: DataSelectorType.pick,
/// );
/// ```
class FixturePipeline<TRequest> {
  /// Where fixture collections come from, in precedence order: the first
  /// source that resolves a request wins, and that source alone provides
  /// the selected document's payload.
  final List<FixtureSource<TRequest>> sources;

  /// How a document is chosen from a collection.
  final DataSelectorType selector;

  /// The interactive picker used by [DataSelectorType.pick]; without one,
  /// pick falls back to the first document.
  final DataSelectorView? view;

  /// Applied before every served response, to simulate latency. Defaults
  /// to [DataSelectorDelay.instant]; any [Duration] works.
  final Duration delay;

  // Selection Memory: collection signature → remembered document id.
  final Map<String, String> _remembered = {};

  // In-flight interactive picks, so concurrent requests for the same
  // collection share one dialog.
  final Map<String, Future<_Pick?>> _pendingPicks = {};

  final math.Random _random = math.Random();

  /// Creates a pipeline over one [source], or over several [sources] in
  /// precedence order — exactly one of the two must be given.
  FixturePipeline({
    FixtureSource<TRequest>? source,
    List<FixtureSource<TRequest>>? sources,
    required this.selector,
    this.view,
    this.delay = DataSelectorDelay.instant,
  }) : sources = List.unmodifiable(sources ?? [if (source != null) source]) {
    if ((source == null) == (sources == null)) {
      throw ArgumentError(
        'Provide exactly one of source or sources to FixturePipeline.',
      );
    }
  }

  /// Serves one request: finds its collection, selects a document, loads
  /// the payload.
  ///
  /// Never throws for a miss — [FixtureNotFound], [FixtureEmpty], and
  /// [FixtureCancelled] are returned as outcomes for the adapter to render
  /// (or throw). Exceptions from a source propagate.
  Future<FixtureOutcome> serve(TRequest request) async {
    for (final source in sources) {
      final collection = await source.resolve(request);
      if (collection == null) continue;
      if (collection.items.isEmpty) {
        return const FixtureEmpty();
      }
      final document = await _select(collection);
      if (document == null) {
        return const FixtureCancelled();
      }
      if (delay > Duration.zero) {
        await Future<void>.delayed(delay);
      }
      return FixtureServed(
        document: document,
        payload: await source.data(document),
      );
    }
    return const FixtureNotFound();
  }

  /// Forgets the remembered choice for this collection, so the next pick
  /// is interactive again.
  void clearRememberedSelectionFor(FixtureCollection fixture) {
    _remembered.remove(_signature(fixture));
  }

  /// Forgets every remembered choice.
  void clearRememberedSelections() => _remembered.clear();

  /// The document to serve, or `null` when the user cancelled the pick.
  Future<FixtureDocument?> _select(FixtureCollection fixture) async {
    final items = fixture.items;
    // A single option needs no strategy and no UI.
    if (items.length == 1) return items.first;

    switch (selector) {
      case DataSelectorType.defaultValue:
        return items.firstWhere(
          (option) => option.defaultOption ?? false,
          orElse: () => throw StateError(
            'No document in fixture collection "${fixture.description}" is '
            'marked as default. Mark one with "default": true, or use '
            'another DataSelectorType.',
          ),
        );
      case DataSelectorType.random:
        return items[_random.nextInt(items.length)];
      case DataSelectorType.pick:
        final view = this.view;
        if (view == null) return items.first;
        final key = _signature(fixture);
        final rememberedId = _remembered[key];
        for (final item in items) {
          if (item.identifier == rememberedId) return item;
        }
        // This request's layout, the one its signature describes, kept in
        // case the view reorders a list it is handed.
        final layout = List.of(items);
        // A cancelled pick (null) propagates instead of silently choosing.
        final pick = await _pickOnce(key, fixture, layout, view);
        if (pick == null) return null;
        if (pick.choice.remember) {
          _remembered[key] = pick.choice.document.identifier;
        }
        // The pick may be one shared with a concurrent request and made on
        // that request's collection: serve the document at the same
        // position in this one (equal signatures mean equal layouts).
        final index = pick.index;
        return index >= 0 && index < layout.length
            ? layout[index]
            : pick.choice.document;
    }
  }

  Future<_Pick?> _pickOnce(
    String key,
    FixtureCollection fixture,
    List<FixtureDocument> shown,
    DataSelectorView view,
  ) {
    final pending = _pendingPicks[key];
    if (pending != null) {
      return pending;
    }
    late final Future<_Pick?> request;
    request = view
        .pick(fixture)
        .then<_Pick?>(
          (choice) => choice == null
              ? null
              : (choice: choice, index: shown.indexOf(choice.document)),
        )
        .whenComplete(() {
      if (identical(_pendingPicks[key], request)) {
        _pendingPicks.remove(key);
      }
    });
    _pendingPicks[key] = request;
    return request;
  }

  static String _signature(FixtureCollection fixture) {
    final buffer = StringBuffer(fixture.description);
    for (final item in fixture.items) {
      buffer
        ..write('|')
        ..write(item.identifier)
        ..write('|')
        ..write(item.description)
        ..write('|')
        ..write(item.defaultOption ?? false)
        ..write('|')
        ..write(item.dataPath ?? '');
    }
    return buffer.toString();
  }
}
