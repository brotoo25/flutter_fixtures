import 'dart:convert';
import 'dart:typed_data';

/// Converts one box value between its application type and JSON data.
///
/// The same conversions apply to single values, defaults, and each value
/// in a collection. Nulls pass through directly. Hive CE still uses its
/// own TypeAdapter for native persistence.
///
/// ```dart
/// final dates = HiveValueCodec<DateTime>(
///   encode: (date) => date.toIso8601String(),
///   decode: (json) => DateTime.parse(json as String),
/// );
/// ```
class HiveValueCodec<T> {
  /// Creates a codec for non-null values. A nullable box can use the
  /// same codec because null values bypass both conversions.
  const HiveValueCodec({
    required Object Function(T value) encode,
    required T Function(Object json) decode,
  })  : _encode = encode,
        _decode = decode;

  final Object Function(T value) _encode;
  final T Function(Object json) _decode;

  /// Produces JSON data (primitives, lists or string-keyed maps).
  Object encode(T value) => _encode(value);

  /// Restores a value from a fixture or recording.
  T decode(Object json) => _decode(json);
}

// Deep-copy validated data on capture and replay. JavaScript's JSON decoder
// moves integer-like property names ahead of other fields. Escape leading
// digits and the escape itself so even nested maps keep their original order.
final _escapedField = RegExp(r'^[0-9~]');

Object? snapshotHiveJson(Object? value,
    {bool replay = false, bool allowBinary = false}) {
  Object? copy(Object? item) =>
      snapshotHiveJson(item, replay: replay, allowBinary: allowBinary);
  String field(String key) {
    if (replay) return key.startsWith('~') ? key.substring(1) : key;
    return key.startsWith(_escapedField) ? '~$key' : key;
  }

  if (!allowBinary && value is TypedData) {
    throw JsonUnsupportedObjectError(value);
  }
  if (value is List) return <dynamic>[for (final item in value) copy(item)];
  if (value is Map) {
    return <String, dynamic>{
      for (final e in value.entries) field(e.key as String): copy(e.value),
    };
  }
  return value;
}
