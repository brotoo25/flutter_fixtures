import 'hive_request.dart';
import 'hive_value_codec.dart';

/// The wire shapes shared by fixture payloads and recorded results.
class HiveResult<T> {
  HiveResult(this.request, this.codec);

  final HiveRequest<T> request;
  final HiveValueCodec<T>? codec;

  /// Only an absent or empty collection uses these defaults. An explicit
  /// null response to get represents a stored null, even with a fallback.
  Object? missing() => switch (request.operation) {
        HiveOperation.get => request.defaultValue,
        HiveOperation.containsKey || HiveOperation.isNotEmpty => false,
        HiveOperation.isEmpty => true,
        HiveOperation.keys => <Object>[],
        HiveOperation.allValues || HiveOperation.valuesBetween => <T>[],
        HiveOperation.toMap => <Object, T>{},
        HiveOperation.length || HiveOperation.clear || HiveOperation.add => 0,
        HiveOperation.addAll => List.generate(request.values!.length, (i) => i),
        _ => null,
      };

  Object? _encode(T? value) => request.encodeValue(value, codec: codec);

  T _decode(Object? value) =>
      value == null || codec == null ? value as T : codec!.decode(value);

  /// Snapshot mutable results at capture time. Pairs retain key types and
  /// box order, unlike JSON objects which can only have string keys.
  Object? encode(Object? result) {
    return switch (request.operation) {
      HiveOperation.get || HiveOperation.getAt => _encode(result as T?),
      HiveOperation.allValues ||
      HiveOperation.valuesBetween =>
        (result as List<T>).map(_encode).toList(),
      HiveOperation.toMap => [
          for (final entry in (result as Map<Object, T>).entries)
            [entry.key, _encode(entry.value)],
        ],
      _ => snapshotHiveJson(result),
    };
  }

  Object? replay(Object? data) => decode(snapshotHiveJson(data, replay: true));

  Object? decode(Object? data) {
    try {
      return switch (request.operation) {
        HiveOperation.get ||
        HiveOperation.getAt =>
          data == null ? null : _decode(data),
        HiveOperation.keyAt =>
          data == null ? null : HiveRequest.checkedKey(data),
        HiveOperation.containsKey ||
        HiveOperation.isEmpty ||
        HiveOperation.isNotEmpty =>
          data as bool,
        HiveOperation.keys =>
          (data as List).map(HiveRequest.checkedKey).toList(),
        HiveOperation.allValues ||
        HiveOperation.valuesBetween =>
          (data as List).map(_decode).toList(),
        HiveOperation.toMap => _entries(data),
        HiveOperation.length ||
        HiveOperation.clear =>
          RangeError.checkNotNegative(data as int),
        HiveOperation.add => HiveRequest.checkedKey(data) as int,
        HiveOperation.addAll => _generatedKeys(data as List),
        HiveOperation.put ||
        HiveOperation.putAt ||
        HiveOperation.putAll ||
        HiveOperation.delete ||
        HiveOperation.deleteAt ||
        HiveOperation.deleteAll =>
          null,
      };
    } on TypeError catch (error) {
      throw FormatException('Invalid payload for $request. $error');
    } on ArgumentError catch (error) {
      throw FormatException('Invalid payload for $request. ${error.message}');
    } on FormatException catch (error) {
      throw FormatException('Invalid payload for $request. ${error.message}');
    }
  }

  Map<Object, T> _entries(Object? data) {
    if (data is Map) {
      return {
        for (final entry in data.entries)
          HiveRequest.checkedKey(entry.key): _decode(entry.value),
      };
    }
    final result = <Object, T>{};
    for (final pair in data as List) {
      if (pair is! List || pair.length != 2) {
        throw const FormatException('Expected a [key, value] pair for toMap');
      }
      result[HiveRequest.checkedKey(pair.first)] = _decode(pair.last);
    }
    return result;
  }

  List<int> _generatedKeys(List<dynamic> data) {
    if (data.length != request.values!.length) {
      throw const FormatException('Expected one addAll key per input value');
    }
    return [for (final key in data) HiveRequest.checkedKey(key) as int];
  }
}
