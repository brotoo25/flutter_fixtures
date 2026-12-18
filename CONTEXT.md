# Domain Glossary

The vocabulary of the `flutter_fixtures` workspace. Code, docs, and reviews
should use these terms exactly.

## Fixture Collection

The set of possible responses for one request, parsed from a fixture file.
Carries a description and a list of **Fixture Documents**. Wire format:
`{"description": ..., "values": [...]}` — note the JSON key is `values`,
the Dart field is `items`.

## Fixture Document

One possible response inside a collection: an identifier, a human-readable
description, an optional default marker, and a payload. The payload is
either inline (`data`) or an external file reference (`dataPath`) — never
both; the constructor enforces this. For HTTP fixtures the typed
`statusCode` field carries the response status: set explicitly (`status`
in the wire format), or read from a 3-digit code at the start of the
description. Optional `headers` provide string-valued HTTP response
headers. `HttpFixtureHeaders` owns the reserved origin stamps for both
HTTP adapters.

## Fixture Outcome

The result of serving one request through the **Fixture Pipeline**
(`FixtureOutcome`): served (`FixtureServed`, the selected Fixture Document
plus its payload) or a **Fixture Miss**. Adapters map outcomes to their
own domain and error policy — the choreography itself lives in one place.

## Fixture Miss

A request the pipeline could not serve (`FixtureMiss`): not found, empty,
or cancelled. A miss is both an outcome and an `Exception` carrying its
own message, so an adapter that fails on a miss throws (or wraps) the
outcome itself and consumers branch on the case — `FixtureCancelled` —
never on message text. `FixtureHttpClient` throws the miss directly.
The Dio adapter rejects with the miss as the
`DioException.error`; the sqflite adapter degrades not-found and empty to
the operation's default and throws only on cancel.

## Sqflite Fixture Source

The sqflite-typed **Fixture Source** (`SqfliteFixtureSource`, an alias for
`FixtureSource<SqfliteQuery>`): `resolve` takes a statement and returns a
Fixture Collection, or `null` when the source has none. The built-in
adapter is `SqfliteFileFixtureSource` — core's file source with the sqflite
naming convention.

Statement identity is one model: `SqfliteQuery` carries every field a
`DatabaseAdapter` operation takes, with two projections —
`fixtureCandidates` (deliberately lossy fixture-file names, so one
fixture serves a family of statements) and `recordingTarget` (total
canonical JSON for record & replay, so differing arguments never match).

## Hive CE Box Adapter

The repository interface for a normal Hive Community Edition box
(`HiveBoxAdapter<T>`). Data calls return futures so a fixture can wait for
a pick. `RealHiveBoxAdapter` reads the native box synchronously and awaits
writes. `FixtureHiveBoxAdapter` uses a Fixture Pipeline for every call.
Missing or empty collections give empty-box defaults. Cancellation throws
`FixtureCancelled`. Fixture writes simulate results without storing data.

`HiveRequest<T>` describes one box operation. `HiveFixtureSource` accepts
requests across value types. `HiveFileFixtureSource` uses `fixtureCandidates`
for key- or index-specific files followed by the operation and box file.
`RecorderHiveBoxAdapter` wraps either adapter with `TrafficRecorder.run`.
Its source is `RecordedSources.hiveCe` (`hive_ce`). The operation and
`recordingTarget` match the normalized box name and all arguments.
`HiveValueCodec<T>` converts individual application values to and from JSON.
Entry pairs preserve integer and string keys through persistence.
Hive CE rejects replay misses by default. Forwarding is opt-in.

## Fixture Source

The seam for providing fixtures for one kind of request
(`FixtureSource<TRequest>`, core): `resolve` turns a domain request into a
Fixture Collection — or `null` when the source has none — and `data`
materializes a document's payload. One seam serves every domain; the
request type is the only thing that varies (`HttpFixtureRequest`,
`SqfliteQuery`, anything custom). Sources build model objects — the wire
format belongs to the Fixture Collection and Fixture Document alone.

