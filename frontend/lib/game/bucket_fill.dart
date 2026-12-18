import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import '../theme/palette.dart';
import 'rules/models.dart';

/// The bucket: the area of [marks] under [point], filled with [color], or
/// null when there's nothing to fill there (a thin stroke, or an area that's
/// already that colour).
///
/// The marks are drawn into a grid of [width] × [height] cells, with crisp
/// edges and in the order they're painted ([Sketch.layer]). The area is every
/// cell connected to the one under [point] that has the same colour and no
/// thin stroke on it; the empty canvas and the eraser are one colour, so a
/// tap on the background fills all of it that it reaches. The area then
/// grows by 2 cells, so it reaches under the lines around it and leaves no
/// light rim along them, and its outline and the outlines of its holes are
/// kept as the [Fill]'s contours, simplified to a few points.
Fill? bucketFill(
  List<SketchMark> marks,
  Offset point,
  Color color, {
  int width = 400,
  int height = 500,
}) {
  final grid = _Grid(width, height);
  for (final mark in Sketch.layer(marks)) {
    switch (mark) {
      case Stroke():
        grid.stroke(mark);
      case Fill():
        grid.fill(mark);
    }
  }
  final x = (point.dx * width).floor().clamp(0, width - 1);
  final y = (point.dy * height).floor().clamp(0, height - 1);
  final area = grid.area(x, y, _value(color));
  if (area == null) return null;
  _grow(area, width, height);
  final contours = [
    for (final contour in _contours(area, width, height))
      if (_simplified(contour) case final points when points.length >= 3)
        [for (final p in points) Offset(p.dx / width, p.dy / height)],
  ];
  return contours.isEmpty ? null : Fill(color: color, contours: contours);
}

/// The value a colour has in the grid: the eraser is the empty canvas, 0.
int _value(Color color) => color == AppPalette.eraser ? 0 : color.toARGB32() | 0x01000000;

class _Grid {
  _Grid(this.width, this.height)
    : colors = Uint32List(width * height),
      thin = Uint8List(width * height);

  final int width;
  final int height;

  /// The colour of each cell, see [_value].
  final Uint32List colors;

  /// 1 where a thin stroke is on top of the cell.
  final Uint8List thin;

  void stroke(Stroke stroke) {
    final value = _value(stroke.color);
    final mark = stroke.isBackground ? 0 : 1;
    // At least 1.5 cells wide, so the thinnest lines leave no gaps.
    final r = max(stroke.width * width / 2, 0.75);
    final points = [for (final p in stroke.points) Offset(p.dx * width, p.dy * height)];
    if (points.length == 1) points.add(points.first);
    for (var i = 0; i + 1 < points.length; i++) {
      final a = points[i];
      final b = points[i + 1];
      final ab = b - a;
      final length2 = ab.dx * ab.dx + ab.dy * ab.dy;
      final x0 = max(0, (min(a.dx, b.dx) - r).floor());
      final x1 = min(width - 1, (max(a.dx, b.dx) + r).ceil());
      final y0 = max(0, (min(a.dy, b.dy) - r).floor());
      final y1 = min(height - 1, (max(a.dy, b.dy) + r).ceil());
      for (var y = y0; y <= y1; y++) {
        final cy = y + 0.5;
        for (var x = x0; x <= x1; x++) {
          final cx = x + 0.5;
          // The distance from the cell's centre to the segment.
          var t = length2 == 0 ? 0.0 : ((cx - a.dx) * ab.dx + (cy - a.dy) * ab.dy) / length2;
          t = t.clamp(0.0, 1.0);
          final dx = cx - (a.dx + ab.dx * t);
          final dy = cy - (a.dy + ab.dy * t);
          if (dx * dx + dy * dy <= r * r) {
            final i = y * width + x;
            colors[i] = value;
            thin[i] = mark;
          }
        }
      }
    }
  }

  /// Fills the cells whose centres are inside [fill], by the even-odd rule.
  void fill(Fill fill) {
    final value = _value(fill.color);
    final contours = [
      for (final contour in fill.contours)
        [for (final p in contour) Offset(p.dx * width, p.dy * height)],
    ];
    final crossings = <double>[];
    for (var y = 0; y < height; y++) {
      final cy = y + 0.5;
      crossings.clear();
      for (final contour in contours) {
        for (var i = 0; i < contour.length; i++) {
          final a = contour[i];
          final b = contour[(i + 1) % contour.length];
          if ((a.dy <= cy) != (b.dy <= cy)) {
            crossings.add(a.dx + (cy - a.dy) * (b.dx - a.dx) / (b.dy - a.dy));
          }
        }
      }
      crossings.sort();
      for (var k = 0; k + 1 < crossings.length; k += 2) {
        final from = max(0, (crossings[k] - 0.5).ceil());
        final to = min(width, (crossings[k + 1] - 0.5).ceil());
        for (var x = from; x < to; x++) {
          colors[y * width + x] = value;
          thin[y * width + x] = 0;
        }
      }
    }
  }

