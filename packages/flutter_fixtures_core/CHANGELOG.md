# Changelog

## 0.4.2

* Support optional HTTP response `headers` on fixture documents and share
  origin stamps between Dio and package:http through `HttpFixtureHeaders`.
  OpenAPI fixtures keep their selected response content type.
* Share `recordedHttpBodyBytes` across HTTP adapters to restore response
  bytes while honoring edits to saved sessions.
* Add `ForwardToSource.shouldCapture` so streaming adapters can skip
  collecting bytes when a recorder does not need the response.
* Add an optional `Replayed.release` callback for failed uploads.

## 0.4.1

* `TrafficRecorder.run` accepts an optional `encode` callback for typed
  results. It runs only during capture and pairs with `decode` on replay.
* Added `RecordedSources.hiveCe` for Hive Community Edition boxes.
* `TrafficRecorder.run(preflight: true)` uses `ForwardToSource.capture` to
  check arguments before dispatch. Existing callers still capture on return.

## 0.4.0

* **BREAKING**: `FixtureSources` and `HttpFixtureSources` are removed.
  `FixturePipeline` consults several sources itself: replace
  `source: HttpFixtureSources([a, b])` with `sources: [a, b]`. A single
  source is still `source: a`, and `pipeline.source` is now
  `pipeline.sources`. Sources no longer have to hand out their own document
  instances.

* **BREAKING**: fixture files for a request with query values are tried
  most specific first — values (`GET_search_2_test.json`), then
  `GET_search_*_*.json`, then `GET_search_{{page}}_{{q}}.json`, then the
  query-less `GET_search.json`. The query-less file used to be tried first
  and shadowed the others.

* Prefer `{{key}}` placeholders over `*` in fixture file names: `*` is not a
  legal file-name character on Windows. Existing `*` files still match.

* A fixture document can state its HTTP status explicitly: `"status": 200`
  in a fixture file, `statusCode:` on `FixtureDocument`. A 3-digit code at
  the start of the description still works when no status is given.
  `OpenApiFixtureSource` sets the status on the documents it builds.

* `DataSelectorType.defaultValue` on a collection with no default document
  throws a `StateError` that names the collection (it used to say only
  "No element").

* `OpenApiFixtureSource` indexes the spec once when it loads, and concurrent
  first requests share one load instead of each loading the spec.

* A zero `delay` no longer waits for a timer before a response is served.

* Minimum Flutter is stated as 3.27, which the Dart 3.6 constraint already
  required.

## 0.3.1

* `TrafficRecorder.run` (an extension on the seam) owns the record-and-replay
  choreography for call/return sources — lazy description, decide, replay
  through `decode`, rejection via `reject`, live call then record — so a
  custom adapter is a description plus its live call. `RecordedSources`
  names the built-in source strings (`http`, `sqlite`).

* **BREAKING**: the Selection Flow is now the `FixturePipeline<TRequest>`
  module — one object owning source, strategy, view, delay and Selection
  Memory behind a single `serve(request)`. The `FixtureSelector` mixin is
  gone; memory is scoped to the pipeline instance you build (once, for the
  lifetime you want choices remembered) instead of to whichever adapter
  mixed the flow in. `FixtureMiss` (`FixtureNotFound` / `FixtureEmpty` /
  `FixtureCancelled`) is a throwable outcome carrying its own message, so
  adapters raise the case itself and consumers never parse error text.

* **BREAKING**: delays are plain `Duration`s. `DataSelectorDelay` keeps the
  four presets (`instant`, `fast`, `moderate`, `slow`) as `Duration`
  constants; `DataSelectorDelay.custom(ms)`, `duration`, and `apply` are
  gone — pass any `Duration` directly.

* **BREAKING**: one fixture-source seam for every domain. `FixtureSource<TRequest>`
  is now the abstract seam (`resolve(request)` + `data(document)`), and
  `HttpFixtureSource` is an alias for `FixtureSource<HttpFixtureRequest>`.
  The composite is the generic `FixtureSources<TRequest>` (`HttpFixtureSources`
  aliases it for HTTP). The former concrete `FixtureSource` (fixture-file IO)
  is now `FixtureFileSource<TRequest>`, parameterized by the domain's naming
  convention; `HttpFileFixtureSource` extends it and exposes that convention
  as `HttpFileFixtureSource.candidateNames`.

## 0.3.0

* New thin record-and-replay seam: `TrafficRecorder` (`decide` + `record`)
  with its contract types — `RecordedRequest`, `RecordedInteraction`,
  sealed `ReplayDecision` (`Replayed` / `ForwardToSource` /
  `RejectRequest`), and `ReplayMissBehavior`. Transport packages implement
  capture/replay against this seam; the engine ships separately in
  `flutter_fixtures_recorder`. Both calls take builder functions invoked
  only when the recorder's mode needs them, so idle traffic costs nothing.
