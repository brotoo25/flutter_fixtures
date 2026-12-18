<h1 align="center">
  <picture>
    <source media="(prefers-reduced-motion: no-preference)" srcset="https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/readme/login-retry.gif">
    <img src="https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/readme/login-retry.svg" width="100%" alt="Flutter Fixtures — record a 400 and a 200 for POST /login, then replay both in order">
  </picture>
</h1>

<p align="center">
  <a href="https://github.com/brotoo25/flutter_fixtures/actions/workflows/ci.yml"><img src="https://github.com/brotoo25/flutter_fixtures/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <a href="https://pub.dev/packages/flutter_fixtures"><img src="https://img.shields.io/pub/v/flutter_fixtures.svg" alt="Latest version on pub.dev"></a>
  <a href="https://github.com/brotoo25/flutter_fixtures/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT license"></a>
  <a href="https://www.buymeacoffee.com/broto"><img src="https://img.shields.io/badge/Buy%20Me%20a%20Coffee-FFDD00?logo=buymeacoffee&amp;logoColor=black" alt="Buy Me a Coffee"></a>
</p>

**Flutter Fixtures** lets you control what an API call, database query or local read returns. Build a screen before the API is ready, demo it offline or turn a bug report into a repeatable test. The starter includes Dio. Separate adapters cover `package:http`, sqflite and Hive Community Edition.