Precedence is owned by the **Fixture Pipeline**, which holds its sources
in order: they are consulted one by one, the first that resolves wins, and
that source alone provides the selected document's payload.

## Fixture File Source

The one file-backed adapter (`FixtureFileSource<TRequest>`, core), owning
fixture-file IO for every domain: tries candidate file names in order,
decodes JSON, loads document payloads. A missing candidate is skipped; a
matched candidate with malformed JSON fails loudly. A domain contributes
only its **naming convention** — a function from request to ordered
candidate names — so `HttpFileFixtureSource` and
`SqfliteFileFixtureSource` are exactly that and nothing more.

## HTTP Fixture Source

The HTTP-typed **Fixture Source** (`HttpFixtureSource`, an alias for
`FixtureSource<HttpFixtureRequest>`): `resolve` takes an
`HttpFixtureRequest` (method, path, query parameters) and returns a
Fixture Collection, or `null` when the source has none.

Request normalization is owned by `HttpFixtureRequest.fromUri`, the
canonical constructor HTTP adapters use: scheme and host dropped, the URL's
query string merged into the query parameters. Sources assume that shape
and never compensate for raw request fields. `canonicalTarget` renders the
normalized request as one escaped, sorted string — the HTTP identity used
by record & replay, identical whichever HTTP client built the request.

Built-ins: `HttpFileFixtureSource` (the Fixture File Source with the HTTP
naming convention, `HttpFileFixtureSource.candidateNames` — candidates run
most specific first, the query-less file last) and `OpenApiFixtureSource`.

## OpenAPI Source

The HTTP Fixture Source for OpenAPI 3.x JSON documents
(`OpenApiFixtureSource`): matches the request's method and path against the
spec's `paths` (templates and server base paths included). The operation's
summary names the collection; each response — status, description, and
payload examples (or a schema-generated sample) — becomes a Fixture
Document. Its headers preserve the selected media type.

## Schema Sampler

The internal seam under the OpenAPI Source (`OpenApiSchemaSampler`, not
exported): generates a sample payload from a single schema node — explicit
example-like values first, then composition keywords, then typed
placeholders — resolving document-local `$ref`s against the spec.

## Asset Loader

The IO seam under Fixture Source (`FixtureAssetLoader`): how fixture file
content is read. `BundleAssetLoader` (root asset bundle) in production;
in-memory fakes in tests.

## Fixture Pipeline

The module behind `FixturePipeline<TRequest>.serve` (core): everything
between "here is a request" and "here is the payload", owned entirely in
one place — find the collection through the pipeline's **Fixture
Sources** in precedence order, select a document (strategy dispatch via `DataSelectorType`:
pick / defaultValue / random, auto-selecting single-option collections,
Selection Memory read and write, single-flight deduplication of concurrent
interactive picks, response delays), load the payload, and report a
**Fixture Outcome**. A transport adapter holds one pipeline and only
renders outcomes in its native types; the pipeline's constructor is the
whole configuration surface (source or sources, selector, view, delay).

## Selector View

The UI seam (`DataSelectorView.pick`). A view only presents a collection's
options and reports the user's answer as a **Fixture Choice** — it does not
remember, deduplicate, or delay. `FixturesDialogView` (flutter_fixtures_ui)
is the built-in adapter; the dialog widget behind it is private.

## Fixture Choice

The outcome of a user-driven selection (`FixtureChoice`): the chosen
document plus whether to remember it. `null` from a view means the user
cancelled, and cancel propagates out of the selection flow as `null` —
it is never silently converted into a selection.

## Selection Memory

The runtime-only store of remembered choices, owned by the Fixture
Pipeline and scoped to a pipeline instance — build the pipeline once, for
the lifetime you want choices remembered, and hand the same instance to
the adapter. Written when a Fixture Choice asks to
be remembered; cleared via `clearRememberedSelectionFor` /
`clearRememberedSelections` on the pipeline.

## Traffic Recorder

