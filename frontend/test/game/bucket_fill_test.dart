import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/bucket_fill.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/theme/palette.dart';

void main() {
  const ink = AppPalette.ink;
  const red = AppPalette.brushRed;

  /// A closed square outline from 0.3 to 0.7, in thin [ink].
  const square = Stroke(
    color: ink,
    width: 0.008,
    points: [
      Offset(0.3, 0.3),
      Offset(0.7, 0.3),
      Offset(0.7, 0.7),
      Offset(0.3, 0.7),
      Offset(0.3, 0.3),
    ],
  );

  Rect bounds(List<Offset> contour) {
    var rect = Rect.fromPoints(contour.first, contour.first);
    for (final p in contour) {
      rect = rect.expandToInclude(Rect.fromPoints(p, p));
    }
    return rect;
  }

  test('a tap on the empty canvas fills all of it', () {
    final fill = bucketFill(const [], const Offset(0.5, 0.5), red)!;
    expect(fill.color, red);
    expect(fill.contours, hasLength(1));
    expect(
      fill.contours.single,
      unorderedEquals(const [Offset(0, 0), Offset(1, 0), Offset(1, 1), Offset(0, 1)]),
    );
  });

  test('a tap inside an outline fills up to it, a little under the line', () {
    final fill = bucketFill(const [square], const Offset(0.5, 0.5), red)!;
    expect(fill.contours, hasLength(1));
    final area = bounds(fill.contours.single);
    // The line is 0.008 wide, so its inside edge is at 0.304; the fill
    // reaches 2 cells (0.005) under it, but not past it.
    for (final edge in [area.left, area.top]) {
      expect(edge, inInclusiveRange(0.297, 0.302));
    }
    for (final edge in [area.right, area.bottom]) {
      expect(edge, inInclusiveRange(0.698, 0.703));
    }
    expect(
      fill.contours.single.length,
      lessThan(20),
      reason: 'the steps of the cells are simplified away',
    );
  });

  test('a tap outside an outline fills the rest, around it', () {
    final fill = bucketFill(const [square], const Offset(0.1, 0.1), red)!;
    expect(fill.contours, hasLength(2), reason: 'the canvas, with the square as a hole');
    final hole = fill.contours.map(bounds).firstWhere((r) => r.width < 0.9);
    expect(hole.left, inInclusiveRange(0.298, 0.303));
    expect(hole.right, inInclusiveRange(0.697, 0.702));
  });

  test('a gap in the outline lets the fill through', () {
    const open = Stroke(
      color: ink,
      width: 0.008,
      points: [
        Offset(0.3, 0.3),
        Offset(0.7, 0.3),
        Offset(0.7, 0.7),
        Offset(0.3, 0.7),
        Offset(0.3, 0.4),
      ],
    );
    final fill = bucketFill(const [open], const Offset(0.5, 0.5), red)!;
    expect(fill.contours.map(bounds).any((r) => r.width > 0.99), isTrue);
  });

  test('a tap on a thin line, or on an area already that colour, fills nothing', () {
    expect(bucketFill(const [square], const Offset(0.3, 0.5), red), isNull);
    expect(bucketFill(const [], const Offset(0.5, 0.5), AppPalette.eraser), isNull);
    final filled = bucketFill(const [square], const Offset(0.5, 0.5), red)!;
    expect(bucketFill([square, filled], const Offset(0.5, 0.5), red), isNull);
  });

  test(
    'a tap on paint of the biggest brush fills that paint, and the eraser fills with the canvas',
    () {
      const blob = Stroke(color: red, width: 0.08, points: [Offset(0.2, 0.5), Offset(0.8, 0.5)]);
      final fill = bucketFill(const [blob], const Offset(0.5, 0.5), AppPalette.brushBlue)!;
      final area = bounds(fill.contours.single);
      expect(area.left, closeTo(0.16, 0.01));
      expect(area.right, closeTo(0.84, 0.01));
      expect(
        area.top,
        closeTo(0.5 - 0.04 * 0.8, 0.01),
        reason: 'the width is relative to the canvas width',
      );

      final erased = bucketFill(const [blob], const Offset(0.5, 0.5), AppPalette.eraser)!;
      expect(erased.color, AppPalette.eraser);
      // Erased, the blob is canvas again: a tap beside it fills it too.
      final around = bucketFill([blob, erased], const Offset(0.1, 0.1), red)!;
      expect(around.contours, hasLength(1));
    },
  );

  test('thin strokes on top of a fill still bound the next one', () {
    final background = bucketFill(const [], const Offset(0.5, 0.5), red)!;
    final fill = bucketFill([background, square], const Offset(0.5, 0.5), AppPalette.brushBlue)!;
    expect(bounds(fill.contours.single).width, closeTo(0.4, 0.01));
  });

  test('a busy drawing fills quickly', () {
    final marks = [
      for (var i = 0; i < 60; i++)
        Stroke(
          color: i.isEven ? ink : red,
          width: i % 3 == 0 ? 0.08 : 0.016,
          points: [
            for (var k = 0; k <= 100; k++) Offset(k / 100, (i / 60 + 0.1 * (k % 7) / 7) % 1),
          ],
        ),
    ];
    final watch = Stopwatch()..start();
    bucketFill(marks, const Offset(0.5, 0.01), AppPalette.brushBlue);
    expect(watch.elapsedMilliseconds, lessThan(1000));
  });
}
