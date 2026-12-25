import 'package:FilERP/helpers/weighted_barcode_helper.dart';
import 'package:FilERP/models/entities/stok/stok_barkod_dto.dart';
import 'package:FilERP/models/entities/stok/stok_list_dto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const scan = '2827967148341';
  const rule = WeightedBarcodeRule(
    prefix: '28',
    stockBarcodeLength: 7,
    quantityLength: 5,
    controlLength: 1,
    quantityDecimalDigits: 3,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await WeightedBarcodeHelper.saveRules([rule]);
  });

  test('matches a scale barcode from either stock data representation',
      () async {
    for (final stock in [
      StokListDto(
        Barkodlar: '2827967',
        stokbarkod: [StokBarkodDto(Barkod: 'OTHER')],
      ),
      StokListDto(Kod: '2827967'),
    ]) {
      final match = await StockBarcodeIndex.lookup([stock], scan);
      expect(match.stock, same(stock));
      expect(match.barcode, '2827967');
      expect(match.quantity, 14.834);
    }
  });

  test('tries another configured layout when the first base code is absent',
      () async {
    await WeightedBarcodeHelper.saveRules([
      rule.copyWith(prefix: '282', stockBarcodeLength: 6, controlLength: 2),
      rule,
    ]);
    final match =
        StockBarcodeIndex([StokListDto(Barkodlar: '2827967')]).match(scan);
    expect(match.stock, isNotNull);
    expect(match.quantity, 14.834);
  });

  test('matches scanner framing and omitted EAN-13 check digit like camera',
      () {
    final stock = StokListDto(Barkodlar: '2827967');
    final index = StockBarcodeIndex([stock]);
    for (final received in [
      scan,
      '\u0002]E0$scan\u0003',
      '\u200b282796714834',
      ']E0282796714834'
    ]) {
      final match = index.match(received);
      expect(match.stock, same(stock), reason: received);
      expect(match.barcode, '2827967');
      expect(match.quantity, 14.834);
    }
  });

  test('preserves an ordinary UPC and shows the original unmatched label', () {
    const upc = '282796714839';
    final regular = StokListDto(Barkodlar: upc);
    final weighted = StokListDto(Barkodlar: '2827967');
    final index = StockBarcodeIndex([weighted]);
    expect(index.match(upc).stock, isNull);
    expect(
        StockBarcodeIndex([weighted, regular]).match(upc).stock, same(regular));
    const missingStock = ']E02999999148341';
    expect(index.match(missingStock).barcode, missingStock);
  });

  test('keeps an exact ordinary barcode and does not invent unknown stock', () {
    final plain = StokListDto(Barkodlar: scan);
    expect(StockBarcodeIndex([plain]).match(scan).stock, same(plain));
    expect(StockBarcodeIndex([plain]).match(scan).quantity, isNull);
    expect(StockBarcodeIndex([]).match(scan).stock, isNull);
  });
}
