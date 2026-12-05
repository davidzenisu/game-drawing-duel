import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/drawing_details.dart';
import 'package:frontend/game/drawings_zip.dart';
import 'package:frontend/game/game_session.dart';
import 'package:frontend/game/png_text.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/themes.dart';

import '../helpers.dart';

Map<String, Object?> _player(int position, String name) => {'position': position, 'name': name};

/// A server's export, as the API sends it: a setup drawing, and a
/// challenger with boosts, fights, a crown and Arena votes.
final _export = DrawingExport({
  'code': '123456',
  'mode': 'regular',
  'is_test': false,
  'created_at': '2026-10-01T10:00:00Z',
  'launched_at': '2026-10-02T10:00:00Z',
  'exported_at': '2026-10-20T10:00:00Z',
  'players': [_player(0, 'Alex'), _player(1, 'Sam'), _player(2, 'Robin')],
  'trophies': [
    {'player': _player(1, 'Sam'), 'stat': 'busy', 'day': 7, 'won_at': '2026-10-09T00:00:00Z'},
  ],
  'drawings': [
    {
      'id': 'setup-1',
      'title': 'Baron of the Brunch Table',
      'rarity': 'basic',
      'prompt': 'basic',
      'day': null,
      'date': null,
      'created_at': '2026-10-01T11:00:00Z',
      'artist': _player(2, 'Robin'),
      'subject': _player(0, 'Alex'),
      'theme': null,
      'hint': null,
      'prompt_author': null,
      'premade_prompt': false,
      'boosts': <Object?>[],
      'fights': [
        {
          'role': 'fighter',
          'day': 4,
          'date': '2026-10-05',
          'owner': _player(2, 'Robin'),
          'by_chance': false,
          'challenger_id': 'challenger-1',
          'challenger_title': 'Queen of Snooze',
          'fighters': <Object?>[],
          'boosts': 3,
          'fighter_stars': 2,
          'challenger_stars': 5,
          'won': false,
        },
      ],
      'weekly_hero': null,
      'arena_votes': <Object?>[],
      'arena_hero': null,
    },
    {
      'id': 'challenger-1',
      'title': 'Queen of Snooze',
      'rarity': 'hero',
      'prompt': 'challenger',
      'day': 2,
      'date': '2026-10-03',
      'created_at': '2026-10-03T18:00:00Z',
      'artist': _player(0, 'Alex'),
      'subject': _player(1, 'Sam'),
      'theme': 'snow',
      'hint': 'Who sleeps the longest',
      'prompt_author': _player(2, 'Robin'),
      'premade_prompt': false,
      'boosts': [
        {'booster': _player(1, 'Sam'), 'day': 3, 'stars': 2, 'by_chance': false, 'boosted_at': '2026-10-04T09:00:00Z'},
        {'booster': _player(2, 'Robin'), 'day': 3, 'stars': 1, 'by_chance': true, 'boosted_at': '2026-10-05T00:00:00Z'},
      ],
      'fights': [
        {
          'role': 'challenger',
          'day': 4,
          'date': '2026-10-05',
          'owner': _player(2, 'Robin'),
          'by_chance': false,
          'challenger_id': 'challenger-1',
          'challenger_title': 'Queen of Snooze',
          'fighters': <Object?>[],
          'boosts': 3,
          'fighter_stars': 2,
          'challenger_stars': 5,
          'won': true,
        },
      ],
      'weekly_hero': {'day': 7, 'place': 1, 'stars': 9, 'rarity': 'legend', 'decided_at': '2026-10-09T00:00:00Z'},
      'arena_votes': [
        {'week': 7, 'day': 9, 'voter': _player(1, 'Sam'), 'opponent_id': 'x', 'opponent_title': 'X', 'result': 'won'},
        {
          'week': 7,
          'day': 9,
          'voter': _player(2, 'Robin'),
          'opponent_id': 'x',
          'opponent_title': 'X',
          'result': 'draw',
        },
      ],
      'arena_hero': null,
    },
    // Same subject and title as the first, in the same folder.
    {
      'id': 'setup-2',
      'title': 'Baron of the Brunch Table',
      'rarity': 'basic',
      'prompt': 'basic',
      'day': null,
      'date': null,
      'created_at': '2026-10-01T12:00:00Z',
      'artist': _player(1, 'Sam'),
      'subject': _player(0, 'Alex'),
      'theme': null,
      'hint': null,
      'prompt_author': null,
      'premade_prompt': false,
      'boosts': <Object?>[],
      'fights': <Object?>[],
      'weekly_hero': null,
      'arena_votes': <Object?>[],
      'arena_hero': null,
    },
  ],
});

