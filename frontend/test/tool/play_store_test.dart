import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/release_notes_parser.dart';

import '../../tool/play/release_notes.dart';

void main() {
  Release release(List<String> added, [List<String> fixed = const []]) => Release(
    version: '1.0.0',
    date: DateTime(2027),
    sections: [
      (title: 'Added', items: added),
      if (fixed.isNotEmpty) (title: 'Fixed', items: fixed),
    ],
  );

  test('Google Play gets the notes as plain text', () {
    expect(
      playReleaseNotes(release(['**Trades**: swap cards.', 'More pulls.'], ['A bug.'])),
      'Added\n• Trades: swap cards.\n• More pulls.\nFixed\n• A bug.',
    );
  });

  test('notes too long for Google Play lose whole changes, and say where the rest is', () {
    final notes = playReleaseNotes(release(['First.', 'x' * 430], ['y' * 100]));
    expect(notes, 'Added\n• First.\n• ${'x' * 430}\nMore in the app: account menu, What\'s new.');
    expect(notes.length, lessThanOrEqualTo(playNotesLimit));

    expect(playReleaseNotes(release(['z' * 600])), 'More in the app: account menu, What\'s new.');
  });

  test('every version in the release notes fits on Google Play', () {
    for (final release in parseReleaseNotes(File('../CHANGELOG.md').readAsStringSync())) {
      final notes = playReleaseNotes(release);
      expect(notes.runes.length, lessThanOrEqualTo(playNotesLimit), reason: release.version);
      expect(notes, isNotEmpty, reason: release.version);
    }
  });

  test('the store listing keeps to Google Play\'s limits', () {
    const limits = {'title': 30, 'short_description': 80, 'full_description': 4000};
    for (final MapEntry(key: name, value: limit) in limits.entries) {
      final text = File(
        'android/fastlane/metadata/android/en-US/$name.txt',
      ).readAsStringSync().trim();
      expect(text, isNotEmpty, reason: name);
      expect(text.runes.length, lessThanOrEqualTo(limit), reason: name);
    }
  });
}
