import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';

import 'hive_box_adapter.dart';
import 'hive_request.dart';
import 'hive_result.dart';

/// Records a real or fixture-backed box using the inner box's value codec.
///
/// Replay hits return the captured results without calling the inner box,
/// including for writes. Misses are rejected by default. Opt into
/// [ReplayMissBehavior.forward] only if live reads and writes are safe.
/// Both policies require encodable arguments to look up the request.
/// Encoding errors always stop the call before it reaches the inner box.
class RecorderHiveBoxAdapter<T> extends HiveBoxAdapter<T> {
  /// Decorates [inner] without opening a box or reading its contents.
  RecorderHiveBoxAdapter({
    required this.inner,
    required this.recorder,
    this.onReplayMiss = ReplayMissBehavior.reject,
  }) : super(name: inner.name, codec: inner.codec);

  /// Source namespace for Hive CE calls.
  static const source = RecordedSources.hiveCe;

  /// Receives live calls and explicit lifecycle operations.
  final HiveBoxAdapter<T> inner;

  /// The same recorder can serve several boxes, HTTP and SQLite.
  final TrafficRecorder recorder;

  /// Determines whether unmatched or exhausted requests go to [inner].
  final ReplayMissBehavior onReplayMiss;

  @override
  bool get isOpen => inner.isOpen;

  @override
  Future<void> close() => inner.close();

  @override
  Future<Object?> run(HiveRequest<T> request) {
    final result = HiveResult(request, codec);
    return recorder.run(
      preflight: true,
      describe: () => RecordedRequest(
        source: source,
        operation: request.operation.wireName,
        target: request.recordingTarget(codec: codec),
      ),
      live: () => inner.run(request),
      encode: result.encode,
      decode: result.replay,
      onMiss: onReplayMiss,
    );
  }
}
