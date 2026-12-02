import 'fixture_source.dart';
import 'http_fixture_source.dart';

/// The file-backed HTTP fixture source: core's [FixtureFileSource] with the
/// HTTP file naming convention.
///
/// This class owns exactly one thing — how an HTTP request maps to fixture
/// file names ([candidateNames]); file IO belongs to [FixtureFileSource].
/// Candidates, most specific first:
///
/// 1. `{METHOD}_{path}_{values}.json` — query values appended, sorted by
///    key (`GET_search_2_test.json` for `?q=test&page=2`);
/// 2. `{METHOD}_{path}_*_*.json` — one literal `*` per query value. Kept
///    for existing fixtures; prefer the `{{key}}` form below, because `*`
///    is not a legal file-name character on Windows;
/// 3. `{METHOD}_{path}_{{key}}_{{key}}.json` — mustache placeholders named
///    by the sorted query keys, matching any values;
/// 4. `{METHOD}_{path}.json` — the path alone, query ignored
///    (`GET_users.json`).
///
/// A request without query values has only the last candidate.
class HttpFileFixtureSource extends FixtureFileSource<HttpFixtureRequest> {
  HttpFileFixtureSource({
    super.mockFolder = 'assets/fixtures',
    super.assetLoader,
  }) : super(candidates: candidateNames);

  /// The HTTP fixture-file naming convention, as an ordered candidate list.
  static List<String> candidateNames(HttpFixtureRequest request) {
    // Base file name from method and path (slashes replaced by underscores)
    final base = '${request.method}${request.path.replaceAll('/', '_')}';

    // Query parameters in a deterministic order (by key); empty values
    // take no part in the value and wildcard names.
    final query = request.queryParameters;
    final sortedKeys = query.keys.toList()..sort();
    final values = [
      for (final key in sortedKeys)
        if (_segment(query[key]).isNotEmpty) _segment(query[key]),
    ];

    return [
      if (values.isNotEmpty) ...[
        '${base}_${values.join('_')}.json',
        '${base}_${List.filled(values.length, '*').join('_')}.json',
        '${base}_${sortedKeys.map((k) => '{{$k}}').join('_')}.json',
      ],
      '$base.json',
    ];
  }

  static String _segment(Object? value) {
    final text = value is List
        ? value.map((v) => '${v ?? ''}').join('-')
        : '${value ?? ''}';
    return text.replaceAll('/', '_').replaceAll(' ', '_');
  }
}
