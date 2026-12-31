// Google Play's pictures of the game: eight phone screenshots and the feature
// graphic, taken from the mockup. Every test run takes them, so they can't
// stop working unnoticed; to also save them for the store listing, on a Linux
// computer in frontend/:
//
//   flutter test test/tool/store_images_test.dart --dart-define=SAVE_STORE_IMAGES=true

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/screens/arena_screen.dart';
import 'package:frontend/game/screens/boost_screen.dart';
import 'package:frontend/game/screens/collection_screen.dart';
import 'package:frontend/game/screens/daily_hub_screen.dart';
import 'package:frontend/game/screens/drawing_screen.dart';
import 'package:frontend/game/screens/fight_replay_screen.dart';
import 'package:frontend/game/screens/fight_setup_screen.dart';
import 'package:frontend/game/screens/gacha_screen.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/widgets/card_art.dart';
import 'package:frontend/game/widgets/session_scope.dart';
import 'package:frontend/game/widgets/sketch_canvas.dart';
import 'package:frontend/game/widgets/themed_background.dart';
import 'package:frontend/mockup/mock_game_session.dart';
import 'package:frontend/theme/app_theme.dart';

import 'store_artist.dart';

const _save = bool.fromEnvironment('SAVE_STORE_IMAGES');
const _images = 'android/fastlane/metadata/android/en-US/images';

/// Has the signs Roboto lacks, like ★.
const _signs = 'DejaVu Sans';

/// The screens' size on the pictures, a phone's in logical pixels.
const _phone = Size(412, 700);

/// The mockup as players see the real game: without its own buttons, the
/// admins' and the intros.
class _StoreSession extends MockGameSession {
  _StoreSession()
    : super(seed: 7, launchDate: DateTime.utc(2026, 10, 5, 12), bots: StoreArtist(7)) {
    admin = false;
  }

  /// Whether the days still play, to get to the one shown.
  bool playing = true;

  @override
  bool get isMockup => playing;

  @override
  bool get canAdvanceDay => playing && super.canAdvanceDay;

  @override
  bool get canEditContent => false;
}

