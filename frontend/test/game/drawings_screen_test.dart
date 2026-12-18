import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/screens/daily_hub_screen.dart';
import 'package:frontend/game/png_text.dart';
import 'package:frontend/game/screens/drawings_screen.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/widgets/sketch_canvas.dart';

import '../helpers.dart';

/// Until [saved] completes: rendering PNGs needs real time to pass, the
/// rest of the game the test's.
Future<void> saving(WidgetTester tester, Completer<void> saved) async {
  for (var i = 0; i < 1000 && !saved.isCompleted; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
  expect(saved.isCompleted, isTrue, reason: 'saved');
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('admins pick a server, the setup or a day, and a drawing to see it', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 4, drawing: true);
    for (final tutorial in Tutorial.values) {
      await game.markTutorialSeen(tutorial.key);
    }
    await tester.pumpWidget(MaterialApp(home: DailyHubScreen(controller: game)));
    await tester.pump();
    // The launch bonus greets first.
    await tester.tap(find.text("Let's go"));
    await tester.pumpAndSettle();
    await openAdminMenu(tester, 'Drawings');
    expect(find.byType(DrawingsScreen), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    expect(find.byType(SketchView), findsNothing);

    Future<void> pick(String field, String item) async {
      await tester.tap(find.widgetWithText(InputDecorator, field));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(item).last);
      await tester.pumpAndSettle();
    }

    await pick('Server', game.server.code);
    // The setup first, then the days with challengers.
    await tester.tap(find.widgetWithText(InputDecorator, 'Date'));
    await tester.pumpAndSettle();
    expect(find.text('Setup (initial drawings)').last, findsOneWidget);
    expect(find.textContaining('Day 2 · '), findsWidgets);
    await tester.tap(find.text('Setup (initial drawings)').last);
    await tester.pumpAndSettle();

    final setup = (await game.serverDrawings(game.server.code)).firstWhere((d) => d.day == null);
    await pick('Drawing', '${setup.subject}: ${setup.title} (by ${setup.artist})');
    expect(find.byType(SketchView), findsOneWidget);
    expect(find.text('${setup.subject}: ${setup.title}'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("admins download all of a server's drawings as a zip, and one with its details", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 4, drawing: true);
    final saved = <String, Uint8List>{};
    Completer<void> next = Completer();
    await tester.pumpWidget(
      MaterialApp(
        home: DrawingsScreen(
          controller: game,
          available: true,
          save: (bytes, {required name, required mimeType}) async {
            saved[name] = bytes;
            next.complete();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Download all'), findsNothing, reason: 'no server picked yet');

    await tester.tap(find.widgetWithText(InputDecorator, 'Server'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(game.server.code).last);
    await tester.pumpAndSettle();
    final drawings = await game.serverDrawings(game.server.code);
    final button = find.text('Download all ${drawings.length} drawings');
    expect(button, findsOneWidget);

    await tester.tap(button);
    await tester.pump();
    expect(find.textContaining('Preparing'), findsOneWidget);
    await saving(tester, next);
    expect(find.textContaining('Preparing'), findsNothing);
    final zip = saved['Drawing Duel ${game.server.code} drawings.zip']!;
    final archive = ZipDecoder().decodeBytes(zip);
    expect(archive.files.where((f) => f.name.endsWith('.png')), hasLength(drawings.length));
    final json = jsonDecode(utf8.decode(archive.findFile('drawings.json')!.content)) as Map;
    expect(
      [for (final d in json['drawings'] as List) (d as Map)['id']],
      [for (final d in drawings) d.id],
    );

    // One drawing on its own, with the same details.
    next = Completer();
    await tester.tap(find.widgetWithText(InputDecorator, 'Date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Setup (initial drawings)').last);
    await tester.pumpAndSettle();
    final setup = drawings.firstWhere((d) => d.day == null);
    await tester.tap(find.widgetWithText(InputDecorator, 'Drawing'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.textContaining('${setup.subject}: ${setup.title} (by ${setup.artist})').last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Download drawing'));
    await saving(tester, next);
    final png = saved['${setup.subject} - ${setup.title}.png']!;
    expect(
      PngText.read(png),
      allOf(
        containsPair('Author', setup.artist),
        containsPair('Server', game.server.code),
        containsPair('Day', 'Setup'),
      ),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
