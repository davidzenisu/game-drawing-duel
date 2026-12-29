import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/game_app.dart';
import 'package:frontend/mockup/mock_game_session.dart';

void main() {
  const bar = FakeViewPadding(top: 30, bottom: 48);
  final done = find.text('Done');

  /// The game on a phone with a navigation bar, with a sheet open that has
  /// its button at the very bottom.
  Future<void> openSheet(WidgetTester tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(412, 915)
      ..padding = bar
      ..viewPadding = bar;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GameApp(session: MockGameSession(seed: 1), splash: false));
    await tester.pumpAndSettle();
    showModalBottomSheet<void>(
      context: tester.element(find.byType(GameRoot)),
      isScrollControlled: true,
      builder: (context) => SizedBox(
        height: 500,
        child: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Rect button(WidgetTester tester) =>
      tester.getRect(find.ancestor(of: done, matching: find.byType(FilledButton)));

  testWidgets('a button at the bottom of a sheet ends above the navigation bar', (tester) async {
    await openSheet(tester);
    expect(button(tester).bottom, lessThanOrEqualTo(915 - 48));
    expect(button(tester).bottom, greaterThan(915 - 48 - 10));
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(done, findsNothing);
  });

  testWidgets('with the keyboard open, there is no gap above it', (tester) async {
    await openSheet(tester);
    tester.view
      ..viewInsets = const FakeViewPadding(bottom: 300)
      ..padding = const FakeViewPadding(top: 30);
    await tester.pumpAndSettle();
    expect(button(tester).bottom, lessThanOrEqualTo(915 - 300));
    expect(button(tester).bottom, greaterThan(915 - 300 - 10));
  });

  testWidgets("the bar's buttons fit the theme's background", (tester) async {
    await openSheet(tester);
    expect(SystemChrome.latestStyle?.systemNavigationBarIconBrightness, Brightness.dark);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpAndSettle();
    expect(SystemChrome.latestStyle?.systemNavigationBarIconBrightness, Brightness.light);
  });
}
