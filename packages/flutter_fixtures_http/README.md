# Flutter Fixtures for package:http

Inject an `http.Client` that answers from JSON files or an OpenAPI spec.
Wrap that client or a real client to record a session and replay it offline.
The adapter works with Flutter 3.27 and Dart 3.6 or later. The picker and
recorder are optional and require Flutter 3.44 and Dart 3.12.

## Serve fixtures

Add the packages you import directly.

```yaml
dependencies:
  http: ^1.6.0
  flutter_fixtures_core: ^0.4.2
  flutter_fixtures_http: ^0.1.0

flutter:
  assets:
    - assets/fixtures/
```

Create `assets/fixtures/GET_users.json`.

```json
{
  "description": "Users",
  "values": [
    {
      "identifier": "team",
      "description": "Current team",
      "status": 200,
      "default": true,
      "data": [{ "name": "Sam" }]
    },
    {
      "identifier": "busy",
      "description": "429 Too many requests",
      "headers": { "Retry-After": "30" },
      "data": { "message": "Try again later" }
    }
  ]
}
```

Use an injected client in the code that makes the request. Top-level calls
such as `http.get` create their own client and bypass the injected one.

```dart
import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:flutter_fixtures_http/flutter_fixtures_http.dart';
import 'package:http/http.dart' as http;

class UsersApi {
  const UsersApi(this.client);
  final http.Client client;

  Future<http.Response> users() => client.get(Uri.https('api.test', '/users'));
}

http.Client fixtureClient() => FixtureHttpClient(
  pipeline: FixturePipeline(
    source: HttpFileFixtureSource(),
    selector: DataSelectorType.defaultValue,
  ),
);

Future<void> demo() async {
  final client = fixtureClient();
  try {
    final response = await UsersApi(client).users();
    print(response.body); // [{"name":"Sam"}]
  } finally {
    client.close();
  }
}
```

In production pass `http.Client()` to the same `UsersApi`. In a Flutter test,
initialize `TestWidgetsFlutterBinding.ensureInitialized()` to read bundled
assets or inject a `FixtureAssetLoader` for in-memory tests.

### Use a picker and an OpenAPI fallback

Add `flutter_fixtures_ui: ^0.5.0` and import
`package:flutter_fixtures_ui/flutter_fixtures_ui.dart` for the dialog.
With a bundled spec and a widget's `context`, build this pipeline once
and pass it to `FixtureHttpClient(pipeline: pipeline)`.

```dart
final pipeline = FixturePipeline<HttpFixtureRequest>(
  sources: [
    HttpFileFixtureSource(),
    OpenApiFixtureSource(specPath: 'assets/fixtures/openapi.json'),
  ],
  selector: DataSelectorType.pick,
  view: FixturesDialogView(contextProvider: () => context),
  delay: DataSelectorDelay.moderate,
);
```

Insert your own `HttpFixtureSource` anywhere in the list. The first source to
resolve a collection also loads the payload. File lookup tries query-specific
names before the path alone. For example, `GET /users?page=2` can use
`GET_users_2.json`, `GET_users_{{page}}.json` or `GET_users.json`.
An external `dataPath` points to JSON relative to the fixture folder.
Declare any nested asset folders in `pubspec.yaml` too.

The pipeline remembers selections until you call
`pipeline.clearRememberedSelections()` or replace it. A single answer is
automatic. Use `DataSelectorType.random` for exploratory runs.

## Record and replay

Add `flutter_fixtures_recorder: ^0.5.2` and import
`package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart`.
This example reuses the client and API above.

```dart
Future<void> recordAndReplay() async {
  final recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
  final client = RecorderHttpClient(
    inner: fixtureClient(), // Or http.Client() to record a real service.
    recorder: recorder,
    onReplayMiss: ReplayMissBehavior.reject,
  );
  final api = UsersApi(client);
  try {
    recorder.startRecording();
    await api.users();
    final saved = await recorder.stopRecording(name: 'Team');
    await recorder.startReplay(saved!.id);
    final response = await api.users();
    assert(HttpResponseOrigin.of(response) is HttpReplayOrigin);
  } finally {
    client.close();
    recorder.dispose();
  }
}
```