void main() {
  late _StoreSession session;

  Future<void> loadFonts() async {
    Future<void> load(String family, Iterable<Future<ByteData>> files) async {
      final loader = FontLoader(family);
      files.forEach(loader.addFont);
      await loader.load();
    }

    Future<ByteData> file(String path) async =>
        ByteData.sublistView(await File(path).readAsBytes());

    final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final font in manifest.cast<Map<String, Object?>>()) {
      await load(font['family']! as String, [
        for (final asset in (font['fonts']! as List).cast<Map<String, Object?>>())
          rootBundle.load(asset['asset']! as String),
      ]);
    }
    // What Android has itself, or close to it.
    final roboto = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    await load('Roboto', [
      for (final weight in ['Regular', 'Medium', 'Bold', 'Black'])
        file('$roboto/Roboto-$weight.ttf'),
    ]);
    const dejaVu = '/usr/share/fonts/truetype/dejavu';
    if (_save || Directory(dejaVu).existsSync()) {
      await load('monospace', [
        file('$dejaVu/DejaVuSansMono.ttf'),
        file('$dejaVu/DejaVuSansMono-Bold.ttf'),
      ]);
      await load(_signs, [file('$dejaVu/DejaVuSans.ttf'), file('$dejaVu/DejaVuSans-Bold.ttf')]);
    } else {
      // Good enough to check that the pictures can be taken.
      await load('monospace', [file('$roboto/Roboto-Regular.ttf')]);
    }
  }

  ThemeData theme() {
    final theme = AppTheme.light();
    return theme.copyWith(
      textTheme: theme.textTheme.apply(fontFamilyFallback: [_signs]),
      primaryTextTheme: theme.primaryTextTheme.apply(fontFamilyFallback: [_signs]),
    );
  }

  /// Lets [time] pass, frame by frame: nothing settles with a scenery that
  /// always moves.
  Future<void> wait(WidgetTester tester, Duration time) async {
    for (var passed = Duration.zero; passed < time; passed += const Duration(milliseconds: 50)) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> save(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull);
    final view = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('store')));
    await tester.runAsync(() async {
      final image = await view.toImage(pixelRatio: tester.view.devicePixelRatio);
      expect(Size(image.width.toDouble(), image.height.toDouble()), tester.view.physicalSize);
      if (_save) {
        final pixels = await image.toByteData();
        final file = File('$_images/$name.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(_png(pixels!.buffer.asUint8List(), image.width, image.height));
      }
      image.dispose();
    });
  }

  void size(WidgetTester tester, Size size, double pixelRatio) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = pixelRatio;
    addTearDown(tester.view.reset);
    debugDisableShadows = false;
  }

  /// Shows [screen] below [caption], lets [then] use it, and takes the
  /// picture.
  Future<void> screenshot(
    WidgetTester tester,
    String name,
    String caption,
    DailyTheme scenery,
    Widget screen, {
    Future<void> Function()? then,
    Duration settle = const Duration(seconds: 2),
  }) async {
    size(tester, const Size(1080, 1920), 3);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('store'),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ThemedBackground(
            theme: scenery,
            child: Column(
              children: [
                Expanded(child: Center(child: _Caption(caption, size: 27))),
                SizedBox(
                  width: 314,
                  height: 314 / _phone.aspectRatio,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: const [
                        BoxShadow(color: Colors.black38, blurRadius: 16, offset: Offset(0, 6)),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: FittedBox(
                        child: SizedBox.fromSize(
                          size: _phone,
                          child: MediaQuery(
                            data: const MediaQueryData(size: _phone, devicePixelRatio: 3),
                            child: MaterialApp(
                              debugShowCheckedModeBanner: false,
                              theme: theme(),
                              builder: (_, child) => SessionScope(session: session, child: child!),
                              // On top of another one, for its back button.
                              initialRoute: '/screen',
                              routes: {'/': (_) => const SizedBox(), '/screen': (_) => screen},
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
    await wait(tester, settle);
    await then?.call();
    await save(tester, 'phoneScreenshots/$name');
    await tester.pumpWidget(const SizedBox());
    await wait(tester, const Duration(seconds: 5));
    debugDisableShadows = true;
  }

  testWidgets('takes the pictures for Google Play', (tester) async {
    await tester.runAsync(() async {
      await loadFonts();
      session = _StoreSession();
      await session.startOnDayTwentyTwo('Mika');
      session.playing = false;
      for (final tutorial in Tutorial.values) {
        await session.markTutorialSeen(tutorial.key);
      }
    });

    // Drawing Robin, with the last strokes by hand.
    final drawing = StoreArtist(3).doodle('challenger', title: 'The Nap Emperor');
    await screenshot(
      tester,
      '1_draw',
      'Draw your friends',
      DailyTheme.candy,
      const DrawingScreen(
        subject: 'Robin',
        prompt: '"The Nap Emperor"',
        hint: 'A challenger prompt by Sam',
        rarity: Rarity.hero,
        initialTitle: 'The Nap Emperor',
        titleLocked: true,
        theme: DailyTheme.candy,
      ),
      then: () async {
        final pad = find.byType(SketchPad);
        tester.widget<SketchPad>(pad).controller.marks.addAll(drawing.marks);
        final canvas = tester.getRect(pad);
        await tester.dragFrom(
          canvas.topLeft + Offset(canvas.width * 0.62, canvas.height * 0.62),
          Offset(-canvas.width * 0.24, 0),
        );
        await wait(tester, const Duration(seconds: 38));
      },
    );

    await screenshot(
      tester,
      '2_boost',
      'Cheer for the challengers\nyou like most',
      DailyTheme.sky,
      BoostScreen(controller: session),
    );

    await screenshot(
      tester,
      '3_fighters',
      'Pick your fighters',
      DailyTheme.volcano,
      FightSetupScreen(controller: session),
      then: () async {
        await tester.tap(find.text('Roster'));
        await wait(tester, const Duration(seconds: 1));
        final roster = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Standee),
        );
        for (var i = 0; i < 4; i++) {
          await tester.tap(roster.at(i));
          await wait(tester, const Duration(milliseconds: 300));
        }
        Navigator.of(tester.element(roster.first)).pop();
        await wait(tester, const Duration(seconds: 6));
      },
    );

    await tester.runAsync(() => session.submitFighters(session.availableFighters.take(4).toList()));
    await screenshot(
      tester,
      '4_fight',
      'Send them into battle',
      DailyTheme.forest,
      FightReplayScreen(fight: session.yourFight!),
      settle: const Duration(seconds: 5),
    );

    await screenshot(
      tester,
      '5_summon',
      "Summon the heroes\nyour friends drew",
      DailyTheme.space,
      GachaScreen(controller: session),
    );

    await screenshot(
      tester,
      '7_arena',
      'Decide who wins\nin the Arena',
      DailyTheme.castle,
      ArenaScreen(controller: session),
    );

    await screenshot(
      tester,
      '8_daily',
      'A few minutes a day',
      DailyTheme.beach,
      DailyHubScreen(controller: session),
      then: () async {
        // The day's news.
        while (find.byType(Dialog).evaluate().isNotEmpty) {
          Navigator.of(tester.element(find.byType(Dialog).first)).pop();
          await wait(tester, const Duration(seconds: 1));
        }
      },
    );

    await tester.runAsync(() => session.pull(10));
    await screenshot(
      tester,
      '6_collect',
      'Collect every drawing',
      DailyTheme.snow,
      CollectionScreen(controller: session),
      then: () async {
        await tester.tap(find.text('Summoned'));
        await wait(tester, const Duration(seconds: 1));
      },
    );
  });

  testWidgets('takes the feature graphic for Google Play', (tester) async {
    await tester.runAsync(loadFonts);
    size(tester, const Size(1024, 500), 2);
    final artist = StoreArtist(5);
    Widget friend(String title, double width) => Standee(
      width: width,
      still: true,
      card: CharacterCard(
        id: title,
        subject: '',
        title: title,
        rarity: Rarity.hero,
        prompt: '',
        artist: '',
        sketch: artist.doodle('challenger', title: title),
      ),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('store'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme(),
          home: ThemedBackground(
            theme: DailyTheme.forest,
            child: Column(
              children: [
                const SizedBox(height: 14),
                const _Caption('Drawing Duel', size: 40),
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 12,
                  children: [
                    friend('Smoke Alarm Summoner', 76),
                    friend('Windshield Scraper Knight', 86),
                    friend('The Nap Emperor', 98),
                    friend('Brain-Freeze Champion', 86),
                    friend('Astronaut of the Endless Spin', 76),
                  ],
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),
        ),
      ),
    );
    await wait(tester, const Duration(seconds: 1));
    await save(tester, 'featureGraphic');
    debugDisableShadows = true;
  });
}

/// [rgba] as a PNG without transparency, which Google Play asks for and
/// Flutter's own encoder can't leave out.
Uint8List _png(Uint8List rgba, int width, int height) {
  final rows = Uint8List((width * 3 + 1) * height);
  var to = 0;
  for (var y = 0, from = 0; y < height; y++) {
    rows[to++] = 0; // No filter.
    for (var x = 0; x < width; x++, from += 4) {
      for (var channel = 0; channel < 3; channel++) {
        rows[to++] = rgba[from + channel];
      }
    }
  }
  final png = BytesBuilder()..add([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  Uint8List number(int value) => Uint8List(4)..buffer.asByteData().setUint32(0, value);
  void chunk(String type, List<int> data) {
    final body = [...ascii.encode(type), ...data];
    var crc = 0xffffffff;
    for (final byte in body) {
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = crc.isOdd ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
      }
    }
    png
      ..add(number(data.length))
      ..add(body)
      ..add(number(crc ^ 0xffffffff));
  }

  // 8 bits each of red, green and blue.
  chunk('IHDR', [...number(width), ...number(height), 8, 2, 0, 0, 0]);
  chunk('IDAT', ZLibEncoder(level: 9).convert(rows));
  chunk('IEND', const []);
  return png.takeBytes();
}

class _Caption extends StatelessWidget {
  const _Caption(this.text, {required this.size});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: TextStyle(
      fontFamily: 'Roboto',
      fontSize: size,
      height: 1.15,
      fontWeight: FontWeight.w900,
      color: Colors.white,
      decoration: TextDecoration.none,
      shadows: const [
        Shadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 2)),
        Shadow(color: Colors.black38, blurRadius: 2),
      ],
    ),
  );
}