The thin record-and-replay seam in core (`TrafficRecorder`): two calls —
`decide` (how should this request be handled?) and `record` (capture this
interaction). Both take builder functions the recorder invokes only when
its mode requires them, so idle traffic builds nothing and encodes
nothing. Transport packages implement capture and replay against this
contract only (`RecorderInterceptor` in flutter_fixtures_dio,
`RecorderHttpClient` in flutter_fixtures_http,
`RecorderDatabaseAdapter` in flutter_fixtures_sqflite), so they never
depend on the recorder engine. All heavy lifting sits behind the seam in
the **Fixture Recorder**.

For call/return sources — one call, one result: a database statement, a
cache lookup — the whole choreography (describe lazily, decide, serve a
replay, throw a rejection, run live then record) is owned once by
`TrafficRecorder.run`. By default, the recorder decides whether to capture
when the live call returns. Hive CE opts into `preflight: true` so core
checks `ForwardToSource.capture` at dispatch and describes recorded
arguments before a write can commit. Transports with separate response stages
(Dio interceptors and package:http streams) render the decision by hand.
A streaming adapter checks `ForwardToSource.shouldCapture()` before
collecting bytes and before recording the completed stream. The recorder
ties this decision to a single recording so idle traffic passes through
and late responses cannot enter a later session. If an upload fails before
a replay hit can be delivered, the adapter calls `Replayed.release` when
available to return the hit for a retry. Source names (`RecordedSources.http`,
`RecordedSources.sqlite`, `RecordedSources.hiveCe`) are core's constants,
so every adapter's sessions agree on them.

## Fixture Recorder

The record-and-replay engine (`FixtureRecorder`,
flutter_fixtures_recorder) — the one production adapter of core's
**Traffic Recorder** seam. A strict mode machine — idle / recording /
replaying — that source adapters feed captured traffic into (`record`)
and ask how to handle each request (`decide`, which answers with a
**Replay Decision**). Source-agnostic: one recorder serves HTTP,
database, and custom sources at once, and a session can hold them side by
side. Persistence is owned outright — the Session Store is private,
reached only through `sessions`/`deleteSession` and the save on stop. A
save the store rejects loses nothing: the recorder returns to recording
with every captured interaction so the stop can be retried or discarded.
Idle traffic passes through untouched; apps that never record simply
don't depend on this package.

## Replay Decision

The recorder's sealed answer for one request (`ReplayDecision`, core):
serve this recorded interaction (`Replayed`), let the request continue to
the real source (`ForwardToSource`), or fail it (`RejectRequest`, message
phrased by the recorder). Returned by `TrafficRecorder.decide`, which
owns the whole choreography — mode check, ordered lookup, miss policy —
so an adapter only renders the decision in its native types and never
inspects the recorder's mode.

## Recording Session

A named, ordered capture of request/response traffic
(`RecordingSession`): id, name, recorded-at, and the list of **Recorded
Interactions** in capture order. The artifact that is saved, listed,
selected, and replayed.

## Recorded Request

The source-agnostic description of one request (`RecordedRequest`):
a **source** name (`http`, `sqlite`, `hive_ce`, custom), an **operation** (HTTP
method, `query`, `insert`, ...), and a normalized **target** (path with
sorted query, SQL with arguments), plus an informational payload that never
participates in matching. The same logical request must always produce the
same target. Each adapter defines its own rendering through
`HttpFixtureRequest.canonicalTarget`, `SqfliteQuery.recordingTarget`
or `HiveRequest.recordingTarget`. Custom sources own their rendering.

## Recorded Interaction

One captured request/response pair (`RecordedInteraction`): a Recorded
Request plus the response and capture time. The response is opaque to the
recorder — it is whatever the capturing adapter needs to reconstruct its
native response later. The two HTTP adapters share `statusCode`, list-valued
`headers` and decoded `body`. The optional `bodyEncoding` marker distinguishes
JSON, text, bytes and empty HTTP bodies. An unmarked null represents an
absent Dio response body. Both adapters use `recordedHttpBodyBytes` to restore
the original formatting from `bodyBase64` while the decoded body matches.
Dio records `dioResponseType` to distinguish transformed responses from
original HTTP streams and preserve decoded fixture values on same-mode replay.
The round-trip contract: when sessions are persisted, a response
must survive a JSON encode/decode cycle; a persistent Session Store
refuses anything else loudly at save time.

