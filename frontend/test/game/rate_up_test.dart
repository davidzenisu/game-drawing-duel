import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/gacha.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/screens/gacha_screen.dart';
import 'package:frontend/game/widgets/banner_art.dart';
import 'package:frontend/game/widgets/card_art.dart';
import 'package:frontend/game/widgets/hub_tile.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../helpers.dart';

/// A mockup game played to the Monday after its first finale.
Future<MockGameSession> _afterTheFinale() async {
  // Day 1 is a Monday: the finale is on day 7, its heroes join on day 8.
  return launchedGame(launchDate: firstMonday, day: 8);
}

/// Expects no text under [of] to be cut off with an ellipsis.
void expectNothingCutOff(WidgetTester tester, Finder of, String reason) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.descendant(of: of, matching: find.byType(RichText)),
  )) {
    expect(
      paragraph.didExceedMaxLines,
      isFalse,
      reason: '$reason: ${paragraph.text.toPlainText()}',
    );
  }
}

Finder _bannerArt(GachaBanner banner) =>
    find.byWidgetPredicate((w) => w is BannerArt && w.banner == banner);

void main() {
  testWidgets(
    'the weekly hero and its player\'s setup legend are rate-up, on summon and in the pool',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = await _afterTheFinale();
      final heroes = [for (final hero in controller.weeklyHeroes) hero.card];
      expect([for (final hero in heroes) hero.rarity], [Rarity.hero]);
      final hero = heroes.single;
      // The starter legend of the player it portrays joins it.
      final legends = [
        for (final card in controller.pool)
          if (card.day == 0 && card.rarity == Rarity.legend && card.subject == hero.subject) card,
      ];
      expect(legends, hasLength(1));
      expect(controller.rateUp, {hero.id, for (final card in legends) card.id});
      final featured = [hero, ...legends];
      final chances = GachaMachine.characterChances(controller.pool, controller.rateUp);

      await tester.pumpWidget(MaterialApp(home: GachaScreen(controller: controller)));
      await tester.pump();
      final banner = find.ancestor(of: find.text('Rate up this week'), matching: find.byType(Card));
      expect(banner, findsOneWidget);
      expect(
        find.descendant(of: banner, matching: find.text(hero.subject)),
        findsNWidgets(featured.length),
      );
      // Titles can repeat: the premade ones of a description are shared.
      final titles = featured.map((card) => card.title);
      for (final title in titles.toSet()) {
        expect(
          find.descendant(of: banner, matching: find.text(title)),
          findsNWidgets(titles.where((t) => t == title).length),
          reason: 'named, summoned or not',
        );
      }
      expect(tester.takeException(), isNull, reason: 'fits a phone');
      // The pulls are pinned to the bottom of the screen: in view without
      // scrolling, and still there once scrolled down to the rates.
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      void expectPullsInView(String reason) {
        for (final label in ['Pull ×1', 'Pull ×10']) {
          final rect = tester.getRect(find.text(label));
          expect(rect.top >= 0 && rect.bottom <= screen.height, isTrue, reason: '$label $reason');
        }
      }

      expectPullsInView('without scrolling');
      // With the summon button's look while they can be pressed.
      for (final label in ['Pull ×1', 'Pull ×10']) {
        expect(
          find.ancestor(of: find.text(label), matching: find.byType(SummonGlow)),
          findsOneWidget,
          reason: label,
        );
      }
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pump();
      expectPullsInView('once scrolled down');
      expect(find.text('Rates'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await tester.pump();
      // The weekly banner shows them off, drawings and all.
      final art = tester.widget<BannerArt>(_bannerArt(GachaBanner.weekly));
      expect({for (final card in art.featured) card.id}, controller.rateUp);
      final standees = tester.widgetList<Standee>(
        find.descendant(of: _bannerArt(GachaBanner.weekly), matching: find.byType(Standee)),
      );
      expect(standees.map((s) => s.card.id).toSet(), controller.rateUp);
      expect(standees.every((s) => !s.hidden), isTrue, reason: 'a spoiler of what you can pull');

      final open = find.text('See what you can pull');
      await tester.ensureVisible(open);
      await tester.pump();
      await tester.tap(open);
      // Upgrade effects keep animating, so the screen never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Rate up'), findsNWidgets(controller.rateUp.length));
      expect(find.text('Weekly hero'), findsOneWidget);
      expect(
        chances[hero.id],
        greaterThan(chances[controller.pool.firstWhere((c) => c.rarity == Rarity.basic).id]!),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('the standard banner is always there, the weekly one from the first finale on', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = MockGameSession(seed: 1, launchDate: DateTime.utc(2026, 10, 5, 12));
    await controller.signUp('Pat');
    await controller.createServer(['Alex', 'Sam', 'Robin', 'Kim', 'Jo']);
    while (!controller.server.everyoneJoined) {
      await controller.refreshServer();
    }
    await controller.startSetup();
    for (final assignment in controller.assignments) {
      await controller.submitSetupDrawing(assignment, doodle, 'Title');
    }
    await controller.launch();
    await tester.pumpWidget(MaterialApp(home: GachaScreen(controller: controller)));
    await tester.pump();
    // The standard banner comes first, with the week's showcase from the
    // setup: a basic of the first player, a 2 star of the second and a legend
    // of the third.
    final standard = tester.widget<BannerArt>(_bannerArt(GachaBanner.standard));
    final players = [for (final p in controller.server.players) p.name];
    expect(
      [for (final c in standard.featured) (c.rarity, c.subject, c.day)],
      [
        (Rarity.basic, players[0], 0),
        (Rarity.adventurer, players[1], 0),
        (Rarity.legend, players[2], 0),
      ],
    );
    expect(find.text('★★★★ guaranteed within your next 10 standard pulls'), findsOneWidget);
    expect(find.text('Hero'), findsNothing, reason: 'no 3 stars among the setup drawings');
    expect(tester.takeException(), isNull, reason: 'fits a phone');

    // Swiping over shows the weekly banner, closed before the first finale.
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<BannerArt>(_bannerArt(GachaBanner.weekly)).locked, isTrue);
    expect(find.text('Opens once a finale crowns weekly heroes'), findsOneWidget);
    for (final label in ['Pull ×1', 'Pull ×10']) {
      final button = find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(tester.widget<ButtonStyleButton>(button).onPressed, isNull, reason: label);
      expect(
        find.ancestor(of: find.text(label), matching: find.byType(SummonGlow)),
        findsNothing,
        reason: 'plain',
      );
    }
    await tester.tap(find.bySemanticsLabel('Standard banner'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('★★★★ guaranteed within your next 10 standard pulls'), findsOneWidget);

    for (var day = 1; day < 8; day++) {
      await controller.advanceDay();
    }
    await tester.pump();
    expect(
      find.text('Rate up this week'),
      findsOneWidget,
      reason: 'the weekly banner comes first once open',
    );
    expect(tester.widget<BannerArt>(_bannerArt(GachaBanner.weekly)).locked, isFalse);
    expect(find.textContaining('standard pulls'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Standard banner'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Rate up this week'), findsNothing);
    expect(find.text('★★★★ guaranteed within your next 10 standard pulls'), findsOneWidget);
    // A new week: each slot moves on to the next player.
    expect(
      [
        for (final c in tester.widget<BannerArt>(_bannerArt(GachaBanner.standard)).featured)
          (c.rarity, c.subject),
      ],
      [(Rarity.basic, players[1]), (Rarity.adventurer, players[2]), (Rarity.legend, players[3])],
    );

    final pull = find.text('Pull ×1');
    await tester.ensureVisible(pull);
    await tester.pump();
    await tester.tap(pull);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Pull heroes'), findsOneWidget, reason: 'asks first');
    expect(find.text('to pull 1 hero?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Pull'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      controller.collection.every((o) => o.card.day == 0),
      isTrue,
      reason: 'only setup drawings on standard',
    );
    expect(controller.gachaStatus.totalPulls, 1);
    expect(controller.gachaStatus.beginnerPullsLeft, anyOf(isNull, 9));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the weekly banner shows how long its rate-up lasts, the standard one not', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = await _afterTheFinale();
    // Day 8 is a Monday: the rate-up lasts until next Monday, midnight UTC.
    expect(controller.rateUpEndsAt(DateTime.utc(2026, 11, 30, 0, 30)), DateTime.utc(2026, 12, 7));
    expect(controller.rateUpEndsAt(DateTime.utc(2026, 11, 30, 23, 59)), DateTime.utc(2026, 12, 7));

    await tester.pumpWidget(MaterialApp(home: GachaScreen(controller: controller)));
    await tester.pump();
    final now = DateTime.now().toUtc();
    final left = DateTime.utc(now.year, now.month, now.day + 7).difference(now);
    expect(find.text('${left.inDays} days left'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Standard banner'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('days left'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test("pulls from the mockup's pool favour its rate-up", () async {
    final controller = await _afterTheFinale();
    // The 3 star of the week's heroes.
    final hero = controller.weeklyHeroes.firstWhere((h) => h.card.rarity == Rarity.hero).card;
    final heroes = controller.pool.where((c) => c.rarity == Rarity.hero).length;
    final gacha = GachaMachine(random: Random(3));
    var landed = 0, picked = 0;
    for (var i = 0; i < 20000; i++) {
      final card = gacha.pull(
        controller.pool,
        banner: GachaBanner.weekly,
        rateUp: controller.rateUp,
      );
      if (card.rarity != Rarity.hero) continue;
      landed++;
      if (card.id == hero.id) picked++;
    }
    // Half of the 3 star pulls, or all of them if it's the only one.
    expect(picked / landed, closeTo(heroes == 1 ? 1 : GachaMachine.rateUp / 100, 0.05));
  });

  testWidgets('a starter legend you choose is rated up on the standard banner until you pull it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A seed whose pulls land on the chosen legend.
    final controller = await launchedGame(launchDate: firstMonday, day: 3, seed: 8);
    expect(controller.standardRateUp, isNull);
    expect(controller.canChooseStandardRateUp, isTrue);
    final legends = controller.starterLegends;
    expect(legends, isNotEmpty);
    expect(legends.every((c) => c.day == 0 && c.rarity == Rarity.legend), isTrue);
    // Only the ones you don't own yet: not the legends you drew yourself.
    final owned = {for (final o in controller.collection) o.card.id};
    expect(legends.where((c) => owned.contains(c.id)), isEmpty);
    expect(
      controller.pool.where((c) => c.day == 0 && c.rarity == Rarity.legend && owned.contains(c.id)),
      isNotEmpty,
      reason: 'you drew some',
    );

    await tester.pumpWidget(MaterialApp(home: GachaScreen(controller: controller)));
    await tester.pump();
    final yours = controller.pool.firstWhere(
      (c) => c.day == 0 && c.rarity == Rarity.legend && owned.contains(c.id),
    );
    await expectLater(
      controller.chooseStandardRateUp(yours),
      throwsStateError,
      reason: 'you own it',
    );
    expect(find.text('Choose your rate-up'), findsOneWidget);
    expect(find.textContaining('days left'), findsNothing, reason: 'nothing to count down yet');
    await tester.tap(find.text('Choose a legend'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final dialog = find.byType(StandardRateUpDialog);
    expect(dialog, findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.byType(ListTile)),
      findsNWidgets(legends.length),
    );
    expectNothingCutOff(tester, dialog, 'the titles show in full on a phone');
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Rate up')).onPressed,
      isNull,
      reason: 'pick one first',
    );
    final legend = legends.last;
    await tester.tap(find.descendant(of: dialog, matching: find.byType(ListTile)).last);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Rate up'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(controller.standardRateUp, legend.id);
    expect(controller.canChooseStandardRateUp, isFalse);
    expect(controller.rateUpOf(GachaBanner.standard), {legend.id});
    expect(find.text('Choose a legend'), findsNothing);
    expect(find.text('Your rate-up'), findsOneWidget);
    expect(find.textContaining('days left'), findsNothing, reason: 'it lasts until you pull it');
    // It takes the legend's place in the banner's showcase.
    final featured = tester.widget<BannerArt>(_bannerArt(GachaBanner.standard)).featured;
    expect([for (final c in featured) c.rarity], [Rarity.basic, Rarity.adventurer, Rarity.legend]);
    expect(featured.last.id, legend.id);
    expectNothingCutOff(
      tester,
      _bannerArt(GachaBanner.standard),
      'the caption shows the whole title',
    );
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    await expectLater(
      controller.chooseStandardRateUp(legends.first),
      throwsStateError,
      reason: 'once',
    );

    // It holds across weeks.
    while (controller.day < 10) {
      await controller.advanceDay();
    }
    expect(controller.standardRateUp, legend.id);
    expect(controller.canChooseStandardRateUp, isFalse);

    // Until you pull it: then it's used up, with no second choice.
    while (controller.standardRateUpPulled == null && controller.canAffordPull(1)) {
      await controller.pull(1);
    }
    expect(controller.standardRateUpPulled, legend.id);
    expect(controller.standardRateUp, isNull);
    expect(controller.rateUpOf(GachaBanner.standard), isEmpty);
    expect(controller.canChooseStandardRateUp, isFalse);
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Standard banner'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Rate-up used'), findsOneWidget);
    expect(find.text('Choose a legend'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('speed sessions have no standard rate-up to choose', () async {
    final controller = await launchedGame(speed: true);
    expect(controller.canChooseStandardRateUp, isFalse);
    await expectLater(
      controller.chooseStandardRateUp(controller.starterLegends.first),
      throwsStateError,
    );
  });

  test("the mockup's standard pulls favour the legend you chose", () async {
    final controller = await launchedGame(launchDate: firstMonday, day: 2);
    final legend = controller.starterLegends.first;
    await controller.chooseStandardRateUp(legend);
    final legends = controller.pool.where((c) => c.rarity == Rarity.legend).length;
    final gacha = GachaMachine(random: Random(5));
    var landed = 0, picked = 0;
    for (var i = 0; i < 20000; i++) {
      final card = gacha.pull(controller.pool, rateUp: controller.rateUpOf(GachaBanner.standard));
      if (card.rarity != Rarity.legend) continue;
      landed++;
      if (card.id == legend.id) picked++;
    }
    expect(legends, greaterThan(1));
    expect(picked / landed, closeTo(GachaMachine.rateUp / 100, 0.05));
  });
}
