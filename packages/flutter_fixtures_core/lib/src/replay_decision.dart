import 'recorded_interaction.dart';

/// The recorder's answer to "how should this request be handled?".
///
/// Returned by `FixtureRecorder.decide`, which owns the whole choreography —
/// mode check, replay lookup, and miss policy — so adapters only translate
/// each case into their native transport:
///
/// ```dart
/// switch (recorder.decide(request, onMiss: onReplayMiss)) {
///   case Replayed(:final interaction): // serve the recorded response
///   case RejectRequest(:final message): // fail with message
///   case ForwardToSource(): // let the real source handle it
/// }
/// ```
sealed class ReplayDecision {}

/// Serve this recorded interaction instead of touching the real source.
final class Replayed extends ReplayDecision {
  /// The recorded interaction to render as a native response.
  final RecordedInteraction interaction;

  /// Returns a hit to the session when a transport fails to finish sending
  /// its request. Optional for recorders without recoverable replay cursors.
  final void Function()? release;

  Replayed(this.interaction, {this.release});
}

/// Let the request continue to the real source.
///
/// Returned when the recorder is not replaying, and for replay misses under
/// `ReplayMissBehavior.forward`.
final class ForwardToSource extends ReplayDecision {
  /// For calls that opt into `run(preflight: true)`, set this to true
  /// to prepare the request before dispatch or false to skip capture.
  /// Omitting it preserves capture on return.
  final bool? capture;

  final bool Function()? _shouldCapture;

  ForwardToSource({this.capture, bool Function()? shouldCapture})
      : _shouldCapture = shouldCapture;

  /// Whether a streaming adapter should still collect this response.
  /// Check before buffering and before recording. A false [capture] skips
  /// both. Recorders without stream support decide when `record` is called.
  bool shouldCapture() => capture != false && (_shouldCapture?.call() ?? true);
}

/// Fail the request without touching the real source.
///
/// Returned for replay misses under `ReplayMissBehavior.reject`. The
/// [message] is phrased by the recorder — it knows the session — so every
/// adapter reports the same miss the same way.
final class RejectRequest extends ReplayDecision {
  /// Why the request was rejected.
  final String message;

  RejectRequest(this.message);
}
