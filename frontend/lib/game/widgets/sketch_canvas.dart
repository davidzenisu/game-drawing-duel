import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../bucket_fill.dart';
import '../rules/models.dart';

/// Width to height ratio of every character card.
const cardAspectRatio = 4 / 5;

/// Brush sizes relative to the canvas width. The biggest paints behind the
/// others, see [Stroke.backgroundWidth].
const brushWidths = [0.008, 0.016, 0.035, 0.12];

/// The area of [fill] on a canvas of [size], with its holes.
Path fillPath(Fill fill, Size size) {
  final path = Path()..fillType = PathFillType.evenOdd;
  for (final contour in fill.contours) {
    path.addPolygon([for (final p in contour) Offset(p.dx * size.width, p.dy * size.height)], true);
  }
  return path;
}

class SketchPainter extends CustomPainter {
  SketchPainter(this.marks, {super.repaint});

  final List<SketchMark> marks;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    for (final mark in Sketch.layer(marks)) {
      paintMark(canvas, mark, size);
    }
  }

  /// One stroke or fill on a canvas of [size].
  static void paintMark(Canvas canvas, SketchMark mark, Size size) {
    final Stroke stroke;
    switch (mark) {
      case Fill():
        canvas.drawPath(fillPath(mark, size), Paint()..color = mark.color);
        return;
      case Stroke():
        stroke = mark;
    }
    final paint = Paint()
      ..color = stroke.color
      ..strokeWidth = stroke.width * size.width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final points = [for (final p in stroke.points) Offset(p.dx * size.width, p.dy * size.height)];
    if (points.length == 1) {
      canvas.drawCircle(points.first, paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
      return;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length - 1; i++) {
      final mid = Offset.lerp(points[i], points[i + 1], 0.5)!;
      path.quadraticBezierTo(points[i].dx, points[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(SketchPainter oldDelegate) => oldDelegate.marks != marks;
}

/// [sketch] as a PNG image on its cardboard card, [width] pixels wide, drawn
/// exactly like [SketchView] draws it, e.g. to download it.
Future<Uint8List> sketchPng(Sketch sketch, {int width = 800}) async {
  final size = Size(width.toDouble(), (width / cardAspectRatio).roundToDouble());
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & size);
  canvas.drawRect(Offset.zero & size, Paint()..color = AppPalette.cardboard);
  SketchPainter(sketch.marks).paint(canvas, size);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(size.width.toInt(), size.height.toInt());
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      return png!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// Read-only rendering of a [Sketch].
///
/// The sketch is drawn once per size into an image, and every frame after
/// that only draws the image: on the web, a picture of strokes is drawn
/// again stroke by stroke on every frame, so a card that sways, glows or
/// slides along an animation would otherwise cost as much as drawing every
/// one of its strokes, every frame. The images are shared by every view
/// showing the same sketch at the same size, see [_SketchImages].
class SketchView extends StatefulWidget {
  const SketchView(this.sketch, {super.key});

  final Sketch sketch;

  @override
  State<SketchView> createState() => _SketchViewState();
}

class _SketchViewState extends State<SketchView> {
  /// This view's own handle on the image it shows, to dispose.
  ui.Image? _image;
  Object? _key;

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  /// The image of the sketch on a canvas of [size], [ratio] pixels per
  /// logical pixel, made the first time it's needed.
  ui.Image _imageFor(Size size, double ratio) {
    final scale = min(ratio, _SketchImages.maxPixels / max(size.width, size.height));
    final width = max(1, (size.width * scale).ceil());
    final height = max(1, (size.height * scale).ceil());
    final key = (widget.sketch, width, height);
    if (key != _key || _image == null) {
      _image?.dispose();
      _key = key;
      _image = _SketchImages.image(
        key,
        () => _SketchImages.draw(widget.sketch, size, width, height),
      );
    }
    return _image!;
  }

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          if (widget.sketch.isEmpty || !size.isFinite || size.isEmpty) {
            // Nothing to draw once, or no size to draw it at: drawn as is.
            return CustomPaint(painter: SketchPainter(widget.sketch.marks), size: Size.infinite);
          }
          return CustomPaint(painter: _ImagePainter(_imageFor(size, ratio)), size: size);
        },
      ),
    );
  }
}

/// Draws [image] over the whole canvas.
class _ImagePainter extends CustomPainter {
  _ImagePainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_ImagePainter oldDelegate) => oldDelegate.image != image;
}

