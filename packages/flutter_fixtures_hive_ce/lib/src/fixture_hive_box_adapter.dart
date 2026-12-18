import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';

import 'hive_box_adapter.dart';
import 'hive_request.dart';
import 'hive_result.dart';

/// A stateless box backed entirely by a [FixturePipeline].
///
/// Every operation, including writes, goes through selection. Missing and
/// empty collections give the result for an empty box (generated keys
/// start at zero per call). [FixtureCancelled] is thrown on cancellation.
/// Writes never affect future reads or real storage.
class FixtureHiveBoxAdapter<T> extends HiveBoxAdapter<T> {
  /// Creates a fixture box. Reuse [pipeline] to retain remembered choices.
  FixtureHiveBoxAdapter({
    required super.name,
    required this.pipeline,
    super.codec,
  });

  /// Owns source precedence, selection, memory and delay.
  final FixturePipeline<HiveRequest<Object?>> pipeline;

  bool _open = true;

  @override
  bool get isOpen => _open;

  @override
  Future<void> close() async {
    _open = false;
  }

  @override
  Future<Object?> run(HiveRequest<T> request) async {
    if (!_open) throw StateError('Fixture box "$name" is closed.');
    final result = HiveResult(request, codec);
    return switch (await pipeline.serve(request)) {
      FixtureServed(:final payload) => result.decode(payload),
      FixtureCancelled cancelled => throw cancelled,
      FixtureMiss() => result.missing(),
    };
  }
}
