import 'dart:convert';

import 'package:flutter_fixtures_hive_ce/flutter_fixtures_hive_ce.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('targets preserve putAll order, nested map order and key types', () {
    String target(Map<Object, Object> entries) => HiveRequest<Object>(
          boxName: 'Accounts',
          operation: HiveOperation.putAll,
          entries: entries,
        ).recordingTarget();

    final nested = {'z': 1, 'a': 2};
    final reversed = {'a': 2, 'z': 1};
    final original = target({'2': nested, 2: 'integer'});
    expect(original, isNot(target({'2': reversed, 2: 'integer'})));
    expect(jsonDecode(original), {
      'box': 'accounts',
      'entries': [
        ['2', nested],
        [2, 'integer'],
      ],
    });
    expect(target({'A': 1, 'a': 2}), isNot(target({'a': 2, 'A': 1})));
  });

  test('a key and a fallback filename cannot alias another box', () {
    HiveRequest<String> get(String box, Object key) => HiveRequest(
          boxName: box,
          operation: HiveOperation.get,
          key: key,
        );
    expect(get('a', 'b').fixtureCandidates, ['get_a.s-b.json', 'get_a.json']);
    expect(get('a.s-b', 1).fixtureCandidates.last, 'get_a~2es-b.json');
    expect(get('a', 'B').fixtureCandidates.first, 'get_a.s-~42.json');
    expect(get('a', '~42').fixtureCandidates.first, 'get_a.s-~7e42.json');
    expect(get('A', 'b').recordingTarget(), get('a', 'b').recordingTarget());
    expect(get('a', 'b').recordingTarget(),
        isNot(get('a', 'B').recordingTarget()));
  });

  test('bulk inputs are captured once and retain list order', () {
    var visits = 0;
    Iterable<String> values() sync* {
      visits++;
      yield 'second';
      yield 'first';
    }

    final request = HiveRequest(
      boxName: 'playlist',
      operation: HiveOperation.addAll,
      values: values(),
    );
    expect(request.values, ['second', 'first']);
    expect(
        jsonDecode(request.recordingTarget())['values'], ['second', 'first']);
    expect(visits, 1);
    final keys = [1, '2'];
    final deletion = HiveRequest(
      boxName: 'playlist',
      operation: HiveOperation.deleteAll,
      keys: keys,
    );
    keys.clear();
    expect(jsonDecode(deletion.recordingTarget())['keys'], [1, '2']);
  });
}