/// The images of sketches drawn by [SketchView], kept while they fit, the
/// ones shown last kept longest.
abstract final class _SketchImages {
  /// About forty large cards, or many more small ones.
  static const _maxBytes = 48 << 20;

  /// An image needs no more pixels across than this, even for a big card.
  static const maxPixels = 2048;

  static final _images = <Object, ui.Image>{};
  static var _bytes = 0;

  /// The image for [key], its own handle to dispose, made by [make] if it
  /// isn't kept yet.
  static ui.Image image(Object key, ui.Image Function() make) {
    var image = _images.remove(key);
    if (image == null) {
      image = make();
      _bytes += image.width * image.height * 4;
      while (_bytes > _maxBytes && _images.isNotEmpty) {
        final dropped = _images.remove(_images.keys.first)!;
        _bytes -= dropped.width * dropped.height * 4;
        dropped.dispose();
      }
    }
    _images[key] = image;
    return image.clone();
  }

  /// [sketch] drawn on a canvas of [size], into an image [width] by
  /// [height] pixels.
  static ui.Image draw(Sketch sketch, Size size, int width, int height) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(width / size.width, height / size.height);
    SketchPainter(sketch.marks).paint(canvas, size);
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(width, height);
    } finally {
      picture.dispose();
    }
  }
}

/// What a touch on the [SketchPad] does.
enum SketchTool {
  /// Draws a stroke.
  brush,

  /// Fills the area touched, see [bucketFill].
  fill,
}

class SketchPadController extends ChangeNotifier {
  final List<SketchMark> _marks = [];

  /// What [undo] takes back, latest last.
  final List<_PadAction> _history = [];

  /// What [redo] brings back, next last: what [undo] took back since the
  /// last mark or clear.
  final List<_PadAction> _undone = [];

  /// The stroke being drawn, until the finger lifts.
  Stroke? _current;

  /// Moves closer than this to the last point, relative to the canvas, add
  /// no point: they'd only make the drawing heavier, not look any different.
  static const minStep = 0.003;

  /// The latest move too close to add, added once the finger lifts so the
  /// stroke still ends where it did.
  Offset? _skipped;

  /// Counts the changes to the marks other than the stroke being drawn, so
  /// [SketchPad] knows when to draw them again.
  int _version = 0;

  /// The marks other than the stroke being drawn, behind it and in front of
  /// it, as drawn at [_picturesVersion] and [_picturesSize].
  ({ui.Picture behind, ui.Picture front})? _pictures;
  int? _picturesVersion;
  Size? _picturesSize;
  Color color = AppPalette.ink;
  double width = brushWidths[1];
  SketchTool tool = SketchTool.brush;
  bool enabled = true;

  /// Everything drawn, in the order it was drawn.
  List<SketchMark> get marks => _marks;

  bool get isEmpty => _marks.isEmpty;

  Sketch toSketch() => Sketch([
    for (final mark in _marks)
      switch (mark) {
        Stroke() => Stroke(
          color: mark.color,
          width: mark.width,
          points: List.unmodifiable(mark.points),
        ),
        Fill() => mark,
      },
  ]);

  void setColor(Color value) {
    color = value;
    notifyListeners();
  }

  /// Picks the brush, with this width.
  void setWidth(double value) {
    width = value;
    tool = SketchTool.brush;
    notifyListeners();
  }

  void setTool(SketchTool value) {
    tool = value;
    notifyListeners();
  }

  /// Whether there's a mark or a clear for [undo] to take back.
  bool get canUndo => _history.isNotEmpty;

  /// Whether there's something [undo] took back for [redo] to bring back.
  bool get canRedo => _undone.isNotEmpty;

  /// Takes back the latest mark, or brings back every mark the latest clear
  /// removed.
  void undo() {
    if (_history.isEmpty) return;
    final action = _history.removeLast();
    switch (action) {
      case _Drawn():
        _marks.removeLast();
      case _Cleared(:final marks):
        _marks.addAll(marks);
    }
    _current = null;
    _version++;
    _undone.add(action);
    notifyListeners();
  }

  /// Does again what [undo] took back last: draws the mark again, or clears
  /// the canvas again.
  void redo() {
    if (_undone.isEmpty) return;
    final action = _undone.removeLast();
    switch (action) {
      case _Drawn(:final mark):
        _marks.add(mark);
      case _Cleared():
        _marks.clear();
    }
    _current = null;
    _version++;
    _history.add(action);
    notifyListeners();
  }