## Session Store

The recorder's persistence seam (`RecordingSessionStore`): save, load,
delete sessions, and list lightweight summaries
(`RecordingSessionSummary` — id, name, recorded-at, interaction count),
so browsing never loads recorded payloads (the file store reads only the
head of each session file, where the summary fields are written). Built-ins:
`FileRecordingSessionStore` (JSON files on disk, lazily resolved
directory, not on web) and `MemoryRecordingSessionStore` (runtime-only);
`sessionStoreForDirectory` picks files where possible and memory on web.

## Session Replay

The playback engine (`SessionReplay`): interactions grouped by request key
(`source operation target` by default, customizable via a
`RequestKeyBuilder`), one cursor per key, responses served in recorded
order, each recording exactly once — an exhausted key is a miss, making
the end of the session's scope explicit rather than silently repeating
stale responses. A miss returns `null` — the miss policy
(`ReplayMissBehavior`: forward / reject) is chosen by the source adapter
but interpreted by the Fixture Recorder's `decide`, which turns it into a
Replay Decision. Progress is the engine's knowledge, not a UI's:
`servedCount` and per-interaction `serveOrder` (surfaced on the Fixture
Recorder as `replayedCount` / `replayServeOrder`, which notifies after
hits, in a microtask, so an adapter may be called while widgets are
building) — nothing outside the engine re-derives keys or cursors.

## Response Origin

For package:http, `HttpResponseOrigin.of` accepts either a streamed or
buffered response and returns `HttpFixtureOrigin`, `HttpReplayOrigin` or
`HttpLiveOrigin`. A replay stamp takes precedence over a captured fixture
stamp. A strict replay miss throws `HttpReplayMiss`.

Where a Dio response came from (`ResponseOrigin`, flutter_fixtures_dio),
stamped by the package's interceptors and read once through
`ResponseOrigin.of(response)`: `FixtureOrigin` (the served Fixture
Document's identifier and external file path, from `FixturesInterceptor`'s
`x-fixture-document` / `x-fixture-file-path` headers), `ReplayOrigin` (the
capture time, from `RecorderInterceptor`'s `x-fixture-replayed` header), or
`LiveOrigin`. Requests that never produced a response carry their case in
`DioException.error` (a **Fixture Miss**, a replay rejection) — consumers
never parse header strings or error text.

## Recorder Toolbar

The built-in recorder UI (`RecorderToolbar`, the sessions sheet, and the
stop-recording prompt `stopRecordingWithPrompt`). Plain listeners on
`FixtureRecorder` with no private hooks — a custom control surface uses
the same public API and can reuse the prompt and the sheet as-is.

## Database Adapter

The sqflite-shaped consumer seam (`DatabaseAdapter`), mirroring the
statement-level calls of sqflite's `Database` API (not `transaction` or
`batch`) so repositories swap between `RealDatabaseAdapter` (production)
and `FixtureDatabaseAdapter` (fixtures) with no code changes.

## Statement Database Adapter

The one place the nine sqflite-shaped operations become a statement
(`StatementDatabaseAdapter`): the base every built-in Database Adapter
extends, translating each call into a `SqfliteQuery` once and handing it
to a single `run(statement)`. `RealDatabaseAdapter` dispatches the
statement to sqflite, `FixtureDatabaseAdapter` serves it through the
Fixture Pipeline, `RecorderDatabaseAdapter` wraps an inner statement
adapter with decide/record — each is one `run`, and so is a custom
adapter. Results are normalized back to sqflite's return shapes in the
base: `decodeRows` wraps each row in a read-only view (converting first
only the rows that crossed a JSON round trip untyped), so rows are never
copied and never writable, as sqflite's are.
