import 'dart:convert';

import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:flutter_fixtures_hive_ce/flutter_fixtures_hive_ce.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';
import 'package:flutter_test/flutter_test.dart';

class _Assets implements FixtureAssetLoader {
  final files = <String, String>{};
  final loads = <String>[];

  @override
  Future<String> load(String path) async {
    loads.add(path);
    return files[path] ?? (throw StateError('Missing $path'));
  }

  void answer(String file, Object? data) {
    files['assets/fixtures/hive_ce/$file.json'] = jsonEncode({
      'values': [
        {'identifier': 'ok', 'description': 'One option', 'data': data},
      ],
    });
  }
}

class _Picker implements DataSelectorView {
  int calls = 0;
  bool cancel = false;

  @override
  Future<FixtureChoice?> pick(FixtureCollection fixture) async {
    calls++;
    if (cancel) return null;
    return FixtureChoice(document: fixture.items.last);
  }
}

const _options = '''
{"description":"Account","values":[
  {"identifier":"a","description":"First","default":true,"data":"Ada"},
  {"identifier":"b","description":"Second","dataPath":"data/second.json"}
]}
''';

void main() {
  late _Assets assets;
  late _Picker picker;
  late FixtureHiveBoxAdapter<String> box;

  setUp(() {
    assets = _Assets();
    picker = _Picker();
    box = FixtureHiveBoxAdapter(
      name: 'Users',
      pipeline: FixturePipeline(
        source: HiveFileFixtureSource(assetLoader: assets),
        selector: DataSelectorType.pick,
        view: picker,
      ),
    );
  });

  test('key, index and box names are unambiguous and path safe', () async {
    assets
      ..answer('get_users.i-1', 'integer')
      ..answer('get_users.s-1', 'string')
      ..answer('get_users.s-~2e~2e~2f~41~20~c3~a9', 'escaped')
      ..answer('get_users', 'fallback')
      ..answer('getAt_users.at-1', 'position')
      ..answer('get_users~2es-1', 'different box');

    expect(await box.get(1), 'integer');
    expect(await box.get('1'), 'string');
    expect(await box.get('../A é'), 'escaped');
    expect(await box.getAt(1), 'position');
    expect(await box.get('missing'), 'fallback');
    expect(assets.loads.skip(4), [
      'assets/fixtures/hive_ce/get_users.s-missing.json',
      'assets/fixtures/hive_ce/get_users.json',
    ]);
    final other = FixtureHiveBoxAdapter<String>(
        name: 'users.s-1', pipeline: box.pipeline);
    expect(await other.get('missing'), 'different box');
    expect(picker.calls, 0);
  });

  test('bad keys and indices fail before reaching any source', () async {
    await expectLater(box.get(true), throwsArgumentError);
    await expectLater(box.getAt(-1), throwsRangeError);
    await expectLater(box.putAt(-1, 'invalid'), throwsRangeError);
    await expectLater(box.put(-1, 'invalid'), throwsArgumentError);
    await expectLater(
        box.valuesBetween(endKey: 0x100000000), throwsArgumentError);
    await expectLater(box.putAll({1.5: 'invalid'}), throwsArgumentError);
    await expectLater(box.deleteAll([1, false]), throwsArgumentError);
    expect(assets.loads, isEmpty);
  });

  test('sources resolve in order and load their own payloads', () async {
    final first = _Assets();
    final layered = FixtureHiveBoxAdapter<String>(
      name: 'users',
      pipeline: FixturePipeline(
        sources: [
          HiveFileFixtureSource(mockFolder: 'priority', assetLoader: first),
          HiveFileFixtureSource(mockFolder: 'fallback', assetLoader: assets),
        ],
        selector: DataSelectorType.defaultValue,
      ),
    );
    assets.files['fallback/get_users.json'] = _options;
    expect(await layered.get('x'), 'Ada');
    expect(first.loads,
        ['priority/get_users.s-x.json', 'priority/get_users.json']);
    assets.loads.clear();
    first.files['priority/get_users.json'] =
        '{"values":[{"identifier":"a","description":"A","dataPath":"result.json"}]}';
    first.files['priority/result.json'] = '"from first"';
    expect(await layered.get('x'), 'from first');
    expect(assets.loads, isEmpty);
  });

  testWidgets(
      'concurrent reads share one picker and respect the pipeline delay',
      (tester) async {
    assets.files['test/get_users.json'] = _options;
    assets.files['test/data/second.json'] = '"Grace"';
    final delayed = FixtureHiveBoxAdapter<String>(
      name: 'users',
      pipeline: FixturePipeline(
        source: HiveFileFixtureSource(mockFolder: 'test', assetLoader: assets),
        selector: DataSelectorType.pick,
        view: picker,
        delay: const Duration(milliseconds: 100),
      ),
    );
    final answers = <String?>[];
    for (var i = 0; i < 2; i++) {
      delayed.get(1).then(answers.add);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 99));
    expect(picker.calls, 1);
    expect(answers, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(answers, ['Grace', 'Grace']);
  });

  test('missing and empty collections use stateless empty-box defaults',
      () async {
    assets.files['assets/fixtures/hive_ce/get_users.s-empty.json'] =
        '{"values":[]}';
    assets.answer('get_users.s-null', null);
    expect(await box.get('empty', defaultValue: 'anonymous'), 'anonymous');
    expect(await box.get('unknown', defaultValue: 'guest'), 'guest');
    expect(await box.get('null', defaultValue: 'guest'), isNull);
    expect(await box.getAt(0), isNull);
    expect(await box.keyAt(0), isNull);
    expect(await box.isEmpty, isTrue);
    expect(await box.isNotEmpty, isFalse);
    expect(await box.containsKey(1), isFalse);
    expect(await box.length, 0);
    expect(await box.keys, isEmpty);
    expect(await box.values, isEmpty);
    expect(await box.valuesBetween(startKey: 1), isEmpty);
    expect(await box.toMap(), isEmpty);
    await box.put(1, 'text');
    await box.putAt(1, 'replacement');
    await box.putAll({1: 'first', 'x': 'other'});
    expect(await box.add('new'), 0);
    expect(await box.addAll(['a', 'b']), [0, 1]);
    expect(await box.get(1), isNull);
    await box.delete(1);
    await box.deleteAt(1);
    await box.deleteAll([1, 'x']);
    expect(await box.clear(), 0);
    await box.close();
    expect(box.isOpen, isFalse);
    await expectLater(box.get(1), throwsStateError);
  });

  test('reads and simulated writes use operation-specific results', () async {
    assets
      ..answer('get_users', 'unchanged')
      ..answer('keyAt_users', 7)
      ..answer('containsKey_users', true)
      ..answer('keys_users', [7, '7'])
      ..answer('values_users', ['a', 'b'])
      ..answer('toMap_users', {'7': 'string key'})
      ..answer('length_users', 2)
      ..answer('isEmpty_users', false)
      ..answer('isNotEmpty_users', true)
      ..answer('add_users', 9)
      ..answer('addAll_users', [10, 11])
      ..answer('clear_users', 2);
    expect(await box.keyAt(0), 7);
    expect(await box.containsKey('7'), isTrue);
    expect(await box.keys, [7, '7']);
    expect(await box.values, ['a', 'b']);
    expect(await box.toMap(), {'7': 'string key'});
    expect(await box.length, 2);
    expect(await box.isEmpty, isFalse);
    expect(await box.isNotEmpty, isTrue);
    expect(await box.add('a'), 9);
    expect(await box.addAll(['b', 'c']), [10, 11]);
    await expectLater(box.addAll(['b']), throwsFormatException);
    expect(await box.clear(), 2);
    expect(await box.get(7), 'unchanged');
  });

  test('fixture models decode for reads, ranges and mixed-key maps', () async {
    final date = DateTime.utc(2027);
    final json = date.toIso8601String();
    assets
      ..answer('get_dates', json)
      ..answer('getAt_dates', json)
      ..answer('values_dates', [json])
      ..answer('valuesBetween_dates', [json])
      ..answer('toMap_dates', [
        [1, json],
        ['1', json]
      ]);
    final dates = FixtureHiveBoxAdapter<DateTime>(
      name: 'dates',
      pipeline: box.pipeline,
      codec: HiveValueCodec(
        encode: (date) => date.toIso8601String(),
        decode: (json) => DateTime.parse(json as String),
      ),
    );
    expect(await dates.get('today'), date);
    expect(await dates.getAt(0), date);
    expect(await dates.values, [date]);
    expect(await dates.valuesBetween(startKey: 1), [date]);
    expect(await dates.toMap(), {1: date, '1': date});
  });

  test('mutable results stay independent of the recording across restarts',
      () async {
    assets.answer('get_users', {
      '~2': 'literal',
      '2': 'two',
      '1': 'one',
      'roles': ['reader']
    });
    final recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
    addTearDown(recorder.dispose);
    final recorded = RecorderHiveBoxAdapter(
      inner: FixtureHiveBoxAdapter<Map>(
        name: 'users',
        pipeline: box.pipeline,
      ),
      recorder: recorder,
    );
    recorder.startRecording();
    final live = (await recorded.get(1))!;
    (live['roles'] as List).clear();
    final session = (await recorder.stopRecording())!;

    recorder.startReplayOf(session);
    final replayed = (await recorded.get(1))!;
    expect(replayed.keys, live.keys);
    expect(replayed['~2'], 'literal');
    expect(replayed['2'], 'two');
    expect(replayed['roles'], ['reader']);
    (replayed['roles'] as List).clear();
    recorder.restartReplay();
    expect((await recorded.get(1))!['roles'], ['reader']);
  });

  test('recorded fixture choices and writes replay without source or picker',
      () async {
    assets.files['assets/fixtures/hive_ce/get_users.json'] = _options;
    assets.files['assets/fixtures/hive_ce/put_users.json'] = _options;
    assets.files['assets/fixtures/hive_ce/data/second.json'] = '"Grace"';
    final recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
    addTearDown(recorder.dispose);
    final recording = RecorderHiveBoxAdapter(
      inner: box,
      recorder: recorder,
      onReplayMiss: ReplayMissBehavior.forward,
    );
    recorder.startRecording();
    picker.cancel = true;
    await expectLater(
        recording.put('active', 'a'), throwsA(isA<FixtureCancelled>()));
    await expectLater(
        recording.get('active'), throwsA(isA<FixtureCancelled>()));
    expect(recorder.recordedCount, 0);
    picker.cancel = false;
    expect(await recording.get('active'), 'Grace');
    await recording.put('active', 'a');
    assets.files['assets/fixtures/hive_ce/data/second.json'] = '"Hopper"';
    expect(await recording.get('active'), 'Hopper');
    final saved = (await recorder.stopRecording())!;
    expect(saved.interactions, hasLength(3));
    assets.loads.clear();
    picker.calls = 0;
    await recorder.startReplay(saved.id);
    expect(await recording.get('active'), 'Grace');
    await recording.put('active', 'a');
    expect(await recording.get('active'), 'Hopper');
    expect(assets.loads, isEmpty);
    expect(picker.calls, 0);
    expect(await recording.get('active'), 'Hopper');
    expect(picker.calls, 1);
  });
}
