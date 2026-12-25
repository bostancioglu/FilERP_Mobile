import 'package:FilERP/helpers/barcode_reader_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('filerp/barcode_device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('uses Android device identity and honors an explicit override',
      () async {
    messenger.setMockMethodCallHandler(
        channel, (_) async => ['M3 Mobile Co., Ltd.', 'M3', 'SM15']);
    var settings = await BarcodeReaderPreferences.load();
    expect(settings.mode, BarcodeInputMode.automatic);
    expect(settings.usesClipboard, isTrue);

    await BarcodeReaderPreferences.setMode(BarcodeInputMode.standard);
    expect((await BarcodeReaderPreferences.load()).usesClipboard, isFalse);

    messenger.setMockMethodCallHandler(
        channel, (_) async => ['Urovo', 'Urovo', 'DT50']);
    await BarcodeReaderPreferences.setMode(BarcodeInputMode.automatic);
    settings = await BarcodeReaderPreferences.load();
    expect(settings.usesClipboard, isFalse);
    expect(settings.transport, BarcodeInputTransport.nativeKeyboard);
    await BarcodeReaderPreferences.setMode(BarcodeInputMode.m3Clipboard);
    expect((await BarcodeReaderPreferences.load()).usesClipboard, isTrue);

    expect(await BarcodeReaderPreferences.getSoundEnabled(), isTrue);
    await BarcodeReaderPreferences.setSoundEnabled(false);
    expect((await BarcodeReaderPreferences.load()).soundEnabled, isFalse);
  });

  test('preserves an installed M3 clipboard choice from the old settings',
      () async {
    SharedPreferences.setMockInitialValues({
      'quick_barcode_native_terminal': true,
      'quick_barcode_m3_clipboard': true,
    });
    final settings = await BarcodeReaderPreferences.load();
    expect(settings.mode, BarcodeInputMode.m3Clipboard);
    expect(settings.usesClipboard, isTrue);
  });

  test('uses the standard field on iOS even if an Android mode was stored',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await BarcodeReaderPreferences.setMode(BarcodeInputMode.m3Clipboard);
    expect((await BarcodeReaderPreferences.load()).usesClipboard, isFalse);
  });
}