void main() {
  test("a player's download says what the game shows of the character, no boosts or rankings", () {
    const card = CharacterCard(
      id: 'c1',
      subject: 'Sam',
      title: 'Queen of Snooze',
      rarity: Rarity.hero,
      prompt: 'Challenger: Snowy Peaks',
      artist: 'Alex',
      sketch: doodle,
      day: 2,
      theme: DailyTheme.snow,
      promptAuthor: 'Robin',
    );
    expect(DrawingDetails.ofCard(card), {
      'Title': 'Sam - Queen of Snooze',
      'Author': 'Alex',
      'Software': 'Drawing Duel',
      'Character': 'Queen of Snooze',
      'Subject': 'Sam',
      'Rarity': 'Hero',
      'Prompt': 'Challenger: Snowy Peaks',
      'Theme': DailyTheme.snow.label,
      'Prompt author': 'Robin',
      'Day': '2',
    });
    const premade = CharacterCard(
      id: 'c2',
      subject: 'Sam',
      title: 'Nap Knight',
      rarity: Rarity.basic,
      prompt: 'Challenger',
      artist: 'Alex',
      sketch: doodle,
      day: 3,
      premadePrompt: true,
    );
    expect(DrawingDetails.ofCard(premade)['Prompt author'], 'Premade title');
    const setup = CharacterCard(
      id: 'c3',
      subject: 'Sam',
      title: 'Sam',
      rarity: Rarity.basic,
      prompt: 'Basic',
      artist: 'Alex',
      sketch: doodle,
    );
    expect(DrawingDetails.ofCard(setup), allOf(containsPair('Day', 'Setup'), isNot(contains('Prompt author'))));
  });

  test("an admin's download holds every detail of the drawing", () {
    final [setup, challenger, _] = _export.drawings;
    final details = DrawingDetails.ofExport(_export, challenger);
    expect(details, {
      'Title': 'Sam - Queen of Snooze',
      'Author': 'Alex',
      'Creation Time': '2026-10-03T18:00:00Z',
      'Software': 'Drawing Duel',
      'Character': 'Queen of Snooze',
      'Subject': 'Sam',
      'Rarity': 'Hero',
      'Prompt': 'Challenger',
      'Theme': DailyTheme.snow.label,
      'Hint': 'Who sleeps the longest',
      'Prompt author': 'Robin',
      'Day': '2',
      'Date': '2026-10-03',
      'Server': '123456',
      'Boosts': '3★: Sam 2★, Robin 1★ (by chance)',
      'Fights won': "1: day 4 against Robin's fighters",
      'Fights lost': '',
      'Fights undecided': '',
      'Weekly hero': '1st place, week ending on day 7, Legend, 9★',
      'Arena': '1 won, 0 lost, 1 draw',
      'Arena hero': '',
      'Drawing ID': 'challenger-1',
    });
    final setupDetails = DrawingDetails.ofExport(_export, setup);
    expect(setupDetails['Prompt'], 'Basic');
    expect(setupDetails['Day'], 'Setup');
    expect(setupDetails['Fights lost'], "1: day 4 as Robin's fighter against Queen of Snooze");
  });

  testWidgets('all drawings zip up as PNGs with their details, and a JSON file with their strokes', (tester) async {
    await tester.runAsync(() async {
      final progress = <(int, int)>[];
      final zip = await drawingsZip(
        _export,
        (id) async => doodle,
        onProgress: (done, total) => progress.add((done, total)),
      );
      expect(progress, [(0, 3), (1, 3), (2, 3), (3, 3)]);

      final archive = ZipDecoder().decodeBytes(zip);
      expect(archive.files.map((f) => f.name), [
        'drawings/setup/Alex - Baron of the Brunch Table.png',
        'drawings/day-002/Sam - Queen of Snooze.png',
        'drawings/setup/Alex - Baron of the Brunch Table (2).png',
        'drawings.json',
      ]);
      final png = archive.findFile('drawings/day-002/Sam - Queen of Snooze.png')!.content;
      expect(PngText.read(png), containsPair('Prompt author', 'Robin'));

      final json = jsonDecode(utf8.decode(archive.findFile('drawings.json')!.content)) as Map;
      expect(json['code'], '123456');
      expect(json['trophies'], hasLength(1));
      final [first, second, third] = json['drawings'] as List;
      expect((second as Map)['file'], 'drawings/day-002/Sam - Queen of Snooze.png');
      expect(second['boosts'], hasLength(2));
      expect((third as Map)['file'], 'drawings/setup/Alex - Baron of the Brunch Table (2).png');
      expect((first as Map)['sketch'], {
        'strokes': [
          {
            'color': 0xFF000000,
            'width': 0.01,
            'points': [0.1, 0.1, 0.9, 0.9],
          },
        ],
      });
    });
  });
}
