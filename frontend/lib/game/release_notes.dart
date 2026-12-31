import 'package:flutter/services.dart';

import 'release_notes_parser.dart';

export 'release_notes_parser.dart';

/// Where the app bundles the release notes: the repository's own file.
const releaseNotesAsset = 'assets/CHANGELOG.md';

List<Release>? _loaded;

/// The release notes in [bundle], or the app's own, loaded once.
Future<List<Release>> loadReleaseNotes([AssetBundle? bundle]) async {
  if (bundle != null) return _load(bundle);
  return _loaded ??= await _load(rootBundle);
}

/// The version of the installed app: the latest one in its release notes.
Future<String> installedVersion() async => (await loadReleaseNotes()).first.version;

Future<List<Release>> _load(AssetBundle bundle) async =>
    parseReleaseNotes(await bundle.loadString(releaseNotesAsset));
