import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';

import 'hive_request.dart';

/// A source for requests from boxes of any value type.
typedef HiveFixtureSource = FixtureSource<HiveRequest<Object?>>;

/// Reads Hive CE fixtures using the candidate names on [HiveRequest].
/// Core handles asset lookup, JSON parsing and relative dataPath files.
class HiveFileFixtureSource extends FixtureFileSource<HiveRequest<Object?>> {
  /// Looks under assets/fixtures/hive_ce unless given a different folder.
  HiveFileFixtureSource({
    super.mockFolder = 'assets/fixtures/hive_ce',
    super.assetLoader,
  }) : super(candidates: candidateNames);

  /// The ordered file names for a box call.
  static List<String> candidateNames(HiveRequest<Object?> request) =>
      request.fixtureCandidates;
}
