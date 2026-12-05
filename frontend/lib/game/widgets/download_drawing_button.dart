import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../platform/download.dart';
import '../drawing_details.dart';
import '../png_text.dart';
import '../rules/models.dart';
import 'sketch_canvas.dart';

/// App bar action saving a drawing as a PNG on its cardboard card, named
/// after the character ([subject] and [title]), with its [details] as text
/// fields of the PNG ([PngText]). Only where the browser can download
/// ([canDownload]); hidden elsewhere.
class DownloadDrawingButton extends StatefulWidget {
  const DownloadDrawingButton({
    super.key,
    required this.sketch,
    required this.subject,
    required this.title,
    this.details,
    this.available = canDownload,
    this.save = downloadFile,
  });

  /// For a character of the pool, with what the game shows of it
  /// ([DrawingDetails.ofCard]).
  DownloadDrawingButton.card(CharacterCard card, {Key? key, bool available = canDownload})
    : this(
        key: key,
        sketch: card.sketch,
        subject: card.subject,
        title: card.title,
        details: () => DrawingDetails.ofCard(card),
        available: available,
      );

  final Sketch sketch;
  final String subject;
  final String title;

  /// The details to write into the PNG, worked out when downloading.
  final FutureOr<Map<String, String>> Function()? details;

  /// Whether downloads work here, and how they're saved: [canDownload] and
  /// [downloadFile] unless a test says otherwise.
  final bool available;
  final Future<void> Function(Uint8List bytes, {required String name, required String mimeType}) save;

  /// E.g. "Kim - Baron of the Brunch Table.png", without characters file
  /// systems don't allow.
  static String fileName(String subject, String title) {
    final name = '$subject - $title'.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '').trim();
    return '${name.isEmpty ? 'drawing' : name}.png';
  }

  @override
  State<DownloadDrawingButton> createState() => _DownloadDrawingButtonState();
}

class _DownloadDrawingButtonState extends State<DownloadDrawingButton> {
  bool _saving = false;

  Future<void> _download() async {
    setState(() => _saving = true);
    try {
      final details = await widget.details?.call();
      final drawn = await sketchPng(widget.sketch);
      final png = details == null ? drawn : PngText.write(drawn, details);
      await widget.save(png, name: DownloadDrawingButton.fileName(widget.subject, widget.title), mimeType: 'image/png');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Couldn't download the drawing.")));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.available) return const SizedBox.shrink();
    return IconButton(
      onPressed: _saving ? null : _download,
      tooltip: 'Download drawing',
      icon: _saving
          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
          : const Icon(Icons.download_rounded),
    );
  }
}
