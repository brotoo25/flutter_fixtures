// Only the meta-package is imported: every name below must reach the test
// through its re-exports.
import 'package:flutter_fixtures/flutter_fixtures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Flutter Fixtures Meta-Package', () {
    test('exports all necessary components', () {
      // Core components
      expect(
        DataSelectorType.values,
        containsAll([
          DataSelectorType.pick,
          DataSelectorType.defaultValue,
          DataSelectorType.random,
        ]),
      );

      // Verify that the Fixture mixin is available
      expect(FixturePipeline, isNotNull);

      // Verify that the FixtureCollection classes are available
      expect(FixtureCollection, isNotNull);
      expect(FixtureDocument, isNotNull);

      // Verify that the Dio implementation is exported
      expect(FixturesInterceptor, isNotNull);
      expect(HttpFixtureSource, isNotNull);

      // Verify that the UI components are exported
      expect(FixturesDialogView, isNotNull);
    });
  });
}
