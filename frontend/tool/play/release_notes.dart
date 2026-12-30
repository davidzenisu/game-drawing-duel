// Writes the release notes Google Play shows for the latest version, from
// CHANGELOG.md. Used by the "Android release" workflow, in frontend/:
//
//   dart run tool/play/release_notes.dart ../CHANGELOG.md notes.txt

import 'dart:io';

import 'package:frontend/game/release_notes_parser.dart';

/// The longest release notes Google Play takes, in characters.
const playNotesLimit = 500;

const _more = 'More in the app: account menu, What\'s new.';

/// [release]'s notes as plain text, at most [playNotesLimit] characters: as
/// many of its changes as fit, then where to read the rest.
String playReleaseNotes(Release release) {
  final lines = <String>[
    for (final section in release.sections) ...[
      section.title,
      for (final item in section.items) '• ${item.replaceAll('**', '')}',
    ],
  ];
  final all = lines.join('\n');
  if (all.runes.length <= playNotesLimit) return all;

  final kept = <String>[];
  for (final line in lines) {
    if ([...kept, line, _more].join('\n').runes.length > playNotesLimit) break;
    kept.add(line);
  }
  // No section title without a change below it.
  while (kept.isNotEmpty && !kept.last.startsWith('•')) {
    kept.removeLast();
  }
  return [...kept, _more].join('\n');
}

void main(List<String> arguments) {
  final [changelog, output] = arguments;
  final latest = parseReleaseNotes(File(changelog).readAsStringSync()).first;
  File(output).writeAsStringSync(playReleaseNotes(latest));
}
