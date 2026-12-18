import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:http/http.dart' as http;

/// Where an [http.Response] or [http.StreamedResponse] came from.
///
/// A replay of a recorded fixture is a [HttpReplayOrigin]. Responses
/// without a Flutter Fixtures stamp have a [HttpLiveOrigin].
sealed class HttpResponseOrigin {
  const HttpResponseOrigin();

  /// Reads the origin even for error statuses, without reading the body.
  static HttpResponseOrigin of(http.BaseResponse response) {
    final headers = response.headers;
    final replayed = headers[HttpFixtureHeaders.replayed];
    if (replayed != null) {
      return HttpReplayOrigin(recordedAt: DateTime.tryParse(replayed));
    }
    final document = headers[HttpFixtureHeaders.document];
    if (document != null) {
      return HttpFixtureOrigin(
        document: document,
        filePath: headers[HttpFixtureHeaders.filePath],
      );
    }
    return const HttpLiveOrigin();
  }
}

/// A response served by the fixture pipeline.
final class HttpFixtureOrigin extends HttpResponseOrigin {
  /// The selected document's identifier.
  final String document;

  /// The external payload path, if any.
  final String? filePath;

  /// Creates an origin for a selected fixture.
  const HttpFixtureOrigin({required this.document, this.filePath});
}

/// A response served from a recording session.
final class HttpReplayOrigin extends HttpResponseOrigin {
  /// The original capture time, or null if the stamp is malformed.
  final DateTime? recordedAt;

  /// Creates an origin for a replayed interaction.
  const HttpReplayOrigin({required this.recordedAt});
}

/// An unstamped response, for example from a real backend.
final class HttpLiveOrigin extends HttpResponseOrigin {
  /// Creates an origin for an unstamped response.
  const HttpLiveOrigin();
}
