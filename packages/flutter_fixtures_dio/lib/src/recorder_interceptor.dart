import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';

/// The Dio adapter for the record-and-replay seam ([TrafficRecorder]).
///
/// While the recorder is recording, this interceptor captures every response
/// (including non-2xx responses surfaced as errors) into the in-progress
/// session. While it is replaying, requests are answered from the active
/// session without touching the network. When the recorder is idle, traffic
/// passes through untouched — the rest of the app never notices the module
/// exists.
///
/// Add it before other interceptors that produce responses (such as
/// `FixturesInterceptor`), so replayed sessions win. The engine —
/// `FixtureRecorder` from `flutter_fixtures_recorder` — plugs in through
/// the seam:
///
/// ```dart
/// final dio = Dio();
/// dio.interceptors.add(RecorderInterceptor(recorder: recorder));
/// ```
///
/// Recording captures whatever reaches this interceptor's response stage:
/// real network traffic, and responses produced by later interceptors that
/// resolve through the response chain — `FixturesInterceptor` does, so
/// fixture-chosen responses can be recorded into a session and replayed
/// without dialogs. A later interceptor using a plain `handler.resolve`
/// bypasses the response stage and is not captured.
///
/// Replayed responses behave like the live ones did: they flow through the
/// response-interceptor chain, carry the [replayedHeader], and an error
/// status (per the request's `validateStatus`) surfaces as a
/// `DioException.badResponse` exactly as the original did.
///
/// HTTP requests are described to the recorder with source `'http'`, the
/// method as operation, and the path with sorted query as target — the host
/// is intentionally dropped, so a session recorded against one environment
/// replays against another.
class RecorderInterceptor extends Interceptor {
  /// The [RecordedRequest.source] used for HTTP traffic.
  static const String source = RecordedSources.http;

  /// Set on every replayed response, with the interaction's capture time as
  /// value. Read it through `ResponseOrigin.of`.
  static const String replayedHeader = HttpFixtureHeaders.replayed;

  /// The recorder this interceptor feeds and reads.
  final TrafficRecorder recorder;

  /// Policy for replay requests with no recorded response.
  final ReplayMissBehavior onReplayMiss;

  RecorderInterceptor({
    required this.recorder,
    this.onReplayMiss = ReplayMissBehavior.forward,
  });

  /// Describes a Dio request in the recorder's source-agnostic shape.
  ///
  /// Request identity is core's knowledge: `HttpFixtureRequest.fromUri`
  /// normalizes, `canonicalTarget` renders — no HTTP normalization lives
  /// in this package.
  static RecordedRequest describe(RequestOptions options) {
    final request = HttpFixtureRequest.fromUri(options.method, options.uri);
    return RecordedRequest(
      source: source,
      operation: request.method,
      target: request.canonicalTarget,
      payload: _recordablePayload(options.data),
    );
  }

  // The payload is informational — it never participates in matching — so
  // it must never make a session unsaveable: anything that is not plain
  // JSON data (FormData, streams) is recorded as its string form.
  static Object? _recordablePayload(Object? data) {
    if (data == null || data is String || data is num || data is bool) {
      return data;
    }
    try {
      jsonEncode(data);
      return data;
    } on JsonUnsupportedObjectError {
      return data.toString();
    }
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    switch (recorder.decide(() => describe(options), onMiss: onReplayMiss)) {
      case Replayed(:final interaction):
        // Resolve/reject through the following interceptor stages, so the
        // rest of the chain observes a replayed response exactly like a
        // live one (this interceptor's own capture is a no-op while
        // replaying).
        final response = _toResponse(interaction, options);
        if (options.validateStatus(response.statusCode)) {
          handler.resolve(response, true);
        } else {
          handler.reject(
            DioException.badResponse(
              statusCode: response.statusCode!,
              requestOptions: options,
              response: response,
            ),
            true,
          );
        }
      case RejectRequest(:final message):
        handler.reject(
          DioException(requestOptions: options, error: message),
          true,
        );
      case ForwardToSource():
        handler.next(options);
    }
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    _capture(response);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    // Error-status responses (4xx/5xx) arrive here, and they are part of
    // the traffic a session should reproduce. Transport failures without a
    // response are not captured.
    final response = err.response;
    if (response != null) _capture(response);
    handler.next(err);
  }

