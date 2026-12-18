import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:http/http.dart' as http;

import 'http_body.dart';

/// A replay missed and [ReplayMissBehavior.reject] prevented forwarding.
class HttpReplayMiss extends http.ClientException {
  /// Creates a rejection with the recorder's message and the requested URI.
  HttpReplayMiss(super.message, super.uri);
}

/// Decorates a real or fixture-backed [http.Client] with record and replay.
///
/// ```dart
/// final client = RecorderHttpClient(
///   inner: http.Client(),
///   recorder: recorder,
///   onReplayMiss: ReplayMissBehavior.reject,
/// );
/// ```
///
/// The inner client owns forwarded requests, including streamed uploads.
/// Replay hits and strict misses consume the request locally. A strict miss
/// throws [HttpReplayMiss]. Errors from the wrapped client propagate.
///
/// During recording, [send] streams chunks as they arrive and saves a copy
/// only on successful completion, including for HTTP error statuses. Read
/// the whole stream before stopping the recorder. Failed and cancelled
/// streams leave no interaction. Convenience methods such as [get] already
/// read the stream for you.
class RecorderHttpClient extends http.BaseClient {
  /// Wraps [inner]. Set [closeInner] to false if another owner closes it.
  RecorderHttpClient({
    required this.inner,
    required this.recorder,
    this.onReplayMiss = ReplayMissBehavior.forward,
    this.closeInner = true,
  });

  /// The real or fixture client to which the recorder forwards requests.
  final http.Client inner;

  /// Shared with other adapters to capture a single session.
  final TrafficRecorder recorder;

  /// What to do during replay when no recorded response remains.
  final ReplayMissBehavior onReplayMiss;

  /// Whether closing this client also closes [inner].
  final bool closeInner;

  bool _closed = false;

  /// Describes a request using the same source and canonical target as Dio.
  /// Streamed and multipart uploads omit the informational payload.
  static RecordedRequest describe(http.BaseRequest request) {
    final query = HttpFixtureRequest.fromUri(request.method, request.url);
    return RecordedRequest(
      source: RecordedSources.http,
      operation: query.method,
      target: query.canonicalTarget,
      payload: requestPayload(request),
    );
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) throw http.ClientException('Client is closed.', request.url);
    // Reject reuse before decide() advances a replay cursor.
    if (request.finalized) throw StateError('Request already finalized.');

