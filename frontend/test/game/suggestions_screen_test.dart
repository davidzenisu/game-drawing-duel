import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/game_app.dart';
import 'package:frontend/game/game_session.dart';
import 'package:frontend/game/screens/suggestions_screen.dart';
import 'package:frontend/game/tutorials.dart';

import '../helpers.dart';

void main() {
  testWidgets('the account menu leads to the board: post an idea, open one and upvote it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame();
    for (final tutorial in Tutorial.values) {
      await game.markTutorialSeen(tutorial.key);
    }
    await tester.pumpWidget(GameApp(session: game, splash: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Let's go"));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ideas & bugs'));
    await tester.pumpAndSettle();
    expect(find.byType(SuggestionsScreen), findsOneWidget);
    expect(find.text('A dark mode for the canvas'), findsOneWidget);
    expect(find.text('Undo removes two strokes'), findsOneWidget);

    // Post a bug report.
    await tester.tap(find.text('Suggest'));
    await tester.pumpAndSettle();
    final post = find.widgetWithText(FilledButton, 'Post');
    expect(
      tester.widget<FilledButton>(post).onPressed,
      isNull,
      reason: 'needs a title and a description',
    );
    await tester.tap(find.text('Bug'));
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Hub flickers');
    await tester.enterText(
      find.widgetWithText(TextField, 'Description'),
      'When I come back from a fight.',
    );
    await tester.pump();
    await tester.tap(post);
    await tester.pumpAndSettle();
    expect(find.text('Hub flickers'), findsOneWidget);
    expect(find.textContaining('by you'), findsOneWidget);

    // Open the friend's bug report and upvote it.
    await tester.tap(find.text('Undo removes two strokes'));
    await tester.pumpAndSettle();
    expect(
      find.text('Sometimes one tap on undo takes away the last two strokes instead of one.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Upvote · 0 upvotes'));
    await tester.pumpAndSettle();
    expect(find.text('Upvoted · 1 upvote'), findsOneWidget);
    expect(
      (await game.suggestions()).firstWhere((s) => s.title == 'Undo removes two strokes').voted,
      isTrue,
    );
    await tester.tapAt(const Offset(195, 40));
    await tester.pumpAndSettle();

    // Remove your own, once confirmed.
    await tester.tap(find.text('Hub flickers'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove this suggestion?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Hub flickers'), findsNothing);
    expect((await game.suggestions()).map((s) => s.title), isNot(contains('Hub flickers')));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('admins set a status; the author confirms it fixed; done ones hide unless all show', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame();
    final mine = await game.suggest(
      kind: SuggestionKind.bug,
      title: 'Hub flickers',
      description: 'After a fight.',
    );
    await tester.pumpWidget(MaterialApp(home: SuggestionsScreen(session: game)));
    await tester.pumpAndSettle();
    expect(find.text('In progress'), findsOneWidget, reason: "the friend's bug report");
    expect(find.text('Open'), findsNWidgets(2));

    // The mockup's player sets their own to in review, like a server admin.
    await tester.tap(find.text('Hub flickers'));
    await tester.pumpAndSettle();
    expect(find.text("It's fixed now"), findsNothing, reason: 'not in review yet');
    await tester.tap(find.byType(DropdownMenu<SuggestionStatus>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In review').last);
    await tester.pumpAndSettle();
    expect(
      (await game.suggestions()).firstWhere((s) => s.id == mine.id).status,
      SuggestionStatus.inReview,
    );

    // It works now: done, and a pull waits on the notification board.
    final gifts = game.gifts.length;
    await tester.tap(find.text("It's fixed now"));
    await tester.pumpAndSettle();
    expect(find.text("It's fixed now"), findsNothing);
    expect(find.byType(DropdownMenu<SuggestionStatus>), findsNothing, reason: 'done stays done');
    expect(find.textContaining('A pull is waiting for you'), findsOneWidget);
    expect(game.gifts, hasLength(gifts + 1));
    await tester.tapAt(const Offset(195, 40));
    await tester.pumpAndSettle();

    // Done ones only show with "Show all".
    expect(find.text('Hub flickers'), findsNothing);
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    expect(find.text('Hub flickers'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comments: read them, add yours, remove it; rejected ones take no more', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame();
    await tester.pumpWidget(MaterialApp(home: SuggestionsScreen(session: game)));
    await tester.pumpAndSettle();
    final idea = find.ancestor(
      of: find.text('A dark mode for the canvas'),
      matching: find.byType(ListTile),
    );
    Finder commentCount(Finder tile, int count) => find.descendant(
      of: tile,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Semantics && w.properties.label == '$count ${count == 1 ? 'comment' : 'comments'}',
      ),
    );
    expect(
      find.descendant(of: idea, matching: find.byIcon(Icons.chat_bubble_outline_rounded)),
      findsOneWidget,
    );
    expect(commentCount(idea, 1), findsOneWidget, reason: '1 comment');

    // The friend's comment, and yours.
    await tester.tap(find.text('A dark mode for the canvas'));
    await tester.pumpAndSettle();
    expect(find.text('Comments (1)'), findsOneWidget);
    expect(find.textContaining('Maybe the colors could stay the same'), findsOneWidget);
    final send = find.byTooltip('Send');
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(of: find.byIcon(Icons.send_rounded), matching: find.byType(IconButton)),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Add a comment'),
      'Or a dark mode for everything!',
    );
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.text('Or a dark mode for everything!'), findsOneWidget);
    expect(find.text('Comments (2)'), findsOneWidget);
    expect(find.textContaining('You · today'), findsOneWidget);
    expect(
      (await game.suggestions())
          .firstWhere((s) => s.title == 'A dark mode for the canvas')
          .comments,
      2,
    );

    // Remove yours, once confirmed.
    await tester.tap(find.byTooltip('Remove comment').last);
    await tester.pumpAndSettle();
    expect(find.text('Remove this comment?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Or a dark mode for everything!'), findsNothing);
    expect(find.text('Comments (1)'), findsOneWidget);
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(commentCount(idea, 1), findsOneWidget, reason: 'the board counts them too');

    // A rejected one shows its comments but takes no more.
    final bug = (await game.suggestions()).firstWhere((s) => s.title == 'Undo removes two strokes');
    await game.commentOn(bug, 'Only on the big canvas.');
    await game.setSuggestionStatus(bug, SuggestionStatus.rejected);
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo removes two strokes'));
    await tester.pumpAndSettle();
    expect(find.text('Only on the big canvas.'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Add a comment'), findsNothing);
    expect(find.text("It's rejected: it takes no more comments."), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("admins open another server's board, set a status and comment, tagged as admin", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame();
    await game.suggest(kind: SuggestionKind.idea, title: 'Only here', description: 'Mine.');
    await tester.pumpWidget(MaterialApp(home: SuggestionsScreen(session: game)));
    await tester.pumpAndSettle();
    expect(find.text('Only here'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('DEMO').last);
    await tester.pumpAndSettle();
    expect(find.text('Only here'), findsNothing);
    expect(find.textContaining('by Nora'), findsOneWidget);
    expect(find.text('Suggest'), findsNothing, reason: 'up to its players');
    expect(find.byTooltip('Upvote'), findsNothing);

    await tester.tap(find.text('Undo removes two strokes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Upvote · '), findsNothing);
    expect(find.text('Report'), findsNothing);
    await tester.tap(find.byType(DropdownMenu<SuggestionStatus>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In review').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Add a comment'), 'Fixed, please check.');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Admin'), findsOneWidget);
    final theirs = (await game.suggestions(
      serverCode: 'DEMO',
    )).firstWhere((s) => s.title == 'Undo removes two strokes');
    expect((theirs.status, theirs.comments), (SuggestionStatus.inReview, 1));
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();

    // Back on your own: untouched.
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining("you're here").last);
    await tester.pumpAndSettle();
    expect(find.text('Only here'), findsOneWidget);
    expect(find.text('Suggest'), findsOneWidget);
    expect(find.text('In review'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('players get no server picker, and no tag on their comments', (tester) async {
    final game = await launchedGame();
    game.admin = false;
    final idea = (await game.suggestions()).first;
    await game.commentOn(idea, 'As a player.');
    await tester.pumpWidget(MaterialApp(home: SuggestionsScreen(session: game)));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    await tester.tap(find.text(idea.title));
    await tester.pumpAndSettle();
    expect(find.text('As a player.'), findsOneWidget);
    expect(find.text('Admin'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
