import 'dart:convert';

import 'fixture_asset_loader.dart';
import 'fixture_collection.dart';
import 'fixture_document.dart';
import 'http_fixture_source.dart';
import 'openapi_schema_sampler.dart';

/// Builds fixture collections from an OpenAPI 3.x JSON document.
///
/// [resolve] matches the request's method and path against the spec's `paths`
/// (handling `{param}` templates and `servers` base paths) and returns a
/// [FixtureCollection]: the operation's documentation names the collection,
/// and each response — status code, description, and payload examples (or a
/// schema-generated sample) — becomes a selectable document. Callers should
/// prefer hand-written fixtures; this source is the generated fallback.
///
/// The spec is loaded and indexed once, on the first request. A spec that
/// cannot be loaded or holds malformed JSON fails loudly: the spec was
/// explicitly configured, so a broken spec reports as broken instead of as
/// "no fixture found".
class OpenApiFixtureSource implements HttpFixtureSource {
  /// The asset path of the OpenAPI JSON document.
  final String specPath;

  /// The seam used to read the spec file.
  final FixtureAssetLoader assetLoader;

  // The in-flight or completed load, shared by concurrent requests.
  Future<_OpenApiSpec>? _spec;

  OpenApiFixtureSource({
    required this.specPath,
    this.assetLoader = const BundleAssetLoader(),
  });

  @override
  Future<FixtureCollection?> resolve(HttpFixtureRequest request) async {
    final pending = _spec ??= _loadSpec();
    final _OpenApiSpec spec;
    try {
      spec = await pending;
    } catch (_) {
      // A failed load is not kept, so the next request tries again.
      if (identical(_spec, pending)) _spec = null;
      rethrow;
    }
    return spec.collectionFor(request.method, request.path);
  }

  @override
  Future<Object?> data(FixtureDocument document) async {
    // Spec-derived documents always carry their payload inline.
    return document.data;
  }

  Future<_OpenApiSpec> _loadSpec() async {
    final String content;
    try {
      content = await assetLoader.load(specPath);
    } catch (e) {
      throw StateError('OpenAPI spec "$specPath" could not be loaded: $e');
    }
    final decoded = jsonDecode(content);
    if (decoded is! Map) {
      throw FormatException('OpenAPI spec "$specPath" is not a JSON object.');
    }
    return _OpenApiSpec(decoded.cast<String, dynamic>());
  }
}

/// A loaded OpenAPI document, indexed once for request matching.
///
/// Request normalization (scheme, host, query) is owned by
/// [HttpFixtureRequest.fromUri]; only the OpenAPI-specific parts — path
/// templates and `servers` base paths — are handled here.
class _OpenApiSpec {
  _OpenApiSpec(Map<String, dynamic> document)
      : _sampler = OpenApiSchemaSampler(document),
        _paths = _indexPaths(document['paths']),
        _basePaths = _serverBasePaths(document['servers']);

  final OpenApiSchemaSampler _sampler;

  // Concrete paths before templated ones, each group in spec order — so
  // /users/me wins over /users/{id} wherever they sit in the spec.
  final List<_PathEntry> _paths;

  // The path component of each `servers` URL, without a trailing slash.
  final List<String> _basePaths;

  static final RegExp _exactStatus = RegExp(r'^\d{3}$');
  static final RegExp _statusRange =
      RegExp(r'^([1-5])XX$', caseSensitive: false);

  static List<_PathEntry> _indexPaths(Object? paths) {
    if (paths is! Map) return const [];
    final entries = [
      for (final entry in paths.entries)
        if (entry.value is Map)
          _PathEntry(
            entry.key.toString(),
            (entry.value as Map).cast<String, dynamic>(),
          ),
    ];
    return [
      ...entries.where((entry) => !entry.isTemplated),
      ...entries.where((entry) => entry.isTemplated),
    ];
  }

