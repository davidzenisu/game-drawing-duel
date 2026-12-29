import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/drawing_details.dart';
import 'package:frontend/game/png_text.dart';
import 'package:frontend/game/widgets/download_drawing_button.dart';
import 'package:frontend/game/widgets/sketch_canvas.dart';
import 'package:frontend/theme/palette.dart';

import '../helpers.dart';

void main() {
  testWidgets('the drawing renders as a PNG on its cardboard card, like in the app', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final png = await sketchPng(doodle, width: 400);
      // The PNG signature, then the image it decodes to.
      expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      final codec = await ui.instantiateImageCodec(png);
      final image = (await codec.getNextFrame()).image;
      expect((image.width, image.height), (400, 500));
      final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      // A corner is cardboard; the diagonal stroke is ink.
      Color at(int x, int y) {
        final i = (y * image.width + x) * 4;
        return Color.fromARGB(
          pixels.getUint8(i + 3),
          pixels.getUint8(i),
          pixels.getUint8(i + 1),
          pixels.getUint8(i + 2),
        );
      }

      expect(at(399, 0), AppPalette.cardboard);
      expect(at(200, 250), const Color(0xFF000000));
      image.dispose();
    });
  });

  test('downloads are named after the character', () {
    expect(
      drawingFileName('Kim', 'Baron of the Brunch Table'),
      'Kim - Baron of the Brunch Table.png',
    );
    expect(drawingFileName('Kim', 'AC/DC: "Live"?'), 'Kim - ACDC Live.png');
  });

  testWidgets('in the browser the button downloads, in the app it shares', (tester) async {
    Future<void> show({required bool shares}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              DownloadDrawingButton(
                sketch: doodle,
                subject: 'Kim',
                title: 'Baron',
                details: () => throw StateError('offline'),
                shares: shares,
              ),
            ],
          ),
        ),
      ),
    );
    await show(shares: false);
    await tester.tap(find.byTooltip('Download drawing'));
    await tester.pump();
    expect(find.text("Couldn't download the drawing."), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await show(shares: true);
    expect(find.byTooltip('Download drawing'), findsNothing);
    await tester.tap(find.byTooltip('Share drawing'));
    await tester.pump();
    expect(find.text("Couldn't share the drawing."), findsOneWidget);
  });

  testWidgets("a character's download carries its details", (tester) async {
    final saved = Completer<(Uint8List, String)>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              DownloadDrawingButton(
                sketch: doodle,
                subject: 'Kim',
                title: 'Baron of the Brunch Table',
                details: () => {'Author': 'Robin', 'Prompt author': 'Sam'},
                shares: false,
                save: (bytes, {required name, required mimeType}) async =>
                    saved.complete((bytes, name)),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Download drawing'));
    for (var i = 0; i < 500 && !saved.isCompleted; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    final (png, name) = await saved.future;
    expect(name, 'Kim - Baron of the Brunch Table.png');
    expect(PngText.read(png), {'Author': 'Robin', 'Prompt author': 'Sam'});
  });
}
