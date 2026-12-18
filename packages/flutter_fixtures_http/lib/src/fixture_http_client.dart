import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:http/http.dart' as http;

import 'http_body.dart';

/// An [http.Client] that serves every request from [pipeline].
///
/// Build one client and pipeline for the lifetime of remembered selections.
/// Pass it anywhere an [http.Client] is expected. No request can reach the
/// network, even when every source misses.
///
/// ```dart
/// final client = FixtureHttpClient(
///   pipeline: FixturePipeline(
///     source: HttpFileFixtureSource(),
///     selector: DataSelectorType.defaultValue,
///   ),
/// );
/// ```
///
/// A [FixtureMiss] is thrown directly, including [FixtureCancelled] on
/// picker dismissal. An invalid status throws [FormatException]. HTTP error
/// statuses are ordinary responses. As with any [http.BaseClient], [read]
/// and [readBytes] throw [http.ClientException] for statuses of 400 or higher.
class FixtureHttpClient extends http.BaseClient {
  /// Creates a client backed exclusively by [pipeline].
  FixtureHttpClient({required this.pipeline});

  /// Sources, picker, selection memory and delays for this client.
  final FixturePipeline<HttpFixtureRequest> pipeline;

  bool _closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) throw http.ClientException('Client is closed.', request.url);

    // Consume the upload once, including streamed and multipart requests.
    // The pipeline only needs the method and URI.
    await request.finalize().drain<void>();
    final query = HttpFixtureRequest.fromUri(request.method, request.url);
    switch (await pipeline.serve(query)) {
      case FixtureMiss miss:
        throw miss;
      case FixtureServed(:final document, :final payload):
        final status = document.statusCode;
        if (status == null || status < 100 || status > 599) {
          throw FormatException(
            'Fixture document "${document.identifier}" needs an HTTP status '
            'from 100 to 599. Set "status" or start its description with the code.',
          );
        }
        final headers = HttpFixtureHeaders.forDocument(document);
        final bytes = query.method == 'HEAD' || status == 204 || status == 304
            ? const <int>[]
            : encodeHttpBody(payload, headers);
        return http.StreamedResponse(
          http.ByteStream.fromBytes(bytes),
          status,
          request: request,
          contentLength: bytes.length,
          headers: headers,
        );
    }
  }

  /// Stops accepting requests. The pipeline remains available to other clients.
  @override
  void close() => _closed = true;
}
