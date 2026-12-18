import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/png_text.dart';
import 'package:frontend/game/widgets/sketch_canvas.dart';

import '../helpers.dart';

void main() {
  testWidgets('text fields go into the PNG, which still decodes', (tester) async {
    await tester.runAsync(() async {
      final png = await sketchPng(doodle, width: 40);
      final written = PngText.write(png, {
        'Title': 'Kim - Baron of the Brunch Table',
        'Author': 'Robin',
        'Boosts': '3★: Sam 2★, Jürgen 1★',
        'Hint': '',
      });
      expect(PngText.read(written), {
        'Title': 'Kim - Baron of the Brunch Table',
        'Author': 'Robin',
        'Boosts': '3★: Sam 2★, Jürgen 1★',
      }, reason: 'empty values left out');
      expect(PngText.read(png), isEmpty);
      // The text chunks come before the end of the image.
      expect(String.fromCharCodes(written.sublist(written.length - 8, written.length - 4)), 'IEND');
      final codec = await ui.instantiateImageCodec(written);
      final image = (await codec.getNextFrame()).image;
      expect((image.width, image.height), (40, 50));
      image.dispose();
    });
  });

  testWidgets('plain ASCII values are tEXt chunks, others UTF-8 iTXt ones', (tester) async {
    await tester.runAsync(() async {
      final png = await sketchPng(doodle, width: 40);
      final written = String.fromCharCodes(
        PngText.write(png, {'Author': 'Robin', 'Subject': 'Zoë'}),
      );
      expect(written.contains('tEXtAuthor\x00Robin'), isTrue);
      expect(written.contains('iTXtSubject\x00'), isTrue);
    });
  });

  test('keywords must be what PNG allows, and the file a PNG', () {
    final notPng = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9]);
    expect(() => PngText.write(notPng, {'Title': 'x'}), throwsFormatException);
    expect(() => PngText.read(notPng), throwsFormatException);
  });

  testWidgets('bad keywords are refused', (tester) async {
    await tester.runAsync(() async {
      final png = await sketchPng(doodle, width: 40);
      for (final keyword in ['', ' Title', 'Tïtle', 'x' * 80]) {
        expect(() => PngText.write(png, {keyword: 'x'}), throwsArgumentError, reason: keyword);
      }
    });
  });
}
