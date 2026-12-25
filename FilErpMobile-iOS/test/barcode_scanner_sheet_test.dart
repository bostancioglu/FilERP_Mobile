import 'dart:typed_data';

import 'package:FilERP/widgets/barcode_scanner_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final brand in ['M3 Mobile', 'Urovo']) {
    testWidgets('single scan page uses the saved terminal settings on $brand',
        (tester) async {
      SharedPreferences.setMockInitialValues({'barcode_read_sound': false});
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const device = MethodChannel('filerp/barcode_device');
      messenger.setMockMethodCallHandler(device, (_) async => [brand]);
      int? nativeView;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views,
          (call) async {
        if (call.method == 'create') {
          final args = call.arguments as Map;
          final config = const StandardMessageCodec()
              .decodeMessage(ByteData.sublistView(args['params'] as Uint8List));
          nativeView = args['id'] as int;
          expect(config['clipboardEnabled'], brand == 'M3 Mobile');
          expect(config['keyboardEnabled'], isFalse);
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(device, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      });

      String? result;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await Navigator.push<String>(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const BarcodeScannerSheet()),
                );
              },
              child: const Text('Okut'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Okut'));
      await tester.pumpAndSettle();
      expect(find.byType(MobileScanner), findsNothing);
      expect(find.byTooltip('Kamerayla okut'), findsOneWidget);

      expect(nativeView, isNotNull);
      await messenger.handlePlatformMessage(
        'filerp/terminal_barcode_input/$nativeView',
        const StandardMethodCodec()
            .encodeMethodCall(const MethodCall('submit', '0000123')),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(result, '0000123');
      expect(tester.takeException(), isNull);
    });
  }
}
