import 'dart:typed_data';

import 'package:FilERP/helpers/weighted_barcode_helper.dart';
import 'package:FilERP/models/entities/stok/stok_list_dto.dart';
import 'package:FilERP/models/entities/stok/stok_fiyat_dto.dart';
import 'package:FilERP/widgets/barcode_keyboard_field.dart';
import 'package:FilERP/widgets/quick_barcode_scan_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ObservedStock extends StokListDto {
  _ObservedStock() : super(Kod: 'ST01', Ad: 'Örnek ürün');

  int reads = 0;

  @override
  List<String> getBarkodListesi() {
    reads++;
    return ['Ab-123'];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const identityChannel = MethodChannel('filerp/barcode_device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    messenger.setMockMethodCallHandler(
        identityChannel, (_) async => ['Urovo', 'Urovo', 'DT50']);
  });
  tearDown(() => messenger.setMockMethodCallHandler(identityChannel, null));

  testWidgets('collects raw input and checks stock once when saving',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'barcode_read_sound': false, 'barcode_input_mode': 'keyboard'});
    final stock = _ObservedStock();
    QuickBarcodeScanResult? result;
    final theme = ThemeData.dark();
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result =
                  await showQuickBarcodeScanSheet(context, stoklar: [stock]);
            },
            child: const Text('Aç'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Aç'));
    await tester.pumpAndSettle();

    final surface = find.byWidgetPredicate((widget) =>
        widget is Container &&
        widget.decoration is BoxDecoration &&
        (widget.decoration as BoxDecoration).color ==
            theme.colorScheme.surfaceContainerLow &&
        (widget.decoration as BoxDecoration).borderRadius ==
            const BorderRadius.vertical(top: Radius.circular(24)));
    expect(surface, findsOneWidget);
    expect(stock.reads, 0);

    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).keyboardType, TextInputType.none);
    await tester.tap(find.byTooltip('Klavyeyi aç'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).keyboardType, TextInputType.text);
    await tester.tap(find.byTooltip('Klavyeyi kapat'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).keyboardType, TextInputType.none);
    await tester.enterText(field, 'Ab-123');
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pumpAndSettle();
    expect(find.text('Ab-123'), findsNWidgets(2));
    expect(tester.widget<TextField>(field).decoration?.hintText, 'Ab-123');
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);

    await tester.enterText(field, 'Bilinmeyen-42');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Bilinmeyen-42'), findsNWidgets(2));
    expect(find.text('Stok bulunamadı'), findsNothing);
    expect(stock.reads, 0);

    // A scanner without an Enter suffix leaves the current value in the field.
    await tester.enterText(field, 'ab-123');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();

    expect(stock.reads, 1);
    expect(find.text('Stok bulunamadı'), findsOneWidget);
    expect(find.text('1 eşleşmedi'), findsOneWidget);
    expect(find.text('Bilinmeyen-42'), findsOneWidget);
    expect(find.text('ST01 - Örnek ürün'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    final unmatchedRow = find
        .ancestor(
          of: find.text('Bilinmeyen-42'),
          matching: find.byType(Row),
        )
        .first;
    await tester.tap(find.descendant(
      of: unmatchedRow,
      matching: find.byIcon(Icons.delete_outline),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
    expect(result!.lines.single.quantity, 2);
    expect(result!.lines.single.scanCount, 2);
    expect(result!.lines.single.stok, same(stock));
  });

  testWidgets('reviews sales prices and retries only the rejected row',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'barcode_read_sound': false, 'barcode_input_mode': 'keyboard'});
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final stock = StokListDto(Id: 1, Kod: '28003', Ad: 'Tavuk');
    final secondStock = StokListDto(Id: 2, Kod: '28004', Ad: 'Yumurta');
    const error = 'Satış birim fiyatı 190,00 TL tutarını aşamaz.';
    final requests = <List<(int?, double?, double)>>[];
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showQuickBarcodeScanSheet(
              context,
              stoklar: [stock, secondStock],
              sale: QuickBarcodeSaleOptions(
                currency: 'TL',
                loadPrice: (stock) async => stock.Id == 1 ? 195.0 : 20.0,
                priceLimits: (stock) => stock.Id == 1
                    ? StokfiyatDto(Minimumsatisfiyati: 100, Maksimumsatisfiyati: 190)
                    : null,
                saveLines: (lines) async {
                  requests.add([
                    for (final line in lines)
                      (line.stok!.Id, line.unitPrice, line.quantity),
                  ]);
                  return {
                    for (final line in lines)
                      if (line.unitPrice! > 190) line: error,
                  };
                },
              ),
            ),
            child: const Text('Aç'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Aç'));
    await tester.pumpAndSettle();
    final barcode = find.byType(TextField);
    for (final code in ['28003', '28003', '28004']) {
      await tester.enterText(barcode, code);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(find.text('195,0'), findsOneWidget);
    expect(find.text('28003 · Adet: 2'), findsOneWidget);
    expect(find.text('28004 · Adet: 1'), findsOneWidget);
    expect(find.text('Min 100,00 TL  •  Maks 190,00 TL'), findsOneWidget);
    expect(find.text('20,0'), findsOneWidget);
    expect(requests, isEmpty);
    await tester.tap(find.text('Kalemleri Ekle'));
    await tester.pumpAndSettle();

    expect(find.text('1 kalem eklendi'), findsOneWidget);
    expect(find.text(error), findsOneWidget);
    expect(find.text('28003 - Tavuk'), findsOneWidget);
    expect(find.text('28004 - Yumurta'), findsNothing);
    await tester.enterText(
        find.widgetWithText(TextField, 'Birim fiyat (TL)'), '189,50');
    await tester.enterText(find.widgetWithText(TextField, 'Miktar'), '2,5');
    expect(find.text('28003 · Adet: 2'), findsOneWidget);
    await tester.tap(find.text('Kalemleri Ekle'));
    await tester.pumpAndSettle();
    expect(requests, [
      [(1, 195.0, 2.0), (2, 20.0, 1.0)],
      [(1, 189.5, 2.5)],
    ]);
    expect(find.text('Barkod Özeti'), findsNothing);
  });

  testWidgets('detects M3 and retains the last Android terminal scan',
      (tester) async {
    SharedPreferences.setMockInitialValues({'barcode_read_sound': false});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const identityChannel = MethodChannel('filerp/barcode_device');
    messenger.setMockMethodCallHandler(
        identityChannel, (_) async => ['M3 Mobile', 'M3', 'SM15']);
    addTearDown(
        () => messenger.setMockMethodCallHandler(identityChannel, null));
    int? viewId;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views,
        (call) async {
      if (call.method == 'create') {
        final args = call.arguments as Map;
        expect(args['viewType'], 'filerp/terminal_barcode_input');
        viewId = args['id'] as int;
        final params = const StandardMessageCodec()
            .decodeMessage(ByteData.sublistView(args['params'] as Uint8List));
        expect(params['clipboardEnabled'], isTrue);
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showQuickBarcodeScanSheet(context, stoklar: []),
            child: const Text('Aç'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Aç'));
    await tester.pumpAndSettle();
    expect(viewId, isNotNull);
    expect(find.byTooltip('Barkod giriş modu'), findsNothing);
    expect(find.byType(TextField), findsNothing);

    final channel = MethodChannel('filerp/terminal_barcode_input/$viewId');
    final keyboardChanges = <Object?>[];
    final hints = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setKeyboard') keyboardChanges.add(call.arguments);
      if (call.method == 'setHint') hints.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.tap(find.byTooltip('Klavyeyi aç'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Klavyeyi kapat'));
    await tester.pumpAndSettle();
    expect(keyboardChanges, [true, false]);

    Future<void> nativeInput(String method, String text) async {
      await messenger.handlePlatformMessage(
        'filerp/terminal_barcode_input/$viewId',
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, text)),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    await nativeInput('submit', '0000123');
    await nativeInput('submit', '0000123');
    expect(find.text('0000123'), findsNWidgets(2));
    expect(find.text('Son okunan'), findsOneWidget);
    expect(hints, ['0000123']);
    expect(find.text('Stok bulunamadı'), findsNothing);
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(find.text('Stok bulunamadı'), findsOneWidget);
  });

  testWidgets('uses the scale quantity and groups repeat scans on Save',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'barcode_read_sound': false, 'barcode_input_mode': 'keyboard'});
    await WeightedBarcodeHelper.saveRules([
      const WeightedBarcodeRule(
        prefix: '28',
        stockBarcodeLength: 7,
        quantityLength: 5,
        controlLength: 1,
        quantityDecimalDigits: 3,
      ),
    ]);
    addTearDown(() {
      WeightedBarcodeHelper.setCachedRules(WeightedBarcodeHelper.defaultRules);
    });

    final stock = StokListDto(Kod: '2827967', Ad: 'Tartılı ürün');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showQuickBarcodeScanSheet(context, stoklar: [stock]),
            child: const Text('Aç'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Aç'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.enterText(
          find.byType(TextField), i == 0 ? '2827967148341' : ']E0282796714834');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(find.text('2827967 - Tartılı ürün'), findsOneWidget);
    expect(find.text('29,668'), findsOneWidget);
    expect(find.text('Stok bulunamadı'), findsNothing);
  });

  testWidgets('uses the saved M3 mode in a single barcode dialog',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'barcode_input_mode': 'm3Clipboard',
      'barcode_read_sound': false,
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    int? viewId;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views,
        (call) async {
      if (call.method == 'create')
        viewId = (call.arguments as Map)['id'] as int;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
        SystemChannels.platform_views, null));

    String? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<String>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  content: BarcodeKeyboardField(
                    decoration: const InputDecoration(hintText: 'Barkod'),
                    onSubmitted: (code) => Navigator.pop(dialogContext, code),
                  ),
                ),
              );
            },
            child: const Text('Tekli okut'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Tekli okut'));
    await tester.pumpAndSettle();
    expect(viewId, isNotNull);
    await messenger.handlePlatformMessage(
      'filerp/terminal_barcode_input/$viewId',
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('submit', '2827967148341')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(result, '2827967148341');
  });
}
