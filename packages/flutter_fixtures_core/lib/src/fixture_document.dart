/// Represents a single fixture document
///
/// A FixtureDocument contains information about a specific fixture,
/// including its identifier, description, and data.
///
/// A document carries its payload either inline ([data]) or as a reference
/// to an external file ([dataPath]) — never both. The constructor enforces
/// this, so a fixture that declares both fails at parse time instead of deep
/// inside an adapter.
class FixtureDocument {
  /// A unique identifier for this fixture document
  final String identifier;

  /// A human-readable description of this fixture document.
  final String description;

  /// The HTTP status code this document is served with, if any.
  ///
  /// Set explicitly (`"status": 200` in a fixture file), or — when absent —
  /// read from a 3-digit code at the start of [description]
  /// (`"200 Success"`). `null` when neither is present.
  final int? statusCode;

  /// Optional HTTP response headers, one string value per name.
  final Map<String, String> headers;

  /// Whether this is the default option in the collection
  final bool? defaultOption;

  /// The inline data for this fixture, if available
  final dynamic data;

  /// The path to the data file for this fixture, if data is stored externally
  final String? dataPath;

  FixtureDocument({
    required this.identifier,
    required this.description,
    required this.defaultOption,
    int? statusCode,
    this.headers = const {},
    this.data,
    String? dataPath,
  })  : statusCode = statusCode ?? _statusCodeIn(description),
        // An empty path means "no external file".
        dataPath = (dataPath != null && dataPath.isEmpty) ? null : dataPath {
    if (data != null && this.dataPath != null) {
      throw ArgumentError(
        'A fixture document may provide either data or dataPath, not both '
        '(document "$identifier").',
      );
    }
  }

  /// Creates a document from its fixture-file JSON representation.
  factory FixtureDocument.fromJson(Map<String, dynamic> json) {
    final headers = json['headers'] ?? const {};
    if (headers is! Map ||
        headers.entries
            .any((entry) => entry.key is! String || entry.value is! String)) {
      throw FormatException(
        'Fixture document "${json['identifier']}" needs a "headers" object '
        'with string names and values.',
      );
    }
    return FixtureDocument(
      identifier: json['identifier'] as String,
      description: json['description'] as String,
      defaultOption: json['default'] as bool? ?? false,
      statusCode: json['status'] as int?,
      headers: Map<String, String>.from(headers),
      data: json['data'],
      dataPath: json['dataPath'] as String?,
    );
  }

  static final RegExp _leadingStatusCode = RegExp(r'^\s*(\d{3})\b');

  static int? _statusCodeIn(String description) {
    final match = _leadingStatusCode.firstMatch(description);
    return match == null ? null : int.parse(match.group(1)!);
  }
}
