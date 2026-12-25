import 'dart:convert';

import 'package:FilERP/helpers/arac_yukleme_fis_helper.dart';
import 'package:FilERP/models/entities/depo/dathareket_dto.dart';
import 'package:FilERP/models/entities/fatura/faturahareket_dto.dart';
import 'package:FilERP/models/entities/irsaliye/irsaliyehareket_dto.dart';
import 'package:FilERP/helpers/warehouse_line_fields.dart';
import 'package:FilERP/services/auth/user_parameters.dart';
import 'package:FilERP/models/entities/rapor/stok/stokbakiye_dto.dart';
import 'package:FilERP/models/entities/stok/stok_dto.dart';
import 'package:FilERP/services/yazici/bluetooth_print_service.dart';
import 'package:FilERP/services/yazici/tspl_print_job.dart';
import 'package:FilERP/services/yazici/yazici_sablon_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('converts the shared receipt format with Turkish characters', () {
    final receipt = BluetoothPrintService.instance.buildSatirlarFisi([
      const FisSatir('Şube "A"'),
    ]);
    final job = latin1.decode(buildTsplPrintJob(receipt, paperWidthMm: 80));

    expect(job, startsWith('SIZE 72 mm,'));
    expect(job, contains('GAP 0 mm,0 mm\r\n'));
    expect(job, contains('CODEPAGE 857\r\nCLS\r\n'));
    expect(job, contains('\x9eube \\["]A\\["]'));
    expect(job, endsWith('PRINT 1,1\r\n'));
  });

  test('preserves binary logos, barcodes and separate copies', () {
    final receipt = [
      for (var i = 0; i < 2; i++) ...[
        0x1b,
        0x61,
        1,
        0x1d,
        0x76,
        0x30,
        0,
        1,
        0,
        1,
        0,
        0x80,
        0x0a,
        0x1d,
        0x68,
        80,
        0x1d,
        0x48,
        2,
        0x1d,
        0x6b,
        0x49,
        6,
        ...'123456'.codeUnits,
        0x0a,
        0x1d,
        0x56,
        0,
      ],
    ];
    final job = latin1.decode(buildTsplPrintJob(receipt, paperWidthMm: 58));

    expect(job, startsWith('SIZE 58 mm,'));
    expect(job, contains('BITMAP 228,8,1,1,0,\x7f\r\n'));
    expect(job, contains('"128",80,1,0,2,2,"123456"\r\n'));
    expect('PRINT 1,1'.allMatches(job), hasLength(2));
  });

  test('sends the selected language through the Bluetooth print entry point',
      () async {
    SharedPreferences.setMockInitialValues({
      'sirket_adi': '  Misan Gıda  ',
      'firma_adi': 'Ana Firma',
    });
    const channel = MethodChannel('groons.web.app/print');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final jobs = <List<int>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'writebytes');
      jobs.add(List<int>.from(call.arguments as List));
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final service = BluetoothPrintService.instance;
    await service.savePrinter('alpha', 'TSC 1299');
    expect(await service.printTest(), isTrue);
    await service.setPrinterLanguage(BluetoothPrinterLanguage.tspl);
    expect(await service.printTest(), isTrue);

    expect(jobs.first.take(3), [0x1b, 0x74, 0x0d]);
    expect(latin1.decode(jobs.first), contains('Misan G\x8dda'));
    final job = latin1.decode(jobs.last);
    expect(job, startsWith('SIZE '));
    expect(job, contains('"TOPLAMLAR"'));
    expect(job, endsWith('PRINT 1,1\r\n'));
    expect(job.split('\r\n').firstWhere((line) => line.startsWith('TEXT ')),
        endsWith('"Misan G\x8dda"'));
    expect(job, isNot(contains('Ana Firma')));
    expect(job, isNot(contains('FilERP')));
  });

  test('thermal receipts put the centered totals heading before the figures',
      () {
    final service = BluetoothPrintService.instance;
    final tarih = DateTime(2026, 12, 5);
    const genislik = 48;
    final receipts = [
      (
        service.buildSatisFisi(
          belgeno: '1',
          cariAd: '',
          kasiyerAd: '',
          subeAd: '',
          kalemler: [],
          toplamTutar: 12,
          kdv: 2,
        ),
        'Ara Toplam',
        32,
      ),
      (
        service.buildZRaporuFisi(
          kasaAd: 'Kasa',
          tarih1: tarih,
          tarih2: tarih,
          toplamTahsilat: 12,
          toplamOdeme: 2,
          satirGenisligi: genislik,
        ),
        'Toplam Tahsilat',
        genislik,
      ),
      (
        service.buildAmbarDurumFisi(
          depoAd: 'Depo',
          tarih1: tarih,
          tarih2: tarih,
          satirlar: [],
          satirGenisligi: genislik,
        ),
        'Toplam Giri',
        genislik,
      ),
      (
        service.buildAracYuklemeFisi(
          belgeNo: '1',
          tarih: tarih,
          depoAd: '',
          plasiyerAd: '',
          satirlar: [],
          satirGenisligi: genislik,
        ),
        'Toplam Kalem',
        genislik,
      ),
      (
        service.buildIrsaliyeFisi(
          belgeNo: '1',
          tarih: tarih,
          cariAd: '',
          kalemler: [],
          satirGenisligi: genislik,
        ),
        'Toplam Kalem',
        genislik,
      ),
    ];

    for (final (bytes, ilkToplam, kolon) in receipts) {
      final text = latin1.decode(bytes);
      final cizgiVeBaslik =
          '${'=' * kolon}\n\x1ba\x01\x1bE\x01\x1d!\x00TOPLAMLAR\n';
      expect(text, contains(cizgiVeBaslik));
      expect(text.indexOf('TOPLAMLAR'), lessThan(text.indexOf(ilkToplam)));
    }
  });

  test('keeps the 80 mm receipt amount and currency inside the print area', () {
    const amount = '12.345,67 TL';
    for (final columns in [44, 48]) {
      final row = FisBicim(columns).satir('GENEL TOPLAM', amount);
      final receipt = BluetoothPrintService.instance.buildSatirlarFisi([
        FisSatir(row, kalin: true),
      ]);
      final commands = latin1
          .decode(buildTsplPrintJob(receipt, paperWidthMm: 80))
          .split('\r\n')
          .where((line) => line.startsWith('TEXT '))
          .toList();

      expect(commands, hasLength(2)); // Normal and bold overlay.
      final command = RegExp(r'^TEXT (\d+),\d+,"([12])",0,1,1,"(.*)"$');
      for (final line in commands) {
        final match = command.firstMatch(line)!;
        final x = int.parse(match[1]!);
        final pitch = match[2] == '1' ? 8 : 12;
        final content = match[3]!;
        expect(content, row);
        expect(x, greaterThanOrEqualTo(16));
        expect(x + pitch * content.length, lessThanOrEqualTo(560));
      }
    }
  });

  test('keeps existing ESC/POS paper and columns when adjusting TSC', () async {
    SharedPreferences.setMockInitialValues({
      'yazici_kagit_eni': 58,
      'yazici_satir_genisligi': 35,
    });
    final printer = BluetoothPrintService.instance;
    final settings = YaziciSablonService.instance;
    await printer.savePrinter('alpha', 'TSC 1299');
    expect(await settings.getFaturaFisBosluklari(), (ust: 1, alt: 1));
    await settings.setFaturaFisBoslugu(ust: true, satir: 0);

    await printer.setPrinterLanguage(BluetoothPrinterLanguage.tspl);
    expect(await settings.getKagitEni(), 80);
    expect(await settings.getSatirGenisligi(), 44);
    await settings.setSatirGenisligi(60);
    expect(await settings.getSatirGenisligi(), 44);
    await settings.setKagitEni(58);
    await settings.setSatirGenisligi(42);
    await settings.setFaturaFisBoslugu(ust: false, satir: 3);

    await printer.setPrinterLanguage(BluetoothPrinterLanguage.escPos);
    expect(await settings.getKagitEni(), 58);
    expect(await settings.getSatirGenisligi(), 35);
    expect(await settings.getFaturaFisBosluklari(), (ust: 0, alt: 1));
    await settings.setKagitEni(80);
    expect(await settings.getSatirGenisligi(), 48);

    await printer.setPrinterLanguage(BluetoothPrinterLanguage.tspl);
    expect(await settings.getKagitEni(), 58);
    expect(await settings.getSatirGenisligi(), 42);
    expect(await settings.getFaturaFisBosluklari(), (ust: 1, alt: 3));

    await printer.savePrinter('alpha-second', 'TSC 3300');
    await printer.setPrinterLanguage(BluetoothPrinterLanguage.tspl);
    expect(await settings.getKagitEni(), 80);
    expect(await settings.getSatirGenisligi(), 44);
    expect(await settings.getFaturaFisBosluklari(), (ust: 1, alt: 1));
  });

  test('reads the active company again after switching and falls back to firm',
      () async {
    SharedPreferences.setMockInitialValues({
      'sirket_adi': 'Misan Gıda',
      'firma_adi': 'Ana Firma',
    });
    final prefs = await SharedPreferences.getInstance();
    final printer = BluetoothPrintService.instance;
    expect(await printer.getFisFirmaAdi(), 'Misan Gıda');

    await prefs.setString('sirket_adi', 'Diğer Şirket');
    expect(await printer.getFisFirmaAdi(), 'Diğer Şirket');

    await prefs.remove('sirket_adi');
    expect(await printer.getFisFirmaAdi(), 'Ana Firma');
  });

  test('keeps the full company title in the loading receipt and preview', () {
    const company = 'Misan Gıda Üretim ve Dağıtım Sanayi Ticaret A.Ş.';
    const width = 32;
    final service = BluetoothPrintService.instance;
    final heading = FisBicim(width).firmaBasligi(company);
    final now = DateTime(2026, 12, 3);

    final preview = service.buildAracYuklemeFisiMetin(
      belgeNo: 'TEST',
      tarih: now,
      depoAd: 'Merkez',
      plasiyerAd: 'Test',
      satirlar: [],
      satirGenisligi: width,
      firmaAdi: company,
    );
    final receipt = service.buildAracYuklemeFisi(
      belgeNo: 'TEST',
      tarih: now,
      depoAd: 'Merkez',
      plasiyerAd: 'Test',
      satirlar: [],
      satirGenisligi: width,
      firmaAdi: company,
    );
    final job = latin1.decode(buildTsplPrintJob(receipt, paperWidthMm: 80));

    expect(heading.map((line) => line.metin).join(' '), company);
    expect(heading.every((line) => line.metin.length <= width && !line.buyuk),
        isTrue);
    expect(preview.take(heading.length).map((line) => line.trim()).join(' '),
        company);
    expect(job.indexOf('Misan'), lessThan(job.indexOf('Y\x9aKLEME')));
  });

  test(
      'vehicle receipts round displayed quantities to at most three decimals',
      () {
    final stok = StokDto.fromJson({
      'Id': 1,
      'Ad': 'Tavuk',
      'Kod': 'A1',
      'Temelolcubrid': 1,
      'Temelolcubr': {'Id': 1, 'Kod': 'kg'},
      'Stokolcubr': [
        {
          'Olcubrid': 2,
          'Carpim': 6.0015,
          'Sira': 1,
          'Olcubr': {'Id': 2, 'Ad': 'Paket'}
        },
      ],
    });
    final kalem = DathareketDto()
      ..miktar = 48.012
      ..olcubrid = 1;
    final satir =
        AracYuklemeFisHelper.fisSatiri(kalem, stok: stok, barkodAdedi: 5);
    expect(satir.ikinciMiktar, 8);
    expect(satir.ikinciOlcubr, 'Paket');
    final yazici = BluetoothPrintService.instance;
    final tarih = DateTime(2026, 12, 4);
    final kalemler = [
      satir,
      const AracYuklemeSatir(
          ad: 'Tartılı Ürün', miktar: 1.234567890123, olcubr: 'kg'),
      const AracYuklemeSatir(ad: 'B1 - Yumurta', miktar: 12, olcubr: 'Adet'),
    ];
    for (final en in [32, 42]) {
      final onizleme = yazici.buildAracYuklemeFisiMetin(
        belgeNo: 'Y-TEST',
        tarih: tarih,
        depoAd: 'Merkez',
        plasiyerAd: 'Test',
        satirlar: kalemler,
        satirGenisligi: en,
      );
      final cikti = yazici.buildAracYuklemeFisi(
        belgeNo: 'Y-TEST',
        tarih: tarih,
        depoAd: 'Merkez',
        plasiyerAd: 'Test',
        satirlar: kalemler,
        satirGenisligi: en,
      );
      for (final metin in ['A1 - Tavuk', '48,012 kg', '8 Paket', '1,235 kg']) {
        expect(onizleme.any((row) => row.contains(metin)), isTrue);
        expect(latin1.decode(cikti), contains(metin));
        expect(latin1.decode(buildTsplPrintJob(cikti, paperWidthMm: 80)),
            contains(metin));
      }
      expect(onizleme, contains(matches(r'Toplam Miktar +49,247 kg$')));
      expect(onizleme, contains(matches(r'Toplam Miktar +12 Adet')));
      expect(latin1.decode(cikti), matches(r'Toplam Miktar +12 Adet'));
      expect(onizleme.singleWhere((row) => row.trimLeft().startsWith('Koli')),
          endsWith('5'));
      expect(onizleme.singleWhere((row) => row.startsWith('Toplam Koli')),
          endsWith('5'));
      final bosaltma = yazici.buildAracYuklemeFisiMetin(
        belgeNo: 'B-TEST',
        tarih: tarih,
        depoAd: 'Merkez',
        plasiyerAd: 'Test',
        satirlar: kalemler,
        satirGenisligi: en,
        bosaltma: true,
        tamamlandi: true,
        kalanUrunler: const [
          AracYuklemeSatir(
            ad: 'A1 - Tavuk',
            miktar: 12.34000000001,
            olcubr: 'kg',
            ikinciMiktar: 2.05678,
            ikinciOlcubr: 'Paket',
          ),
        ],
      );
      expect(bosaltma, contains(matches(r'Toplam Miktar +49,247 kg$')));
      expect(bosaltma, contains(matches(r'Miktar +12,34 kg$')));
      expect(bosaltma, contains(matches(r'Miktar 2 +2,057 Paket$')));
    }

    kalem.miktar2 = 7.5;
    expect(AracYuklemeFisHelper.fisSatiri(kalem, stok: stok).ikinciMiktar, 7.5);
    expect(
        AracYuklemeFisHelper.fisSatiri(DathareketDto()).ikinciMiktar, isNull);
  });

  test('writes preview rows in the selected printer format without clipping',
      () async {
    final service = BluetoothPrintService.instance;
    const channel = MethodChannel('groons.web.app/print');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final messages = <List<int>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'writebytes');
      if (call.arguments is Uint8List) {
        throw PlatformException(code: 'invalid_native_argument');
      }
      messages.add(List<int>.from(call.arguments as List));
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final rows = [
      for (var i = 0; i < 9; i++) ...[
        'Tavuk',
        FisBicim(44).satir('  Miktar', '48,012 kg'),
        FisBicim(44).satir('  Miktar 2', '8 Paket'),
        FisBicim(44).satir('  Koli', '8'),
      ],
      FisBicim(44).satir('Toplam Kalem', '9'),
      FisBicim(44).satir('Toplam Koli', '72'),
    ];
    for (final paper in [58, 80]) {
      messages.clear();
      expect(
          await service.printReceiptPreview(rows,
              language: BluetoothPrinterLanguage.tspl,
              paperWidthMm: paper,
              columns: 44),
          isTrue);
      final metadata = latin1.decode(messages.first);
      final size = RegExp(r'SIZE (\d+) mm,(\d+) mm').firstMatch(metadata)!;
      final width = int.parse(size[1]!) * 8;
      final height = int.parse(size[2]!) * 8;
      expect(width, (paper == 80 ? 72 : 58) * 8);
      expect(latin1.decode(messages.last), 'PRINT 1,1\r\n');

      var expectedY = 8;
      int? lineHeight;
      for (final command in messages.skip(1).take(messages.length - 2)) {
        final header = RegExp(r'^BITMAP (\d+),(\d+),(\d+),(\d+),0,')
            .firstMatch(latin1.decode(command))!;
        final x = int.parse(header[1]!);
        final y = int.parse(header[2]!);
        final stride = int.parse(header[3]!);
        final rowsHigh = int.parse(header[4]!);
        lineHeight ??= rowsHigh ~/ 2;
        expect(lineHeight, greaterThanOrEqualTo(28));
        expect(x + stride * 8, lessThan(width));
        expect(y + rowsHigh, lessThan(height));
        expect(y, expectedY);
        expect(command.length, header.end + stride * rowsHigh + 2);
        final bitmap = command.sublist(header.end, command.length - 2);
        expect(bitmap, contains(isNot(255)));
        // The second row in each band contains a right-aligned value.
        expect(
          [
            for (var i = lineHeight * stride; i < bitmap.length; i++)
              if (i % stride >= stride - 2) bitmap[i],
          ],
          contains(isNot(255)),
        );
        expectedY += rowsHigh;
      }
      expect(expectedY - 8, rows.length * lineHeight!);
    }

    messages.clear();
    expect(
        await service.printReceiptPreview(rows,
            language: BluetoothPrinterLanguage.escPos,
            paperWidthMm: 80,
            columns: 44),
        isTrue);
    final esc = latin1.decode(messages.single);
    for (final row in rows) {
      expect(esc, contains('$row\n'));
    }
  });

  test('vehicle unloading receipt separates remaining stock from transfers',
      () {
    final hareket = DathareketDto()..stokid = 1;
    final kgHareketi = DathareketDto()..stokid = 1..olcubrid = 5;
    const satir = AracYuklemeSatir(ad: 'A1 - Tavuk', miktar: 2.375, olcubr: 'kg');
    final bakiyeler = [
      StokbakiyeDto.fromJson({
        'Stokid': 1,
        'Kod': 'A1',
        'Ad': 'Tavuk',
        'Olcubr': 'kg',
        'Olcubrid': 5,
        'ToplamBakiyemiktar': 8.125,
      }),
      StokbakiyeDto.fromJson({
        'Stokid': 2,
        'Kod': 'B1',
        'Ad': 'Yumurta',
        'Olcubr': 'Adet',
        'ToplamBakiyemiktar': 12,
      }),
    ];
    final kalan = AracYuklemeFisHelper.kalanUrunler(
        bakiyeler, [hareket], [satir],
        tamamlandi: false);
    expect(kalan.satirlar.map((line) => line.miktar), [5.75, 12]);
    const farkliOlcuAdi = AracYuklemeSatir(
      ad: 'A1 - Tavuk', miktar: 2.375, olcubr: 'Kilogram',
    );
    final idIle = AracYuklemeFisHelper.kalanUrunler(
        bakiyeler, [kgHareketi], [farkliOlcuAdi], tamamlandi: false);
    expect(idIle.satirlar.map((line) => line.miktar), [5.75, 12]);
    final mevcut = AracYuklemeFisHelper.kalanUrunler(
        bakiyeler, [hareket], [satir],
        tamamlandi: true);
    expect(mevcut.satirlar.first.miktar, 8.125);

    final rows = BluetoothPrintService.instance.buildAracYuklemeFisiMetin(
      belgeNo: 'DAT-1',
      tarih: DateTime(2026, 12, 5),
      depoAd: 'Ana Depo',
      plasiyerAd: 'Plasiyer',
      satirlar: [satir],
      bosaltma: true,
      cikisDepoAd: 'Araç Deposu',
      kalanUrunler: kalan.satirlar,
      satirGenisligi: 44,
    );
    expect(rows, contains('Çıkış (Plasiyer): Araç Deposu'));
    expect(rows, contains('Giriş (Merkez): Ana Depo'));
    expect(rows, contains('Boşaltılan Ürünler'));
    expect(rows, contains('A1 - Tavuk'));
    expect(rows, contains(matches(r'Toplam Miktar +2,375 kg')));
    final totals = rows.indexWhere((row) => row.trim() == 'TOPLAMLAR');
    expect(rows[totals - 1], '=' * 44);
    expect(rows[totals + 1], startsWith('Toplam Miktar'));
    expect(rows[totals + 2], startsWith('Toplam Kalem'));
    expect(rows.any((row) => row.startsWith('Basım')), isFalse);
    expect(rows, contains('Araçta Kalan Ürünler (Tahmini)'));
    expect(rows, contains('B1 - Yumurta'));
    expect(rows, contains(matches(r'Miktar +5,75 kg')));
    final eksik = AracYuklemeFisHelper.kalanUrunler(
        bakiyeler, [DathareketDto()..stokid = 9], [satir], tamamlandi: false);
    expect(eksik.eksik, isTrue);
    expect(eksik.satirlar.map((line) => line.miktar), [8.125, 12]);

    const alternatif = AracYuklemeSatir(
      ad: 'A1 - Tavuk', miktar: 1, olcubr: 'Paket',
      ikinciMiktar: 2.375, ikinciOlcubr: 'KG',
    );
    final cevrilen = AracYuklemeFisHelper.kalanUrunler(
        bakiyeler, [hareket], [alternatif], tamamlandi: false);
    expect(cevrilen.eksik, isFalse);
    expect(cevrilen.satirlar.map((line) => line.miktar), [5.75, 12]);
  });

  test('package quantities survive server DTOs and receipt formatting', () {
    final invoice = FaturahareketDto.fromJson({'Paketadedi': 8});
    final shipment = IrsaliyehareketDto.fromJson({'Paketadedi': 5});
    final transfer = DathareketDto.fromJson({'Paketadedi': 3});
    expect(invoice.copy().toJson()['paketadedi'], 8);
    expect(shipment.copy().toInsertJson('irsaliye')['paketadedi'], 5);
    expect(transfer.toWarehouseJson('dat')['paketadedi'], 3);
    expect(
        AracYuklemeFisHelper.fisSatiri(transfer, barkodAdedi: 99).barkodAdedi,
        3);
    final slip = BluetoothPrintService.instance.buildIrsaliyeFisi(
      belgeNo: '1',
      tarih: DateTime(2026, 12, 5),
      cariAd: 'Test',
      kalemler: [
        IrsaliyeFisKalem(
            ad: 'Tavuk',
            miktar: 48.012,
            olcubr: 'kg',
            koli: shipment.paketadedi),
      ],
    );
    expect(latin1.decode(slip), contains(RegExp(r'Toplam Koli +5')));
  });

  test('uses price limits from the first price record in the document currency',
      () {
    final stok = StokDto.fromJson({
      'Stokfiyat': [
        {
          'Id': 3,
          'Sira': 1,
          'Dovizid': 2,
          'Minimumsatisfiyati': 5,
          'Maksimumsatisfiyati': 8
        },
        {
          'Id': 2,
          'Sira': 2,
          'Dovizid': 1,
          'Minimumsatisfiyati': 125,
          'Maksimumsatisfiyati': 170
        },
        {
          'Id': 1,
          'Sira': 1,
          'Dovizid': 1,
          'Minimumsatisfiyati': 120,
          'Maksimumsatisfiyati': 190
        },
      ],
    });
    final fiyat = stok.fiyatKaydi(1)!;
    expect(fiyat.fiyatSiniriMetni('TL'), 'Min 120,00 TL  •  Maks 190,00 TL');
    expect(fiyat.fiyatSiniriHatasi(119, 'TL'), contains('120,00 TL'));
    expect(fiyat.fiyatSiniriHatasi(191, 'TL'), contains('190,00 TL'));
    expect(fiyat.fiyatSiniriHatasi(190, 'TL'), isNull);
    expect(stok.fiyatKaydi(2)!.Maksimumsatisfiyati, 8);
    expect(stok.fiyatKaydi(3), isNull);
    expect(
        StokDto.fromJson(stok.toJson()).fiyatKaydi(1)!.Minimumsatisfiyati, 120);
    final payload = base64Url.encode(utf8.encode(jsonEncode({
      UserParameters.claimName: {'Satisfiyatilimitiuygula': true},
    })));
    expect(
        UserParameters.fromToken('header.$payload.signature')
            .satisFiyatiLimitiUygula,
        isTrue);
  });

  test('prints the same invoice totals on ESC/POS and TSC', () async {
    final service = BluetoothPrintService.instance;
    const channel = MethodChannel('groons.web.app/print');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final messages = <List<int>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'writebytes');
      messages.add(List<int>.from(call.arguments as List));
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    for (final language in BluetoothPrinterLanguage.values) {
      final columns = language == BluetoothPrinterLanguage.tspl ? 44 : 48;
      final rows = service.buildFaturaFisiMetin(
        belgeNo: 'Y-1',
        tarih: DateTime(2026, 12, 4),
        cariAd: 'Test',
        kalemler: const [
          FaturaFisKalem(
              ad: 'Tavuk',
              miktar: 48.012,
              birimFiyat: 10.12376,
              tutar: 480.12,
              birim: 'kg',
              koli: 8),
          FaturaFisKalem(
              ad: 'Yumurta', miktar: 30, birimFiyat: 2, birim: 'Adet', koli: 1),
        ],
        araToplam: 540.12,
        kdvToplam: 0,
        genelToplam: 540.12,
        eskiBakiye: 200,
        satirGenisligi: columns,
        ustBosluk: 2,
        altBosluk: 3,
      );
      expect(rows.take(2), ['', '']);
      expect(rows.reversed.take(3), ['', '', '']);
      expect(rows[2], isNotEmpty);
      expect(rows[rows.length - 4], isNotEmpty);
      expect(rows, contains(matches(r'Birim Fiyat +10,124 TL$')));
      expect(rows, contains(matches(r'Birim Fiyat +2,00 TL$')));
      expect(rows, contains(matches(r'Tutar +480,12 TL$')));
      expect(rows, contains(matches(r'Toplam Miktar +48,012 kg')));
      expect(rows, contains(matches(r'Toplam Miktar +30 Adet')));
      expect(rows, contains(matches(r'Toplam Koli +9')));
      expect(rows, contains(matches(r'Yeni Bakiye +740,12 TL B')));
      final cariBasligi = rows.indexWhere((row) => row.trim() == 'CARİ BAKİYE');
      expect(rows[cariBasligi - 1], '=' * columns);
      expect(rows[cariBasligi + 1], startsWith('Eski Bakiye'));
      expect(rows[cariBasligi + 2], startsWith('Yeni Bakiye'));
      messages.clear();
      expect(
          await service.printReceiptPreview(rows,
              language: language, paperWidthMm: 80, columns: columns),
          isTrue);
      if (language == BluetoothPrinterLanguage.tspl) {
        expect(latin1.decode(messages.first), contains('SIZE 72 mm,'));
        expect(latin1.decode(messages.last), 'PRINT 1,1\r\n');
      } else {
        final esc = latin1.decode(messages.single);
        for (final row in rows) {
          // ESC/POS temporarily switches to CP852 to print Ş.
          final encoded = row.replaceAll('Ş', '\x1bt\x12\xb8\x1bt\r').replaceAll('İ', '\x98');
          expect(esc, contains('$encoded\n'));
        }
      }
    }
  });

  test('defaults to ESC/POS and stores the language per printer', () async {
    SharedPreferences.setMockInitialValues({});
    final service = BluetoothPrintService.instance;
    await service.savePrinter('alpha', 'TSC 1299');
    expect(await service.getPrinterLanguage(), BluetoothPrinterLanguage.escPos);

    expect(await service.setPrinterLanguage(BluetoothPrinterLanguage.tspl),
        isTrue);
    await service.savePrinter('other', 'Other');
    expect(await service.getPrinterLanguage(), BluetoothPrinterLanguage.escPos);

    await service.savePrinter('alpha', 'TSC 1299');
    expect(await service.getPrinterLanguage(), BluetoothPrinterLanguage.tspl);
  });
}
