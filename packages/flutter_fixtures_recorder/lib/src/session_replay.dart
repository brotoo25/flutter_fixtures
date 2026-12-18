import 'dart:collection';

import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';

import 'recording_session.dart';

/// Plays back a Recording Session, serving responses in recorded order.
///
/// Interactions are grouped by request key (see [RequestKeyBuilder]); each
/// key keeps its own cursor. Repeated requests with the same key receive
/// the responses in the order they were recorded — so a polling endpoint
/// that was captured returning `pending`, `pending`, `done` replays exactly
/// that progression. Each recording is served exactly once: when a key's
/// recordings are exhausted, further requests are misses, making the end
/// of the session's scope explicit instead of silently repeating stale
/// responses. [restart] rewinds every cursor for another pass.
///
/// Progress is observable: [servedCount] is how many interactions have
/// been served since the last (re)start, and [serveOrder] records, per
/// interaction index, the order it was served in — what a timeline UI
/// needs, without re-deriving keys or cursors outside the engine.
///
/// The engine is source-agnostic: keys start with the request's source, so
/// HTTP traffic, database queries, and custom sources coexist in one
/// session without colliding.
///
/// A miss — a key that was never recorded, or one whose recordings are
/// used up — returns `null`; what happens then (forward to the real
/// source, fail) is the adapter's policy, not this class's — see
/// `ReplayMissBehavior`.
class SessionReplay {
  /// The session being replayed.
  final RecordingSession session;

  final RequestKeyBuilder _keyOf;

  // Interaction indices per key, in recorded order.
  final Map<String, List<int>> _indicesByKey = {};
  final Map<String, int> _cursors = {};
  late final List<int?> _serveOrder;
  int _servedCount = 0;
  int _generation = 0;

  SessionReplay(this.session, {RequestKeyBuilder? keyOf})
    : _keyOf = keyOf ?? RecordedRequest.defaultKey {
    final interactions = session.interactions;
    for (var i = 0; i < interactions.length; i++) {
      _indicesByKey
          .putIfAbsent(_keyOf(interactions[i].request), () => [])
          .add(i);
    }
    _serveOrder = List<int?>.filled(interactions.length, null);
  }

  /// How many interactions have been served since the last (re)start.
  int get servedCount => _servedCount;

  /// For each interaction in [session] (by index), the 1-based order in
  /// which it was served since the last (re)start, or `null` if it has not
  /// been served yet. A read-only live view: it reflects later serves.
  late final List<int?> serveOrder = UnmodifiableListView(_serveOrder);

  /// Returns the next recorded response for this request, or `null` if the
  /// session holds no recording for it — including when the key's
  /// recordings have all been served.
  RecordedInteraction? next(RecordedRequest request) =>
      take(request)?.interaction;

  /// Like [next], with a way to release this particular hit if the upload
  /// fails. Concurrent hits keep their responses, even for the same key.
  Replayed? take(RecordedRequest request, {void Function()? onRelease}) {
    final key = _keyOf(request);
    final indices = _indicesByKey[key];
    if (indices == null) return null;
    var cursor = _cursors[key] ?? 0;
    while (cursor < indices.length && _serveOrder[indices[cursor]] != null) {
      cursor++;
    }
    if (cursor >= indices.length) return null;
    _cursors[key] = cursor + 1;
    final index = indices[cursor];
    _serveOrder[index] = ++_servedCount;
    final generation = _generation;
    var released = false;
    return Replayed(
      session.interactions[index],
      release: () {
        if (released || generation != _generation) return;
        released = true;
        final order = _serveOrder[index]!;
        _serveOrder[index] = null;
        _servedCount--;
        // Revisit the earliest released slot and close the gap in the timeline.
        if (cursor < _cursors[key]!) _cursors[key] = cursor;
        for (var i = 0; i < _serveOrder.length; i++) {
          final later = _serveOrder[i];
          if (later != null && later > order) _serveOrder[i] = later - 1;
        }
        onRelease?.call();
      },
    );
  }

  /// Rewinds every per-key cursor to the beginning of the session and
  /// clears the serve order.
  void restart() {
    _generation++;
    _cursors.clear();
    _serveOrder.fillRange(0, _serveOrder.length, null);
    _servedCount = 0;
  }
}