  /// The cells connected to ([x], [y]) that have its colour and no thin stroke
  /// on them, as 1s; null when that's a thin stroke or already [value].
  Uint8List? area(int x, int y, int value) {
    final start = y * width + x;
    final target = colors[start];
    if (thin[start] == 1 || target == value) return null;
    final area = Uint8List(width * height);
    final todo = [start];
    area[start] = 1;
    while (todo.isNotEmpty) {
      final i = todo.removeLast();
      final cx = i % width;
      void visit(int j) {
        if (area[j] == 0 && colors[j] == target && thin[j] == 0) {
          area[j] = 1;
          todo.add(j);
        }
      }

      if (cx > 0) visit(i - 1);
      if (cx < width - 1) visit(i + 1);
      if (i >= width) visit(i - width);
      if (i < width * (height - 1)) visit(i + width);
    }
    return area;
  }
}

/// Grows [area] by 2 cells: once by its 8 neighbours, once by its 4.
void _grow(Uint8List area, int width, int height) {
  for (final diagonals in [true, false]) {
    final before = Uint8List.fromList(area);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (before[y * width + x] == 0) continue;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            if (!diagonals && dx != 0 && dy != 0) continue;
            final nx = x + dx;
            final ny = y + dy;
            if (nx >= 0 && nx < width && ny >= 0 && ny < height) area[ny * width + nx] = 1;
          }
        }
      }
    }
  }
}

/// The outlines of [area] along the cells' edges, in cell corners: its
/// outline and the outlines of its holes, each a closed loop.
List<List<Offset>> _contours(Uint8List area, int width, int height) {
  final stride = width + 1;
  // Every edge between a cell of the area and one outside it, going
  // clockwise around the area: by the corner it starts at, where it ends.
  final first = Int32List(stride * (height + 1))..fillRange(0, stride * (height + 1), -1);
  final second = Int32List(stride * (height + 1))..fillRange(0, stride * (height + 1), -1);
  void edge(int from, int to) {
    if (first[from] == -1) {
      first[from] = to;
    } else {
      second[from] = to;
    }
  }

  bool inside(int x, int y) =>
      x >= 0 && x < width && y >= 0 && y < height && area[y * width + x] == 1;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (area[y * width + x] == 0) continue;
      final c = y * stride + x;
      if (!inside(x, y - 1)) edge(c, c + 1);
      if (!inside(x + 1, y)) edge(c + 1, c + 1 + stride);
      if (!inside(x, y + 1)) edge(c + 1 + stride, c + stride);
      if (!inside(x - 1, y)) edge(c + stride, c);
    }
  }

  final contours = <List<Offset>>[];
  for (var start = 0; start < first.length; start++) {
    while (first[start] != -1 || second[start] != -1) {
      final loop = <Offset>[];
      var at = start;
      var dx = 0;
      var dy = 0;
      do {
        // Where two loops touch at a corner, turn right: around the cell
        // just passed, keeping cells that only touch diagonally apart.
        var next = first[at];
        if (next == -1 || (second[at] != -1 && _direction(at, second[at], stride) == (-dy, dx))) {
          next = second[at];
          second[at] = -1;
        } else {
          first[at] = second[at];
          second[at] = -1;
        }
        loop.add(Offset((at % stride).toDouble(), (at ~/ stride).toDouble()));
        (dx, dy) = _direction(at, next, stride);
        at = next;
      } while (at != start);
      contours.add(loop);
    }
  }
  return contours;
}

(int, int) _direction(int from, int to, int stride) => switch (to - from) {
  1 => (1, 0),
  -1 => (-1, 0),
  final d when d == stride => (0, 1),
  _ => (0, -1),
};

/// [loop] with only the points that matter: its corners, then fewer of them
/// wherever leaving one out moves the outline by less than 0.7 cells, which
/// turns the cells' steps into slopes and curves.
List<Offset> _simplified(List<Offset> loop) {
  final corners = <Offset>[
    for (var i = 0; i < loop.length; i++)
      if (!_straight(
        loop[(i - 1 + loop.length) % loop.length],
        loop[i],
        loop[(i + 1) % loop.length],
      ))
        loop[i],
  ];
  if (corners.length <= 4) return corners;
  // Split the loop at the corner farthest from the first one, so both halves
  // are open lines.
  var far = 1;
  for (var i = 2; i < corners.length; i++) {
    if ((corners[i] - corners[0]).distanceSquared > (corners[far] - corners[0]).distanceSquared) {
      far = i;
    }
  }
  final a = _douglasPeucker([...corners.sublist(0, far + 1)], 0.7);
  final b = _douglasPeucker([...corners.sublist(far), corners[0]], 0.7);
  return [...a.sublist(0, a.length - 1), ...b.sublist(0, b.length - 1)];
}

bool _straight(Offset a, Offset b, Offset c) =>
    (b.dx - a.dx) * (c.dy - b.dy) == (b.dy - a.dy) * (c.dx - b.dx);

List<Offset> _douglasPeucker(List<Offset> points, double tolerance) {
  if (points.length <= 2) return points;
  final a = points.first;
  final b = points.last;
  final ab = b - a;
  final length = ab.distance;
  var farthest = 0.0;
  var index = 0;
  for (var i = 1; i < points.length - 1; i++) {
    final p = points[i] - a;
    final d = length == 0 ? p.distance : (p.dx * ab.dy - p.dy * ab.dx).abs() / length;
    if (d > farthest) {
      farthest = d;
      index = i;
    }
  }
  if (farthest <= tolerance) return [a, b];
  final left = _douglasPeucker(points.sublist(0, index + 1), tolerance);
  final right = _douglasPeucker(points.sublist(index), tolerance);
  return [...left.sublist(0, left.length - 1), ...right];
}
