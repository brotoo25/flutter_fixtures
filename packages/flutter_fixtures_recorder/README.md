# Flutter Fixtures Recorder

Record real request/response traffic in a Flutter app and replay it later
without the real backend. It works for HTTP (Dio and `package:http`), sqflite, Hive CE and
other data sources through an adapter you write. Use it for product demos, offline environments, and repeatable
scenarios that tests, CI jobs or AI coding agents run with no user
interaction. Part of [Flutter Fixtures](https://pub.dev/packages/flutter_fixtures).

The recorder is a self-contained module: nothing else in Flutter Fixtures
depends on it, and adding it to an app changes nothing until you press
record. It ships with built-in UI tools (a toolbar and a sessions sheet),
but every control they offer is available on the public API, so you can
build your own UI instead.

This package is the **engine**. It knows nothing about HTTP or SQL — one
recorder captures and replays traffic from any data source, and a single
session can hold traffic from several sources at once. The contract
between sources and the engine is the thin `TrafficRecorder` seam in
`flutter_fixtures_core` (just `decide` + `record`); each transport
package ships its own implementation of the capture/replay side:

| Adapter | Ships in | Source |
| --- | --- | --- |
| `RecorderInterceptor` | `flutter_fixtures_dio` | HTTP via a Dio interceptor |
| `RecorderHttpClient` | [`flutter_fixtures_http`](https://github.com/brotoo25/flutter_fixtures/tree/main/packages/flutter_fixtures_http) | HTTP via a wrapped `http.Client` |
| `RecorderDatabaseAdapter` | `flutter_fixtures_sqflite` | sqflite via a `DatabaseAdapter` decorator |
| `RecorderHiveBoxAdapter<T>` | [`flutter_fixtures_hive_ce`](https://github.com/brotoo25/flutter_fixtures/tree/main/packages/flutter_fixtures_hive_ce) | Hive CE via a real or fixture-backed `HiveBoxAdapter<T>` |
| (your code) | anywhere | anything else — see [Any source](#any-source) below |

## Quick Start

```yaml
dependencies:
  flutter_fixtures_recorder: ^0.5.2  # the engine + UI tools
  flutter_fixtures_dio: ^0.4.1       # ships RecorderInterceptor
```

Requires Flutter 3.44 or later. The toolbar, save dialog and sessions sheet
are built with [`material_ui`](https://pub.dev/packages/material_ui) and work
whichever Material library your app uses. In an app still on
`package:flutter/material.dart` they cannot see your theme, so they use the
default Material theme, and messages such as "Saved" appear in a small notice
at the bottom of the screen instead of a snackbar.

Create one recorder, hand it to the adapters for the sources you use, and
drop the toolbar somewhere in your debug/demo UI:

```dart
import 'package:flutter_fixtures_dio/flutter_fixtures_dio.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';

// Files where possible, memory on web — the directory resolves lazily,
// so everything constructs synchronously.
final recorder = FixtureRecorder(
  store: sessionStoreForDirectory(() async =>
      '${(await getApplicationDocumentsDirectory()).path}/fixture_recordings'),
);

// HTTP:
final dio = Dio();
dio.interceptors.add(RecorderInterceptor(recorder: recorder));

// Database (RecorderDatabaseAdapter ships in flutter_fixtures_sqflite):
final db = RecorderDatabaseAdapter(
  inner: RealDatabaseAdapter(await openDatabase('app.db')),
  recorder: recorder,
);

// Anywhere in your widget tree:
RecorderToolbar(recorder: recorder)
```

Press record, exercise the app, stop and name the session. Later — with or
without internet — pick the session from the sessions sheet and every wired
source receives the same responses in the same order.

For `package:http`, inject `RecorderHttpClient(inner: client, recorder: recorder)`.
The inner client can be a real client or a `FixtureHttpClient`. Read each
`send` response stream to completion before stopping the recording. Dio
and `package:http` share a sequence for the same HTTP method and target.

## How replay works

- Every source describes a request in the same shape (`RecordedRequest`):
  a **source** name (`'http'`, `'sqlite'`, `'hive_ce'`, ...), an **operation** (an HTTP
  method, `query`, `insert`, ...), and a normalized **target** (a path with
  sorted query, a SQL statement with its arguments). The default match key
  is `source operation target`, so sources never collide inside a session.
- Repeated requests with the same key are served **in recorded order**: a
  polling endpoint captured as `pending → pending → done` replays exactly
  that progression. Each recording serves **exactly once** — when a key's
  recordings run out, the session's scope has explicitly ended and further
  requests are misses (`restartReplay` rewinds for another pass).
- Misses — requests never recorded, or replayed past their recordings —
  follow the `ReplayMissBehavior` the adapter passes in: **forward** to
  the real source or **reject** to keep the source untouched. Dio, `package:http` and
  sqflite default to forward. Hive CE defaults to reject. The recorder
  interprets the policy — adapters
  only render the resulting `ReplayDecision`. Composed with
  `FixturesInterceptor` and `forward`, the fixture picker reappears when
  a session runs out — and picks marked "Remember" answer silently.

## The pieces

| Class | Role |
| --- | --- |
| `FixtureRecorder` | The single entry point: mode transitions (idle / recording / replaying), capture, replay lookup, session management. A `ChangeNotifier`, so any widget can observe it. |
| `RecordedRequest` | The source-agnostic description of one request: source + operation + target (+ informational payload). |
| `RecordingSession` / `RecordedInteraction` | The saved artifact: a named, ordered capture of traffic, JSON-serializable. The response inside an interaction is opaque to the recorder — the adapter that wrote it reads it back. |
| `RecordingSessionStore` | The persistence seam: save/load full sessions, list lightweight summaries. Built-ins: `FileRecordingSessionStore` (JSON files, survives restarts) and `MemoryRecordingSessionStore` (runtime-only, web-friendly); `sessionStoreForDirectory` picks the right one per platform. |
| `SessionReplay` | The playback engine: per-request-key cursors over a session. |
| `ReplayDecision` | The recorder's sealed answer per request: `Replayed`, `ForwardToSource`, or `RejectRequest` — returned by `decide`, rendered by adapters. |
| `ReplayMissBehavior` | The miss policy adapters pass to `decide`: forward or reject. |
| `RecorderToolbar` / `stopRecordingWithPrompt` / `showRecordingSessionsSheet` | The built-in UI tools: start/stop recording with a save-or-discard prompt, list/select/delete sessions, stop or restart replay. The prompt and the sheet are plain functions, reusable from a custom control surface. |

## Any source

An adapter is code that (1) describes its requests as `RecordedRequest`s,
(2) asks the recorder how each one should be handled, and (3) renders the
decision in its own types. For a call/return source — one call, one
result: an in-memory cache, a platform channel, a GraphQL client — the
whole choreography is owned by `TrafficRecorder.run`, so an adapter is a
description plus its live call:

```dart
Future<Object?> loadPreferences(FixtureRecorder recorder) {
  return recorder.run(
    describe: () => RecordedRequest(
      source: 'memory',
      operation: 'read',
      target: 'user_preferences',
    ),
    live: realPreferenceLookup,
    // encode: (value) => ...      // runs only during capture with core 0.4.1+
    // decode: (recorded) => ...   // if the native type is not JSON-shaped
    // onMiss: ReplayMissBehavior.reject,
  );
}
```

`run` describes lazily (only when the recorder's mode needs it), serves a
replay through `decode` (identity by default), throws a rejection (a
`StateError` unless you pass `reject:`), and on forward runs the live call
and records its result — only while recording, so idle traffic costs
nothing. Transports that split request and response stages (Dio's
interceptor chain) render the sealed `ReplayDecision` by hand instead —
see `RecorderInterceptor`:

```dart
switch (recorder.decide(() => request)) {
  case Replayed(:final interaction): // serve interaction.response
  case RejectRequest(:final message): // fail with message
  case ForwardToSource(): // continue, then recorder.record(() => ...)
}
```

Keep the target **normalized** (the same logical request must always
produce the same target) and the response **JSON-encodable** — a
persistent store refuses anything else loudly at save time.

## Headless record and replay

Nothing here needs the toolbar. A session is plain JSON: record it once,
commit the file, and replay it in later runs with no dialog and no network.

```dart
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_fixtures_dio/flutter_fixtures_dio.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';

final sessionFile = File('test/sessions/users.json');
final recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
  ..interceptors.add(RecorderInterceptor(
    recorder: recorder,
    // During replay, fail any request the session has no answer for.
    onReplayMiss: ReplayMissBehavior.reject,
  ));

// Run once, against the real API, to record the session.
Future<void> record() async {
  recorder.startRecording();
  await dio.get('/users');
  final session = await recorder.stopRecording(name: 'Users');
  sessionFile
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode(session!.toJson()));
}

// In every later run, replay it: the request is answered from the file.
Future<void> replay() async {
  recorder.startReplayOf(RecordingSession.fromJson(
    jsonDecode(sessionFile.readAsStringSync()),
  ));
  await dio.get('/users');
}
```

Record from the running app, or from a `test()` in a file that has no `testWidgets` and never calls `TestWidgetsFlutterBinding.ensureInitialized()`. Once Flutter's test binding starts, every real HTTP request in that file gets an empty 400 response instead of reaching the network. Repeats of the same request are answered with the recorded responses in order, and once those run out the request is a miss. A recording holds real requests and responses, so record against test data and check it for sensitive values before committing it.

During replay, `ReplayMissBehavior.reject` fails any request the session
has no answer left for, so a replay never reaches the real source.
`recorder.restartReplay()` rewinds the session for another pass. A
[test in the repository](https://github.com/brotoo25/flutter_fixtures/blob/main/packages/flutter_fixtures_dio/test/readme_headless_recipes_test.dart) covers this recipe with in-memory
fixtures in place of the network.

## Bring your own UI

The built-in widgets are plain listeners on `FixtureRecorder` — they use no
private hooks. A custom control surface is just:

```dart
ListenableBuilder(
  listenable: recorder,
  builder: (context, _) => switch (recorder.mode) {
    RecorderMode.idle => IconButton(
        icon: const Icon(Icons.fiber_manual_record),
        onPressed: recorder.startRecording,
      ),
    RecorderMode.recording => IconButton(
        icon: const Icon(Icons.stop),
        // Or stopRecordingWithPrompt(context, recorder) for the built-in
        // save-or-discard dialog.
        onPressed: () => recorder.stopRecording(name: 'My demo'),
      ),
    RecorderMode.replaying => IconButton(
        icon: const Icon(Icons.stop),
        onPressed: recorder.stopReplay,
      ),
  },
)
```

Sessions are listed with `recorder.sessions()`, replayed with
`recorder.startReplay(id)` (or `startReplayOf(session)` for sessions built
in code or bundled with the app), and deleted with
`recorder.deleteSession(id)`.

## Custom storage

Implement `RecordingSessionStore` to keep sessions anywhere — a database, a
remote service, shared preferences:

```dart
class MyStore implements RecordingSessionStore {
  Future<void> save(RecordingSession session) async { ... }
  Future<RecordingSession?> load(String id) async { ... }
  Future<List<RecordingSessionSummary>> list() async { ... }
  Future<void> delete(String id) async { ... }
}
```

## Custom request matching

If your requests carry volatile parts (timestamps, signatures in an HTTP
query), provide a custom key builder so they still match during replay:

```dart
FixtureRecorder(
  store: store,
  keyOf: (request) => request.source == 'http'
      ? '${request.source} ${request.operation} ${request.target.split('?').first}'
      : RecordedRequest.defaultKey(request),
)
```

## Notes

- Responses are stored as JSON. A response that cannot be JSON-encoded
  (a stream, raw bytes) is rejected loudly at save time — a record-time
  error beats a corrupted replay mid-demo.
- `FileRecordingSessionStore` is not available on web;
  `sessionStoreForDirectory` falls back to `MemoryRecordingSessionStore`
  there, so recordings live for the app's lifetime.
- Listing sessions (`recorder.sessions()`) returns lightweight
  `RecordingSessionSummary` values. The file store reads only the head of
  each session file for it, so recorded payloads are neither parsed nor
  retained by a listing, only by a replay.
- Replay hits notify the recorder's listeners in a microtask, so an adapter
  may be called while widgets are building (a query started from
  `initState`, for example).
- Request payloads are informational and never block a save: the Dio
  adapter records anything that is not plain JSON data (multipart
  `FormData`, streams) as its string form.
