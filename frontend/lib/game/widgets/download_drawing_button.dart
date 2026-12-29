import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../platform/download.dart';
import '../drawing_details.dart';
import '../png_text.dart';
import '../rules/models.dart';
import 'sketch_canvas.dart';

/// App bar action downloading a drawing, or in the app sharing it
/// ([sharesFiles]), as a PNG on its cardboard card, named after the character
/// ([subject] and [title], [drawingFileName]), with its [details] as text
/// fields of the PNG ([PngText]).
class DownloadDrawingButton extends StatefulWidget {
  const DownloadDrawingButton({
    super.key,
    required this.sketch,
    required this.subject,
    required this.title,
    this.details,
    this.shares = sharesFiles,
    this.save = handOverFile,
  });

  /// For a character of the pool, with what the game shows of it
  /// ([DrawingDetails.ofCard]).
  DownloadDrawingButton.card(CharacterCard card, {Key? key})
    : this(
        key: key,
        sketch: card.sketch,
        subject: card.subject,
        title: card.title,
        details: () => DrawingDetails.ofCard(card),
      );

  final Sketch sketch;
  final String subject;
  final String title;

  /// The details to write into the PNG, worked out when it's tapped.
  final FutureOr<Map<String, String>> Function()? details;

  /// Whether the file is shared or downloaded, and how: [sharesFiles] and
  /// [handOverFile] unless a test says otherwise.
  final bool shares;
  final Future<void> Function(Uint8List bytes, {required String name, required String mimeType})
  save;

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
      await widget.save(
        png,
        name: drawingFileName(widget.subject, widget.title),
        mimeType: 'image/png',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't ${widget.shares ? 'share' : 'download'} the drawing.")),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: _saving ? null : _download,
      tooltip: widget.shares ? 'Share drawing' : 'Download drawing',
      icon: _saving
          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
          : Icon(widget.shares ? Icons.share_rounded : Icons.download_rounded),
    );
  }
}
