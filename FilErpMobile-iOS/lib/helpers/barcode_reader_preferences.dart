import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum BarcodeInputMode {
  automatic('Otomatik'),
  standard('Standart'),
  m3Clipboard('M3 pano'),
  keyboard('Klavye');

  const BarcodeInputMode(this.label);

  final String label;
}

enum BarcodeInputTransport { keyboard, nativeKeyboard, clipboard }

class BarcodeReaderPreferences {
  const BarcodeReaderPreferences({
    required this.mode,
    required this.isM3,
    this.isUrovo = false,
    required this.soundEnabled,
  });

  static const _modeKey = 'barcode_input_mode';
  static const _soundKey = 'barcode_read_sound';
  static const _deviceChannel = MethodChannel('filerp/barcode_device');

  static bool get supportsClipboard =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final BarcodeInputMode mode;
  final bool isM3;
  final bool isUrovo;
  final bool soundEnabled;

  BarcodeInputTransport get transport {
    if (!supportsClipboard || mode == BarcodeInputMode.keyboard) {
      return BarcodeInputTransport.keyboard;
    }
    if (mode == BarcodeInputMode.m3Clipboard ||
        (mode == BarcodeInputMode.automatic && isM3)) {
      return BarcodeInputTransport.clipboard;
    }
    return BarcodeInputTransport.nativeKeyboard;
  }

  bool get usesClipboard => transport == BarcodeInputTransport.clipboard;
  bool get usesNativeInput => transport != BarcodeInputTransport.keyboard;

  bool get opensTerminalScanner =>
      supportsClipboard &&
      (usesClipboard || isM3 || isUrovo || mode == BarcodeInputMode.standard);

  BarcodeReaderPreferences copyWith({
    BarcodeInputMode? mode,
    bool? soundEnabled,
  }) =>
      BarcodeReaderPreferences(
        mode: mode ?? this.mode,
        isM3: isM3,
        isUrovo: isUrovo,
        soundEnabled: soundEnabled ?? this.soundEnabled,
      );

  static Future<BarcodeReaderPreferences> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_modeKey);
    final legacyM3 =
        (prefs.getBool('quick_barcode_native_terminal') ?? false) &&
            (prefs.getBool('quick_barcode_m3_clipboard') ?? false);
    final mode = BarcodeInputMode.values
            .where((item) => item.name == saved)
            .firstOrNull ??
        (legacyM3 ? BarcodeInputMode.m3Clipboard : BarcodeInputMode.automatic);
    final device = supportsClipboard ? await _deviceNames() : const <String>[];
    return BarcodeReaderPreferences(
      mode: mode,
      isM3: device.any((name) => name == 'm3' || name.startsWith('m3mobile')),
      isUrovo: device.any((name) => name.startsWith('urovo')),
      soundEnabled: prefs.getBool(_soundKey) ?? true,
    );
  }

  static Future<List<String>> _deviceNames() async {
    try {
      final identity =
          await _deviceChannel.invokeListMethod<String>('getIdentity');
      return [
        for (final value in identity ?? const <String>[])
          value.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), ''),
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  static Future<bool> setMode(BarcodeInputMode mode) async =>
      (await SharedPreferences.getInstance()).setString(_modeKey, mode.name);

  static Future<bool> setSoundEnabled(bool value) async =>
      (await SharedPreferences.getInstance()).setBool(_soundKey, value);

  static Future<bool> getSoundEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_soundKey) ?? true;
}
