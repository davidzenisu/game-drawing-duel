import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/content.dart';
import 'package:frontend/game/rules/content_csv.dart';
import 'package:frontend/game/rules/setup_plan.dart';
import 'package:frontend/game/rules/themes.dart';

void main() {
  group('hints', () {
    test('reads one hint per row under the header, of any theme', () {
      final read = ContentCsv.hints(
        '﻿theme,description,premade_title\r\n'
        'volcano, a challenger who burns dinner every night ,Smoke Alarm Summoner\r\n'
        '\r\n'
        'snow,"a challenger staring into the freezer, unable to decide",The One Who Holds the Freezer Door Open\n'
        'castle,"a challenger who says ""because I said so""",Decree-Maker of the Household\n',
      );
      expect(read.problems, isEmpty);
      expect(read.drafts.map((d) => (d.pool, d.text, d.premadeTitle)), [
        (HintPool.volcano, 'a challenger who burns dinner every night', 'Smoke Alarm Summoner'),
        (
          HintPool.snow,
          'a challenger staring into the freezer, unable to decide',
          'The One Who Holds the Freezer Door Open',
        ),
        (
          HintPool.castle,
          'a challenger who says "because I said so"',
          'Decree-Maker of the Household',
        ),
      ]);
    });

    test('takes Christmas hints too', () {
      final read = ContentCsv.hints(
        'theme,description,premade_title\nchristmas,a tree thief,Spruce Goose',
      );
      expect(read.problems, isEmpty);
      expect(read.drafts.single.pool, HintPool.christmas);
    });

    test('there is a pool per theme, named like it, and the Christmas one', () {
      expect(HintPool.values.map((p) => p.name), [
        for (final theme in DailyTheme.values) theme.name,
        'christmas',
      ]);
      expect(
        DailyTheme.values.map((t) => HintPool.of(t).name),
        DailyTheme.values.map((t) => t.name),
      );
    });

    test('the header is checked, ignoring case', () {
      expect(ContentCsv.hints('Theme,Description,Premade_Title\nforest,a,b').isRejected, isFalse);
      expect(ContentCsv.hints('description,theme,premade_title\nforest,a,b').problems, [
        'Line 1: the first line must be the header "theme,description,premade_title".',
      ]);
      expect(ContentCsv.hints('theme;description;premade_title\nforest;a;b').isRejected, isTrue);
    });

    test('a file with any wrong row is rejected whole, every problem listed by line', () {
      final read = ContentCsv.hints(
        'theme,description,premade_title\n'
        'volcano,a toast burner,The Toast Incinerator\n'
        'moon,a moon walker,Moon Walker\n'
        'snow,,Nobody\n'
        'snow,a skier,\n'
        'snow,a long one,${'x' * 61}\n'
        'snow,a skier\n'
        'snow,"a skier,Unclosed\n'
        'volcano,A Toast Burner,Again\n',
      );
      expect(read.drafts, isEmpty);
      expect(read.problems, [
        'Line 3: unknown theme "moon", use one of forest, beach, volcano, snow, jungle, space, castle, sunken, bazaar, swamp, temple, frontier, sky, candy, christmas.',
        'Line 4: the description is empty.',
        'Line 5: the premade title is empty.',
        'Line 6: the premade title is longer than 60 characters.',
        'Line 7: 2 fields instead of 3 (theme,description,premade_title).',
        'Line 8: a quote is not closed.',
        'Line 9: the same as line 2.',
      ]);
    });

    test('the same description is fine in another theme', () {
      final read = ContentCsv.hints(
        'theme,description,premade_title\nvolcano,a toast burner,A\nsnow,a toast burner,B',
      );
      expect(read.drafts, hasLength(2));
    });

    test('empty files, files with no rows and more than 1000 rows are rejected', () {
      expect(ContentCsv.hints('').problems, ['The file is empty.']);
      expect(ContentCsv.hints('theme,description,premade_title\n\n').problems, [
        'The file has no rows under its header.',
      ]);
      String rows(int count) => [
        'theme,description,premade_title',
        for (var i = 0; i < count; i++) 'forest,a walker no. $i,Walker $i',
      ].join('\n');
      expect(ContentCsv.hints(rows(1000)).drafts, hasLength(1000));
      expect(ContentCsv.hints(rows(1001)).problems, [
        'The file has 1001 rows: at most 1000 at once.',
      ]);
    });
  });

  group('starter prompts', () {
    test('reads one starter prompt per row under the header, of any type', () {
      final read = ContentCsv.setupHints(
        'prompt,text\nalter,Them by night\nmage,"Their talent, hidden"\n',
      );
      expect(read.problems, isEmpty);
      expect(read.drafts.map((d) => (d.prompt, d.text)), [
        (SetupPrompt.alter, 'Them by night'),
        (SetupPrompt.mage, 'Their talent, hidden'),
      ]);
    });

    test('a file with any wrong row is rejected whole', () {
      final read = ContentCsv.setupHints(
        'prompt,text\n'
        'alter,Them by night\n'
        'wizard,Them\n'
        'mage, \n'
        'alter,them BY night\n',
      );
      expect(read.drafts, isEmpty);
      expect(read.problems, [
        'Line 3: unknown prompt type "wizard", use one of basic, alter, knight, mage, rogue, hero, legend.',
        'Line 4: the text is empty.',
        'Line 5: the same as line 2.',
      ]);
      expect(ContentCsv.setupHints('theme,description,premade_title\nforest,a,b').problems, [
        'Line 1: the first line must be the header "prompt,text".',
      ]);
    });
  });
}
