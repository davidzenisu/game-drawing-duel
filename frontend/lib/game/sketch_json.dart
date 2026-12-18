import 'dart:ui';

import 'rules/models.dart';

/// The JSON form of a [Sketch] the API stores, see `SketchData` in the backend:
/// `{"strokes": [{"color": 0xFF000000, "width": 0.016, "points": [x, y, …]}]}`.
/// A [Fill] is in the same list, in drawing order:
/// `{"type": "fill", "color": 0xFF000000, "contours": [[x, y, …], …]}`.
abstract final class SketchJson {
  static Map<String, Object?> encode(Sketch sketch) => {
    'strokes': [
      for (final mark in sketch.marks)
        switch (mark) {
          Stroke() => {
            'color': mark.color.toARGB32(),
            'width': _round(mark.width),
            'points': _flat(mark.points),
          },
          Fill() => {
            'type': 'fill',
            'color': mark.color.toARGB32(),
            'contours': [for (final contour in mark.contours) _flat(contour)],
          },
        },
    ],
  };

  static Sketch decode(Object? json) {
    if (json case {'strokes': List strokes}) {
      return Sketch([
        for (final mark in strokes)
          switch (mark) {
            {'type': 'fill', 'color': int color, 'contours': List contours} => Fill(
              color: Color(color),
              contours: [for (final contour in contours) _points(contour)],
            ),
            {'color': int color, 'width': num width, 'points': List points} => Stroke(
              color: Color(color),
              width: width.toDouble(),
              points: _points(points),
            ),
            _ => throw const FormatException('Unexpected stroke in sketch.'),
          },
      ]);
    }
    throw const FormatException('Unexpected sketch.');
  }

  static List<double> _flat(List<Offset> points) => [
    for (final point in points) ...[_round(point.dx), _round(point.dy)],
  ];

  static List<Offset> _points(Object? flat) {
    if (flat is! List) throw const FormatException('Unexpected points in sketch.');
    return [
      for (var i = 0; i + 1 < flat.length; i += 2)
        Offset((flat[i] as num).toDouble(), (flat[i + 1] as num).toDouble()),
    ];
  }

  /// A ten-thousandth of the canvas is finer than any screen shows, and
  /// keeps the files small.
  static double _round(double value) => (value * 10000).roundToDouble() / 10000;
}
