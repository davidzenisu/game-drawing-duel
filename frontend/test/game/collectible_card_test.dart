import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/widgets/collectible_card.dart';

import '../helpers.dart';

void main() {
  testWidgets('a sleeved card shows in its sleeve, whole and as a tile', (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    await game.openCardPack();
    final card = (await game.trades()).cards.first;
    Future<void> show({required bool sleeved}) async {
      final face = CardFace.ofCard(card.copy(sleeved: sleeved), week: 1);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                SizedBox(width: 380, child: CollectibleCard(face: face)),
                SizedBox(width: 148, child: CollectibleCardTile(face: face, copies: 2)),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
    }

    final sleeve = find.byKey(const ValueKey('card-sleeve'));
    await show(sleeved: false);
    expect(sleeve, findsNothing);
    await show(sleeved: true);
    expect(sleeve, findsNWidgets(2));
    // The count doesn't cover the tile's seal.
    final seal = find.descendant(
      of: find.byType(CollectibleCardTile),
      matching: find.byIcon(Icons.verified_rounded),
    );
    expect(tester.getRect(seal).overlaps(tester.getRect(find.byType(Chip))), isFalse);
    expect(find.bySemanticsLabel(RegExp('· sleeved · you have 2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
