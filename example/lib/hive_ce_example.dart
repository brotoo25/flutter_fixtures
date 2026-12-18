import 'dart:typed_data';

import 'package:flutter_fixtures/flutter_fixtures.dart';
import 'package:flutter_fixtures_hive_ce/flutter_fixtures_hive_ce.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';

/// Run from example/ with `flutter run -t lib/hive_ce_example.dart`.
void main() => runApp(const HiveCeExample());

class HiveCeExample extends StatelessWidget {
  const HiveCeExample({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      home: const HiveCeExamplePage(),
    );
  }
}

/// The same repository works with both adapters and during replay.
class Walks {
  Walks(this.box);

  final HiveBoxAdapter<String> box;

  Future<String> favorite() async =>
      await box.get('favorite') ?? 'No favorite yet';

  Future<String> save() async =>
      'Coastal trail saved under key ${await box.add("Coastal trail")}';

  Future<String> list() async {
    final entries = await box.toMap();
    return entries.isEmpty
        ? 'No saved walks'
        : entries.entries.map((e) => '${e.key} · ${e.value}').join('\n');
  }
}

class HiveCeExamplePage extends StatefulWidget {
  const HiveCeExamplePage({super.key});

  @override
  State<HiveCeExamplePage> createState() => _HiveCeExamplePageState();
}

class _HiveCeExamplePageState extends State<HiveCeExamplePage> {
  final _recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
  late final _fixtures = FixtureHiveBoxAdapter<String>(
    name: 'walks',
    pipeline: FixturePipeline(
      source: HiveFileFixtureSource(),
      selector: DataSelectorType.pick,
      view: FixturesDialogView(contextProvider: () => context),
      delay: DataSelectorDelay.fast,
    ),
  );
  RealHiveBoxAdapter<String>? _real;
  bool _useHive = false;
  bool _busy = false;
  String _result = '';

  Walks _repository(HiveBoxAdapter<String> box) => Walks(
    RecorderHiveBoxAdapter(
      inner: box,
      recorder: _recorder,
      onReplayMiss: ReplayMissBehavior.reject,
    ),
  );

  late Walks _walks = _repository(_fixtures);

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    try {
      _result = await action();
    } on FixtureCancelled {
      _result = 'Selection cancelled';
    } catch (error) {
      _result = error.toString();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switchSource(bool useHive) => _run(() async {
    if (useHive && _real == null) {
      // Open a real, memory-only Hive CE box only when requested.
      final box = await Hive.openBox<String>('walks', bytes: Uint8List(0));
      if (!mounted) {
        await box.close();
        return '';
      }
      _real = RealHiveBoxAdapter(box);
    }
    _useHive = useHive;
    _walks = _repository(useHive ? _real! : _fixtures);
    return '';
  });

  @override
  void dispose() {
    _real?.close();
    _recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Hive CE · Saved walks')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              RecorderToolbar(recorder: _recorder),
              const SizedBox(height: 20),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Fixtures')),
                  ButtonSegment(value: true, label: Text('Hive CE')),
                ],
                selected: {_useHive},
                onSelectionChanged: _busy
                    ? null
                    : (s) => _switchSource(s.single),
              ),
              const SizedBox(height: 12),
              Text(
                _useHive
                    ? 'This box keeps your walks in memory until you exit.'
                    : 'Pick a favorite to record. Fixture writes leave the list unchanged.',
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : () => _run(_walks.favorite),
                child: const Text('Read favorite'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : () => _run(_walks.save),
                child: const Text('Add Coastal trail'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : () => _run(_walks.list),
                child: const Text('List walks'),
              ),
              if (!_useHive)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () {
                          _fixtures.pipeline.clearRememberedSelections();
                          setState(() => _result = 'Selection forgotten');
                        },
                  child: const Text('Forget selection'),
                ),
              const SizedBox(height: 16),
              if (_busy)
                const Text('Loading…')
              else
                Text(_result, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
        ),
      ),
    );
  }
}
