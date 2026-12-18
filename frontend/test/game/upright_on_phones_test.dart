import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/widgets/upright_on_phones.dart';

void main() {
  testWidgets('a phone held sideways is asked to turn upright, the game kept underneath', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var taps = 0;
    Future<void> pump(Size size) async {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => UprightOnPhones(child: child!),
          home: Scaffold(
            body: Center(
              child: TextButton(onPressed: () => taps++, child: const Text('Play')),
            ),
          ),
        ),
      );
    }

    const turn = 'Turn your phone upright';
    // Upright: the game.
    await pump(const Size(412, 915));
    expect(find.text(turn), findsNothing);
    await tester.tap(find.text('Play'));
    expect(taps, 1);

    // Sideways: covered, and nothing underneath reacts to taps.
    await pump(const Size(915, 412));
    expect(find.text(turn), findsOneWidget);
    await tester.tapAt(const Offset(457, 206));
    expect(taps, 1);

    // A tablet held sideways plays as usual.
    await pump(const Size(1280, 800));
    expect(find.text(turn), findsNothing);
  });

  test('only phones, and only held sideways', () {
    const sideways = Size(915, 412);
    expect(UprightOnPhones.sideways(sideways, TargetPlatform.android), isTrue);
    expect(UprightOnPhones.sideways(sideways, TargetPlatform.iOS), isTrue);
    expect(
      UprightOnPhones.sideways(const Size(412, 915), TargetPlatform.android),
      isFalse,
      reason: 'upright',
    );
    expect(
      UprightOnPhones.sideways(const Size(1280, 800), TargetPlatform.android),
      isFalse,
      reason: 'a tablet',
    );
    expect(
      UprightOnPhones.sideways(sideways, TargetPlatform.windows),
      isFalse,
      reason: 'a short browser window',
    );
    expect(UprightOnPhones.sideways(sideways, TargetPlatform.macOS), isFalse);
  });
}
