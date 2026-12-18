import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/upgrades.dart';
import 'package:frontend/game/widgets/stroke_effects.dart';
import 'package:frontend/theme/palette.dart';

const _sketch = Sketch([
  Stroke(
    color: Color(0xFF000000),
    width: 0.01,
    points: [Offset(0.1, 0.1), Offset(0.5, 0.3), Offset(0.9, 0.9)],
  ),
  Stroke(color: Color(0xFFFF0000), width: 0.05, points: [Offset(0.2, 0.8)]),
]);

Widget _view({required ElementKind element, required bool animate, double width = 120}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: width,
          height: width * 1.4,
          child: EffectSketchView(
            sketch: _sketch,
            effects: UpgradeEffect.values,
            element: element,
            animate: animate,
          ),
        ),
      ),
    );

void main() {
  test('the glow takes the element colour only while the element is shown', () {
    const accent = AppPalette.brushBlue;
    const shown = [UpgradeEffect.light, UpgradeEffect.element, UpgradeEffect.echo];
    expect(glowColor(shown, ElementKind.fire, accent), AppPalette.elementFire);
    // The element switched off, or not unlocked yet.
    const hidden = [UpgradeEffect.light, UpgradeEffect.echo];
    expect(glowColor(hidden, ElementKind.fire, accent), accent);
    expect(glowColor(shown, null, accent), accent);
  });

  testWidgets('a still view paints one frame of its effects and asks for no more', (tester) async {
    for (final element in ElementKind.values) {
      await tester.pumpWidget(_view(element: element, animate: false));
      expect(tester.hasRunningAnimations, isFalse, reason: '$element');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('an animated view keeps playing, its blurred layers drawn from images', (
    tester,
  ) async {
    for (final element in ElementKind.values) {
      await tester.pumpWidget(_view(element: element, animate: true));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 170));
      }
      expect(tester.hasRunningAnimations, isTrue, reason: '$element');
      // A new size draws its layers again.
      await tester.pumpWidget(_view(element: element, animate: true, width: 200));
      await tester.pump(const Duration(milliseconds: 170));
      // Stopped, it shows a still frame.
      await tester.pumpWidget(_view(element: element, animate: false, width: 200));
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
  });
}