  static List<String> _serverBasePaths(Object? servers) {
    if (servers is! List) return const [];
    final basePaths = <String>[];
    for (final server in servers) {
      if (server is! Map) continue;
      final url = server['url'];
      if (url is! String) continue;
      var base = Uri.tryParse(url)?.path ?? '';
      if (base.endsWith('/')) {
        base = base.substring(0, base.length - 1);
      }
      if (base.isNotEmpty) basePaths.add(base);
    }
    return basePaths;
  }

  /// The collection for the operation matching [method] and [requestPath],
  /// or `null` when the spec documents none.
  ///
  /// The path is tried as given, then with each `servers` base path
  /// stripped.
  FixtureCollection? collectionFor(String method, String requestPath) {
    final path = requestPath.startsWith('/') ? requestPath : '/$requestPath';
    final candidates = [
      path,
      for (final base in _basePaths)
        if (path.startsWith('$base/')) path.substring(base.length),
    ];
    for (final candidate in candidates) {
      final segments = _splitPath(candidate);
      for (final entry in _paths) {
        if (!entry.matches(segments)) continue;
        final operation = _deref(entry.item)[method.toLowerCase()];
        if (operation is Map) {
          return _buildCollection(
            operation.cast<String, dynamic>(),
            method,
            entry.template,
          );
        }
      }
    }
    return null;
  }

  FixtureCollection _buildCollection(
    Map<String, dynamic> operation,
    String method,
    String template,
  ) {
    final summary = (operation['summary'] as String?)?.trim();
    final description = (summary != null && summary.isNotEmpty)
        ? summary
        : (operation['operationId'] as String?) ??
            '${method.toUpperCase()} $template';

    final drafts = <_DocumentDraft>[];
    final responses = operation['responses'];
    if (responses is Map) {
      for (final entry in responses.entries) {
        final code = _statusCodeFor(entry.key.toString());
        if (code == null || entry.value is! Map) continue;
        final response = _deref((entry.value as Map).cast<String, dynamic>());
        drafts.addAll(_documentsFor(code, response));
      }
    }
    _uniquifyIdentifiers(drafts);
    final defaultIndex = _defaultIndex(drafts);
    return FixtureCollection(
      description: description,
      items: [
        for (var i = 0; i < drafts.length; i++)
          drafts[i].toDocument(defaultOption: i == defaultIndex),
      ],
    );
  }

  /// Numeric keys as-is, `2XX`-style ranges as their first code, and
  /// `default` (conventionally the catch-all error) as 500.
  int? _statusCodeFor(String key) {
    if (_exactStatus.hasMatch(key)) {
      return int.parse(key);
    }
    final range = _statusRange.firstMatch(key);
    if (range != null) {
      return int.parse(range.group(1)!) * 100;
    }
    if (key == 'default') {
      return 500;
    }
    return null;
  }

  /// One document per named example, or a single document from the inline
  /// example, the schema example, or a schema-generated sample.
  List<_DocumentDraft> _documentsFor(int code, Map<String, dynamic> response) {
    final responseDescription = (response['description'] as String?)?.trim();
    final hasDescription =
        responseDescription != null && responseDescription.isNotEmpty;
    final documentDescription =
        hasDescription ? '$code $responseDescription' : '$code';
    final fallbackIdentifier =
        hasDescription ? responseDescription : 'Response $code';

    final content = _jsonContent(response['content']);
    _DocumentDraft draft(String identifier, Object? data) => _DocumentDraft(
          code: code,
          identifier: identifier,
          description: documentDescription,
          // A media range can select an example but isn't a response type.
          contentType: content?.key.contains('*') == true ? null : content?.key,
          data: data,
        );

    final mediaType = content?.value;
    if (mediaType == null) {
      // No body documented (e.g. 204) — still a selectable outcome.
      return [draft(fallbackIdentifier, null)];
    }

    final namedExamples = mediaType['examples'];
    if (namedExamples is Map && namedExamples.isNotEmpty) {
      final drafts = <_DocumentDraft>[];
      for (final entry in namedExamples.entries) {
        if (entry.value is! Map) continue;
        final example = _deref((entry.value as Map).cast<String, dynamic>());
        final summary = (example['summary'] as String?)?.trim();
        drafts.add(draft(
          (summary != null && summary.isNotEmpty)
              ? summary
              : entry.key.toString(),
          example['value'],
        ));
      }
      if (drafts.isNotEmpty) {
        return drafts;
      }
    }

    if (mediaType.containsKey('example')) {
      return [draft(fallbackIdentifier, mediaType['example'])];
    }

    return [draft(fallbackIdentifier, _sampler.sample(mediaType['schema']))];
  }

