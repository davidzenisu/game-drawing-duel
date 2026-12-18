import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/widgets/sketch_canvas.dart';

final _sketch = Sketch([
  Stroke(
    color: Colors.orange,
    width: brushWidths.last,
    points: const [Offset(0.2, 0.3), Offset(0.7, 0.6)],
  ),
  Stroke(
    color: Colors.black,
    width: brushWidths[1],
    points: const [Offset(0.1, 0.1), Offset(0.5, 0.4), Offset(0.6, 0.9), Offset(0.9, 0.2)],
  ),
  const Stroke(color: Colors.blue, width: 0.02, points: [Offset(0.5, 0.5)]),
]);

void main() {
  Future<void> show(WidgetTester tester, Size size, {Sketch? sketch}) => tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox.fromSize(size: size, child: SketchView(sketch ?? _sketch)),
      ),
    ),
  );

  /// The view as shown, and the sketch painted the plain way, as pixels.
  Future<(Uint8List, Uint8List)> looks(WidgetTester tester, Sketch sketch) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.descendant(of: find.byType(SketchView), matching: find.byType(RepaintBoundary)).first,
    );
    final size = boundary.size;
    return (await tester.runAsync(() async {
      final shown = await boundary.toImage();
      final recorder = ui.PictureRecorder();
      SketchPainter(sketch.marks).paint(Canvas(recorder), size);
      final plain = await recorder.endRecording().toImage(size.width.round(), size.height.round());
      final pixels = (
        (await shown.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List(),
        (await plain.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List(),
      );
      shown.dispose();
      plain.dispose();
      return pixels;
    }))!;
  }

  /// How many channels of [a] and [b] differ by more than a little.
  int differences(Uint8List a, Uint8List b) {
    var count = 0;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 8) count++;
    }
    return count;
  }

  testWidgets('a sketch looks just like its strokes painted, at every size it is shown', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in [const Size(160, 200), const Size(80, 100), const Size(160, 200)]) {
      await show(tester, size);
      final (shown, plain) = await looks(tester, _sketch);
      expect(shown.length, plain.length);
      expect(differences(shown, plain), lessThan(shown.length ~/ 500), reason: '$size');
      // Something was drawn at all.
      expect(shown.any((c) => c != 0), isTrue);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('every frame draws an image, not the strokes again', (tester) async {
    await show(tester, const Size(160, 200));
    final paints = tester.widgetList<CustomPaint>(
      find.descendant(of: find.byType(SketchView), matching: find.byType(CustomPaint)),
    );
    expect(paints.map((p) => p.painter), everyElement(isNot(isA<SketchPainter>())));
  });

  testWidgets('an empty sketch shows nothing, without an error', (tester) async {
    await show(tester, const Size(160, 200), sketch: Sketch.empty);
    final (shown, _) = await looks(tester, Sketch.empty);
    expect(shown.every((c) => c == 0), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two views of the same sketch, and a view removed, are fine', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(width: 120, height: 150, child: SketchView(_sketch)),
            SizedBox(width: 120, height: 150, child: SketchView(_sketch)),
          ],
        ),
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await show(tester, const Size(120, 150));
    expect(tester.takeException(), isNull);
  });
}
