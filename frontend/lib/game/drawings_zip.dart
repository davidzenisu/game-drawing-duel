import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'drawing_details.dart';
import 'game_session.dart';
import 'png_text.dart';
import 'rules/models.dart';
import 'sketch_json.dart';
import 'widgets/sketch_canvas.dart';

/// A zip of all of [export]'s drawings: each as a PNG with its details
/// ([DrawingDetails.ofExport]) in a folder per day, `drawings/setup` and
/// `drawings/day-002` on, and `drawings.json`: the export with each
/// drawing's strokes as stored (`sketch`) and its file in the zip (`file`).
/// [sketchOf] loads a drawing's strokes; [onProgress] follows them.
Future<Uint8List> drawingsZip(
  DrawingExport export,
  Future<Sketch> Function(String id) sketchOf, {
  void Function(int done, int total)? onProgress,
}) async {
  final drawings = export.drawings;
  final archive = Archive();
  final taken = <String>{};
  final entries = <Map<String, Object?>>[];
  onProgress?.call(0, drawings.length);
  for (final (i, drawing) in drawings.indexed) {
    final sketch = await sketchOf(drawing['id'] as String);
    final day = drawing['day'] as int?;
    final folder = 'drawings/${day == null ? 'setup' : 'day-${'$day'.padLeft(3, '0')}'}';
    final name = drawingFileName(
      DrawingDetails.nameOf(drawing['subject']),
      drawing['title'] as String,
    );
    var path = '$folder/$name';
    for (var n = 2; !taken.add(path.toLowerCase()); n++) {
      path = '$folder/${name.substring(0, name.length - 4)} ($n).png';
    }
    final png = PngText.write(await sketchPng(sketch), DrawingDetails.ofExport(export, drawing));
    // Already compressed.
    archive.add(ArchiveFile.bytes(path, png)..compression = CompressionType.none);
    entries.add({...drawing, 'file': path, 'sketch': SketchJson.encode(sketch)});
    onProgress?.call(i + 1, drawings.length);
  }
  final json = const JsonEncoder.withIndent('  ').convert({...export.json, 'drawings': entries});
  archive.add(ArchiveFile.bytes('drawings.json', utf8.encode(json)));
  return ZipEncoder().encodeBytes(archive);
}