* `HttpFixtureRequest.canonicalTarget`: the escaped, sorted rendering of a
  request's identity, used as the record & replay match key — identical
  whichever HTTP client built the request.

* `HttpFixtureRequest.fromUri` is the canonical constructor: it owns HTTP
  request normalization (scheme and host dropped, the URL's query string
  merged into `queryParameters`), so sources see one shape and never
  compensate. Fixes fixture-file candidates for absolute request URLs,
  which previously came out as `GET_https:__host_path.json`.
* New `HttpFixtureSources`, an ordered composite that is itself an
  `HttpFixtureSource`: first source to resolve wins and alone provides the
  selected document's payload. Source precedence now lives (and is tested)
  in core instead of each HTTP adapter.
* `OpenApiFixtureSource` no longer strips schemes or query strings from
  request paths — that compensation moved behind `fromUri`; it keeps only
  the OpenAPI-specific `servers` base-path handling.

* New `FixtureSelector.serve` runs the whole fixture pipeline — find a
  collection, select a document, load its payload — and reports a
  `FixtureOutcome` (`FixtureNotFound` / `FixtureEmpty` / `FixtureCancelled`
  / `FixtureServed`). Adapters map outcomes to their own domain and error
  policy instead of each re-implementing the choreography.
* **BREAKING**: the `DataQuery` interface was removed. HTTP providers
  implement `HttpFixtureSource`; sqflite providers implement
  `SqfliteFixtureSource` (in `flutter_fixtures_sqflite`); custom domains
  define their own source seam and drive it with `FixtureSelector.serve`.

* **BREAKING**: `FixtureSelectionMemory` was removed; remembered choices
  live inside `FixtureSelector`, scoped to the mixing-in instance and keyed
  by the same collection signature as pick deduplication. Clear them with
  `clearRememberedSelectionFor` / `clearRememberedSelections` on the
  selector. The `@visibleForTesting FixtureSelector.clearPendingPicks` is
  gone with the static state that required it.

* New `HttpFixtureSource` seam: resolves an `HttpFixtureRequest` (method,
  path, query parameters) to a `FixtureCollection`. HTTP adapters consult an
  ordered list of sources; the first that resolves wins. Sources build model
  objects directly, so the fixture wire format lives only in
  `FixtureCollection.fromJson` / `FixtureDocument.fromJson` and document
  invariants are enforced at construction.
* New `HttpFileFixtureSource` implements the seam over fixture files,
  owning the HTTP file naming convention (moved from `DioDataQuery`).
* New `OpenApiFixtureSource` implements the seam over an OpenAPI 3.x JSON
  document: operation docs name the collection, and each response's status,
  description, and payload examples (or a schema-generated sample) become
  selectable documents.

## 0.2.0

* **BREAKING**: `DataSelectorView.pick` now returns `FixtureChoice?` (the chosen document plus a remember flag); `null` means the user cancelled.
* **BREAKING**: `DataSelectorType` is now a plain enum (`pick`, `defaultValue`, `random`) instead of a sealed class hierarchy.
* **BREAKING**: `FixtureDocument` rejects documents declaring both `data` and `dataPath`; invalid fixtures now fail at parse time.
* `FixtureSelector` owns the full selection flow: it writes selection memory, deduplicates concurrent picks for the same collection, and propagates cancel as `null`.
* New `FixtureSource` concentrates fixture-file IO (candidate resolution, JSON decoding, payload loading) behind the new `FixtureAssetLoader` seam.
* New `FixtureDocument.statusCode` exposes the leading 3-digit code of the description as a typed field.
* New `FixtureCollection.fromJson` / `FixtureDocument.fromJson` own the fixture wire format.

## 0.1.3

* Support JSON arrays as response data in `DataQuery`.

## 0.1.2 Response Delay

  * Add `DataSelectorDelay` class to simulate response delays.
  * Add delay to `FixtureSelector.select` method.

## 0.1.1 Selection Memory

* Add in-memory selection memory to remember user choices for fixture collections.
* Add `FixtureSelectionMemory` class to manage remembered selections.
* Auto-select single option when using Pick selector.

## 0.1.0 - First Minor Release

* Updated all packages to version 0.1.0
* Renamed `Fixture` mixin to `FixtureSelector` for better clarity
* Improved documentation across all packages
* Added comprehensive CONTRIBUTING.md guide
* Added MIT License
* Updated GitHub repository references to brotoo25/flutter_fixtures

## 0.0.1 - Initial Release

* Initial release of Flutter Fixtures
* Restructured as a workspace with multiple packages:
  * flutter_fixtures_core: Core interfaces and domain models
  * flutter_fixtures_dio: Dio implementation
  * flutter_fixtures_ui: UI components
  * flutter_fixtures: Meta-package that depends on all the above
* Support for Dio HTTP client
* Three fixture selection modes: Random, Default, and Pick
* Dialog-based UI for user selection
* Example app demonstrating basic and advanced usage
