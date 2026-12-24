import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/screens/drawing_screen.dart';
import 'package:frontend/game/widgets/drawing_keys.dart';
import 'package:frontend/game/widgets/sketch_canvas.dart';
import 'package:frontend/theme/palette.dart';

void main() {
  Future<SketchPadController> open(
    WidgetTester tester, {
    bool startOnReady = false,
    Duration? timeLimit,
  }) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: DrawingScreen(
          subject: 'Sam',
          prompt: 'Basic',
          hint: 'Them by day',
          rarity: Rarity.basic,
          startOnReady: startOnReady,
          timeLimit: timeLimit,
        ),
      ),
    );
    await tester.pump();
    return tester.widget<SketchPad>(find.byType(SketchPad)).controller;
  }

  Future<void> draw(WidgetTester tester, Offset by) async {
    await tester.dragFrom(tester.getCenter(find.byType(SketchPad)), by);
    await tester.pump();
  }

  Future<void> chord(
    WidgetTester tester,
    List<LogicalKeyboardKey> held,
    LogicalKeyboardKey key,
  ) async {
    for (final modifier in held) {
      await tester.sendKeyDownEvent(modifier);
    }
    await tester.sendKeyEvent(key);
    for (final modifier in held.reversed) {
      await tester.sendKeyUpEvent(modifier);
    }
    await tester.pump();
  }

  testWidgets('1 to 9 pick the colours and 0 the eraser, on the number pad too', (tester) async {
    final pad = await open(tester);
    pad.setTool(SketchTool.fill);
    const rows = [
      [
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit5,
        LogicalKeyboardKey.digit6,
        LogicalKeyboardKey.digit7,
        LogicalKeyboardKey.digit8,
        LogicalKeyboardKey.digit9,
        LogicalKeyboardKey.digit0,
      ],
      [
        LogicalKeyboardKey.numpad1,
        LogicalKeyboardKey.numpad2,
        LogicalKeyboardKey.numpad3,
        LogicalKeyboardKey.numpad4,
        LogicalKeyboardKey.numpad5,
        LogicalKeyboardKey.numpad6,
        LogicalKeyboardKey.numpad7,
        LogicalKeyboardKey.numpad8,
        LogicalKeyboardKey.numpad9,
        LogicalKeyboardKey.numpad0,
      ],
    ];
    for (final keys in rows) {
      final picked = <Color>[];
      for (final key in keys) {
        await tester.sendKeyEvent(key);
        picked.add(pad.color);
      }
      expect(picked, [...AppPalette.brushes, AppPalette.eraser]);
    }
    expect(pad.tool, SketchTool.fill, reason: 'a colour keeps the tool');

    // Ctrl + 1 is the browser's.
    await chord(tester, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.digit1);
    expect(pad.color, AppPalette.eraser);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Q, W, E and R pick the brush sizes, F the bucket', (tester) async {
    final pad = await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    expect(pad.tool, SketchTool.fill);
    final widths = <double>[];
    for (final key in [
      LogicalKeyboardKey.keyQ,
      LogicalKeyboardKey.keyW,
      LogicalKeyboardKey.keyE,
      LogicalKeyboardKey.keyR,
    ]) {
      await tester.sendKeyEvent(key);
      widths.add(pad.width);
    }
    expect(widths, brushWidths);
    expect(pad.tool, SketchTool.brush);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('undo, redo and clear, with Ctrl or Cmd', (tester) async {
    final pad = await open(tester);
    await draw(tester, const Offset(80, 40));
    await draw(tester, const Offset(-60, 30));
    expect(pad.marks, hasLength(2));

    for (final command in [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.metaLeft]) {
      await chord(tester, [command], LogicalKeyboardKey.keyZ);
      expect(pad.marks, hasLength(1));
      await chord(tester, [command], LogicalKeyboardKey.keyY);
      expect(pad.marks, hasLength(2));
      await chord(tester, [command], LogicalKeyboardKey.keyZ);
      await chord(tester, [command, LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.keyZ);
      expect(pad.marks, hasLength(2));
    }

    for (final delete in [LogicalKeyboardKey.delete, LogicalKeyboardKey.backspace]) {
      await tester.sendKeyEvent(delete);
      expect(pad.isEmpty, isTrue);
      await chord(tester, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyZ);
      expect(pad.marks, hasLength(2));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a key pressed while drawing counts from the next stroke, undo drops this one', (
    tester,
  ) async {
    final pad = await open(tester);
    final center = tester.getCenter(find.byType(SketchPad));
    final mouse = await tester.startGesture(center);
    await mouse.moveBy(const Offset(60, 0));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await mouse.moveBy(const Offset(60, 0));
    await mouse.up();
    await draw(tester, const Offset(0, 80));
    expect(
      [for (final mark in pad.marks) (mark as Stroke).color],
      [AppPalette.ink, AppPalette.brushRed],
    );

    final again = await tester.startGesture(center);
    await again.moveBy(const Offset(60, 0));
    await chord(tester, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyZ);
    await again.moveBy(const Offset(60, 0));
    await again.up();
    expect(pad.marks, hasLength(2));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the keys wait for Ready, stop with the time and stay out of the title', (
    tester,
  ) async {
    final pad = await open(tester, startOnReady: true, timeLimit: challengerDrawTime);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    expect(pad.color, AppPalette.ink, reason: 'not before Ready');

    // Ready by keyboard: its button goes away with the focus on it.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    Focus.of(tester.element(find.text('Ready'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('Ready'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    expect(pad.color, AppPalette.brushRed);

    await draw(tester, const Offset(80, 40));
    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TextField), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(pad.color, AppPalette.brushRed, reason: 'typing the title');
    expect(pad.marks, hasLength(1));
    Navigator.of(tester.element(find.byType(TextField))).pop();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    expect(pad.color, AppPalette.brushOrange, reason: 'back to drawing');

    await tester.pump(challengerDrawTime);
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    expect(pad.color, AppPalette.brushOrange, reason: 'time is up');
    expect(pad.marks, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'on a computer the tooltips name the keys',
    (tester) async {
      await open(tester);
      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      for (final (:color, :name, :key) in drawingColors) {
        expect(
          find.descendant(
            of: find.byTooltip('$name ($key)'),
            matching: find.byWidgetPredicate(
              (w) => w is AnimatedContainer && (w.decoration as BoxDecoration?)?.color == color,
            ),
          ),
          findsOneWidget,
        );
      }
      for (final tip in [
        'Brush size (Q)',
        'Brush size (W)',
        'Brush size (E)',
        'Broad brush (R)',
        'Fill (F)',
        mac ? 'Undo (⌘Z)' : 'Undo (Ctrl+Z)',
        mac ? 'Redo (⌘Y)' : 'Redo (Ctrl+Y)',
        'Clear (Delete)',
      ]) {
        expect(find.byTooltip(tip), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows, TargetPlatform.macOS}),
  );

  testWidgets('on a phone the tooltips name no keys', (tester) async {
    await open(tester);
    expect(find.byTooltip('Black'), findsNothing);
    expect(find.byTooltip('Undo'), findsOneWidget);
    expect(find.byTooltip('Fill'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.mobile());
}
