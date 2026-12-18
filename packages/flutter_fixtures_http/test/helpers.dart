import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';

class Assets implements FixtureAssetLoader {
  Assets(this.files);

  final Map<String, String> files;
  final paths = <String>[];

  @override
  Future<String> load(String path) async {
    paths.add(path);
    return files[path] ?? (throw StateError('Missing asset $path'));
  }
}

class Source implements HttpFixtureSource {
  Source(this.collection);

  final FixtureCollection? collection;
  final requests = <HttpFixtureRequest>[];
  int loads = 0;

  @override
  Future<FixtureCollection?> resolve(HttpFixtureRequest request) async {
    requests.add(request);
    return collection;
  }

  @override
  Future<Object?> data(FixtureDocument document) async {
    loads++;
    return document.data;
  }
}

FixtureDocument doc(String id, int status, [Object? data]) => FixtureDocument(
      identifier: id,
      description: '$status response',
      defaultOption: true,
      data: data,
    );

Source single(Object? body, {int status = 200}) => Source(
    FixtureCollection(description: 'Result', items: [doc('ok', status, body)]));
