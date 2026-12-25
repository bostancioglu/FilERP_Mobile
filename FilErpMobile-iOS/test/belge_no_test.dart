import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:FilERP/pages/irsaliye/Alis/alisirsaliye_ekle_page.dart';
import 'package:FilERP/services/cache/list_cache_service.dart';
import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/theme/theme_controller.dart';
import 'package:FilERP/widgets/belge_no_alani.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const documentId = '11111111-1111-1111-1111-111111111111';

void main() {
  late Directory cache;
  setUpAll(() async {
    cache = await Directory.systemTemp.createTemp('filerp_belge_no_');
    Hive.init(cache.path);
    await ListCacheService.instance.init();
    for (final e in {
      'Roboto': 'assets/fonts/Roboto-Regular.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf'
    }.entries) {
      await (FontLoader(e.key)..addFont(rootBundle.load(e.value))).load();
    }
  });
  tearDownAll(() async {
    await Hive.close();
    await cache.delete(recursive: true);
  });

  test('yalnız rakam 9 haneye tamamlanır', () {
    expect(belgeNoTamamla('123'), '000000123');
    expect(belgeNoTamamla(' 7 '), '000000007');
    expect(belgeNoTamamla('000000003'), '000000003');
    expect(belgeNoTamamla('1234567890'), '1234567890');
    for (final no in ['', 'Y-ABC12', 'GÇ-123', 'A12']) {
      expect(belgeNoTamamla(no), no);
    }
    expect(belgeNoTamamla(null), '');
  });

  for (final (yazilan, beklenen) in [
    ('123', '000000123'),
    ('A-12', 'A-12'),
    (null, '1'), // dokunulup değiştirilmeyen eski kayıt
  ]) {
    testWidgets('irsaliye belge no: $yazilan -> $beklenen', (tester) async {
      SharedPreferences.setMockInitialValues(
          {'token_final': 'fixture', 'sube_id': 1});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final boundary = GlobalKey();
      final bodies = <String>[];
      final answer = Completer<http.Response>();
      Future<void> settle() async {
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await http.runWithClient(() async {
        // The list cache writes to disk, which needs real time.
        await tester.runAsync(() async {
          await tester.pumpWidget(RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme:
                      AppTheme.build(Brightness.light, design: ErpDesign.atlas),
                  initialRoute: '/edit',
                  routes: {
                    '/': (_) => const Scaffold(body: Text('Liste')),
                    '/edit': (_) =>
                        const AlisIrsaliyeEklePage(irsaliyeId: documentId),
                  })));
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await settle();
        await tester.pumpAndSettle();
        final kutu = find.byWidgetPredicate(
            (w) => w is TextField && w.controller?.text == '1');
        final alan = tester.widget<TextField>(kutu).controller!;
        await tester.tap(find
            .byWidgetPredicate((w) => w is TextField && w.controller == alan));
        await tester.pump();
        await tester.pump();
        // Kutuya girince numara seçili gelir; yazılan eskisinin yerine geçer.
        expect(alan.selection,
            const TextSelection(baseOffset: 0, extentOffset: 1));
        if (yazilan != null) {
          await tester.enterText(
              find.byWidgetPredicate(
                  (w) => w is TextField && w.controller == alan),
              yazilan);
          await tester.pump();
          expect(alan.text, yazilan); // yazarken araya girmez
        }
        await tester.tap(find.text('Özet'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kaydet').last);
        await tester.pumpAndSettle();
        expect(alan.text, beklenen);
        await tester.tap(find.text('Taslak Kaydet'));
        await settle();
        final giden = jsonDecode(bodies.single) as Map<String, dynamic>;
        expect(giden['belgeno'], beklenen);
        expect(giden['belgeserino'], 'TEST2026$beklenen');
        answer.complete(http.Response('', 204));
        await settle();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
          () => MockClient((request) async {
                final path = request.url.path;
                if (request.method != 'GET') {
                  bodies.add(request.body);
                  return answer.future;
                }
                Object data = [];
                const customer = {'Id': 1, 'Ad': 'Test Müşterisi', 'Kod': 'C1'};
                if (path.endsWith('/Cari')) data = [customer];
                if (path.endsWith('/Doviz')) {
                  data = [
                    {'Id': 1, 'Ad': 'Türk Lirası', 'Birim': 'TRY'}
                  ];
                }
                if (path.contains('IrsaliyeFull')) {
                  data = {
                    'Id': documentId,
                    'Cariid': 1,
                    'Cari': customer,
                    'Belgedurum': 0,
                    'Belgeseri': 'TEST',
                    'Belgeyil': 2026,
                    'Belgeno': '1',
                    'Kdvdahil': false,
                    'Tarih': '2026-11-06',
                    'Belgetipi': 1,
                    'Dovizid': 1,
                    'Kur': 1,
                    'Irsaliyehareket': [
                      {
                        'Id': 21,
                        'Stokid': 1,
                        'Stok': {'Id': 1, 'Ad': 'Ürün', 'Kod': 'ST.001'},
                        'Olcubrcarpim': 1,
                        'Miktar': 10,
                        'Fiyat': 100,
                        'Kdvorani': 20,
                        'Tutar': 1200
                      }
                    ]
                  };
                }
                return http.Response(jsonEncode({'Data': data}), 200, headers: {
                  'content-type': 'application/json; charset=utf-8'
                });
              }));
    });
  }
}