  /// Removes every mark; [undo] brings them back.
  void clear() {
    if (_marks.isEmpty) return;
    _history.add(_Cleared(List.of(_marks)));
    _undone.clear();
    _marks.clear();
    _current = null;
    _version++;
    notifyListeners();
  }

  /// Starts over with a blank pad: unlike [clear], nothing to undo.
  void reset() {
    _end();
    _marks.clear();
    _history.clear();
    _undone.clear();
    _current = null;
    _version++;
    notifyListeners();
  }

  void lock() {
    enabled = false;
    _end();
    notifyListeners();
  }

  void unlock() {
    enabled = true;
    notifyListeners();
  }

  void _begin(Offset point) {
    _end();
    // Left over if an undo took back the stroke while it was being drawn.
    _skipped = null;
    if (!enabled) return;
    switch (tool) {
      case SketchTool.brush:
        final stroke = Stroke(color: color, width: width, points: [point]);
        _current = stroke;
        _add(stroke);
      case SketchTool.fill:
        if (bucketFill(_marks, point, color) case final fill?) _add(fill);
    }
  }

  void _add(SketchMark mark) {
    _marks.add(mark);
    _version++;
    _history.add(_Drawn(mark));
    _undone.clear();
    notifyListeners();
  }

  void _extend(Offset point) {
    final current = _current;
    if (!enabled || current == null) return;
    if ((point - current.points.last).distance < minStep) {
      _skipped = point;
      return;
    }
    _skipped = null;
    current.points.add(point);
    notifyListeners();
  }

  /// The finger lifted: the stroke joins the other marks.
  void _end() {
    final current = _current;
    if (current == null) return;
    _current = null;
    _version++;
    if (_skipped case final last?) {
      _skipped = null;
      current.points.add(last);
      notifyListeners();
    }
  }

  /// The marks other than the stroke being drawn, drawn once per change
  /// rather than on every move of the finger.
  ({ui.Picture behind, ui.Picture front}) _picturesFor(Size size) {
    if (_pictures case final pictures? when _picturesVersion == _version && _picturesSize == size) {
      return pictures;
    }
    _disposePictures();
    ui.Picture record(bool behind) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      for (final mark in _marks) {
        if (mark.isBackground == behind && !identical(mark, _current)) {
          SketchPainter.paintMark(canvas, mark, size);
        }
      }
      return recorder.endRecording();
    }

    _picturesVersion = _version;
    _picturesSize = size;
    return _pictures = (behind: record(true), front: record(false));
  }

  void _disposePictures() {
    _pictures?.behind.dispose();
    _pictures?.front.dispose();
    _pictures = null;
  }

  @override
  void dispose() {
    _disposePictures();
    super.dispose();
  }
}

/// Paints [SketchPadController.marks] exactly like [SketchPainter], from
/// pictures of the marks already drawn, with only the stroke being drawn
/// painted anew: behind the others if it's a background stroke.
class _PadPainter extends CustomPainter {
  _PadPainter(this.controller) : super(repaint: controller);

  final SketchPadController controller;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final pictures = controller._picturesFor(size);
    final current = controller._current;
    canvas.drawPicture(pictures.behind);
    if (current != null && current.isBackground) SketchPainter.paintMark(canvas, current, size);
    canvas.drawPicture(pictures.front);
    if (current != null && !current.isBackground) SketchPainter.paintMark(canvas, current, size);
  }

  @override
  bool shouldRepaint(_PadPainter oldDelegate) => oldDelegate.controller != controller;
}

/// A step [SketchPadController.undo] can take back.
sealed class _PadAction {
  const _PadAction();
}

/// A stroke drawn or an area filled.
class _Drawn extends _PadAction {
  const _Drawn(this.mark);

  final SketchMark mark;
}

/// The canvas cleared, with the [marks] it removed.
class _Cleared extends _PadAction {
  const _Cleared(this.marks);

  final List<SketchMark> marks;
}

/// Editable drawing surface. Points are stored normalised to its size.
class SketchPad extends StatelessWidget {
  const SketchPad({super.key, required this.controller});

  final SketchPadController controller;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        Offset normalise(Offset local) => Offset(
          (local.dx / size.width).clamp(0.0, 1.0),
          (local.dy / size.height).clamp(0.0, 1.0),
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) => controller._begin(normalise(details.localPosition)),
          onPanUpdate: (details) => controller._extend(normalise(details.localPosition)),
          onPanEnd: (_) => controller._end(),
          onPanCancel: controller._end,
          child: RepaintBoundary(
            child: CustomPaint(painter: _PadPainter(controller), size: size),
          ),
        );
      },
    );
  }
}
