# Changelog

## 0.5.2

* Scope streamed response capture to the recording that requested it.
  Idle requests and forwarded replay misses can pass through unbuffered.
* Allow a failed upload to return its replay hit for a retry while preserving
  concurrent hits and their order.

## 0.5.1

* `FixtureRecorder.decide` now signals when recording is active so
  `TrafficRecorder.run` can check arguments before live writes.

## 0.5.0

* **BREAKING**: requires Flutter 3.44 (Dart 3.12). The toolbar, the save
  dialog and the sessions sheet are now built with `package:material_ui`, the
  replacement for `package:flutter/material.dart`, which Flutter 3.50
  deprecates.

* The UI works in apps built on either Material library. In an app built on
  `material_ui` it uses the app's theme and localizations, and
  `stopRecordingWithPrompt` reports through the app's `ScaffoldMessenger` as
  before. In an app still on `package:flutter/material.dart` it cannot see
  those, so it uses the default Material theme, following the platform
  brightness, and shows its messages in a small notice at the bottom of the
  screen instead of a snackbar.

## 0.4.0

* Fix: a replay hit decided while widgets were building — a database query
  started from `initState`, with the toolbar elsewhere in the tree — threw
  "setState() or markNeedsBuild() called during build". Replay hits now
  notify listeners in a microtask; hits decided in the same turn share one
  notification. `replayedCount` and `replayServeOrder` still update
  immediately.

* `FileRecordingSessionStore.list` reads only the head of each session file
  instead of parsing every recorded payload. Session files now carry an
  `interactionCount` field ahead of `interactions`; files written by
  earlier versions still list (they are parsed in full) and still load.
  Listing ten sessions totalling 15 MB went from 121 ms to 9 ms.

* `SessionReplay.serveOrder` is a read-only live view instead of a copy
  made on every read.

* The package also re-exports `RecordedSources` and the
  `TrafficRecorder.run` extension from core.

* Update to `flutter_fixtures_core` 0.4.0.

## 0.3.0

* Version aligned with the rest of the Flutter Fixtures packages. No functional changes since 0.1.0.

## 0.1.0

* Initial release: record real request/response traffic from any data source and replay it later, in order.
* Source-agnostic domain: `RecordedRequest` (source + operation + target) describes requests from any adapter, and one session can hold several sources at once.
* `FixtureRecorder` controller with idle / recording / replaying modes; `decide` returns a sealed `ReplayDecision` (`Replayed` / `ForwardToSource` / `RejectRequest`) so adapters only render decisions, never re-implement replay choreography.
* Replay serves each recording exactly once, in recorded order per request key; an exhausted key is a miss, so the end of a session's scope is explicit (with `forward`, traffic returns to the real source — or to the fixtures picker when composed with `FixturesInterceptor`). `restartReplay` rewinds for another pass.
* `RecordingSessionStore` persistence seam with file and in-memory implementations; `list` returns lightweight `RecordingSessionSummary` values, and `sessionStoreForDirectory` picks files where possible and memory on web, resolving the directory lazily so recorders construct synchronously. Persistent saves reject unencodable responses loudly.
* A save the store rejects loses nothing: the recorder returns to recording with every captured interaction, the error propagates, and `stopRecordingWithPrompt` reports it in a snackbar so the user can retry or discard.
* Replay progress is observable: the recorder notifies on every replayed hit and exposes `replayedCount` / `replayServeOrder` (`SessionReplay.servedCount` / `serveOrder`), so timelines read the engine instead of mirroring it. The stop-recording notification fires once the session is saved.
* Built-in UI tools: `RecorderToolbar`, `stopRecordingWithPrompt` (the toolbar's save-or-discard flow, reusable from custom surfaces), and the recorded-sessions sheet (deleting the session being replayed stops the replay).
* Source adapters ship in the transport packages against core's thin `TrafficRecorder` seam: `RecorderInterceptor` (flutter_fixtures_dio) and `RecorderDatabaseAdapter` (flutter_fixtures_sqflite).
