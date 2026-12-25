import 'package:shared_preferences/shared_preferences.dart';

enum BluetoothPrinterLanguage { escPos, tspl }

const bluetoothPrinterMacKey = 'bt_printer_mac';
const _languageKey = 'bt_printer_language';

BluetoothPrinterLanguage readPrinterLanguage(SharedPreferences prefs) {
  final mac = prefs.getString(bluetoothPrinterMacKey);
  return prefs.getString('$_languageKey.$mac') ==
          BluetoothPrinterLanguage.tspl.name
      ? BluetoothPrinterLanguage.tspl
      : BluetoothPrinterLanguage.escPos;
}

Future<bool> writePrinterLanguage(
  SharedPreferences prefs,
  BluetoothPrinterLanguage language,
) async {
  final mac = prefs.getString(bluetoothPrinterMacKey);
  return mac != null &&
      await prefs.setString('$_languageKey.$mac', language.name);
}
