import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/upgrades.dart';
import 'package:frontend/mockup/mock_game_session.dart';

/// A one-stroke drawing for tests that need any drawing at all.
const doodle = Sketch([
  Stroke(color: Color(0xFF000000), width: 0.01, points: [Offset(0.1, 0.1), Offset(0.9, 0.9)]),
]);

/// A Monday: launched on it, days 1 to 7 are the first week and day 8
/// starts the next.
final firstMonday = DateTime.utc(2026, 10, 5, 12);

/// A mockup game you (Pat) created with [others], with everyone joined, your
/// setup drawings done, launched and moved on to [day]: its canned demo day,
/// with nothing done on the days before, or only your challenger drawn each
/// day with [drawing]. Your drawings are titled "Title", or "Drawing 0",
/// "Drawing 1"… with [numberedTitles]. [create] makes the game, e.g. a
/// subclass for a test.
Future<MockGameSession> launchedGame({
  List<String> others = const ['Alex', 'Sam', 'Robin', 'Kim', 'Jo'],
  int seed = 1,
  DateTime? launchDate,
  bool speed = false,
  bool numberedTitles = false,
  int day = 1,
  bool drawing = false,
  MockGameSession Function()? create,
}) async {
  final game = create?.call() ?? MockGameSession(seed: seed, launchDate: launchDate);
  await game.signUp('Pat');
  await game.createServer(others, speed: speed);
  while (!game.server.everyoneJoined) {
    await game.refreshServer();
  }
  await game.startSetup();
  for (final (i, assignment) in game.assignments.indexed) {
    await game.submitSetupDrawing(assignment, doodle, numberedTitles ? 'Drawing $i' : 'Title');
  }
  await game.launch();
  while (game.day < day) {
    if (drawing && game.promptToDraw != null) await game.submitChallenger(doodle);
    await game.advanceDay();
  }
  return game;
}

/// The items of the app bar's admin menu (`AdminMenu`), none without one.
Future<List<String>> adminMenuItems(WidgetTester tester) async {
  final menu = find.byTooltip('Admin');
  if (menu.evaluate().isEmpty) return const [];
  await tester.tap(menu);
  await tester.pumpAndSettle();
  final items = [
    for (final item in tester.widgetList<ListTile>(
      find.descendant(of: find.byWidgetPredicate((w) => w is PopupMenuItem), matching: find.byType(ListTile)),
    ))
      (item.title! as Text).data!,
  ];
  // Closes the menu.
  await tester.tapAt(Offset.zero);
  await tester.pumpAndSettle();
  return items;
}

/// Opens [item] of the app bar's admin menu.
Future<void> openAdminMenu(WidgetTester tester, String item) async {
  await tester.tap(find.byTooltip('Admin'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item));
  await tester.pumpAndSettle();
}

/// Up to [max] of [owned], each portraying a different player, as a team
/// has to.
List<OwnedCard> oneEach(Iterable<OwnedCard> owned, [int max = 4]) {
  final seen = <String>{};
  return owned.where((o) => seen.add(o.card.subject)).take(max).toList();
}
