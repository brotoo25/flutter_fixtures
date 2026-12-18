# Flutter Fixtures for Hive CE

Give a repository a `HiveBoxAdapter<T>` to use a normal
[Hive Community Edition](https://pub.dev/packages/hive_ce) box, choose
responses from JSON, or replay a session. For a runnable example, open
[Saved walks](https://github.com/brotoo25/flutter_fixtures/blob/main/example/lib/hive_ce_example.dart) with
`cd example && flutter run -t lib/hive_ce_example.dart` from the workspace root.

## Set up

Add the opt-in adapter to the app that owns the box. The starter bundle
keeps its existing dependencies.

```yaml
dependencies:
  flutter_fixtures_core: ^0.4.1
  flutter_fixtures_hive_ce: ^0.1.0
  hive_ce: ^2.24.0

flutter:
  assets:
    - assets/fixtures/hive_ce/
```

The adapter targets Flutter 3.27 and Dart 3.6 or later. The optional dialog
and recorder packages require Flutter 3.44 and Dart 3.12 or later.

## Swap boxes

```dart
import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:flutter_fixtures_hive_ce/flutter_fixtures_hive_ce.dart';
import 'package:hive_ce/hive_ce.dart';

class Walks {
  Walks(this.box);
  final HiveBoxAdapter<String> box;

  Future<String?> favorite() => box.get('favorite', defaultValue: 'No favorite');
  Future<int> save(String name) => box.add(name);
  Future<List<String>> all() => box.values;
}

// After initializing Hive in the app.
Future<Walks> liveWalks() async =>
    Walks(RealHiveBoxAdapter(await Hive.openBox<String>('walks')));

final fixtures = FixtureHiveBoxAdapter<String>(
  name: 'walks',
  pipeline: FixturePipeline(
    source: HiveFileFixtureSource(),
    selector: DataSelectorType.defaultValue,
  ),
);
final demo = Walks(fixtures);
```

Await data calls, including getters such as `await box.keys`. A normal
Hive CE box reads synchronously. The real adapter takes that snapshot
immediately, then returns a future so the same repository can wait for
assets, dialogs and delays. Write futures await Hive CE's write. Collection
reads materialize lists or maps in box order. Values themselves can be mutable.

Use unsigned 32-bit `int` keys or case-sensitive strings that round-trip
through UTF-8 in at most 255 bytes. Box names are lowercased. All adapters
validate keys even on reads and throw `ArgumentError` for invalid keys.
Negative indices throw `RangeError`. The native box owns opening, adapter
registration, watch streams, flushing, compaction and deletion from disk.
Lazy boxes, isolated boxes and box collections are outside this API.
`name`, `isOpen` and `close()` are lifecycle operations. Closing a real
adapter closes its underlying box, including through a recorder. Replay hits
work even when the inner box is closed.

## Serve a fixture

Create `assets/fixtures/hive_ce/get_walks.s-favorite.json`.

```json
{
  "description": "Favorite walk",
  "values": [
    {"identifier": "city", "description": "City", "default": true, "data": "Waterfront loop"},
    {"identifier": "forest", "description": "Forest", "data": "Kauri track"}
  ]
}
```

`await demo.favorite()` now returns `Waterfront loop`. Use `dataPath` in
place of `data` to read a JSON payload relative to the fixture folder.
Register nested asset directories in your app too.

`HiveFileFixtureSource` supplies candidate names to core's `FixtureFileSource`.
The first existing file wins. A malformed file raises an error. Customize the
folder with `mockFolder`, or inspect `HiveRequest.fixtureCandidates` to see
the exact names for a request.

| Call | First candidate | Fallback |
| --- | --- | --- |
| `get('7')` | `get_walks.s-7.json` | `get_walks.json` |
| `get(7)` | `get_walks.i-7.json` | `get_walks.json` |
| `putAt(2, 'Hill')` | `putAt_walks.at-2.json` | `putAt_walks.json` |
| `valuesBetween(startKey: 7)` | `valuesBetween_walks.json` | — |
| `addAll(['Hill', 'Lake'])` | `addAll_walks.json` | — |

Use the native member name followed by `_` and the box name. Only
single-key and indexed operations get a more specific file. In box names
and string keys, bytes outside `[a-z0-9_-]` become `~` plus two lowercase
UTF-8 hex digits. For example, `A/b` becomes `~41~2fb`. If a long key
would exceed the filesystem's filename limit, use the box-wide fallback.
If the box name alone makes the filename too long, use a custom
`HiveFixtureSource`.

### Payloads and misses

Each call resolves its own fixture. Missing files and empty `values` arrays
use the defaults below. A selected `null` for `get` represents a stored null
even when you supplied a default. Real boxes retain native index errors.

| Operation | Document `data` | Missing or empty |
| --- | --- | --- |
| `get`, `getAt` | One value or `null` | `defaultValue` for `get` if supplied, otherwise `null` |
| `containsKey`, `isNotEmpty`, `isEmpty` | Boolean | `false`, `false`, `true` respectively |
| `keyAt`, `keys` | One key or a list of keys | `null`, `[]` respectively |
| `values`, `valuesBetween` | List of values | `[]` |
| `toMap` | Pairs like `[[7,"Hill"],["7","Lake"]]` or an object for string keys | `{}` |
| `length`, `clear` | Non-negative integer count | `0` |
| `add`, `addAll` | One generated integer key or one per input in a list | `0` or consecutive keys from zero per call |
| `put`, `putAt`, `putAll`, `delete`, `deleteAt`, `deleteAll` | Ignored | Completes normally |

On JavaScript builds, JSON decoding can reorder numeric string keys in
hand-written fixtures. When order matters, supply `toMap` data as a list
of pairs such as `[["2","Hill"],["1","Lake"]]`. Recorded sessions preserve
the order automatically.

**Fixture writes are stateless.** They participate in selection and delay,
leave subsequent read fixtures unchanged and never open or mutate storage.
For read-after-write behavior, use a real box.

### Select responses

Pass `sources: [overrides, HiveFileFixtureSource()]` to the pipeline to try
a custom `HiveFixtureSource` first. The first source with a collection also
loads its payload. Custom sources should return fresh mutable data on each
read so changes by the caller stay local. A single option is automatic.
Use `defaultValue` with a marked default for repeatable tests, or `random`
for variation.

For interactive selection, add `flutter_fixtures_ui` or the starter bundle.
Create this pipeline once per box so remembered choices live as long as
the box. Sharing a pipeline across boxes also shares remembered choices
and concurrent dialogs for collections with identical option layouts.

```dart
final pipeline = FixturePipeline(
  source: HiveFileFixtureSource(),
  selector: DataSelectorType.pick,
  view: FixturesDialogView.of(context),
  delay: DataSelectorDelay.fast,
);
```

Dismissal throws `FixtureCancelled`, including on writes. Catch it to keep
the current screen unchanged. Use `pipeline.clearRememberedSelections()` to
prompt again. With no view, `pick` selects the first option.

## Application models

Register the usual Hive CE `TypeAdapter` for native model storage. Pass a
`HiveValueCodec<T>` to either inner adapter for fixture and recording JSON.
For example, given a `Walk` with `toJson` and `fromJson` methods, use the
same codec in both configurations.

```dart
final codec = HiveValueCodec<Walk>(
  encode: (walk) => walk.toJson(),
  decode: (value) => Walk.fromJson(value as Map<String, dynamic>),
);
final real = RealHiveBoxAdapter(await Hive.openBox<Walk>('walks'), codec: codec);
final fake = FixtureHiveBoxAdapter<Walk>(
  name: 'walks',
  pipeline: pipeline,
  codec: codec,
);
```

Encode each non-null value as a JSON primitive, list or string-keyed object.
The adapter handles nulls and box keys. Use a codec whenever JSON decoding
would change the runtime type, including dates, byte arrays and typed lists.
Recording rejects binary data without a codec, even inside an untyped box.
For nested or untyped data, JSON restores arrays as `List<dynamic>` and
objects as `Map<String, dynamic>`. Use a codec if you need other types.
A `HiveValueCodec<Walk>` works for both `Walk` and `Walk?` boxes. Use
`Box<Map>` for native map storage, as Hive CE rejects typed maps in debug
builds. Keep inputs stable until the call finishes.

## Record and replay

Add `flutter_fixtures_recorder: ^0.5.1` and import
`package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart`.
Wrap either adapter. The same `FixtureRecorder` can also serve Dio and sqflite.

```dart
final recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
final walks = Walks(RecorderHiveBoxAdapter(
  inner: fixtures,
  recorder: recorder,
  onReplayMiss: ReplayMissBehavior.reject,
));

recorder.startRecording();
await walks.favorite();
await walks.save('Coastal trail');
final session = (await recorder.stopRecording(name: 'Weekend'))!;
await recorder.startReplay(session.id);
await walks.favorite();
await walks.save('Coastal trail');
```

The wrapper calls core's `TrafficRecorder.run(preflight: true)`. With
recorder 0.5.1 or later, calls started while idle skip capture even if
recording starts before they return. During recording, an unsupported
argument fails before any write. Older versions can report an error after the
write has committed. Custom recorders should return `ForwardToSource(capture: true)`
while recording to check arguments first. Invalid read results fail at
capture and stay out of the session.
Successful calls are captured under `hive_ce`, the operation
name and a stable JSON target containing the box name and arguments.
This includes defaults, indices, bounds, keys and encoded write values.
Matching preserves iteration order for lists, maps and `putAll` entries.
For example, a missing key returns its default map in the order supplied.
Keep the field order in your codec's output consistent between runs.
Inside recorded map values, fields starting with a digit or `~` get a
`~` prefix to preserve order in JavaScript. Replay removes the prefix.
Use ordinary field names in fixtures and codecs.
A recording can contain sensitive keys, defaults and values. Use test data
and review sessions before sharing them.

Replay consumes each response once per matching request in recorded order.
Hits bypass the box and picker entirely, even for writes. Unmatched or
exhausted requests throw `StateError` by default. Opt into
`ReplayMissBehavior.forward` only when live reads and writes are safe.
Both policies need encodable arguments to look up the request. If encoding
fails, the error propagates and the call never reaches the inner box.
Wrap a fixture box to replay without opening Hive at all.
For persistence, use `sessionStoreForDirectory(() async => directoryPath)`
to save files where supported and use memory on the web.