  /// Picks the JSON media type from a response's `content` map, falling
  /// back to the first entry.
  MapEntry<String, Map<String, dynamic>>? _jsonContent(Object? content) {
    if (content is! Map || content.isEmpty) {
      return null;
    }
    MapEntry? chosen;
    for (final entry in content.entries) {
      final key = entry.key.toString().toLowerCase();
      if (key.startsWith('application/json') || key.contains('+json')) {
        chosen = entry;
        break;
      }
    }
    chosen ??= content.entries.first;
    final value = chosen.value;
    if (value is! Map) {
      return null;
    }
    return MapEntry(
        chosen.key.toString(), _deref(value.cast<String, dynamic>()));
  }

  /// Follows document-local `$ref`s on [node] until a concrete object is
  /// reached.
  Map<String, dynamic> _deref(Map<String, dynamic> node) {
    var current = node;
    final seen = <String>{};
    while (true) {
      final ref = current[r'$ref'];
      if (ref is! String || !seen.add(ref)) {
        return current;
      }
      final resolved = _sampler.resolvePointer(ref);
      if (resolved is! Map) {
        return current;
      }
      current = resolved.cast<String, dynamic>();
    }
  }

  /// Suffixes repeated identifiers (`"Error (2)"`) so every document stays
  /// individually addressable.
  void _uniquifyIdentifiers(List<_DocumentDraft> drafts) {
    final counts = <String, int>{};
    for (final draft in drafts) {
      final identifier = draft.identifier;
      final count = counts[identifier] = (counts[identifier] ?? 0) + 1;
      if (count > 1) {
        draft.identifier = '$identifier ($count)';
      }
    }
  }

  /// The index of the default document: the first 2xx, or the first overall.
  int _defaultIndex(List<_DocumentDraft> drafts) {
    final index = drafts.indexWhere((d) => d.code >= 200 && d.code < 300);
    return index < 0 ? 0 : index;
  }
}

List<String> _splitPath(String path) =>
    path.split('/').where((segment) => segment.isNotEmpty).toList();

/// One entry of the spec's `paths`, with its template split once.
class _PathEntry {
  _PathEntry(this.template, this.item) : _segments = _splitPath(template);

  /// The path as written in the spec, e.g. `/users/{id}`.
  final String template;

  /// The path item object (possibly a `$ref`).
  final Map<String, dynamic> item;

  final List<String> _segments;

  bool get isTemplated => template.contains('{');

  /// Whether a request path with these [segments] matches this template:
  /// same length, and every non-`{param}` segment equal.
  bool matches(List<String> segments) {
    if (_segments.length != segments.length) {
      return false;
    }
    for (var i = 0; i < _segments.length; i++) {
      final segment = _segments[i];
      final isParam = segment.startsWith('{') && segment.endsWith('}');
      if (!isParam && segment != segments[i]) {
        return false;
      }
    }
    return true;
  }
}

/// A document under construction, keeping the response's status [code] bound
/// to its content so default marking cannot drift to another document.
class _DocumentDraft {
  _DocumentDraft({
    required this.code,
    required this.identifier,
    required this.description,
    required this.contentType,
    required this.data,
  });

  final int code;
  String identifier;
  final String description;
  final String? contentType;
  final Object? data;

  FixtureDocument toDocument({required bool defaultOption}) => FixtureDocument(
        identifier: identifier,
        description: description,
        defaultOption: defaultOption,
        statusCode: code,
        headers: {if (contentType != null) 'content-type': contentType!},
        data: data,
      );
}
