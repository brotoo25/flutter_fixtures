<p align="center">
  <img src="https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/readme/hero.svg" width="100%" alt="flutter_fixtures: answer your app's HTTP and database requests from fixture files, an OpenAPI spec, or a recorded session. A GET /users request maps to GET_users.json, which offers Success 200, Empty 200 and Error 500 responses to pick from.">
</p>

<p align="center">
  <a href="https://github.com/brotoo25/flutter_fixtures/actions/workflows/ci.yml"><img src="https://github.com/brotoo25/flutter_fixtures/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <a href="https://pub.dev/packages/flutter_fixtures"><img src="https://img.shields.io/pub/v/flutter_fixtures.svg" alt="pub.dev version"></a>
  <a href="https://github.com/brotoo25/flutter_fixtures/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT license"></a>
</p>

Flutter Fixtures sits between your app and its data. The requests you already make through Dio or sqflite are answered from JSON fixture files instead of a live backend, and each fixture can hold several responses, so you can switch between success, empty and error states from a dialog inside the running app.

Use it to build screens before the API exists, demo without a network, and reproduce the edge cases that are hard to hit for real.

It works as a mock API layer for Flutter: stand in for a backend that does not exist yet, generate responses from an OpenAPI spec, run widget and integration tests without a network, and record real traffic once to replay it later. None of it needs a person at the screen, so tests, CI and AI coding agents can run it unattended: see [Headless use](#headless-use-tests-ci-and-ai-agents).

<p align="center">
  <img src="https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/recording.gif" width="230" alt="The example app making a request twice and picking a different fixture response each time">
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/pick.png" width="230" alt="The pick dialog listing Success 200, Success from data file 200 and Failure 400 for a login request">
</p>
<p align="center"><em>The example app: one request, three possible answers, chosen at runtime.</em></p>

## Quick start

**1. Add the package.** The meta-package bundles the Dio interceptor and the pick dialog.

```bash
flutter pub add flutter_fixtures
```

**2. Register the interceptor** on the Dio instance your app already uses. The pipeline is where fixtures come from, how one is chosen, and who asks. Build it once, next to the Dio instance, so remembered choices survive.

```dart
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_fixtures/flutter_fixtures.dart';

// The dialog needs a context. Hand this key to MaterialApp(navigatorKey: ...).
final navigatorKey = GlobalKey<NavigatorState>();

final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
  ..interceptors.add(
    FixturesInterceptor(
      pipeline: FixturePipeline(
        source: HttpFileFixtureSource(),
        selector: DataSelectorType.pick,
        view: FixturesDialogView(
          contextProvider: () => navigatorKey.currentContext!,
        ),
      ),
    ),
  );
```

**3. Write a fixture.** Create `assets/fixtures/GET_users.json` and register the folder in `pubspec.yaml`.

```json
{
  "description": "Users List",
  "values": [
    { "identifier": "Success", "description": "200", "default": true,
      "data": { "users": [{ "id": 1, "name": "Alice" }] } },
    { "identifier": "Empty",   "description": "200", "data": { "users": [] } },
    { "identifier": "Error",   "description": "500", "data": { "error": "Internal Server Error" } }
  ]
}
```

```yaml
flutter:
  assets:
    - assets/fixtures/
```

**4. Make the request as usual.** A dialog asks which response to return. Pick *Error* and your error screen shows up.

```dart
final response = await dio.get('/users');
```

> **Tip:** Use `DataSelectorType.defaultValue` for automated tests and CI, and `DataSelectorType.random` to shake loose state bugs during development. The dialog is for humans.

## Headless use: tests, CI and AI agents

The response-picker dialog is for a person at the screen. Code can do the same job in two ways: serve each endpoint's default response, or replay a recorded session. Both run with no user interaction and no backend, so a test, a CI job or an AI coding agent can use them unattended.

**Serve default responses.** Write one fixture file per endpoint, or point `OpenApiFixtureSource` at an OpenAPI 3.x JSON spec. A fixture file with one response serves it; with several, mark one with `"default": true`, or the request fails. A spec serves the first 2xx response of each operation, or the first response if none is 2xx.

```dart
dio.interceptors.add(FixturesInterceptor(
  pipeline: FixturePipeline(
    source: HttpFileFixtureSource(),
    selector: DataSelectorType.defaultValue, // no dialog
  ),
));
```

`HttpFileFixtureSource` reads fixtures through Flutter's asset bundle. Where there is none, such as a plain `test()`, pass your own `FixtureAssetLoader` (one method, `Future<String> load(String path)`) as `assetLoader:` to read them from a map or from disk.

**Replay a recorded session.** A session is plain JSON: record it once, commit the file, and replay it in later runs with no dialog and no network (needs [`flutter_fixtures_recorder`](https://pub.dev/packages/flutter_fixtures_recorder)).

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

A [test in the repository](https://github.com/brotoo25/flutter_fixtures/blob/main/packages/flutter_fixtures_dio/test/readme_headless_recipes_test.dart) covers both recipes, using in-memory fixtures in place of the asset bundle and the network.

## How it works

<p align="center">
  <img src="https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/readme/pipeline.svg" width="100%" alt="A request is matched against sources in order (fixture files, OpenAPI spec, your source), one response is selected by strategy (default, random, pick), a delay is applied, and the answer is returned. A second lane records every response and replays it in order.">
</p>

**1. The request becomes a file name.** `GET /users` looks for `GET_users.json`; slashes become underscores. For a request with query values, the most specific file wins: `GET_search_2_test.json` for `/search?q=test&page=2` (values in sorted-key order), then `GET_search_{{page}}_{{q}}.json`, which matches any values, then plain `GET_search.json`.

**2. Sources are consulted in order.** Fixture files first, then an OpenAPI spec if you add one, then any `FixtureSource` of your own: pass them to the pipeline as `sources: [...]`. The first source that resolves the request provides the collection.

**3. One response is selected.**

| Strategy | What happens |
| --- | --- |
| `DataSelectorType.defaultValue` | Returns the entry marked `"default": true` |
| `DataSelectorType.random` | Returns any entry at random |
| `DataSelectorType.pick` | Shows a dialog and returns what you chose. Choices can be remembered per request. |

**4. The answer is delayed, then returned.** Pass `delay` to the pipeline to test loading states: the presets `DataSelectorDelay.instant` (default), `fast` (~100 ms), `moderate` (~500 ms) and `slow` (~2 s), or any `Duration`.

### Anatomy of a fixture file

| Field | Meaning |
| --- | --- |
| `description` | Title of the collection, shown in the pick dialog |
| `values[]` | The possible responses |
| `values[].identifier` | Label of one response |
| `values[].description` | Its description. A leading 3-digit code (`"200 Success"`) is the HTTP status, unless `status` is set |
| `values[].status` | The HTTP status code, when the description does not start with one |
| `values[].default` | Marks the response used by `defaultValue` |
| `values[].data` | The inline payload |
| `values[].dataPath` | A JSON file relative to the fixtures folder, for large payloads. Use instead of `data`, and list its subfolder (for example `assets/fixtures/data/`) in `pubspec.yaml` too. |

## Beyond HTTP

### SQLite with sqflite

Code your repositories against `DatabaseAdapter`, then decide at startup whether it talks to a real database or to fixtures. Nothing in the repository changes.

```dart
import 'package:flutter_fixtures_sqflite/flutter_fixtures_sqflite.dart';

// Development: answer queries from assets/fixtures/database/
final db = FixtureDatabaseAdapter(
  pipeline: FixturePipeline(
    source: SqfliteFileFixtureSource(),
    selector: DataSelectorType.pick,
    view: FixturesDialogView.of(context),
  ),
);

// Production: the real thing
// final db = RealDatabaseAdapter(await openDatabase('app.db'));

final users = await db.query('users'); // -> query_users.json
```

Fixture files are named `{operation}_{table}.json`, so `db.insert('orders', …)` reads `insert_orders.json`. See the [sqflite package](https://pub.dev/packages/flutter_fixtures_sqflite) for the full adapter API.

<p align="center">
  <img src="https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/recording-sqflite.gif" width="230" alt="The SQLite tab querying the users table, picking a fixture, then switching to the products table and picking again">
</p>

### OpenAPI specs

If your API ships an OpenAPI 3.x document, drop it in your assets and every documented response becomes a selectable fixture, labelled by status code and description, with payloads taken from the spec's examples or generated from its schema. Hand-written files still win when both exist.

```dart
FixturesInterceptor(
  pipeline: FixturePipeline(
    sources: [
      HttpFileFixtureSource(),
      OpenApiFixtureSource(specPath: 'assets/fixtures/openapi.json'),
    ],
    selector: DataSelectorType.pick,
  ),
)
```

Details live in the [Dio package](https://pub.dev/packages/flutter_fixtures_dio#openapi-fixtures).

### Record and replay

Capture real traffic once, then replay it later in the same order, with no network at all. One recorder covers every wired source, so an HTTP call and a SQL query recorded in the same session come back together. It ships with a toolbar and a sessions sheet, and every control is also on the public API.

```dart
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';

final recorder = FixtureRecorder(
  store: sessionStoreForDirectory(() async =>
      '${(await getApplicationDocumentsDirectory()).path}/fixture_recordings'),
);

dio.interceptors.add(RecorderInterceptor(recorder: recorder));   // HTTP
final db = RecorderDatabaseAdapter(inner: realDb, recorder: recorder); // SQL

RecorderToolbar(recorder: recorder) // anywhere in your debug UI
```

Place `RecorderInterceptor` before `FixturesInterceptor` and the two chain: fixture picks are recorded too, and a replay serves them back without showing a dialog. Ordering, miss policies and custom storage are covered in the [recorder package](https://pub.dev/packages/flutter_fixtures_recorder).

<p align="center">
  <img src="https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/recording-recorder.gif" width="230" alt="The Recorder tab: start recording, pick responses for two requests, save the session as Login demo, then replay it and watch both requests answered instantly with no dialog">
</p>
<p align="center"><em>Record two picks, save, replay: the same answers come back in order, tagged REPLAY.</em></p>

## Packages

<p align="center">
  <img src="https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/readme/packages.svg" width="100%" alt="Package map: the flutter_fixtures meta-package bundles core, dio and ui; sqflite and recorder are opt-in packages that build on core.">
</p>

| Package | | What it adds |
| --- | --- | --- |
| [`flutter_fixtures`](https://pub.dev/packages/flutter_fixtures) | [![pub](https://img.shields.io/pub/v/flutter_fixtures.svg)](https://pub.dev/packages/flutter_fixtures) | Core + Dio + UI in one dependency |
| [`flutter_fixtures_core`](https://pub.dev/packages/flutter_fixtures_core) | [![pub](https://img.shields.io/pub/v/flutter_fixtures_core.svg)](https://pub.dev/packages/flutter_fixtures_core) | Models, fixture sources, selection flow, OpenAPI, the recorder seam |
| [`flutter_fixtures_dio`](https://pub.dev/packages/flutter_fixtures_dio) | [![pub](https://img.shields.io/pub/v/flutter_fixtures_dio.svg)](https://pub.dev/packages/flutter_fixtures_dio) | `FixturesInterceptor` and `RecorderInterceptor` for Dio |
| [`flutter_fixtures_ui`](https://pub.dev/packages/flutter_fixtures_ui) | [![pub](https://img.shields.io/pub/v/flutter_fixtures_ui.svg)](https://pub.dev/packages/flutter_fixtures_ui) | The pick dialog |
| [`flutter_fixtures_sqflite`](https://pub.dev/packages/flutter_fixtures_sqflite) | [![pub](https://img.shields.io/pub/v/flutter_fixtures_sqflite.svg)](https://pub.dev/packages/flutter_fixtures_sqflite) | `DatabaseAdapter` with real, fixture and recording implementations |
| [`flutter_fixtures_recorder`](https://pub.dev/packages/flutter_fixtures_recorder) | [![pub](https://img.shields.io/pub/v/flutter_fixtures_recorder.svg)](https://pub.dev/packages/flutter_fixtures_recorder) | Record & replay engine, toolbar and sessions sheet |

Pick only what you need:

```yaml
dependencies:
  flutter_fixtures_core: ^0.4.0     # always
  flutter_fixtures_dio: ^0.4.0      # HTTP via Dio
  flutter_fixtures_ui: ^0.5.0       # the pick dialog
  flutter_fixtures_sqflite: ^0.4.0  # SQLite
  flutter_fixtures_recorder: ^0.5.0 # record & replay
```

To support another data source, depend on core alone: every domain shares one `FixtureSource<TRequest>` seam, file-backed sources reuse `FixtureFileSource` with their own naming convention, and a `FixturePipeline` drives it. The [core package](https://pub.dev/packages/flutter_fixtures_core) walks through a custom source, and a custom selector UI is one method:

```dart
class MySelectorView implements DataSelectorView {
  @override
  Future<FixtureChoice?> pick(FixtureCollection fixture) async {
    // show your UI; return the choice, or null if cancelled
  }
}
```

## Example app

The [example](https://github.com/brotoo25/flutter_fixtures/tree/main/example) has four tabs: Basic, Advanced (query wildcards and OpenAPI), SQLite, and Recorder.

```bash
cd example && flutter run
```

## Roadmap

<details>
<summary>What exists and what is planned</summary>

**HTTP clients**
- [x] Dio
- [ ] http package
- [ ] Chopper
- [ ] Retrofit
- [ ] GraphQL

**Database providers**
- [x] SQLite (sqflite)
- [ ] Hive
- [ ] Isar
- [ ] ObjectBox
- [ ] Realm

**UI selectors**
- [x] Dialog
- [ ] Bottom sheet
- [ ] Dropdown
- [ ] Notification with actions
- [ ] Sidebar panel

**Other**
- [x] OpenAPI-driven fixtures
- [x] Response delay simulation
- [x] Record & replay
- [ ] Fixture validation
- [ ] Network condition simulation

Want to take one? Open an issue first so we can agree on the approach.

</details>

## Development

The repository is a Dart workspace managed with Melos. Setup and the test, format and analyze commands are in the [repository README](https://github.com/brotoo25/flutter_fixtures#development).

## Contributing

Contributions are welcome on [GitHub](https://github.com/brotoo25/flutter_fixtures). Read [CONTRIBUTING.md](https://github.com/brotoo25/flutter_fixtures/blob/main/CONTRIBUTING.md), then open a pull request. For a new implementation from the roadmap, open an issue first to discuss the approach.

## Support

If this library saves you time, consider supporting its development.

<a href="https://www.buymeacoffee.com/broto" target="_blank"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="50"></a>

## License

MIT. See [LICENSE](https://github.com/brotoo25/flutter_fixtures/blob/main/LICENSE).
