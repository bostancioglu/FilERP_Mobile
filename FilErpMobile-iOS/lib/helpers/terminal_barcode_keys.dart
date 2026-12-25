import 'package:flutter/services.dart';

class TerminalBarcodeKeys {
  final _buffer = StringBuffer();
  Duration? _lastKey;
  static const _timeout = Duration(milliseconds: 750);

  void clear() {
    _buffer.clear();
    _lastKey = null;
  }

  ({bool handled, String? barcode}) capture(KeyEvent event) {
    if (event is! KeyDownEvent || event.synthesized) {
      return (handled: false, barcode: null);
    }
    final lastKey = _lastKey;
    if (lastKey != null && event.timeStamp - lastKey > _timeout) clear();

    final key = event.logicalKey;
    final character = event.character;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        (key == LogicalKeyboardKey.tab &&
            !HardwareKeyboard.instance.isShiftPressed) ||
        character == '\r' ||
        character == '\n') {
      final barcode = _buffer.toString().trim();
      clear();
      return (
        handled: barcode.isNotEmpty,
        barcode: barcode.isEmpty ? null : barcode
      );
    }

    final digit = key.keyId - LogicalKeyboardKey.numpad0.keyId;
    final label = key.keyLabel;
    final text = character ??
        (digit >= 0 && digit <= 9
            ? digit.toString()
            : (label.length == 1 ? label : ''));
    if (text.isEmpty) return (handled: false, barcode: null);
    _lastKey = event.timeStamp;
    _buffer.write(text);
    return (handled: true, barcode: null);
  }
}
