import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/upgrades.dart';
import 'package:frontend/game/widgets/card_art.dart';

const _card = CharacterCard(
  id: '1',
  subject: 'S',
  title: 'T',
  rarity: Rarity.legend,
  prompt: '',
  artist: 'A',
  sketch: Sketch([
    Stroke(
      color: Color(0xFF000000),
      width: 0.01,
      points: [Offset(0.1, 0.1), Offset(0.5, 0.3), Offset(0.9, 0.9)],
    ),
    Stroke(color: Color(0xFFFF0000), width: 0.05, points: [Offset(0.2, 0.8)]),
  ]),
);

/// The one picture a still standee is shown as, once it's made.
Finder get _pictures => find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter.runtimeType.toString() == '_PicturePainter',
);

// Pictures are kept between tests: each test draws its own size.
Widget _standees({required bool animated, required double width}) => MaterialApp(
  home: Scaffold(
    body: Wrap(
      children: [
        for (final element in ElementKind.values)
          Standee(
            card: _card,
            width: width,
            effects: UpgradeEffect.values,
            element: element,
            still: true,
          ),
        // Something that never stops, such as a live card in a fight.
        if (animated) const Standee(card: _card, width: 90, effects: UpgradeEffect.values),
      ],
    ),
  ),
);

void main() {
  testWidgets('a still standee becomes one picture with all its effects, made between frames', (
    tester,
  ) async {
    await tester.pumpWidget(_standees(animated: false, width: 90));
    // Plain until its picture is made.
    expect(_pictures, findsNothing);
    await tester.pump(const Duration(milliseconds: 50));
    expect(_pictures, findsNWidgets(ElementKind.values.length));
    expect(tester.takeException(), isNull);
    // Shown again, it reuses the pictures made.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_standees(animated: false, width: 90));
    expect(_pictures, findsNWidgets(ElementKind.values.length));
  });

  testWidgets('still standees get their pictures even while something keeps animating', (
    tester,
  ) async {
    await tester.pumpWidget(_standees(animated: true, width: 80));
    expect(_pictures, findsNothing);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.hasRunningAnimations, isTrue);
    expect(_pictures, findsNWidgets(ElementKind.values.length));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
