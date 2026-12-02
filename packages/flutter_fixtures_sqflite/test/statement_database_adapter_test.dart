import 'dart:convert';

import 'package:flutter_fixtures_sqflite/flutter_fixtures_sqflite.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StatementDatabaseAdapter.decodeRows', () {
    test('wraps string-keyed rows read-only, without copying them', () {
      final source = <Map<String, dynamic>>[
        {'id': 1},
      ];

      final rows = StatementDatabaseAdapter.decodeRows(source);

      expect(() => rows.single['id'] = 2, throwsUnsupportedError);
      // A view, not a copy: it still reads through to the source row.
      source.single['id'] = 3;
      expect(rows.single['id'], 3);
    });

    test('restores rows that crossed a JSON round trip, read-only', () {
      final restored = jsonDecode('[{"id": 1, "name": "Alice"}]');

      final rows = StatementDatabaseAdapter.decodeRows(restored);

      expect(rows, [
        {'id': 1, 'name': 'Alice'},
      ]);
      expect(() => rows.single['name'] = 'Bob', throwsUnsupportedError);
    });

    test('no result is no rows', () {
      expect(StatementDatabaseAdapter.decodeRows(null), isEmpty);
    });
  });
}
