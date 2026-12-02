# Changelog

## 0.5.0

* **BREAKING**: requires Flutter 3.44 (Dart 3.12).

* Update to `flutter_fixtures_ui` 0.5.0: the dialog is built with
  `package:material_ui` and works in apps built on either Material library.
  See its changelog.

## 0.4.0

* Update to `flutter_fixtures_core`, `flutter_fixtures_dio`, and
  `flutter_fixtures_ui` 0.4.0. See their changelogs for the breaking
  changes: `FixturePipeline(sources: [...])` replaces `HttpFixtureSources`,
  fixture files are tried most specific first, a failed fixture rejects
  with the original error object, and Flutter 3.35 is required.

## 0.3.1

* The package README now mirrors the repository README: quick start, how a request is answered, sqflite, OpenAPI, record & replay, and the package map.
* Documents the `FixturePipeline` API introduced in `flutter_fixtures_core` / `flutter_fixtures_dio` 0.3.1.

## 0.3.0

* Update to `flutter_fixtures_core`, `flutter_fixtures_dio`, and `flutter_fixtures_ui` 0.3.0 (see their changelogs for the breaking source-seam changes and the new record & replay adapters).
* Record & replay ships as the opt-in `flutter_fixtures_recorder` package; the Dio and sqflite adapters for it live in their transport packages.

## 0.2.0

* Update to `flutter_fixtures_core`, `flutter_fixtures_dio`, and `flutter_fixtures_ui` 0.2.0 (see their changelogs for the breaking selection-flow and dialog API changes).

## 0.1.7 Remove sqflite from meta-package

* Remove flutter_fixtures_sqflite dependency from meta-package
* Users who need SQLite/sqflite support should depend on flutter_fixtures_sqflite directly

## 0.1.5 Add sqflite Support

* Add flutter_fixtures_sqflite ^0.1.2 dependency to meta-package
* Users can now access SQLite/sqflite database mocking functionality via the main flutter_fixtures package

## 0.1.4 Bump dependency constraints

* Update meta-package dependencies: flutter_fixtures_core ^0.1.2, flutter_fixtures_dio ^0.1.2.

## 0.1.3 Bump dependency constraints

* Update meta-package dependencies: flutter_fixtures_core ^0.1.1, flutter_fixtures_ui ^0.1.2.

## 0.1.2 Bump dependency constraints

* Update meta-package dependencies: flutter_fixtures_dio ^0.1.1, flutter_fixtures_ui ^0.1.1.

## 0.1.1 Align with dio/ui 0.1.1

* Bump meta-package version; no code changes.
* Depends on flutter_fixtures_dio and flutter_fixtures_ui compatible with 0.1.1.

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