  // The capture thunk runs only while recording, so idle traffic builds
  // no request description and copies no headers.
  void _capture(Response response) {
    recorder.record(() {
      final data = response.data;
      final fixture = response.headers[HttpFixtureHeaders.document] != null;
      final mode = response.requestOptions.responseType;
      final type = response.headers[Headers.contentTypeHeader]?.firstOrNull;
      final binary = data is Uint8List ||
          (!fixture && mode == ResponseType.bytes && data is List<int>) ||
          type?.split(';').first.trim().toLowerCase() ==
              'application/octet-stream';
      return RecordedInteraction(
        request: describe(response.requestOptions),
        response: {
          'statusCode': response.statusCode ?? 0,
          'headers': response.headers.map,
          'body': data,
          // Dio has already transformed the response. Keep the mode so
          // clients can distinguish it from an original HTTP byte stream.
          'dioResponseType': mode.name,
          if (data is List)
            'bodyEncoding': binary ? 'bytes' : 'json'
          else if (data is String && Transformer.isJsonMimeType(type))
            'bodyEncoding':
                !fixture && mode == ResponseType.plain ? 'text' : 'json',
        },
        recordedAt: DateTime.now(),
      );
    });
  }

  Response _toResponse(RecordedInteraction recorded, RequestOptions options) {
    final captured = (recorded.response as Map?) ?? const {};
    final status = captured['statusCode'] as int? ?? 0;
    final headers = Headers.fromMap({
      for (final entry in ((captured['headers'] as Map?) ?? const {}).entries)
        // Content-length was captured from the original encoding and may
        // not match the re-encoded body, so it is not replayed.
        if ((entry.key as String).toLowerCase() != 'content-length' ||
            options.method.toUpperCase() == 'HEAD' ||
            status == 304)
          entry.key as String: List<String>.from(entry.value as List),
      replayedHeader: [recorded.recordedAt.toIso8601String()],
    });
    return Response(
      requestOptions: options,
      statusCode: status,
      data: _replayData(captured, options.responseType, headers, status),
      headers: headers,
    );
  }

  // Resolving an interceptor skips Dio's transformer. Reuse decoded values
  // directly, especially legacy plain strings whose wire bytes were lost.
  Object? _replayData(
      Map captured, ResponseType mode, Headers headers, int status) {
    final body = captured['body'];
    final kind = captured['bodyEncoding'];
    final contentType = headers[Headers.contentTypeHeader]?.firstOrNull;
    if (body == null && kind == null) return null;
    final dioMode = captured['dioResponseType'];
    // Legacy Dio fixtures stored the decoded value and the document stamp
    // without noting the requested response mode.
    if (headers[HttpFixtureHeaders.document] != null &&
        (dioMode == mode.name || (dioMode == null && kind == null))) {
      if (kind == 'bytes') return recordedHttpBodyBytes(captured);
      // JSON persistence erases the element type of a decoded fixture list.
      if (mode == ResponseType.bytes &&
          body is List &&
          body.every((v) => v is int)) {
        return List<int>.from(body);
      }
      return body;
    }
    if (mode == ResponseType.plain &&
        body is String &&
        (kind == null || kind == 'text')) {
      return body;
    }
    if (mode == ResponseType.json && kind != 'bytes') {
      if (kind == 'text' &&
          body is String &&
          Transformer.isJsonMimeType(contentType)) {
        return body.isEmpty ? null : jsonDecode(body);
      }
      return body;
    }
    DioMediaType? type;
    if (contentType != null) {
      try {
        type = DioMediaType.parse(contentType);
      } on FormatException {
        // Use Dio's default UTF-8 for an unrecognized content type.
      }
    }
    final charset = Encoding.getByName(type?.parameters['charset']) ?? utf8;
    // Before bodyEncoding, Dio stored downloads as bare lists even for
    // image/*, PDF and responses without a content type.
    final bytes = kind == null &&
            (mode == ResponseType.bytes || mode == ResponseType.stream) &&
            body is List &&
            body.every((v) => v is int && v >= 0 && v <= 255)
        ? Uint8List.fromList(body.cast<int>())
        : recordedHttpBodyBytes(captured,
            charset: charset, mimeType: type?.mimeType);
    return switch (mode) {
      ResponseType.stream =>
        ResponseBody.fromBytes(bytes, status, headers: headers.map),
      ResponseType.bytes => bytes,
      // HEAD and 204 responses can still declare a binary media type.
      ResponseType.json when bytes.isEmpty => null,
      ResponseType.json when Transformer.isJsonMimeType(contentType) =>
        jsonDecode(charset.decode(bytes)),
      ResponseType.plain when charset != utf8 => charset.decode(bytes),
      // Dio's default transformer assumes UTF-8 for non-JSON media types.
      ResponseType.plain ||
      ResponseType.json =>
        utf8.decode(bytes, allowMalformed: true),
    };
  }
}
