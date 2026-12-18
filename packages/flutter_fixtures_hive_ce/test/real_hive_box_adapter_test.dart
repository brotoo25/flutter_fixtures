import 'dart:io';

import 'package:flutter_fixtures_hive_ce/flutter_fixtures_hive_ce.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';

class _Note {
  const _Note(this.text);

  final String text;
}

class _NoteAdapter extends TypeAdapter<_Note> {
  @override
  int get typeId => 12;

  @override
  _Note read(BinaryReader reader) => _Note(reader.readString());

  @override
  void write(BinaryWriter writer, _Note obj) => writer.writeString(obj.text);
}

final _codec = HiveValueCodec<_Note>(
  encode: (note) => {'text': note.text},
  decode: (json) => _Note((json as Map)['text'] as String),
);

void main() {
  late Directory directory;

  setUpAll(() => Hive.registerAdapter(_NoteAdapter()));

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('hive-ce-fixtures-');
    Hive.init(directory.path);
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('reads snapshot immediately and writes persist through reopen',
      () async {
    final box = await Hive.openBox<String>('Notes');
    final adapter = RealHiveBoxAdapter(box);
    expect(adapter.name, 'notes');
    expect(adapter.isOpen, isTrue);
    expect(await adapter.get('absent', defaultValue: 'fallback'), 'fallback');

    final write = adapter.put(1, 'first');
    expect(box.get(1), 'first');
    await write;
    final value = adapter.get(1);
    final values = adapter.values;
    await adapter.putAll({1: 'updated', '1': 'string'});
    expect(await value, 'first');
    expect(await values, ['first']);
    await adapter.close();
    expect(box.isOpen, isFalse);
    await expectLater(adapter.get(1), throwsA(isA<HiveError>()));
    final reopened = await Hive.openBox<String>('notes');
    expect(reopened.toMap(), {1: 'updated', '1': 'string'});
  });

  test('string keys must fit Hive CE’s one-byte UTF-8 length field', () async {
    final box = RealHiveBoxAdapter(await Hive.openBox<int>('keys'));
    final valid = '${'é' * 127}a';
    await box.put(valid, 1);
    await expectLater(box.put('é' * 128, 2), throwsArgumentError);
    await box.close();
    expect((await Hive.openBox<int>('keys')).toMap(), {valid: 1});
  });

  test('nullable data distinguishes a stored null from an absent key',
      () async {
    final box = RealHiveBoxAdapter(await Hive.openBox<String?>('nullable'));
    await box.put(0, null);
    expect(await box.containsKey(0), isTrue);
    expect(await box.get(0, defaultValue: 'default'), isNull);
    expect(await box.get('0', defaultValue: 'default'), 'default');
    expect(await box.values, [null]);
  });

  test('typed values use Hive TypeAdapter on disk and codec only on capture',
      () async {
    final box = await Hive.openBox<_Note>('notes');
    final recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
    addTearDown(recorder.dispose);
    final adapter = RecorderHiveBoxAdapter(
      inner: RealHiveBoxAdapter(box,
          codec: HiveValueCodec<_Note>(
            encode: (_) => fail('idle operation encoded a model'),
            decode: (_) => fail('idle operation decoded a model'),
          )),
      recorder: recorder,
    );
    const note = _Note('saved');
    await adapter.put('live', note);
    expect(await adapter.get('live'), same(note));
    expect(recorder.recordedCount, 0);
    await adapter.close();
    expect(adapter.isOpen, isFalse);
    final reopened = await Hive.openBox<_Note>('notes');
    expect(reopened.get('live')!.text, 'saved');
  });

  test('encoding errors precede writes and leave the session saveable',
      () async {
    final recorder = FixtureRecorder(
      store: FileRecordingSessionStore('${directory.path}/sessions'),
    );
    addTearDown(recorder.dispose);
    final dates = await Hive.openBox<DateTime?>('dates');
    final date = DateTime.utc(2026);
    final box = RecorderHiveBoxAdapter(
      inner: RealHiveBoxAdapter(dates),
      recorder: recorder,
    );
    await box.put(1, date); // Idle passthrough needs no codec.
    recorder.startRecording();
    await expectLater(box.add(date), throwsFormatException);
    await expectLater(box.get(1), throwsFormatException);
    expect(dates.length, 1);
    expect(recorder.recordedCount, 0);

    final typed = RecorderHiveBoxAdapter(
      inner: RealHiveBoxAdapter<DateTime?>(dates,
          codec: HiveValueCodec<DateTime>(
            encode: (v) => v.toIso8601String(),
            decode: (v) => DateTime.parse(v as String),
          )),
      recorder: recorder,
    );
    expect(await typed.add(null), 2);
    expect(await typed.values, [date, null]);
    final saved = (await recorder.stopRecording())!;
    await dates.close();
    await recorder.startReplay(saved.id);
    expect(await typed.values, [date, null]);
  });

  test('all operations on a real typed box survive file replay with box closed',
      () async {
    final store = FileRecordingSessionStore('${directory.path}/sessions');
    final recorder = FixtureRecorder(store: store);
    addTearDown(recorder.dispose);
    final live = await Hive.openBox<_Note>('notes');
    final box = RecorderHiveBoxAdapter(
      inner: RealHiveBoxAdapter(live, codec: _codec),
      recorder: recorder,
      onReplayMiss: ReplayMissBehavior.reject,
    );

    Future<void> exercise(HiveBoxAdapter<_Note> notes) async {
      expect(await notes.isEmpty, isTrue);
      expect(await notes.get('missing'), isNull);
      expect(
          (await notes.get('missing', defaultValue: const _Note('new')))!.text,
          'new');
      await notes.put(1, const _Note('a'));
      await notes.putAll({'1': const _Note('b'), '2': const _Note('c')});
      expect(await notes.isNotEmpty, isTrue);
      expect(await notes.length, 3);
      expect(await notes.containsKey('2'), isTrue);
      expect(await notes.keys, [1, '1', '2']);
      expect(await notes.keyAt(0), 1);
      expect(await notes.keyAt(1), '1');
      expect((await notes.get(1))!.text, 'a');
      expect((await notes.get('1'))!.text, 'b');
      expect((await notes.getAt(2))!.text, 'c');
      expect((await notes.values).map((n) => n.text), ['a', 'b', 'c']);
      expect(
          (await notes.valuesBetween(startKey: '1', endKey: '2'))
              .map((n) => n.text),
          ['b', 'c']);
      final entries = await notes.toMap();
      expect(entries.keys, [1, '1', '2']);
      expect(entries[1]!.text, 'a');
      expect(entries['1']!.text, 'b');
      await notes.putAt(0, const _Note('changed'));
      expect((await notes.get(1))!.text, 'changed');
      expect(await notes.add(const _Note('d')), 2);
      expect(await notes.addAll([const _Note('e'), const _Note('f')]), [3, 4]);
      await notes.deleteAt(0);
      await notes.delete('1');
      await notes.deleteAll([3, '2', 99]);
      expect(await notes.keys, [2, 4]);
      expect(await notes.clear(), 2);
      expect(await notes.length, 0);
    }

    recorder.startRecording();
    await exercise(box);
    expect(live.isEmpty, isTrue);
    final saved = (await recorder.stopRecording())!;
    expect(saved.interactions.map((i) => i.request.operation).toSet(),
        HiveOperation.values.map((o) => o.wireName).toSet());
    expect(
        saved.interactions.map((i) => i.request.source).toSet(), {'hive_ce'});
    await live.put('sentinel', const _Note('intact'));
    await live.close();
    final restored = await recorder.startReplay(saved.id);
    expect(restored, isNot(same(saved)));
    await exercise(box);
    expect(recorder.replayedCount, saved.interactions.length);
    final reopened = await Hive.openBox<_Note>('notes');
    expect(reopened.keys, ['sentinel']);
    expect(reopened.get('sentinel')!.text, 'intact');
  });

  test('replay matches box, typed key, arguments, and operation before writing',
      () async {
    final recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
    addTearDown(recorder.dispose);
    final live = RealHiveBoxAdapter(await Hive.openBox<int>('counts'));
    final other = RealHiveBoxAdapter(await Hive.openBox<int>('elsewhere'));
    RecorderHiveBoxAdapter<int> strict(HiveBoxAdapter<int> inner) =>
        RecorderHiveBoxAdapter(
          inner: inner,
          recorder: recorder,
        );
    final box = strict(live);
    recorder.startRecording();
    await box.put(1, 42);
    await box.get(1, defaultValue: 0);
    await box.valuesBetween(startKey: 1, endKey: 5);
    await box.putAt(0, 7);
    await box.deleteAll([1, '1']);
    await box.addAll([4, 5]);
    final session = (await recorder.stopRecording())!;
    await live.clear();
    recorder.startReplayOf(session);
    await expectLater(strict(other).put(1, 42), throwsStateError);
    await expectLater(box.put('1', 42), throwsStateError);
    await expectLater(box.put(1, 43), throwsStateError);
    await expectLater(box.get(1, defaultValue: 1), throwsStateError);
    await expectLater(
        box.valuesBetween(startKey: 1, endKey: 4), throwsStateError);
    await expectLater(
        box.valuesBetween(startKey: 0, endKey: 5), throwsStateError);
    await expectLater(box.putAt(1, 7), throwsStateError);
    await expectLater(box.deleteAll([1, 1]), throwsStateError);
    await expectLater(box.addAll([5, 4]), throwsStateError);
    await expectLater(box.delete(1), throwsStateError);
    expect(recorder.replayedCount, 0);
    await box.put(1, 42);
    expect(await box.get(1, defaultValue: 0), 42);
    await expectLater(box.put(1, 42), throwsStateError);
    expect(await live.isEmpty, isTrue);
    expect(await other.isEmpty, isTrue);

    final forward = RecorderHiveBoxAdapter(
      inner: live,
      recorder: recorder,
      onReplayMiss: ReplayMissBehavior.forward,
    );
    await forward.put(1, 91);
    expect(await live.get(1), 91);
    expect(await forward.get(1), 91);
  });
}
