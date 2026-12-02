import 'package:dio/dio.dart';
import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';

/// Dio interceptor that serves fixture responses through a
/// [FixturePipeline].
///
/// Every request is normalized into an [HttpFixtureRequest] and served by
/// the pipeline — sources, selection strategy, picker, memory and delay all
/// live there. This interceptor only renders the outcome in Dio's terms: a
/// [FixtureServed] becomes a [Response] with the document's
/// `statusCode`, and a [FixtureMiss] rejects with a [DioException] whose
/// `error` is the miss itself, so callers can branch on [FixtureNotFound],
/// [FixtureEmpty], or [FixtureCancelled]. Anything else that goes wrong —
/// a source that throws, a document without a status — rejects with the
/// original error object in `DioException.error`.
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
/// Build the pipeline once, next to the Dio instance: remembered choices
/// live in it. Served responses are stamped with [documentHeader] (and
/// [filePathHeader] when the payload is an external file); read them
/// through `ResponseOrigin.of`.
class FixturesInterceptor extends Interceptor {
  /// Set on every fixture-served response, with the served document's
  /// identifier as value. Read it through `ResponseOrigin.of`.
  static const String documentHeader = 'x-fixture-document';

  /// Set on fixture-served responses whose document has an external
  /// payload file, with that file's path as value.
  static const String filePathHeader = 'x-fixture-file-path';

  /// The pipeline every request is served through.
  final FixturePipeline<HttpFixtureRequest> pipeline;

  FixturesInterceptor({required this.pipeline});

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      // options.uri carries the merged query and resolves relative paths
      // against the base URL; fromUri owns the normalization from there.
      final request = HttpFixtureRequest.fromUri(options.method, options.uri);

      switch (await pipeline.serve(request)) {
        case FixtureMiss miss:
          return handler.reject(
            DioException(
              requestOptions: options,
              error: miss,
              message: miss.message,
            ),
          );
        case FixtureServed(:final document, :final payload):
          final statusCode = document.statusCode;
          if (statusCode == null) {
            final error = FormatException(
              'Fixture document "${document.identifier}" has no HTTP status: '
              'set "status", or start its description with a 3-digit code '
              '(description: "${document.description}").',
            );
            return handler.reject(
              DioException(
                requestOptions: options,
                error: error,
                message: error.message,
              ),
            );
          }

          final response = Response(
            requestOptions: options,
            data: payload,
            statusCode: statusCode,
            headers: Headers(),
          );

          // Stamp the origin, so consumers read it once instead of
          // re-deriving it (see ResponseOrigin).
          response.headers.set(documentHeader, document.identifier);
          final filePath = document.dataPath;
          if (filePath != null) {
            response.headers.set(filePathHeader, filePath);
          }

          // Resolve through the response-interceptor stage, so interceptors
          // registered earlier (logging, RecorderInterceptor) observe the
          // fixture-served response like any other.
          return handler.resolve(response, true);
      }
    } catch (e, stackTrace) {
      // Keep the original error and its stack trace, so callers can branch
      // on the error's type and see where it came from.
      return handler.reject(
        DioException(
          requestOptions: options,
          error: e,
          stackTrace: stackTrace,
          message: 'Error processing fixture: $e',
        ),
      );
    }
  }
}
