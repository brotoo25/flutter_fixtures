import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';
import 'package:flutter_test/flutter_test.dart';

RecordedRequest request(String operation, String target) {
  return RecordedRequest(source: 'http', operation: operation, target: target);
}

RecordedInteraction interaction(
  String operation,
  String target, {
  Object? body,
}) {
  return RecordedInteraction(
    request: request(operation, target),
    response: body,
    recordedAt: DateTime(2026, 8, 28),
  );
}

void main() {
  late MemoryRecordingSessionStore store;
  late FixtureRecorder recorder;

  setUp(() {
    store = MemoryRecordingSessionStore();
    recorder = FixtureRecorder(store: store);
  });

  group('recording', () {
    test('captures interactions and saves a session on stop', () async {
      recorder.startRecording(name: 'Demo');
      final decision = recorder.decide(() => request('GET', '/users'));
      expect((decision as ForwardToSource).capture, isTrue);
      recorder.record(() => interaction('GET', '/users'));
      recorder.record(() => interaction('POST', '/login'));

      final session = await recorder.stopRecording();

      expect(session, isNotNull);
      expect(session!.name, 'Demo');
      expect(session.interactions, hasLength(2));
      expect(recorder.mode, RecorderMode.idle);
      expect(await store.load(session.id), isNotNull);
    });

    test('a name given at stop time wins', () async {
      recorder.startRecording(name: 'Draft');
      recorder.record(() => interaction('GET', '/users'));
      final session = await recorder.stopRecording(name: 'Final');
      expect(session!.name, 'Final');
    });

    test('an unnamed session gets a timestamped default name', () async {
      recorder.startRecording();
      recorder.record(() => interaction('GET', '/users'));
      final session = await recorder.stopRecording();
      expect(session!.name, startsWith('Session '));
    });

    test('a blank name counts as absent', () async {
      recorder.startRecording(name: '  ');
      recorder.record(() => interaction('GET', '/users'));
      final session = await recorder.stopRecording(name: '');
      expect(session!.name, startsWith('Session '));
    });

    test('discard saves nothing', () async {
      recorder.startRecording();
      recorder.record(() => interaction('GET', '/users'));
      final session = await recorder.stopRecording(discard: true);
      expect(session, isNull);
      expect(await store.list(), isEmpty);
    });

    test('an empty recording is not saved', () async {
      recorder.startRecording();
      final session = await recorder.stopRecording();
      expect(session, isNull);
      expect(await store.list(), isEmpty);
    });

    test('record is a no-op while idle', () {
      recorder.record(() => interaction('GET', '/users'));
      expect(recorder.recordedCount, 0);
    });

    test('stopRecording while idle returns null', () async {
      expect(await recorder.stopRecording(), isNull);
    });

    test('notifies listeners on mode changes and captures', () {
      var notifications = 0;
      recorder.addListener(() => notifications++);

      recorder.startRecording();
      recorder.record(() => interaction('GET', '/users'));
      expect(notifications, 2);
    });

    test('the stop notification fires once the session is saved', () async {
      List<RecordingSessionSummary>? listedOnIdle;
      recorder.addListener(() async {
        if (recorder.mode == RecorderMode.idle) {
          listedOnIdle = await recorder.sessions();
        }
      });

      recorder.startRecording();
      recorder.record(() => interaction('GET', '/users'));
      final saved = await recorder.stopRecording();
      await Future<void>.delayed(Duration.zero);

      expect(listedOnIdle?.map((s) => s.id), [saved!.id]);
    });

    test('a failed save keeps the recording so it can be retried', () async {
      final store = _FailingStore();
      recorder = FixtureRecorder(store: store);
      var notifications = 0;
      recorder.addListener(() => notifications++);

      recorder.startRecording(name: 'Keep me');
      recorder.record(() => interaction('GET', '/users'));
      recorder.record(() => interaction('POST', '/login'));
      await expectLater(recorder.stopRecording(), throwsStateError);

      // Nothing lost, still recording, listeners told.
      expect(recorder.mode, RecorderMode.recording);
      expect(recorder.recordedCount, 2);
      expect(notifications, 4); // start, 2 captures, failed stop

      // Retrying once the store works saves everything captured so far.
      store.failing = false;
      final session = await recorder.stopRecording();
      expect(session?.name, 'Keep me');
      expect(session?.interactions, hasLength(2));
      expect(recorder.mode, RecorderMode.idle);
    });

    test('a failed save can be discarded instead of retried', () async {
      recorder = FixtureRecorder(store: _FailingStore());
      recorder.startRecording();
      recorder.record(() => interaction('GET', '/users'));
      await expectLater(recorder.stopRecording(), throwsStateError);

      expect(await recorder.stopRecording(discard: true), isNull);
      expect(recorder.mode, RecorderMode.idle);
      expect(recorder.recordedCount, 0);
    });
  });

  group('replay', () {
    late RecordingSession saved;

    setUp(() async {
      recorder.startRecording();
      recorder.record(() => interaction('GET', '/users', body: 'recorded'));
      saved = (await recorder.stopRecording())!;
    });

    test('startReplay loads the session and serves responses', () async {
      await recorder.startReplay(saved.id);

      expect(recorder.isReplaying, isTrue);
      expect(recorder.replaySession?.id, saved.id);
      final decision = recorder.decide(() => request('GET', '/users'));
      expect(decision, isA<Replayed>());
      expect((decision as Replayed).interaction.response, 'recorded');
    });

    test('startReplay with an unknown id throws', () {
      expect(() => recorder.startReplay('nope'), throwsStateError);
    });

    test('starting a replay while replaying switches sessions', () async {
      await recorder.startReplay(saved.id);
      final other = RecordingSession(
        id: 'other',
        name: 'Other',
        recordedAt: DateTime(2026, 8, 28),
        interactions: [interaction('GET', '/users', body: 'other')],
      );

      recorder.startReplayOf(other);

      expect(recorder.replaySession?.id, 'other');
      final decision = recorder.decide(() => request('GET', '/users'));
      expect((decision as Replayed).interaction.response, 'other');
    });

    test('stopReplay returns to idle and is idempotent', () async {
      await recorder.startReplay(saved.id);
      recorder.stopReplay();
      recorder.stopReplay();
      expect(recorder.mode, RecorderMode.idle);
      expect(recorder.replaySession, isNull);
    });

    test('restartReplay rewinds the session to the beginning', () async {
      recorder.startReplayOf(
        RecordingSession(
          id: 'seq',
          name: 'Sequence',
          recordedAt: DateTime(2026, 8, 28),
          interactions: [
            interaction('GET', '/status', body: 'first'),
            interaction('GET', '/status', body: 'second'),
          ],
        ),
      );

      recorder.decide(() => request('GET', '/status'));
      recorder.restartReplay();
      final decision = recorder.decide(() => request('GET', '/status'));
      expect((decision as Replayed).interaction.response, 'first');
    });

    test(
      'replayed hits advance progress and notify; restart resets both',
      () async {
        recorder.startReplayOf(
          RecordingSession(
            id: 'seq',
            name: 'Sequence',
            recordedAt: DateTime(2026, 8, 28),
            interactions: [
              interaction('GET', '/a', body: 'a1'),
              interaction('GET', '/b', body: 'b1'),
              interaction('GET', '/a', body: 'a2'),
            ],
          ),
        );
        var notifications = 0;
        recorder.addListener(() => notifications++);

        recorder.decide(() => request('GET', '/b'));
        recorder.decide(() => request('GET', '/a'));
        recorder.decide(() => request('GET', '/missing')); // a miss
        // Progress is immediate; the hits' notification arrives in a
        // microtask, shared by the hits decided in the same turn.
        expect(recorder.replayedCount, 2);
        expect(recorder.replayServeOrder, [2, 1, null]);
        expect(notifications, 0);
        await Future<void>.value();
        expect(notifications, 1);

        recorder.restartReplay();
        expect(notifications, 2);
        expect(recorder.replayedCount, 0);
        expect(recorder.replayServeOrder, [null, null, null]);

        recorder.stopReplay();
        expect(recorder.replayedCount, 0);
        expect(recorder.replayServeOrder, isEmpty);
      },
    );

    test('a custom key builder threads through to replay matching', () {
      recorder = FixtureRecorder(
        store: store,
        keyOf: (request) =>
            '${request.source} ${request.operation} ${request.target.split('?').first}',
      );
      recorder.startReplayOf(
        RecordingSession(
          id: 'k',
          name: 'Keyed',
          recordedAt: DateTime(2026, 8, 28),
          interactions: [interaction('GET', '/users?ts=1', body: 'ok')],
        ),
      );

      final decision = recorder.decide(() => request('GET', '/users?ts=999'));
      expect((decision as Replayed).interaction.response, 'ok');
    });
  });

  group('decide', () {
    late RecordingSession saved;

    setUp(() async {
      recorder.startRecording();
      recorder.record(() => interaction('GET', '/users', body: 'recorded'));
      saved = (await recorder.stopRecording())!;
    });

    test('forwards while idle, whatever the miss policy says', () {
      expect(
        recorder.decide(() => request('GET', '/users')),
        isA<ForwardToSource>(),
      );
      expect(
        recorder.decide(
          () => request('GET', '/users'),
          onMiss: ReplayMissBehavior.reject,
        ),
        isA<ForwardToSource>(),
      );
    });

    test('replays a recorded request', () async {
      await recorder.startReplay(saved.id);
      expect(recorder.decide(() => request('GET', '/users')), isA<Replayed>());
    });

    test('stream capture is scoped to one recording', () async {
      ForwardToSource forward() =>
          recorder.decide(() => request('GET', '/unknown')) as ForwardToSource;

      final idle = forward();
      await recorder.startReplay(saved.id);
      final miss = forward();
      recorder.stopReplay();
      recorder.startRecording();
      final active = forward();
      expect(idle.shouldCapture(), isFalse);
      expect(miss.shouldCapture(), isFalse);
      expect(active.shouldCapture(), isTrue);
      await recorder.stopRecording();
      expect(active.shouldCapture(), isFalse);
      recorder.startRecording();
      expect(active.shouldCapture(), isFalse);
      expect(forward().shouldCapture(), isTrue);
    });

    test('forwards a miss by default', () async {
      await recorder.startReplay(saved.id);
      expect(
        recorder.decide(() => request('GET', '/unknown')),
        isA<ForwardToSource>().having((d) => d.capture, 'capture', false),
      );
    });

    test('rejects a miss with the session named in the message', () async {
      await recorder.startReplay(saved.id);
      final decision = recorder.decide(
        () => request('GET', '/unknown'),
        onMiss: ReplayMissBehavior.reject,
      );
      expect(decision, isA<RejectRequest>());
      final message = (decision as RejectRequest).message;
      expect(message, contains('GET /unknown'));
      expect(message, contains(saved.name));
    });
  });

  group('laziness', () {
    test('idle decide and record never invoke their builders', () {
      final decision = recorder.decide(
        () => throw StateError('request built while idle'),
      );
      expect((decision as ForwardToSource).capture, isFalse);

      recorder.record(() => throw StateError('capture built while idle'));
      expect(recorder.recordedCount, 0);
    });
  });

  group('mode guards', () {
    test('cannot start recording while recording', () {
      recorder.startRecording();
      expect(() => recorder.startRecording(), throwsStateError);
    });

    test('cannot start recording while replaying', () {
      recorder.startReplayOf(
        RecordingSession(
          id: 'r',
          name: 'Replay',
          recordedAt: DateTime.now(),
          interactions: const [],
        ),
      );
      expect(() => recorder.startRecording(), throwsStateError);
    });

    test('stopRecording while replaying is a no-op returning null', () async {
      recorder.startReplayOf(
        RecordingSession(
          id: 'r',
          name: 'Replay',
          recordedAt: DateTime.now(),
          interactions: const [],
        ),
      );
      expect(await recorder.stopRecording(), isNull);
      expect(recorder.isReplaying, isTrue);
    });

    test('cannot start replay while recording', () {
      recorder.startRecording();
      expect(
        () => recorder.startReplayOf(
          RecordingSession(
            id: 'x',
            name: 'x',
            recordedAt: DateTime.now(),
            interactions: const [],
          ),
        ),
        throwsStateError,
      );
    });
  });

  group('session management', () {
    test('sessions() lists what the store holds', () async {
      recorder.startRecording();
      recorder.record(() => interaction('GET', '/users'));
      final saved = (await recorder.stopRecording())!;

      final listed = await recorder.sessions();
      expect(listed.map((s) => s.id), [saved.id]);
    });

    test('deleteSession removes from the store', () async {
      recorder.startRecording();
      recorder.record(() => interaction('GET', '/users'));
      final saved = (await recorder.stopRecording())!;

      await recorder.deleteSession(saved.id);
      expect(await recorder.sessions(), isEmpty);
    });
  });
}

class _FailingStore extends MemoryRecordingSessionStore {
  bool failing = true;

  @override
  Future<void> save(RecordingSession session) {
    if (failing) throw StateError('disk full');
    return super.save(session);
  }
}
