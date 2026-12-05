import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../backend/sketch_json.dart';
import 'game_session.dart';
import 'png_text.dart';
import 'rules/models.dart';
import 'rules/setup_plan.dart';
import 'rules/themes.dart';
import 'widgets/download_drawing_button.dart';
import 'widgets/sketch_canvas.dart';

/// The details of drawings that downloads carry: as text fields of their
/// PNG files ([PngText]) and, for all of a server's drawings, in a zip with
/// their strokes ([drawingsZip]).
abstract final class DrawingDetails {
  static const software = 'Drawing Duel';

  /// What a player's download of a character of theirs says about it: what
  /// the game shows them, without boosts, fights or rankings.
  static Map<String, String> ofCard(CharacterCard card) => {
    'Title': _title(card.subject, card.title),
    'Author': card.artist,
    'Software': software,
    'Character': card.title,
    'Subject': card.subject,
    'Rarity': card.rarity.label,
    'Prompt': card.prompt,
    if (card.theme case final theme?) 'Theme': theme.label,
    if (card.promptAuthor case final author?)
      'Prompt author': author
    else if (card.premadePrompt)
      'Prompt author': _premade,
    'Day': card.day == 0 ? _setup : '${card.day}',
  };

  /// Every detail of a [drawing] of [export] (see [DrawingExport]), for
  /// server admins' downloads.
  static Map<String, String> ofExport(DrawingExport export, Map<String, Object?> drawing) {
    final subject = _name(drawing['subject']);
    final title = drawing['title'] as String;
    final day = drawing['day'] as int?;
    final fights = [for (final fight in drawing['fights'] as List? ?? const []) fight as Map];
    String fightsWhere(bool? won) {
      final picked = fights.where((f) => f['won'] == won).toList();
      return picked.isEmpty ? '' : '${picked.length}: ${picked.map(_fight).join('; ')}';
    }

    return {
      'Title': _title(subject, title),
      'Author': _name(drawing['artist']),
      'Creation Time': drawing['created_at'] as String? ?? '',
      'Software': software,
      'Character': title,
      'Subject': subject,
      'Rarity': _rarity(drawing['rarity']),
      'Prompt': switch (drawing['prompt']) {
        'challenger' => 'Challenger',
        final String prompt => SetupPrompt.values.asNameMap()[prompt]?.label ?? prompt,
        _ => '',
      },
      'Theme': switch (drawing['theme']) {
        final String theme => DailyTheme.values.asNameMap()[theme]?.label ?? theme,
        _ => '',
      },
      'Hint': drawing['hint'] as String? ?? '',
      'Prompt author': switch (drawing['prompt_author']) {
        final Map author => _name(author),
        _ => drawing['premade_prompt'] == true ? _premade : '',
      },
      'Day': day == null ? _setup : '$day',
      'Date': drawing['date'] as String? ?? '',
      'Server': export.code,
      'Boosts': _boosts(drawing['boosts'] as List? ?? const []),
      'Fights won': fightsWhere(true),
      'Fights lost': fightsWhere(false),
      'Fights undecided': fightsWhere(null),
      'Weekly hero': switch (drawing['weekly_hero']) {
        final Map hero => [
          if (hero['place'] case final int place) '${_ordinal(place)} place',
          'week ending on day ${hero['day']}',
          if (hero['rarity'] != null) _rarity(hero['rarity']),
          if (hero['stars'] case final int stars) '$stars★',
        ].join(', '),
        _ => '',
      },
      'Arena': _arena(drawing['arena_votes'] as List? ?? const []),
      'Arena hero': switch (drawing['arena_hero']) {
        final Map hero => [
          if (hero['place'] case final int place) '${_ordinal(place)} place',
          'Arena of day ${hero['week']}',
          if (hero['rarity'] != null) _rarity(hero['rarity']),
        ].join(', '),
        _ => '',
      },
      'Drawing ID': drawing['id'] as String,
    };
  }

  static const _setup = 'Setup';
  static const _premade = 'Premade title';

  static String _title(String subject, String title) => '$subject - $title';

  static String _name(Object? player) => switch (player) {
    {'name': final String name} => name,
    _ => '',
  };

  static String _rarity(Object? name) => Rarity.values.asNameMap()[name]?.label ?? '$name';

  static String _ordinal(int n) => switch (n) {
    1 => '1st',
    2 => '2nd',
    3 => '3rd',
    _ => '${n}th',
  };

  /// E.g. "3★: Sam 2★, Robin 1★ (by chance)".
  static String _boosts(List boosts) {
    if (boosts.isEmpty) return '';
    final total = boosts.fold<int>(0, (sum, b) => sum + ((b as Map)['stars'] as int));
    final each = [
      for (final b in boosts.cast<Map>())
        '${_name(b['booster'])} ${b['stars']}★${b['by_chance'] == true ? ' (by chance)' : ''}',
    ];
    return '$total★: ${each.join(', ')}';
  }

  /// E.g. "day 4 against Alex's fighters" or "day 4 as Alex's fighter
  /// against Baron of the Brunch Table".
  static String _fight(Map fight) => switch (fight['role']) {
    'challenger' => "day ${fight['day']} against ${_name(fight['owner'])}'s fighters",
    _ => "day ${fight['day']} as ${_name(fight['owner'])}'s fighter against ${fight['challenger_title']}",
  };

  /// E.g. "3 won, 1 lost, 1 draw".
  static String _arena(List votes) {
    if (votes.isEmpty) return '';
    int count(String result) => votes.where((v) => (v as Map)['result'] == result).length;
    final draws = count('draw');
    return '${count('won')} won, ${count('lost')} lost, $draws ${draws == 1 ? 'draw' : 'draws'}';
  }
}

/// A zip of all of [export]'s drawings: each as a PNG with its details
/// ([DrawingDetails.ofExport]) in a folder per day, `drawings/setup` and
/// `drawings/day-002` on, and `drawings.json`: the export with each
/// drawing's strokes as stored (`sketch`) and its file in the zip (`file`).
/// [sketchOf] loads a drawing's strokes; [onProgress] follows them.
Future<Uint8List> drawingsZip(
  DrawingExport export,
  Future<Sketch> Function(String id) sketchOf, {
  void Function(int done, int total)? onProgress,
}) async {
  final drawings = export.drawings;
  final archive = Archive();
  final taken = <String>{};
  final entries = <Map<String, Object?>>[];
  onProgress?.call(0, drawings.length);
  for (final (i, drawing) in drawings.indexed) {
    final sketch = await sketchOf(drawing['id'] as String);
    final day = drawing['day'] as int?;
    final folder = 'drawings/${day == null ? 'setup' : 'day-${'$day'.padLeft(3, '0')}'}';
    final name = DownloadDrawingButton.fileName(DrawingDetails._name(drawing['subject']), drawing['title'] as String);
    var path = '$folder/$name';
    for (var n = 2; !taken.add(path.toLowerCase()); n++) {
      path = '$folder/${name.substring(0, name.length - 4)} ($n).png';
    }
    final png = PngText.write(await sketchPng(sketch), DrawingDetails.ofExport(export, drawing));
    // Already compressed.
    archive.add(ArchiveFile.bytes(path, png)..compression = CompressionType.none);
    entries.add({...drawing, 'file': path, 'sketch': SketchJson.encode(sketch)});
    onProgress?.call(i + 1, drawings.length);
  }
  final json = const JsonEncoder.withIndent('  ').convert({...export.json, 'drawings': entries});
  archive.add(ArchiveFile.bytes('drawings.json', utf8.encode(json)));
  return ZipEncoder().encodeBytes(archive);
}