    final decision = recorder.decide(
      () => describe(request),
      onMiss: onReplayMiss,
    );
    switch (decision) {
      case Replayed(:final interaction, :final release):
        try {
          await request.finalize().drain<void>();
        } catch (_) {
          release?.call();
          rethrow;
        }
        return _replay(request, interaction);
      case RejectRequest(:final message):
        await request.finalize().drain<void>();
        throw HttpReplayMiss(message, request.url);
      case ForwardToSource(:final shouldCapture):
        final response = await inner.send(request);
        if (!shouldCapture()) return response;
        return _capture(request, response, shouldCapture);
    }
  }

  http.StreamedResponse _capture(
    http.BaseRequest request,
    http.StreamedResponse response,
    bool Function() shouldCapture,
  ) {
    // Transform the caller's single subscription to preserve chunking,
    // backpressure, cancellation and errors from the original stream.
    BytesBuilder? buffer = BytesBuilder();
    final stream = response.stream.transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (chunk, sink) {
          if (!shouldCapture()) buffer = null;
          buffer?.add(chunk);
          sink.add(chunk);
        },
        handleError: (error, stack, sink) {
          buffer = null;
          sink.addError(error, stack);
        },
        handleDone: (sink) {
          final complete = buffer;
          if (complete != null && shouldCapture()) {
            recorder.record(
                () => _interaction(request, response, complete.takeBytes()));
          }
          sink.close();
        },
      ),
    );
    if (response case http.BaseResponseWithUrl(:final url)) {
      return _CapturedResponseWithUrl(stream, response, url);
    }
    return _CapturedResponse(stream, response);
  }

  RecordedInteraction _interaction(
    http.BaseRequest request,
    http.StreamedResponse response,
    Uint8List bytes,
  ) {
    final headers = {
      for (final entry in response.headers.entries)
        entry.key.toLowerCase(): entry.value,
    };
    final fields = headers.map((key, value) => MapEntry(key, [value]));
    if (headers.containsKey('set-cookie')) {
      // Only split cookies. Other headers (dates, for instance) can contain
      // literal commas. package:http's cookie parser handles Expires dates.
      final normalized = http.Response.bytes(const [], 200,
          headers: {'set-cookie': headers['set-cookie']!});
      fields['set-cookie'] = normalized.headersSplitValues['set-cookie']!;
    }
    return RecordedInteraction(
      request: describe(request),
      response: {
        'statusCode': response.statusCode,
        'headers': fields,
        if (request.method.toUpperCase() == 'HEAD' &&
            response.contentLength != null)
          'contentLength': response.contentLength,
        if (response case http.BaseResponseWithUrl(:final url))
          'url': url == request.url ? null : url.toString(),
        ...captureBody(bytes, headers),
        if (response.reasonPhrase != null)
          'reasonPhrase': response.reasonPhrase,
        if (response.isRedirect) 'isRedirect': true,
        if (!response.persistentConnection) 'persistentConnection': false,
      },
      recordedAt: DateTime.now(),
    );
  }

  http.StreamedResponse _replay(
    http.BaseRequest request,
    RecordedInteraction interaction,
  ) {
    final captured = interaction.response;
    if (captured is! Map ||
        captured['statusCode'] is! int ||
        captured['statusCode'] < 100 ||
        captured['statusCode'] > 599) {
      throw const FormatException(
          'Expected a recorded HTTP response with a statusCode from 100 to 599.');
    }
    final status = captured['statusCode'] as int;
    final head = request.method.toUpperCase() == 'HEAD';
    final headers = <String, String>{};
    for (final entry in (captured['headers'] as Map? ?? const {}).entries) {
      final key = (entry.key as String).toLowerCase();
      final value = entry.value;
      headers[key] = value is List ? value.join(', ') : value as String;
    }
    headers[HttpFixtureHeaders.replayed] =
        interaction.recordedAt.toIso8601String();
    final bytes = head || status == 204 || status == 304
        ? const <int>[]
        : replayBody(captured, headers);
    // Editing or re-encoding a body can invalidate the recorded byte count.
    // On HEAD and 304 the length describes the resource without a payload.
    final length = int.tryParse(headers['content-length'] ?? '');
    if (!head && status != 304 && length != bytes.length) {
      headers.remove('content-length');
    }
    final response = http.StreamedResponse(
      http.ByteStream.fromBytes(bytes),
      status,
      request: request,
      headers: headers,
      contentLength:
          head ? length ?? captured['contentLength'] as int? : bytes.length,
      reasonPhrase: captured['reasonPhrase'] as String?,
      isRedirect: captured['isRedirect'] as bool? ?? false,
      persistentConnection: captured['persistentConnection'] as bool? ?? true,
    );
    if (!captured.containsKey('url')) return response;
    final url = captured['url'] as String?;
    return _CapturedResponseWithUrl(
        response.stream, response, url == null ? request.url : Uri.parse(url));
  }

  /// Stops accepting requests and closes [inner] once if [closeInner].
  /// The recorder is owned by the caller.
  @override
  void close() {
    if (_closed) return;
    _closed = true;
    if (closeInner) inner.close();
  }
}

// Preserve the optional final URL exposed by clients that follow redirects.
class _CapturedResponse extends http.StreamedResponse {
  _CapturedResponse(Stream<List<int>> stream, http.StreamedResponse response)
      : super(
          stream,
          response.statusCode,
          request: response.request,
          headers: response.headers,
          contentLength: response.contentLength,
          reasonPhrase: response.reasonPhrase,
          isRedirect: response.isRedirect,
          persistentConnection: response.persistentConnection,
        );
}

class _CapturedResponseWithUrl extends _CapturedResponse
    implements http.BaseResponseWithUrl {
  _CapturedResponseWithUrl(super.stream, super.response, this.url);

  @override
  final Uri url;
}
