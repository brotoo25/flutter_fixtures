import 'dart:convert';

import 'package:flutter_fixtures/flutter_fixtures.dart';
import 'package:flutter_fixtures_http/flutter_fixtures_http.dart';
import 'package:flutter_fixtures_recorder/flutter_fixtures_recorder.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

/// Production can inject http.Client() without changing the API call.
class LoginApi {
  const LoginApi(this.client);

  final http.Client client;

  Future<http.Response> login(String username) => client.post(
    Uri.https('api.example.com', '/login'),
    headers: {'content-type': 'application/json'},
    body: jsonEncode({'username': username}),
  );
}

/// Record and replay the same POST /login fixture used by the Dio example.
class HttpExamplePage extends StatefulWidget {
  const HttpExamplePage({super.key});

  @override
  State<HttpExamplePage> createState() => _HttpExamplePageState();
}

class _HttpExamplePageState extends State<HttpExamplePage> {
  final _recorder = FixtureRecorder(store: MemoryRecordingSessionStore());
  late final http.Client _client;
  late final LoginApi _api;
  String? _result;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final pipeline = FixturePipeline(
      source: HttpFileFixtureSource(),
      selector: DataSelectorType.pick,
      view: FixturesDialogView(contextProvider: () => context),
      delay: DataSelectorDelay.moderate,
    );
    _client = RecorderHttpClient(
      inner: FixtureHttpClient(pipeline: pipeline),
      recorder: _recorder,
      onReplayMiss: ReplayMissBehavior.reject,
    );
    _api = LoginApi(_client);
  }

  @override
  void dispose() {
    _client.close();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() => _loading = true);
    String result;
    try {
      final response = await _api.login('admin');
      final origin = switch (HttpResponseOrigin.of(response)) {
        HttpFixtureOrigin(:final document) => 'Fixture · $document',
        HttpReplayOrigin() => 'Replay',
        HttpLiveOrigin() => 'Live',
      };
      final body = const JsonEncoder.withIndent(
        '  ',
      ).convert(jsonDecode(response.body));
      result = '${response.statusCode} · $origin\n\n$body';
    } on FixtureCancelled {
      result = 'Selection cancelled.';
    } on HttpReplayMiss {
      result = 'No login left in this session. Restart or stop replay.';
    } catch (error) {
      result = error.toString();
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('package:http')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          RecorderToolbar(recorder: _recorder),
          const SizedBox(height: 16),
          const Text(
            'Start recording, then choose a login response. Save your session '
            'and open it to repeat the request without the picker. '
            'Sessions last until you leave this page.',
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _loading ? null : _login,
            icon: const Icon(Icons.login),
            label: const Text('POST /login'),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const LinearProgressIndicator()
          else if (_result != null)
            SelectableText(
              _result!,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
        ],
      ),
    );
  }
}
