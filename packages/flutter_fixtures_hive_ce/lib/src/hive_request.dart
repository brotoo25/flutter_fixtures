import 'dart:convert';

import 'hive_value_codec.dart';

/// The supported operations on a normal Hive CE box, named as in Box.
enum HiveOperation {
  get,
  getAt,
  containsKey,
  keyAt,
  keys,
  allValues,
  valuesBetween,
  toMap,
  length,
  isEmpty,
  isNotEmpty,
  put,
  putAt,
  putAll,
  add,
  addAll,
  delete,
  deleteAt,
  deleteAll,
  clear;

  /// Box member name used for fixture lookup and session matching.
  /// Dart reserves the enum member `values`.
  String get wireName => this == allValues ? 'values' : name;
}

/// One box call. A fixture can cover a family of calls via
/// [fixtureCandidates]. Recordings match [operation] and [recordingTarget]
/// including the arguments, even when those calls share a fixture.
class HiveRequest<T> {
  /// Describes a call, snapshotting bulk inputs once for both execution
  /// and subsequent recording.
  HiveRequest({
    required String boxName,
    required this.operation,
    Object? key,
    int? index,
    Object? startKey,
    Object? endKey,
    this.defaultValue,
    this.value,
    Map<Object, T>? entries,
    Iterable<T>? values,
    Iterable<Object>? keys,
  })  : boxName = boxName.toLowerCase(),
        index =
            index == null ? null : RangeError.checkNotNegative(index, 'index'),
        key = key == null ? null : checkedKey(key),
        startKey = startKey == null ? null : checkedKey(startKey),
        endKey = endKey == null ? null : checkedKey(endKey),
        entries = entries == null
            ? null
            : Map.unmodifiable(
                entries.map((k, v) => MapEntry(checkedKey(k), v))),
        values = values == null ? null : List.unmodifiable(values),
        keys = keys == null ? null : List.unmodifiable(keys.map(checkedKey));

  /// Hive CE normalizes box names to lowercase.
  final String boxName;

  /// The Box method or property being accessed.
  final HiveOperation operation;

  /// String or unsigned integer key for a single-key operation.
  final Object? key;

  /// Position for an indexed operation.
  final int? index;

  /// Inclusive start of a valuesBetween read.
  final Object? startKey;

  /// Inclusive end of a valuesBetween read.
  final Object? endKey;

  /// Fallback for get.
  final T? defaultValue;

  /// Value passed to put, putAt or add.
  final T? value;

  /// Key-value pairs passed to putAll.
  final Map<Object, T>? entries;

  /// Ordered values passed to addAll.
  final List<T>? values;

  /// Keys passed to deleteAll.
  final List<Object>? keys;

  /// Checks a box key on input and when restoring JSON data.
  static Object checkedKey(Object? key) {
    // The native frame stores the UTF-8 byte count in a single byte.
    if (key is String && key.length <= 255) {
      final bytes = utf8.encode(key);
      if (bytes.length <= 255 && utf8.decode(bytes) == key) return key;
    }
    if (key is int && key >= 0 && key <= 0xffffffff) return key;
    throw ArgumentError.value(key, 'key',
        'Expected a UTF-8 string of up to 255 bytes or an unsigned 32-bit int');
  }

  @override
  String toString() => 'Hive CE ${operation.wireName} on box "$boxName"';

  /// Most specific name first, followed by the box-wide fallback.
  /// Key kinds and indices have distinct prefixes. Components escape
  /// everything outside `[a-z0-9_-]` as ~ followed by a UTF-8 byte in hex.
  List<String> get fixtureCandidates {
    final base = '${operation.wireName}_${_segment(boxName)}';
    return [
      if (key is String) '$base.s-${_segment(key as String)}.json',
      if (key is int) '$base.i-$key.json',
      if (index != null) '$base.at-$index.json',
      '$base.json',
    ];
  }

  static String _segment(String text) {
    final result = StringBuffer();
    for (final byte in utf8.encode(text)) {
      if ((byte >= 97 && byte <= 122) ||
          (byte >= 48 && byte <= 57) ||
          byte == 45 ||
          byte == 95) {
        result.writeCharCode(byte);
      } else {
        result.write('~${byte.toRadixString(16).padLeft(2, '0')}');
      }
    }
    return result.toString();
  }

  /// Stable JSON target with fixed request fields and typed keys.
  /// Preserve iteration order within arguments. Callers can observe it
  /// in a default map, and Hive applies putAll entries sequentially.
  String recordingTarget({HiveValueCodec<T>? codec}) {
    Object? encode(T? value) => encodeValue(value, codec: codec);

    return jsonEncode({
      'box': boxName,
      if (defaultValue != null) 'defaultValue': encode(defaultValue),
      if (endKey != null) 'endKey': endKey,
      if (entries != null)
        'entries': [
          for (final pair in entries!.entries) [pair.key, encode(pair.value)]
        ],
      if (index != null) 'index': index,
      if (key != null) 'key': key,
      if (keys != null) 'keys': keys,
      if (startKey != null) 'startKey': startKey,
      if (operation == HiveOperation.put ||
          operation == HiveOperation.putAt ||
          operation == HiveOperation.add)
        'value': encode(value),
      if (values != null) 'values': values!.map(encode).toList(),
    });
  }

  /// Snapshots one argument or result for JSON recording. With no codec,
  /// the restored data must still be assignable to the box's value type.
  Object? encodeValue(T? value, {HiveValueCodec<T>? codec}) {
    if (value == null) return null;
    final data = codec == null ? value : codec.encode(value);
    if (data is String || data is bool || (data is num && data.isFinite)) {
      return data;
    }
    if (data is Map || data is List) {
      try {
        // Reject cycles and unsupported values before recursively copying.
        jsonEncode(data, toEncodable: (object) {
          throw JsonUnsupportedObjectError(object);
        });
        final snapshot = snapshotHiveJson(data, allowBinary: codec != null);
        if (codec != null || snapshot is T) return snapshot;
      } on JsonUnsupportedObjectError {
        // Report the operation and box without printing the stored data.
      }
    }
    throw FormatException(
      '$this cannot record a ${value.runtimeType}. '
      'Supply a HiveValueCodec<$T> that converts it to JSON data.',
    );
  }
}
