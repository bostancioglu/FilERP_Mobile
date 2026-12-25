import 'package:FilERP/helpers/terminal_barcode_keys.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('captures numpad characters and Enter for a terminal with delayed keys',
      () {
    final input = TerminalBarcodeKeys();
    final keys = [
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpad8,
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpad7,
    ];
    for (var i = 0; i < keys.length; i++) {
      final result = input.capture(KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyA,
        logicalKey: keys[i],
        timeStamp: Duration(milliseconds: 170 * i),
      ));
      expect(result.handled, isTrue);
      expect(result.barcode, isNull);
    }
    final result = input.capture(const KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.numpadEnter,
      logicalKey: LogicalKeyboardKey.numpadEnter,
      timeStamp: Duration(milliseconds: 680),
    ));
    expect(result.barcode, '2827');
  });
}