[Quick start](#quick-start) · [AI agents](#ai-agents-and-repeatable-tests) · [Architecture](#how-the-pieces-fit-together) · [Record and replay](#record-and-replay) · [Packages](#packages-and-roadmap) · [pub.dev](https://pub.dev/packages/flutter_fixtures)

## One request, two answers

Does a login error disappear after a successful retry? Choose **400** for the first `POST /login` and **200** for the second. Record those choices once, then replay both answers without a dialog.

<p align="center">
  <img src="https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/readme/picker.png" width="336" alt="The example app's login picker with Failure 400 selected and Remember unchecked">
  &nbsp;
  <img src="https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/readme/replay.png" width="336" alt="The Recorder tab shows two completed requests and the same 400 and 200 for recording and replay, newest first">
</p>

**Try it in the [example app](https://github.com/brotoo25/flutter_fixtures/tree/main/example)**

1. From the repository root, run `cd example`, `flutter pub get` and `flutter run`.
2. Open **Recorder** and start recording. Tap **POST /login**, choose **Failure**, then repeat with **Success**. Leave **Remember** off.
3. Stop and save. Select the recording in **Sessions** and tap **POST /login** twice. The log marks both responses **REPLAY**.

## Quick start

Use a **fixture** for a prepared answer or a **session** for a sequence of recorded requests and responses. Both examples start with the same packages.

```sh
flutter pub add dio flutter_fixtures
```

<details>
<summary><strong>Serve a fixed response from a JSON file</strong></summary>

Create `assets/fixtures/POST_login.json` and list `assets/fixtures/` under `flutter.assets` in `pubspec.yaml`. The filename combines the method and path.

```json
{
  "description": "Login",
  "values": [
    {
      "identifier": "Success",
      "description": "Known account",
      "status": 200,
      "data": { "username": "sam" }
    }
  ]
}
```

Call `useFixtures(dio)` when creating your test or development client. The interceptor looks for fixtures for **every request** on that client.

```dart
import 'package:dio/dio.dart';
import 'package:flutter_fixtures/flutter_fixtures.dart';

void useFixtures(Dio dio) {
  final pipeline = FixturePipeline(
    source: HttpFileFixtureSource(),
    selector: DataSelectorType.defaultValue,
  );
  dio.interceptors.add(FixturesInterceptor(pipeline: pipeline));
}
```

Each `POST /login` now returns the same account. See the [login fixture](https://github.com/brotoo25/flutter_fixtures/blob/main/example/assets/fixtures/POST_login.json) for multiple answers and the [Basic example](https://github.com/brotoo25/flutter_fixtures/blob/main/example/lib/basic_example.dart) for the dialog.

</details>

<details>
<summary><strong>Replay the login retry in a Flutter test</strong></summary>

Add the recorder to the project and save the [sample session](https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/readme/login-retry.json) as `test/login-retry.json`.

```sh
flutter pub add flutter_fixtures_recorder
```

Save this as `test/login_test.dart`. Dio treats the replayed 400 as an error under its default status policy.

```dart
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_fixtures/flutter_fixtures.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('login fails once and succeeds on retry', () async {
    final saved = await File('test/login-retry.json').readAsString();
    final recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
    addTearDown(recorder.dispose);
    recorder.startReplayOf(RecordingSession.fromJson(jsonDecode(saved)));

    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    addTearDown(dio.close);
    dio.interceptors.add(
      RecorderInterceptor(
        recorder: recorder,
        onReplayMiss: ReplayMissBehavior.reject,
      ),
    );

    final badLogin = isA<DioException>().having(
      (error) => error.response?.statusCode,
      'status',
      400,
    );
    await expectLater(dio.post('/login'), throwsA(badLogin));

    final retry = await dio.post('/login');
    expect(retry.statusCode, 200);
    expect(retry.data['username'], 'sam');
  });
}
```

Run `flutter test test/login_test.dart`. The test verifies both responses without a device or server. To check the screen itself, pass this client to your sign-in code in a widget or integration test.

</details>

<a name="headless-use-tests-ci-and-ai-agents"></a>

## AI agents and repeatable tests

**Start with the first screen.** Ask the agent building sign-in to inject a client into the repository and write a retry test. When someone changes navigation months later, the same test can catch a regression without anyone resetting an account or writing another mock.

- **Reuse existing scenarios.** Check the app's fixtures, saved sessions and tests first.
- **Test what the user sees.** The session supplies data. A widget or integration test drives the screen and checks the result.
- **Keep the test and sanitized data together.** Run them in CI with default answers or strict replay. Keep a live integration check for changes to the service.

**Example task for an agent**

> Reuse the [login retry session](https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/readme/login-retry.json). Submit the form and check that the error appears. Retry and verify that the error clears and the home screen opens. Fail on unexpected requests. Run the test and keep it in the suite.

## How the pieces fit together

Configure an **adapter** where you create the client or repository. It translates each request and returns the type your app expects, so the same screen works with live data, fixtures or a recording.

![An adapter connects the app to live data or a fixture pipeline. The pipeline uses a fixture source. The recorder and picker are optional.](https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/readme/interfaces.svg)

### Connect a data source

The built-in adapters use `FixturePipeline<T>` to select an answer. Each supplies its own request type `T`.

| Adapter | How it works |
| --- | --- |
| **Dio** | `FixturesInterceptor` converts the HTTP method and URI to an `HttpFixtureRequest`. A missing fixture produces a `DioException`. |
| **`package:http`** | Inject a [`FixtureHttpClient`](https://github.com/brotoo25/flutter_fixtures/blob/main/example/lib/http_example.dart) wherever you use an `http.Client`. It throws a typed `FixtureMiss` if the pipeline cannot serve a request. |
| **sqflite** | Give your repository a `DatabaseAdapter`. Swap `RealDatabaseAdapter` for [`FixtureDatabaseAdapter`](https://github.com/brotoo25/flutter_fixtures/blob/main/example/lib/sqflite_example.dart) to answer a `SqfliteQuery` from fixtures. A missing read fixture returns an empty list. |
| **Hive CE** | Give your repository a `HiveBoxAdapter<T>`. Swap `RealHiveBoxAdapter` for [`FixtureHiveBoxAdapter`](https://github.com/brotoo25/flutter_fixtures/blob/main/example/lib/hive_ce_example.dart) and await reads so a picker can open. Missing `get` fixtures return the supplied default or `null`. |

**Using `package:http`?** Add [`flutter_fixtures_http`](https://github.com/brotoo25/flutter_fixtures/tree/main/packages/flutter_fixtures_http) and `flutter_fixtures_core` to reuse the same JSON files and OpenAPI definitions. In the example app, open **Basic → Try package:http**.

**SharedPreferences and caches.** Wrap a read in your own adapter. Pass the key `hasSeenWelcome` to a `FixturePipeline<String>` and return `false` to see onboarding again without clearing the device.

### Choose where answers come from

**The first matching source wins.** Each `FixtureSource<T>` can find a collection of answers with `resolve` and load the chosen payload with `data`.

Put `HttpFileFixtureSource` before `OpenApiFixtureSource` to cover a rare login failure in JSON. The [OpenAPI 3.x spec](https://github.com/brotoo25/flutter_fixtures/blob/main/example/assets/fixtures/openapi.json) supplies examples or schema-based samples for the other endpoints. For custom requests, give `FixtureFileSource<T>` a filename convention to reuse the JSON reader.

### Choose what people see

- **Design reviews and QA.** Use `DataSelectorType.pick` with `FixturesDialogView` to switch between an empty inbox and a full one. Add a delay to check the loading state.
- **Your own UI.** Implement `DataSelectorView.pick` to present a bottom sheet, side panel or another control. Return a `FixtureChoice` with the chosen document and whether to remember it, or `null` on cancellation.
- **Tests and demos.** Use `DataSelectorType.defaultValue` with `"default": true` on one answer. A single answer is automatic. For exploratory runs, `DataSelectorType.random` varies the result.

The pipeline handles delays and remembered choices for its lifetime. You can replace the picker without changing your fixtures or adapters.

## Record and replay

A successful login opens the wrong screen. Was it the server response, a stale profile row or a saved preference? Share one `FixtureRecorder` across adapters to capture all three in the same session.

![One session holds two Dio responses, a sqflite profile row and a welcome preference read through a custom wrapper.](https://raw.githubusercontent.com/brotoo25/flutter_fixtures/main/docs/readme/session.svg)

Core's `TrafficRecorder` interface lets each adapter ask how to handle a request (`decide`) and capture the result (`record`). The recorder package manages sessions and playback.

- **Dio** can capture live responses or fixture choices. Register `RecorderInterceptor` before `FixturesInterceptor` to capture picks and let replay answer before the dialog opens.
- **`package:http`** uses `RecorderHttpClient(inner: client, recorder: recorder)` around a real or fixture client. It shares HTTP sessions with Dio. When using `send`, read the response stream to completion before stopping the recording.
- **sqflite** uses `RecorderDatabaseAdapter` around a real or fixture adapter. Replaying an insert returns the recorded row ID without writing to the database.
- **Hive CE** uses `RecorderHiveBoxAdapter` around a real or fixture box. Replay matches the box name, operation and arguments, keeping integer and string keys distinct. Replaying `add` returns the saved key without writing.
- **Custom adapters** can wrap a preference read or other single call with `TrafficRecorder.run`. Supply the request description and live call. Use `encode` and `decode` to convert typed results to and from JSON.

### Save a session and play it back

Use `RecorderToolbar` and the sessions sheet, build [your own controls](https://github.com/brotoo25/flutter_fixtures/blob/main/example/lib/recorder_example.dart) or run [a headless test](https://github.com/brotoo25/flutter_fixtures/blob/main/packages/flutter_fixtures_dio/test/readme_headless_recipes_test.dart).

1. Call `startRecording()` and exercise the flow.
2. Await `stopRecording(name: 'Login retry')` to save it.
3. Load it with `startReplay(id)` or pass a session directly to `startReplayOf(session)`.

**Each request key has its own sequence.** A profile read can happen between the login attempts without consuming either answer. The default key combines source, operation and target. HTTP uses the method and path with sorted query parameters, ignoring host and body. SQLite includes statement arguments. Override `keyOf` for custom matching.

> **For offline tests, reject replay misses.** A third login attempt has no recorded answer left. Dio, `package:http` and sqflite forward misses by default. Hive CE rejects them. Set `onReplayMiss: ReplayMissBehavior.reject` on recording adapters and `onMiss: ReplayMissBehavior.reject` on custom `run` calls.

Store sessions in memory, save JSON to disk where supported, or implement `RecordingSessionStore`. Use test data and remove credentials, tokens and personal information before sharing recordings.

## Packages and roadmap

[`flutter_fixtures`](https://pub.dev/packages/flutter_fixtures) bundles [core](https://pub.dev/packages/flutter_fixtures_core), [Dio](https://pub.dev/packages/flutter_fixtures_dio) and the [dialog](https://pub.dev/packages/flutter_fixtures_ui). Install them separately if you only need part of the library. The [`package:http` adapter](https://github.com/brotoo25/flutter_fixtures/tree/main/packages/flutter_fixtures_http) is a separate package. Add [`flutter_fixtures_sqflite`](https://pub.dev/packages/flutter_fixtures_sqflite) for SQLite or [`flutter_fixtures_recorder`](https://pub.dev/packages/flutter_fixtures_recorder) for sessions.

For typed Hive Community Edition boxes, add [`flutter_fixtures_hive_ce`](https://github.com/brotoo25/flutter_fixtures/tree/main/packages/flutter_fixtures_hive_ce). Run `flutter run -t lib/hive_ce_example.dart` from `example/` to switch between fixtures and an in-memory Hive CE box.

| Minimum SDKs | Packages |
| --- | --- |
| Flutter 3.44 · Dart 3.12 | Starter package, dialog and recorder |
| Flutter 3.27 · Dart 3.6 | Core, Dio, `package:http`, sqflite and Hive CE |

**Planned integrations** include Chopper, Retrofit, GraphQL, Isar, ObjectBox and Realm. SharedPreferences is an example of a custom integration you can build today.

[Run the example](https://github.com/brotoo25/flutter_fixtures/tree/main/example) · [Contribute](https://github.com/brotoo25/flutter_fixtures/blob/main/CONTRIBUTING.md) · [Report an issue](https://github.com/brotoo25/flutter_fixtures/issues) · [Support the project](https://www.buymeacoffee.com/broto) · [MIT license](https://github.com/brotoo25/flutter_fixtures/blob/main/LICENSE)
