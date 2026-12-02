# Changelog

## 0.5.0

* **BREAKING**: requires Flutter 3.44 (Dart 3.12). The dialog is now built
  with `package:material_ui`, the replacement for
  `package:flutter/material.dart`, which Flutter 3.50 deprecates.

* The dialog works in apps built on either Material library. In an app built
  on `material_ui` it uses the app's theme and localizations. In an app still
  on `package:flutter/material.dart` it cannot see them, so it uses the
  default Material theme, following the platform brightness, and English
  labels.

## 0.4.0

* **BREAKING**: requires Flutter 3.35 (Dart 3.9). The dialog uses
  `RadioGroup`, which older Flutter versions do not have; the previous
  constraint (`>=3.0.0`) let them resolve the package and then fail to
  compile.

* The dialog is built from `RadioListTile` and `CheckboxListTile`; the whole
  "Remember" row is now tappable.

* Update to `flutter_fixtures_core` 0.4.0.

## 0.3.0

* Update to `flutter_fixtures_core` 0.3.0. No API changes in this package.

## 0.2.0

* **BREAKING**: `FixturesDialogView` is now a plain adapter constructed with a `contextProvider` (or `FixturesDialogView.of(context)`); the dialog widget is a private implementation detail.
* The dialog returns a `FixtureChoice`; remembering selections and deduplicating concurrent dialogs are handled by core, so custom views inherit them.

## 0.1.2 Dialog dynamic height

* Fix dialog height to be dynamic based on content.
* Update `FixturesDialogView` to include "Remember" checkbox.

## 0.1.1 Minor polish

* Minor UI code cleanup/formatting and test updates to keep parity with latest core/dio behavior.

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