For persistence use `FileRecordingSessionStore(directoryPath)` on platforms
with a file system, or `sessionStoreForDirectory` for a memory fallback on
web. Treat sessions as sensitive, including headers, redirect URLs and
request bodies. Replay respects edits to the response `body`. When redacting
a response, also remove `bodyBase64` if present. It holds the original bytes
to preserve details such as JSON whitespace. Inspect files before sharing.

- A replay hit skips the inner client and picker. Each recorded answer is
  consumed once. If an upload fails, `FixtureRecorder` makes that answer
  available again. The default policy forwards misses to the inner client,
  which can reach a live service. Set `ReplayMissBehavior.reject` to throw
  `HttpReplayMiss` (an `http.ClientException`) instead.
- Dio and package:http use the same key, `http METHOD /path?sorted=query`.
  Host and request body are ignored by default. JSON, text, empty and byte
  responses can be shared. Dio applies its own status validation on replay.
  Dio can also replay a captured response as plain text, bytes or a stream.
  Use `ResponseType.bytes` for downloads. By default Dio reads non-JSON
  responses such as newline-delimited JSON as text.
  For an empty HTTP response, Dio replay supplies `null` in JSON mode to
  support typed calls like `get<Map>()`. Use `get<String>()` for an empty
  string. Live Dio can return an empty string for an untyped non-JSON call.
  For older Dio recordings, package:http treats an unmarked list as JSON
  unless a binary content type such as `image/png` indicates a download.
  If the original content type was missing, mark downloads with
  `"bodyEncoding": "bytes"`. Older sessions did not
  distinguish raw JSON text from decoded strings. Dio plain replay keeps
  those strings unchanged. For package:http, mark raw JSON in those sessions
  with `"bodyEncoding": "text"` so it is sent verbatim.
- Use one recorder for both HTTP adapters and sqflite. Closing the wrapper
  closes its inner client once and leaves the recorder to its owner. Pass
  `closeInner: false` to borrow a shared client.

## Responses and streams

- `get`, `post`, `put`, `patch`, `delete`, `head` and `send` return HTTP error
  statuses normally. `read` and `readBytes` throw for status 400 or higher.
  A fixture needs a numeric `status` or a description starting with a
  three-digit code. An invalid status throws `FormatException`.
- Objects, arrays, numbers and booleans become JSON. Strings become text
  unless the fixture declares a JSON content type, which quotes the string.
  Null and omitted payloads produce an empty body. A custom source can
  return `Uint8List` for bytes. In a file use an array of byte values with
  `"headers": {"content-type": "application/octet-stream"}`.
- `HttpResponseOrigin.of(response)` works on both buffered and streamed
  responses. It returns `HttpFixtureOrigin` with the document identifier and
  optional path, `HttpReplayOrigin` with the capture time, or `HttpLiveOrigin`.
- `FixtureHttpClient` throws `FixtureNotFound`, `FixtureEmpty` or
  `FixtureCancelled` directly. It never falls back to the network. Check
  the asset declaration, method and path if a file is missing.
- Send each request once. Forwarded requests go straight to the inner
  client. Streamed and multipart uploads omit the informational request
  payload. For `send`, read the response stream once, for example with
  `await http.Response.fromStream(response)`, before stopping the recorder.
  Capture buffers a copy in memory as chunks arrive. Only completed streams
  are saved. Replay reproduces the bytes in one chunk.

Run the [example app](https://github.com/brotoo25/flutter_fixtures/blob/main/example/lib/http_example.dart)
and open **Basic → Try package:http** to record a login and replay it
without reopening the picker.
