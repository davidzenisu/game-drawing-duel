import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/widgets/sketch_canvas.dart';

void main() {
  Future<SketchPadController> pad(WidgetTester tester) async {
    final controller = SketchPadController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(width: 200, height: 250, child: SketchPad(controller: controller)),
        ),
      ),
    );
    return controller;
  }

  Future<void> stroke(WidgetTester tester) =>
      tester.dragFrom(tester.getCenter(find.byType(SketchPad)), const Offset(40, 20));

  /// The pad as shown, and its marks painted the plain way, as pixels.
  Future<(ByteData, ByteData)> looks(WidgetTester tester, SketchPadController controller) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.descendant(of: find.byType(SketchPad), matching: find.byType(RepaintBoundary)),
    );
    final size = boundary.size;
    return (await tester.runAsync(() async {
      final shown = await boundary.toImage();
      final recorder = ui.PictureRecorder();
      SketchPainter(controller.marks).paint(Canvas(recorder), size);
      final plain = await recorder.endRecording().toImage(size.width.round(), size.height.round());
      final pixels = (
        (await shown.toByteData(format: ui.ImageByteFormat.rawRgba))!,
        (await plain.toByteData(format: ui.ImageByteFormat.rawRgba))!,
      );
      shown.dispose();
      plain.dispose();
      return pixels;
    }))!;
  }

  testWidgets('the pad looks just like the drawing, also while a stroke is being drawn', (
    tester,
  ) async {
    final controller = await pad(tester);
    final center = tester.getCenter(find.byType(SketchPad));
    await stroke(tester);
    controller.setColor(Colors.red);
    controller.setWidth(brushWidths.last);
    // A background stroke, behind the first, while the finger is still down.
    final gesture = await tester.startGesture(center + const Offset(-50, -40));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(15, 12));
      await tester.pump();
    }
    var (shown, plain) = await looks(tester, controller);
    expect(shown.buffer.asUint8List(), plain.buffer.asUint8List(), reason: 'mid-stroke');
    await gesture.up();
    controller.setColor(Colors.blue);
    controller.setWidth(brushWidths.first);
    await stroke(tester);
    controller.undo();
    await tester.pump();
    (shown, plain) = await looks(tester, controller);
    expect(shown.buffer.asUint8List(), plain.buffer.asUint8List(), reason: 'after an undo');
    expect(controller.marks, hasLength(2));
  });

  testWidgets(
    'moves too small to see add no point, and the stroke still ends where the finger lifted',
    (tester) async {
      final controller = await pad(tester);
      final gesture = await tester.startGesture(tester.getCenter(find.byType(SketchPad)));
      await gesture.moveBy(const Offset(30, 0));
      for (var i = 0; i < 10; i++) {
        // A fifth of a pixel on a 200 px pad: well under the threshold.
        await gesture.moveBy(const Offset(0.2, 0));
      }
      await gesture.up();
      final points = (controller.marks.single as Stroke).points;
      expect(points.length, lessThan(6));
      final last = tester.getTopLeft(find.byType(SketchPad));
      expect(
        points.last.dx * 200 + last.dx,
        closeTo(tester.getCenter(find.byType(SketchPad)).dx + 32, 0.01),
      );
    },
  );

  testWidgets('undo goes back through strokes and clears in order', (tester) async {
    final controller = await pad(tester);
    expect(controller.canUndo, isFalse);

    await stroke(tester);
    await stroke(tester);
    controller.clear();
    await stroke(tester);
    controller.clear();
    expect(controller.isEmpty, isTrue);

    // Clearing an empty canvas leaves nothing to undo.
    controller.clear();

    controller.undo();
    expect(controller.marks, hasLength(1), reason: 'the latest clear comes back');
    controller.undo();
    expect(controller.isEmpty, isTrue, reason: 'the stroke drawn after the first clear goes');
    controller.undo();
    expect(controller.marks, hasLength(2), reason: 'the first clear comes back');
    controller.undo();
    controller.undo();
    expect(controller.isEmpty, isTrue);
    expect(controller.canUndo, isFalse);
    controller.undo();
    expect(controller.isEmpty, isTrue);
  });

  testWidgets('redo does again what undo took back, until a new stroke or clear', (tester) async {
    final controller = await pad(tester);
    await stroke(tester);
    await stroke(tester);
    controller.clear();
    expect(controller.canRedo, isFalse);

    controller.undo();
    controller.undo();
    expect(controller.marks, hasLength(1));
    expect(controller.canRedo, isTrue);

    controller.redo();
    expect(controller.marks, hasLength(2), reason: 'the stroke comes back');
    controller.redo();
    expect(controller.isEmpty, isTrue, reason: 'the canvas is cleared again');
    expect(controller.canRedo, isFalse);
    controller.redo();
    expect(controller.isEmpty, isTrue);

    // A new stroke drops what undo took back.
    controller.undo();
    controller.undo();
    await stroke(tester);
    expect(controller.marks, hasLength(2));
    expect(controller.canRedo, isFalse);

    // So does a clear.
    controller.undo();
    expect(controller.canRedo, isTrue);
    controller.clear();
    expect(controller.canRedo, isFalse);
  });

  testWidgets('a locked pad keeps its history', (tester) async {
    final controller = await pad(tester);
    await stroke(tester);
    controller.lock();
    await stroke(tester);
    expect(controller.marks, hasLength(1), reason: 'no strokes while locked');
    controller.unlock();
    controller.undo();
    expect(controller.isEmpty, isTrue);
    expect(controller.canUndo, isFalse);
  });

  testWidgets('the bucket adds a fill that undo and redo take back and bring back', (tester) async {
    final controller = await pad(tester);
    controller.setTool(SketchTool.fill);
    await tester.tapAt(tester.getCenter(find.byType(SketchPad)));
    expect(controller.marks.single, isA<Fill>().having((f) => f.color, 'color', controller.color));
    await stroke(tester);
    expect(controller.marks, hasLength(1), reason: 'the canvas is that colour already');

    controller.undo();
    expect(controller.isEmpty, isTrue);
    controller.redo();
    expect(controller.marks.single, isA<Fill>());
    expect(controller.toSketch().marks.single, same(controller.marks.single));
  });

  test('the biggest brush paints behind the thinner strokes, fills too', () {
    const thin = Stroke(color: Colors.black, width: 0.035, points: [Offset.zero]);
    const big = Stroke(color: Colors.red, width: 0.08, points: [Offset.zero]);
    const fill = Fill(color: Colors.blue, contours: []);
    const bigger = Stroke(color: Colors.green, width: 0.08, points: [Offset.zero]);
    expect(const Sketch([thin, big, fill, bigger]).layered, [big, fill, bigger, thin]);
  });
}
