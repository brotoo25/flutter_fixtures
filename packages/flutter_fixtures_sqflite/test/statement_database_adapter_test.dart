import 'dart:convert';

import 'package:flutter_fixtures_sqflite/flutter_fixtures_sqflite.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StatementDatabaseAdapter.decodeRows', () {
    test('returns rows already in sqflite\'s shape as they are', () {
      final rows = <Map<String, dynamic>>[
        {'id': 1},
      ];

      expect(StatementDatabaseAdapter.decodeRows(rows), same(rows));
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
