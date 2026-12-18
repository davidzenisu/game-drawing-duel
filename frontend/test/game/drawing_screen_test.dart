import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/game_session.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/screens/drawing_recap_screen.dart';
import 'package:frontend/game/screens/drawing_screen.dart';
import 'package:frontend/game/sound.dart';
import 'package:frontend/game/widgets/card_art.dart';
import 'package:frontend/game/widgets/sketch_canvas.dart';
import 'package:frontend/theme/palette.dart';

void main() {
  testWidgets(
    'with sound on, the clock ticks each second, beeps the last 10 and buzzes when time is up',
    (tester) async {
      sound.setEffects(true);
      addTearDown(() => sound.setEffects(false));
      sound.played.clear();
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: DrawingScreen(
            subject: 'Sam',
            prompt: '"Sauna Lord"',
            hint: 'A challenger prompt',
            rarity: Rarity.hero,
            timeLimit: challengerDrawTime,
          ),
        ),
      );
      for (var i = 0; i < 92; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      final played = sound.played;
      expect(
        played.where((s) => s == 'timer_tick.mp3'),
        hasLength(79),
        reason: '89 down to 11 seconds left',
      );
      expect(played.where((s) => s == 'timer_final.mp3'), hasLength(10), reason: '10 down to 1');
      expect(played.where((s) => s == 'time_up.mp3'), hasLength(1));
      expect(played.last, 'time_up.mp3');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('every hurry takes 5s when it hits, at its time left', (tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: DrawingScreen(
          subject: 'Sam',
          prompt: '"Sauna Lord"',
          hint: 'A challenger prompt',
          rarity: Rarity.hero,
          timeLimit: challengerDrawTime,
          hurries: [
            HurryPlan(by: 'Alex', left: Duration(seconds: 45)),
            HurryPlan(by: 'Robin', left: Duration(seconds: 26)),
          ],
        ),
      ),
    );
    expect(find.text('1:30'), findsOneWidget);
    final canvas = tester.getRect(find.byType(SketchPad));

    // 45s in, with 45s left, Alex's hurry takes 5s.
    await tester.pump(const Duration(milliseconds: 45200));
    expect(find.text('Alex sent a hurry! -5s'), findsOneWidget);
    // Once the banner is in, the canvas is as big as before.
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester.getRect(find.byType(SketchPad)),
      canvas,
      reason: 'the banner floats over the top bar',
    );
    // The banner goes away after a few seconds.
    await tester.pump(const Duration(seconds: 4));
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: find.text('Alex sent a hurry! -5s'),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity,
      0,
    );
    // 59s in, with 26s left, Robin's takes 5s too.
    await tester.pump(const Duration(milliseconds: 10600));
    expect(find.text('Robin sent a hurry! -5s'), findsOneWidget);
    expect(tester.getRect(find.byType(SketchPad)), canvas);
    // 90s - 60.2s - 10s of hurries.
    expect(find.text('0:19'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  Future<DrawingResult?> drawWithHurries(
    WidgetTester tester,
    List<String> senders,
    double jitter,
    Set<String> seen,
  ) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    DrawingResult? result;
    final hits = Hurries.hits([for (final _ in senders) jitter]);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () async => result = await Navigator.of(context).push<DrawingResult>(
              MaterialPageRoute(
                builder: (_) => DrawingScreen(
                  subject: 'Sam',
                  prompt: '"Sauna Lord"',
                  hint: 'A challenger prompt',
                  rarity: Rarity.hero,
                  initialTitle: 'Sauna Lord',
                  titleLocked: true,
                  timeLimit: challengerDrawTime,
                  hurries: [
                    for (final (i, by) in senders.indexed) HurryPlan(by: by, left: hits[i]),
                  ],
                ),
              ),
            ),
            child: const Text('Draw'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Draw'));
    await tester.pumpAndSettle();
    final pad = tester.getRect(find.byType(SketchPad));
    await tester.dragFrom(pad.center, const Offset(80, 40));
    // Draw until under 15s are left, noting every hurry banner.
    final under15 = find.textContaining(RegExp(r'^0:(1[0-4]|0\d)$'));
    void note() => seen.addAll([
      for (final text in tester.widgetList<Text>(find.textContaining(' sent '))) text.data!,
    ]);
    note();
    for (var i = 0; i < 300 && under15.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      note();
    }
    expect(under15, findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    return result;
  }

  testWidgets('a few hurries hit one by one, all before the last 15s', (tester) async {
    final seen = <String>{};
    final result = await drawWithHurries(tester, ['Alex', 'Sam', 'Robin', 'Kim'], 0.5, seen);
    expect(seen, {
      for (final by in ['Alex', 'Sam', 'Robin', 'Kim']) '$by sent a hurry! -5s',
    });
    expect(result!.hurriedBy, ['Alex', 'Sam', 'Robin', 'Kim']);
  });

  testWidgets('a full day of hurries all hit before the last 15s, together if they must', (
    tester,
  ) async {
    final senders = ['Alex', 'Sam', 'Robin', 'Kim', 'Jo', 'Lee', 'Max', 'Ana', 'Tom'];
    final seen = <String>{};
    final result = await drawWithHurries(tester, senders, 0.9, seen);
    // 9 cuts of 5s fill the 40s from 55s to 15s left: they hit at once.
    expect(seen, {'Alex, Sam and 7 more sent hurries! -45s'});
    expect(result!.hurriedBy, senders);
  });

  test('hurries are spread between 55s and 15s left', () {
    for (final n in [1, 2, 4, 9]) {
      for (final jitter in [0.0, 0.5, 0.999]) {
        final hits = Hurries.hits(List.filled(n, jitter));
        expect(
          hits,
          everyElement(predicate<Duration>((d) => d >= Hurries.lastLeft && d <= Hurries.firstLeft)),
          reason: '$n × $jitter',
        );
        for (var i = 1; i < n; i++) {
          // The next one only hits once the time the one before took is gone.
          expect(
            hits[i],
            lessThanOrEqualTo(hits[i - 1] - Hurries.cut + const Duration(microseconds: 1)),
            reason: '$n × $jitter',
          );
        }
      }
    }
  });

  testWidgets('once the clock runs there is no backing out, and the result lists every hurry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    DrawingResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () async => result = await Navigator.of(context).push<DrawingResult>(
              MaterialPageRoute(
                builder: (_) => const DrawingScreen(
                  subject: 'Sam',
                  prompt: '"Sauna Lord"',
                  hint: 'A challenger prompt',
                  rarity: Rarity.hero,
                  initialTitle: 'Sauna Lord',
                  titleLocked: true,
                  timeLimit: challengerDrawTime,
                  noBackingOut: true,
                  hurries: [
                    HurryPlan(by: 'Alex', left: Duration(seconds: 45)),
                    HurryPlan(by: 'Robin', left: Duration(seconds: 26)),
                  ],
                ),
              ),
            ),
            child: const Text('Draw'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Draw'));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsNothing, reason: 'no back button while the clock runs');

    // The system back is refused too.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(DrawingScreen), findsOneWidget);
    expect(find.textContaining("There's no starting over"), findsOneWidget);

    ScaffoldMessenger.of(tester.element(find.byType(DrawingScreen))).hideCurrentSnackBar();
    // Draw a line, 20s in: Alex's hurry hit, Robin's not yet.
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 10));
    final pad = tester.getRect(find.byType(SketchPad));
    await tester.dragFrom(pad.center, const Offset(80, 40));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(DrawingScreen), findsNothing);
    expect(result!.title, 'Sauna Lord');
    expect(result!.hurriedBy, ['Alex', 'Robin'], reason: "Robin's counts though it didn't hit yet");
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the clock waits for Ready, and until then the prompt can be read and left', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 664);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<DrawingResult>(
                builder: (_) => const DrawingScreen(
                  subject: 'Daniel',
                  prompt: '"the Missing Guest"',
                  hint: 'Royal Castle',
                  rarity: Rarity.hero,
                  description: 'Who is a challenger forgetting their brunch date?',
                  initialTitle: 'the Missing Guest',
                  titleLocked: true,
                  timeLimit: challengerDrawTime,
                  noBackingOut: true,
                  nameplate: true,
                  startOnReady: true,
                  hurries: [HurryPlan(by: 'Alex', left: Duration(seconds: 45))],
                ),
              ),
            ),
            child: const Text('Draw'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Draw'));
    await tester.pumpAndSettle();
    final pad = tester.widget<SketchPad>(find.byType(SketchPad)).controller;

    // Reading the prompt takes no time.
    await tester.pump(const Duration(seconds: 60));
    expect(find.text('1:30'), findsOneWidget);
    expect(find.textContaining('sent a hurry'), findsNothing);
    await tester.tap(find.byTooltip('About this prompt'));
    await tester.pumpAndSettle();
    expect(find.text('Who is a challenger forgetting their brunch date?'), findsOneWidget);
    await tester.tap(find.text('Back to drawing'));
    await tester.pumpAndSettle();
    expect(pad.enabled, isFalse, reason: 'nothing can be drawn yet');
    expect(find.byType(BackButton), findsOneWidget, reason: 'leaving is still allowed');

    await tester.tap(find.text('Ready'));
    await tester.pump();
    expect(find.text('Ready'), findsNothing);
    expect(pad.enabled, isTrue);
    expect(find.byType(BackButton), findsNothing, reason: 'no backing out once the clock runs');
    await tester.dragFrom(tester.getRect(find.byType(SketchPad)).center, const Offset(60, 30));
    await tester.pump();
    expect(pad.isEmpty, isFalse);
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('1:20'), findsOneWidget);
    // Alex's hurry hits at 45s left, counted from Ready.
    await tester.pump(const Duration(milliseconds: 35400));
    expect(find.text('Alex sent a hurry! -5s'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(DrawingScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'once time is up, Draw again throws the drawing away for stars and starts over, hurries and all',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var stars = 3;
      var retries = 0;
      int? price() => StarRewards.challengerRetries.elementAtOrNull(retries);
      DrawingResult? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: DrawingScreen(
            subject: 'Sam',
            prompt: '"Sauna Lord"',
            hint: 'A challenger prompt',
            rarity: Rarity.hero,
            initialTitle: 'Sauna Lord',
            titleLocked: true,
            timeLimit: challengerDrawTime,
            hurries: const [HurryPlan(by: 'Alex', left: Duration(seconds: 45))],
            noBackingOut: true,
            save: (result) async {
              saved = result;
              return true;
            },
            then: (_) => const Scaffold(body: Text('Recap')),
            retry: DrawingRetry(
              stars: price,
              starsOwned: () => stars,
              pay: () async {
                stars -= price()!;
                retries++;
                return true;
              },
            ),
          ),
        ),
      );
      final pad = find.byType(SketchPad);
      SketchPadController controller() => tester.widget<SketchPad>(pad).controller;
      await tester.dragFrom(tester.getRect(pad).center, const Offset(60, 30));
      // Alex's hurry hits with 45s left.
      await tester.pump(const Duration(milliseconds: 45200));
      expect(find.text('Alex sent a hurry! -5s'), findsOneWidget);
      expect(find.textContaining('Draw again'), findsNothing, reason: 'not while drawing');

      // Time's up: 85s with the hurry.
      await tester.pump(const Duration(seconds: 40));
      await tester.pumpAndSettle();
      expect(find.text("Time's up!"), findsOneWidget);
      expect(find.text('Draw again · 1 ★'), findsOneWidget);
      expect(find.text('Or press Done to send this one.'), findsOneWidget);

      // Keeping it changes nothing.
      await tester.tap(find.text('Draw again · 1 ★'));
      await tester.pumpAndSettle();
      expect(find.text('Draw it again?'), findsOneWidget);
      await tester.tap(find.text('Keep this one'));
      await tester.pumpAndSettle();
      expect((retries, controller().isEmpty), (0, false));

      await tester.tap(find.text('Draw again · 1 ★'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draw again for 1 ★'));
      await tester.pump();
      expect((retries, stars), (1, 2));
      expect(controller().isEmpty, isTrue, reason: 'a blank canvas');
      expect(controller().canUndo, isFalse, reason: 'the old drawing is gone for good');
      expect(find.text('1:30'), findsOneWidget, reason: 'the full time');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Draw again'), findsNothing, reason: 'drawing again');

      // The hurry hits again, then time's up again: the next one costs 2.
      await tester.dragFrom(tester.getRect(pad).center, const Offset(-40, 20));
      await tester.pump(const Duration(milliseconds: 45200));
      expect(find.text('Alex sent a hurry! -5s'), findsOneWidget);
      expect(find.text('0:39'), findsOneWidget);
      await tester.pump(const Duration(seconds: 40));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draw again · 2 ★'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draw again for 2 ★'));
      await tester.pumpAndSettle();
      expect((retries, stars), (2, 0));

      // The third costs 3 stars: not enough.
      await tester.dragFrom(tester.getRect(pad).center, const Offset(30, 30));
      await tester.pump(const Duration(seconds: 91));
      await tester.pumpAndSettle();
      final third = find.widgetWithText(FilledButton, 'Draw again · 3 ★');
      expect(tester.widget<FilledButton>(third).onPressed, isNull, reason: 'not enough stars');
      expect(find.text('Drawing again costs 3 stars.'), findsOneWidget);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Recap'), findsOneWidget);
      expect(saved!.sketch.marks, hasLength(1), reason: 'only the last drawing');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Done before time is up stops the clock to offer Draw again, and Done again sends it',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var stars = 1;
      var retries = 0;
      int? price() => StarRewards.challengerRetries.elementAtOrNull(retries);
      final saved = <DrawingResult>[];
      await tester.pumpWidget(
        MaterialApp(
          home: DrawingScreen(
            subject: 'Sam',
            prompt: '"Sauna Lord"',
            hint: 'A challenger prompt',
            rarity: Rarity.hero,
            initialTitle: 'Sauna Lord',
            titleLocked: true,
            timeLimit: challengerDrawTime,
            noBackingOut: true,
            save: (result) async {
              saved.add(result);
              return true;
            },
            then: (_) => const Scaffold(body: Text('Recap')),
            retry: DrawingRetry(
              stars: price,
              starsOwned: () => stars,
              pay: () async {
                stars -= price()!;
                retries++;
                return true;
              },
            ),
          ),
        ),
      );
      final pad = find.byType(SketchPad);
      await tester.dragFrom(tester.getRect(pad).center, const Offset(60, 30));
      await tester.pump(const Duration(seconds: 20));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(saved, isEmpty, reason: 'not sent yet');
      expect(find.text('Done!'), findsOneWidget);
      expect(find.text('Draw again · 1 ★'), findsOneWidget);
      expect(find.text('Or press Done to send this one.'), findsOneWidget);
      final clock = tester.widget<Text>(find.textContaining(RegExp(r'^\d:\d\d$'))).data;
      await tester.pump(const Duration(seconds: 5));
      expect(
        tester.widget<Text>(find.textContaining(RegExp(r'^\d:\d\d$'))).data,
        clock,
        reason: 'the clock stopped',
      );

      await tester.tap(find.text('Draw again · 1 ★'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draw again for 1 ★'));
      await tester.pump();
      expect((retries, stars), (1, 0));
      expect(find.text('1:30'), findsOneWidget, reason: 'the full time again');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Done!'), findsNothing);

      // Without the stars for another retry, Done sends it right away.
      await tester.dragFrom(tester.getRect(pad).center, const Offset(-40, 20));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(saved, hasLength(1));
      expect(find.text('Recap'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('no Draw again once the retries are used, or without them', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: DrawingScreen(
          subject: 'Sam',
          prompt: '"Sauna Lord"',
          hint: 'A challenger prompt',
          rarity: Rarity.hero,
          timeLimit: challengerDrawTime,
          retry: DrawingRetry(stars: () => null, starsOwned: () => 10, pay: () async => true),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 91));
    await tester.pumpAndSettle();
    expect(find.text("Time's up!"), findsOneWidget);
    expect(find.textContaining('Draw again'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a failed save keeps the drawing for Done to try again, then the next screen takes its place',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var attempts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<DrawingResult>(
                  builder: (_) => DrawingScreen(
                    subject: 'Sam',
                    prompt: '"Sauna Lord"',
                    hint: 'A challenger prompt',
                    rarity: Rarity.hero,
                    initialTitle: 'Sauna Lord',
                    titleLocked: true,
                    timeLimit: challengerDrawTime,
                    noBackingOut: true,
                    save: (_) async {
                      await Future<void>.delayed(const Duration(seconds: 1));
                      return ++attempts > 1;
                    },
                    then: (result) => Scaffold(body: Text('Recap of ${result.title}')),
                  ),
                ),
              ),
              child: const Text('Draw'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Draw'));
      await tester.pumpAndSettle();
      await tester.dragFrom(tester.getRect(find.byType(SketchPad)).center, const Offset(60, 30));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pump();
      expect(find.text('Saving your drawing…'), findsOneWidget);
      final clock = find.textContaining(RegExp(r'^\d:\d\d$'));
      final shown = tester.widget<Text>(clock).data;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Saving your drawing…'), findsNothing);
      expect(find.byType(DrawingScreen), findsOneWidget, reason: 'it failed: still there');
      expect(find.byType(BackButton), findsNothing, reason: 'still no backing out');
      await tester.pump(const Duration(seconds: 5));
      expect(tester.widget<Text>(clock).data, shown, reason: 'the clock stopped at Done');

      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(DrawingScreen), findsNothing);
      expect(find.text('Recap of Sauna Lord'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('running out of time with nothing drawn lets you leave', (tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<DrawingResult>(
                builder: (_) => const DrawingScreen(
                  subject: 'Sam',
                  prompt: '"Sauna Lord"',
                  hint: 'A challenger prompt',
                  rarity: Rarity.hero,
                  timeLimit: challengerDrawTime,
                  noBackingOut: true,
                ),
              ),
            ),
            child: const Text('Draw'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Draw'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 91));
    expect(find.byType(BackButton), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DrawingScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the recap shows the drawing, its nameplate and every hurry on one phone screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const sketch = Sketch([
      Stroke(color: Color(0xFF000000), width: 0.01, points: [Offset(0.1, 0.1), Offset(0.9, 0.9)]),
    ]);
    await tester.pumpWidget(
      const MaterialApp(
        home: DrawingRecapScreen(
          subject: 'Sam',
          result: DrawingResult(
            sketch,
            'Lord of the Top Sauna Bench',
            hurries: [
              HurryPlan(by: 'Alex', left: Duration(seconds: 45)),
              HurryPlan(by: 'Robin', left: Duration(seconds: 30)),
              HurryPlan(by: 'Kim', left: Duration(seconds: 20)),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'it all fits one screen');
    for (final text in [
      'Sam',
      'Lord of the Top Sauna Bench',
      '3 hurries',
      'Alex',
      'Robin',
      'Kim',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.byType(SketchView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the recap lists every hurry with its message, in the order they hit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const sketch = Sketch([
      Stroke(color: Color(0xFF000000), width: 0.01, points: [Offset(0.1, 0.1), Offset(0.9, 0.9)]),
    ]);
    await tester.pumpWidget(
      const MaterialApp(
        home: DrawingRecapScreen(
          subject: 'Sam',
          result: DrawingResult(
            sketch,
            'Lord of the Top Sauna Bench',
            hurries: [
              HurryPlan(by: 'Alex', left: Duration(seconds: 45), message: 'Tick tock ⏰'),
              HurryPlan(by: 'Robin', left: Duration(seconds: 30)),
              HurryPlan(by: 'Kim', left: Duration(seconds: 20), message: 'Draw faster, Sam! 🐢'),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'it all fits one screen');
    expect(find.text('3 hurries'), findsOneWidget);
    final lines = [
      for (final text
          in tester.widgetList<RichText>(find.byType(RichText)).map((t) => t.text.toPlainText()))
        if (text.startsWith('Alex') || text.startsWith('Robin') || text.startsWith('Kim')) text,
    ];
    expect(lines, ['Alex: Tick tock ⏰', 'Robin', 'Kim: Draw faster, Sam! 🐢']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a hurry shows its message as it hits, above the canvas, one after another', (
    tester,
  ) async {
    // A phone browser with its address bar showing.
    tester.view.physicalSize = const Size(390, 664);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: DrawingScreen(
          subject: 'Daniel',
          prompt: '"the Missing Guest"',
          hint: 'Royal Castle',
          rarity: Rarity.hero,
          initialTitle: 'the Missing Guest',
          titleLocked: true,
          timeLimit: challengerDrawTime,
          nameplate: true,
          hurries: [
            HurryPlan(by: 'Alex', left: Duration(seconds: 45), message: 'Tick tock ⏰'),
            HurryPlan(
              by: 'Robin',
              left: Duration(seconds: 45),
              message: 'No pressure 😇 but really, a bit of pressure',
            ),
          ],
        ),
      ),
    );
    final canvas = tester.getRect(find.byType(SketchPad));

    // 45s in, both hit at once: Alex's message first, then Robin's.
    await tester.pump(const Duration(milliseconds: 45200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Alex and Robin sent hurries! -10s'), findsOneWidget);
    expect(find.text('Alex: Tick tock ⏰'), findsOneWidget);
    final banner = tester.getRect(
      find.ancestor(of: find.text('Alex: Tick tock ⏰'), matching: find.byType(Material)).first,
    );
    expect(
      banner.bottom,
      lessThanOrEqualTo(canvas.top),
      reason: "the banner doesn't cover the canvas",
    );
    expect(
      banner.right,
      lessThanOrEqualTo(tester.getRect(find.byType(CircularProgressIndicator)).left),
      reason: 'the clock stays in sight',
    );
    expect(tester.getRect(find.byType(SketchPad)), canvas);
    expect(tester.takeException(), isNull, reason: 'fits a phone');

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Robin: No pressure 😇 but really, a bit of pressure'), findsOneWidget);
    expect(find.text('Alex and Robin sent hurries! -10s'), findsOneWidget, reason: 'still showing');
    expect(tester.takeException(), isNull);

    // Once each message had its time, the banner goes.
    await tester.pump(const Duration(seconds: 3));
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: find.text('Alex and Robin sent hurries! -10s'),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity,
      0,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Done asks for the title, and they can keep drawing instead', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    DrawingResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () async => result = await Navigator.of(context).push<DrawingResult>(
              MaterialPageRoute(
                builder: (_) => const DrawingScreen(
                  subject: 'Sam',
                  prompt: 'Basic',
                  hint: 'Them by day',
                  rarity: Rarity.basic,
                ),
              ),
            ),
            child: const Text('Draw'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Draw'));
    await tester.pumpAndSettle();
    expect(
      find.byType(TextField),
      findsNothing,
      reason: 'no title field taking room from the canvas',
    );
    expect(find.text('Sam · Basic'), findsOneWidget);
    expect(find.text('Them by day'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.dragFrom(tester.getRect(find.byType(SketchPad)).center, const Offset(60, 30));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed,
      isNull,
    );
    await tester.tap(find.text('Keep drawing'));
    await tester.pumpAndSettle();
    expect(find.byType(DrawingScreen), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Title'), ' The early years ');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.byType(DrawingScreen), findsNothing);
    expect(result!.title, 'The early years');
    expect(result!.sketch.strokes, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('drawing and the clock repaint the pad and the clock, not the whole screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: DrawingScreen(
          subject: 'Sam',
          prompt: 'Basic',
          hint: 'Them by day',
          rarity: Rarity.basic,
        ),
      ),
    );
    final undo = find.widgetWithIcon(IconButton, Icons.undo_rounded);
    final gesture = await tester.startGesture(tester.getCenter(find.byType(SketchPad)));
    await gesture.moveBy(const Offset(20, 10));
    await tester.pump();
    // The stroke began: undo turned on.
    final toolbar = tester.widget<IconButton>(undo);
    expect(toolbar.onPressed, isNotNull);
    String clock() => tester.widget<Text>(find.textContaining(RegExp(r'^\d+:\d\d$'))).data!;
    final before = clock();
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(4, 3));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(clock(), isNot(before), reason: 'the clock ticks');
    expect(tester.widget<IconButton>(undo), same(toolbar), reason: 'nothing else was built again');
    await gesture.up();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a clear takes one undo to bring the drawing back, and redo goes forward again', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: DrawingScreen(
          subject: 'Sam',
          prompt: 'Basic',
          hint: 'Them by day',
          rarity: Rarity.basic,
        ),
      ),
    );
    final pad = tester.widget<SketchPad>(find.byType(SketchPad)).controller;
    final undo = find.widgetWithIcon(IconButton, Icons.undo_rounded);
    final redo = find.widgetWithIcon(IconButton, Icons.redo_rounded);
    final clear = find.widgetWithIcon(IconButton, Icons.delete_outline_rounded);
    bool enabled(Finder button) => tester.widget<IconButton>(button).onPressed != null;
    expect(enabled(undo), isFalse, reason: 'nothing to undo yet');
    expect(enabled(redo), isFalse, reason: 'nothing to redo yet');
    expect(enabled(clear), isFalse, reason: 'nothing to clear yet');

    final rect = tester.getRect(find.byType(SketchPad));
    await tester.dragFrom(rect.center, const Offset(80, 40));
    await tester.dragFrom(rect.center, const Offset(-60, 30));
    await tester.pump();
    expect(pad.marks, hasLength(2));

    await tester.tap(clear);
    await tester.pump();
    expect(pad.isEmpty, isTrue);
    expect(enabled(clear), isFalse);
    expect(enabled(undo), isTrue, reason: 'the clear can be undone');

    // One undo brings back both strokes, the next ones take them back one by one.
    await tester.tap(undo);
    await tester.pump();
    expect(pad.marks, hasLength(2));
    await tester.tap(undo);
    await tester.pump();
    expect(pad.marks, hasLength(1));
    await tester.tap(undo);
    await tester.pump();
    expect(pad.isEmpty, isTrue);
    expect(enabled(undo), isFalse);

    // Redo goes forward again: both strokes, then the clear.
    expect(enabled(redo), isTrue);
    await tester.tap(redo);
    await tester.tap(redo);
    await tester.pump();
    expect(pad.marks, hasLength(2));
    await tester.tap(redo);
    await tester.pump();
    expect(pad.isEmpty, isTrue);
    expect(enabled(redo), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the bucket fills the area tapped, the biggest brush paints behind the lines', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: DrawingScreen(
          subject: 'Sam',
          prompt: 'Basic',
          hint: 'Them by day',
          rarity: Rarity.basic,
        ),
      ),
    );
    final pad = tester.widget<SketchPad>(find.byType(SketchPad)).controller;
    BoxBorder? ringOf(Finder icon) =>
        (tester
                    .widget<AnimatedContainer>(
                      find.ancestor(of: icon, matching: find.byType(AnimatedContainer)).first,
                    )
                    .decoration!
                as BoxDecoration)
            .border;
    Matcher ringed(bool on) => isA<Border>().having(
      (b) => b.top.color,
      'color',
      on ? isNot(Colors.transparent) : Colors.transparent,
    );
    final bucket = find.byIcon(Icons.format_color_fill_rounded);
    expect(ringOf(bucket), ringed(false));

    final rect = tester.getRect(find.byType(SketchPad));
    await tester.dragFrom(rect.center, const Offset(60, 30));
    await tester.tap(bucket);
    await tester.pump();
    expect(pad.tool, SketchTool.fill);
    expect(ringOf(bucket), ringed(true));
    expect(ringOf(find.byIcon(Icons.circle).at(1)), ringed(false), reason: 'no brush is on');

    // A touch fills, a drag only fills where it started.
    await tester.dragFrom(rect.topLeft + const Offset(10, 10), const Offset(40, 40));
    await tester.pump();
    expect(pad.marks, [isA<Stroke>(), isA<Fill>()]);
    await tester.tap(find.widgetWithIcon(IconButton, Icons.undo_rounded));
    await tester.pump();
    expect(pad.marks, [isA<Stroke>()], reason: 'undo takes the fill back');

    // A brush size picks the brush again.
    await tester.tap(find.byIcon(Icons.brush_rounded));
    await tester.pump();
    expect(pad.tool, SketchTool.brush);
    expect(pad.width, brushWidths.last);
    expect(ringOf(bucket), ringed(false));
    await tester.dragFrom(rect.center, const Offset(-40, 20));
    expect(pad.marks.last, isA<Stroke>().having((s) => s.isBackground, 'isBackground', isTrue));
    expect(
      Sketch(pad.marks).layered.first,
      same(pad.marks.last),
      reason: 'painted behind the first stroke',
    );
    expect(tester.takeException(), isNull, reason: 'the tools fit a small phone');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the colours fit one row, without taking the canvas', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: DrawingScreen(
          subject: 'Sam',
          prompt: 'Basic',
          hint: 'Them by day',
          rarity: Rarity.basic,
        ),
      ),
    );
    final pad = tester.widget<SketchPad>(find.byType(SketchPad)).controller;
    Finder swatch(Color color) => find.byWidgetPredicate(
      (widget) =>
          widget is AnimatedContainer && (widget.decoration as BoxDecoration?)?.color == color,
    );
    final tops = {
      for (final brush in [...AppPalette.brushes, AppPalette.eraser])
        tester.getRect(swatch(brush)).top,
    };
    expect(tops, hasLength(1), reason: 'one row');
    await tester.tap(swatch(AppPalette.brushBrown));
    await tester.pump();
    expect(pad.color, AppPalette.brushBrown);
    expect(tester.takeException(), isNull, reason: 'the tools fit a small phone');
    expect(
      tester.getRect(find.byType(SketchPad)).width,
      greaterThan(320),
      reason: 'the canvas still takes the width',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("a prompt's title shows at the top only, and the tools say which width is on", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: DrawingScreen(
          subject: 'Sam',
          prompt: '"Sauna Lord"',
          hint: 'A challenger prompt',
          rarity: Rarity.hero,
          initialTitle: 'Sauna Lord',
          titleLocked: true,
        ),
      ),
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Sam · "Sauna Lord"'), findsOneWidget);

    BoxBorder? ringOf(int i) =>
        (tester
                    .widget<AnimatedContainer>(
                      find
                          .ancestor(
                            of: find.byIcon(Icons.circle).at(i),
                            matching: find.byType(AnimatedContainer),
                          )
                          .first,
                    )
                    .decoration!
                as BoxDecoration)
            .border;
    final selected = brushWidths.indexOf(
      tester.widget<SketchPad>(find.byType(SketchPad)).controller.width,
    );
    expect(
      ringOf(selected),
      isA<Border>().having((b) => b.top.color, 'color', isNot(Colors.transparent)),
    );
    expect(
      ringOf((selected + 1) % brushWidths.length),
      isA<Border>().having((b) => b.top.color, 'color', Colors.transparent),
    );
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a challenger shows who and what to draw in its nameplate, and the canvas takes the width',
    (tester) async {
      // A phone browser with its address bar showing.
      tester.view.physicalSize = const Size(390, 664);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: DrawingScreen(
            subject: 'Daniel',
            prompt: '"the Missing Guest"',
            hint: 'Royal Castle',
            rarity: Rarity.hero,
            description: 'Who is a challenger forgetting their brunch date?',
            initialTitle: 'the Missing Guest',
            titleLocked: true,
            timeLimit: challengerDrawTime,
            nameplate: true,
          ),
        ),
      );
      await tester.pump();
      final plate = tester.widget<Nameplate>(find.byType(Nameplate));
      expect((plate.name, plate.title), ('Daniel', 'the Missing Guest'));
      expect(
        find.text('"the Missing Guest"'),
        findsNothing,
        reason: 'the nameplate replaces the quoted title',
      );
      expect(
        find.text('Who is a challenger forgetting their brunch date?'),
        findsNothing,
        reason: 'behind the info',
      );
      expect(find.text('1:30'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'fits a phone');
      final canvas = tester.getRect(find.byType(SketchPad));
      expect(canvas.width, greaterThan(350), reason: 'the canvas takes the full width');

      await tester.tap(find.byTooltip('About this prompt'));
      await tester.pumpAndSettle();
      expect(find.text('Who is a challenger forgetting their brunch date?'), findsOneWidget);
      expect(find.text('Royal Castle'), findsOneWidget);
      await tester.tap(find.text('Back to drawing'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );
}
