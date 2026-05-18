import 'package:flutter/services.dart';

void releaseStuckSlashKey() {
  assert(() {
    final keyboard = HardwareKeyboard.instance;
    if (!keyboard.isPhysicalKeyPressed(PhysicalKeyboardKey.slash) ||
        !keyboard.isLogicalKeyPressed(LogicalKeyboardKey.slash)) {
      return true;
    }

    keyboard.handleKeyEvent(
      const KeyUpEvent(
        physicalKey: PhysicalKeyboardKey.slash,
        logicalKey: LogicalKeyboardKey.slash,
        timeStamp: Duration.zero,
        synthesized: true,
      ),
    );
    return true;
  }());
}
