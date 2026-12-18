import 'package:flutter/foundation.dart' show protected;

import 'hive_request.dart';
import 'hive_value_codec.dart';

/// The repository API for a normal Hive CE box.
///
/// Await all data operations, including reads such as `await box.keys`.
/// This gives a fixture time to load and show a picker. Real reads still
/// happen synchronously before the future completes. Collections are
/// snapshots. Box opening, watch streams and maintenance stay with Hive CE.
abstract class HiveBoxAdapter<T> {
  /// Binds the adapter to a single box and its optional JSON conversions.
  HiveBoxAdapter({required String name, this.codec})
      : name = name.toLowerCase();

  /// The normalized box name used for fixtures and recording.
  final String name;

  /// Converts application models to and from fixture and recording data.
  /// Omit for values which already have the desired JSON runtime type.
  final HiveValueCodec<T>? codec;

  /// Whether the underlying adapter is open. Lifecycle is never replayed.
  bool get isOpen;

  /// Closes this adapter, including any real box it wraps.
  Future<void> close();

  /// Executes one request for this box. Implementations return the typed
  /// result (including typed lists or maps), or null for a void write.
  @protected
  Future<Object?> run(HiveRequest<T> request);

  Future<R> _call<R>(
    HiveOperation operation, {
    Object? key,
    int? index,
    Object? startKey,
    Object? endKey,
    T? defaultValue,
    T? value,
    Map<Object, T>? entries,
    Iterable<T>? values,
    Iterable<Object>? keys,
  }) async {
    final request = HiveRequest<T>(
      boxName: name,
      operation: operation,
      key: key,
      index: index,
      startKey: startKey,
      endKey: endKey,
      defaultValue: defaultValue,
      value: value,
      entries: entries,
      values: values,
      keys: keys,
    );
    return await run(request) as R;
  }

  /// Reads [key], returning [defaultValue] when absent.
  Future<T?> get(Object key, {T? defaultValue}) =>
      _call(HiveOperation.get, key: key, defaultValue: defaultValue);

  /// Reads the value at [index] in the box's key order.
  Future<T?> getAt(int index) => _call(HiveOperation.getAt, index: index);

  /// Checks whether the box contains [key].
  Future<bool> containsKey(Object key) =>
      _call(HiveOperation.containsKey, key: key);

  /// Reads the key at [index]. A missing fixture returns null.
  Future<Object?> keyAt(int index) => _call(HiveOperation.keyAt, index: index);

  /// All keys in box order.
  Future<List<Object>> get keys => _call(HiveOperation.keys);

  /// All values in key order.
  Future<List<T>> get values => _call(HiveOperation.allValues);

  /// Values in key order between the supplied bounds (inclusive).
  Future<List<T>> valuesBetween({Object? startKey, Object? endKey}) =>
      _call(HiveOperation.valuesBetween, startKey: startKey, endKey: endKey);

  /// A snapshot of all entries, preserving integer and string keys.
  Future<Map<Object, T>> toMap() => _call(HiveOperation.toMap);

  /// Number of entries.
  Future<int> get length => _call(HiveOperation.length);

  /// Whether the box has no entries.
  Future<bool> get isEmpty => _call(HiveOperation.isEmpty);

  /// Whether the box has any entries.
  Future<bool> get isNotEmpty => _call(HiveOperation.isNotEmpty);

  /// Writes [value] under [key].
  Future<void> put(Object key, T value) =>
      _call(HiveOperation.put, key: key, value: value);

  /// Replaces the value at [index].
  Future<void> putAt(int index, T value) =>
      _call(HiveOperation.putAt, index: index, value: value);

  /// Writes all [entries] in one call.
  Future<void> putAll(Map<Object, T> entries) =>
      _call(HiveOperation.putAll, entries: entries);

  /// Writes [value] and returns its generated key.
  Future<int> add(T value) => _call(HiveOperation.add, value: value);

  /// Writes [values] and returns the generated keys in input order.
  Future<List<int>> addAll(Iterable<T> values) =>
      _call(HiveOperation.addAll, values: values);

  /// Deletes [key] if present.
  Future<void> delete(Object key) => _call(HiveOperation.delete, key: key);

  /// Deletes the entry at [index].
  Future<void> deleteAt(int index) =>
      _call(HiveOperation.deleteAt, index: index);

  /// Deletes all specified [keys].
  Future<void> deleteAll(Iterable<Object> keys) =>
      _call(HiveOperation.deleteAll, keys: keys);

  /// Removes all entries and returns the number removed.
  Future<int> clear() => _call(HiveOperation.clear);
}
