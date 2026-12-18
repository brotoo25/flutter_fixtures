import 'package:hive_ce/hive_ce.dart';

import 'hive_box_adapter.dart';
import 'hive_request.dart';

/// Adapts an already open Hive CE [Box]. Reads snapshot the box immediately.
/// Write futures complete when Hive CE finishes the corresponding write.
class RealHiveBoxAdapter<T> extends HiveBoxAdapter<T> {
  /// Wraps [box]. The optional codec is used only by a recording decorator.
  RealHiveBoxAdapter(this.box, {super.codec}) : super(name: box.name);

  /// Native access for operations outside the repository API.
  final Box<T> box;

  @override
  bool get isOpen => box.isOpen;

  @override
  Future<void> close() => box.close();

  @override
  Future<Object?> run(HiveRequest<T> request) async {
    switch (request.operation) {
      case HiveOperation.get:
        return box.get(request.key, defaultValue: request.defaultValue);
      case HiveOperation.getAt:
        return box.getAt(request.index!);
      case HiveOperation.containsKey:
        return box.containsKey(request.key);
      case HiveOperation.keyAt:
        return box.keyAt(request.index!);
      case HiveOperation.keys:
        return box.keys.cast<Object>().toList();
      case HiveOperation.allValues:
        return box.values.toList();
      case HiveOperation.valuesBetween:
        return box
            .valuesBetween(
              startKey: request.startKey,
              endKey: request.endKey,
            )
            .toList();
      case HiveOperation.toMap:
        return Map<Object, T>.from(box.toMap());
      case HiveOperation.length:
        return box.length;
      case HiveOperation.isEmpty:
        return box.isEmpty;
      case HiveOperation.isNotEmpty:
        return box.isNotEmpty;
      case HiveOperation.put:
        await box.put(request.key, request.value as T);
      case HiveOperation.putAt:
        await box.putAt(request.index!, request.value as T);
      case HiveOperation.putAll:
        await box.putAll(request.entries!);
      case HiveOperation.add:
        return box.add(request.value as T);
      case HiveOperation.addAll:
        return (await box.addAll(request.values!)).toList();
      case HiveOperation.delete:
        await box.delete(request.key);
      case HiveOperation.deleteAt:
        await box.deleteAt(request.index!);
      case HiveOperation.deleteAll:
        await box.deleteAll(request.keys!);
      case HiveOperation.clear:
        return box.clear();
    }
    return null;
  }
}
