import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/palette.dart';
import 'sketch_canvas.dart';

/// The colours of the canvas in the toolbar's order, the eraser last, with
/// their names and the number key that picks each: 1 to 9, then 0.
final drawingColors = [
  for (final (i, color) in [...AppPalette.brushes, AppPalette.eraser].indexed)
    (color: color, name: _colorNames[i], key: '${(i + 1) % 10}'),
];

const _colorNames = [
  'Black',
  'Red',
  'Orange',
  'Yellow',
  'Green',
  'Blue',
  'Purple',
  'Pink',
  'Brown',
  'Eraser',
];

/// The keys of [brushWidths], thinnest to broadest.
const brushWidthKeys = ['Q', 'W', 'E', 'R'];

const _digits = [
  [LogicalKeyboardKey.digit1, LogicalKeyboardKey.numpad1],
  [LogicalKeyboardKey.digit2, LogicalKeyboardKey.numpad2],
  [LogicalKeyboardKey.digit3, LogicalKeyboardKey.numpad3],
  [LogicalKeyboardKey.digit4, LogicalKeyboardKey.numpad4],
  [LogicalKeyboardKey.digit5, LogicalKeyboardKey.numpad5],
  [LogicalKeyboardKey.digit6, LogicalKeyboardKey.numpad6],
  [LogicalKeyboardKey.digit7, LogicalKeyboardKey.numpad7],
  [LogicalKeyboardKey.digit8, LogicalKeyboardKey.numpad8],
  [LogicalKeyboardKey.digit9, LogicalKeyboardKey.numpad9],
  [LogicalKeyboardKey.digit0, LogicalKeyboardKey.numpad0],
];

const _widthKeys = [
  LogicalKeyboardKey.keyQ,
  LogicalKeyboardKey.keyW,
  LogicalKeyboardKey.keyE,
  LogicalKeyboardKey.keyR,
];

/// Hotkeys for the drawing tools, for players on a computer: the number keys
/// pick the colours and the eraser, Q, W, E and R the brush sizes, F the
/// bucket; Ctrl/Cmd + Z undoes, Ctrl/Cmd + Y or Ctrl/Cmd + Shift + Z redoes,
/// Delete clears. Each does what its button does, so nothing while the
/// canvas is closed. A dialog on top takes the keys first.
class DrawingKeys extends StatelessWidget {
  const DrawingKeys({super.key, required this.controller, required this.child});

  final SketchPadController controller;
  final Widget child;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final action = _actionOf(event.logicalKey);
    if (action == null) return KeyEventResult.ignored;
    // Handled even while the canvas is closed: the browser has its own
    // Ctrl + Y, for one.
    if (controller.enabled) action();
    return KeyEventResult.handled;
  }

  VoidCallback? _actionOf(LogicalKeyboardKey key) {
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isAltPressed) return null;
    if (keyboard.isControlPressed || keyboard.isMetaPressed) {
      return switch (key) {
        LogicalKeyboardKey.keyZ => keyboard.isShiftPressed ? controller.redo : controller.undo,
        LogicalKeyboardKey.keyY => controller.redo,
        // The rest stays with the browser, e.g. Ctrl + 1 for its first tab.
        _ => null,
      };
    }
    final color = _digits.indexWhere((keys) => keys.contains(key));
    if (color >= 0) return () => controller.setColor(drawingColors[color].color);
    final width = _widthKeys.indexOf(key);
    if (width >= 0) return () => controller.setWidth(brushWidths[width]);
    return switch (key) {
      LogicalKeyboardKey.keyF => () => controller.setTool(SketchTool.fill),
      // The delete key of a Mac is a backspace.
      LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace => controller.clear,
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) => Focus(
    debugLabel: 'DrawingKeys',
    autofocus: true,
    skipTraversal: true,
    onKeyEvent: _onKey,
    child: child,
  );
}

/// Whether the player is on a computer, where tooltips name the hotkeys.
bool get showsHotkeys => switch (defaultTargetPlatform) {
  TargetPlatform.linux || TargetPlatform.macOS || TargetPlatform.windows => true,
  _ => false,
};

/// [label] with its hotkey on a computer, e.g. "Fill (F)".
String withHotkey(String label, String key) => showsHotkeys ? '$label ($key)' : label;

/// [label] with its hotkey held with Ctrl, or Cmd on a Mac.
String withCommandKey(String label, String key) =>
    withHotkey(label, defaultTargetPlatform == TargetPlatform.macOS ? '⌘$key' : 'Ctrl+$key');
