import 'package:flutter/material.dart';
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
