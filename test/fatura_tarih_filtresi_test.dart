import 'dart:convert';
import 'package:FilERP/pages/teklif/teklif_list_page.dart';
import 'package:FilERP/pages/irsaliye/irsaliye_list_page.dart';
import 'package:FilERP/pages/irsaliye/Alis/alisirsaliye_list.dart';
import 'package:FilERP/pages/siparis/Alis/alissiparis_list.dart';
import 'package:FilERP/pages/siparis/Satis/satissiparis_list.dart';
import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/models/entities/fatura/fatura_tarih_araligi.dart';
import 'package:FilERP/pages/fatura/Alisfaturasi/alisfatura_list.dart';
import 'package:FilERP/pages/fatura/Satisfaturasi/satisfatura_list.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/widgets/fatura_tarih_filtresi.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Üç takvim ayı ve iki sınır günü dahil', () {
    final range = FaturaTarihAraligi.sonUcAy(DateTime(2024, 5, 31, 10));
    expect(range.yol('Fatura'),
        'Fatura?Baslangictarihi=2024-02-29&Bitistarihi=2024-05-31');
    expect(range.kapsar(DateTime(2024, 2, 29)), isTrue);
    expect(range.kapsar(DateTime(2024, 5, 31, 23, 59)), isTrue);
    expect(range.kapsar(DateTime(2024, 6, 1)), isFalse);
    expect(range.kapsar(DateTime(2024, 2, 28)), isFalse);
    expect(FaturaTarihAraligi.sonUcAy(DateTime(2025, 5, 31)).baslangic,
        DateTime(2025, 2, 28));
    expect(FaturaTarihAraligi.sonUcAy(DateTime(2025, 1, 1)).baslangic,
        DateTime(2024, 10, 1));
    expect(() => FaturaTarihAraligi(range.bitis, range.baslangic).yol('Fatura'),
        throwsArgumentError);
    expect(FaturaTarihAraligi(range.baslangic).yol('Fatura'),
        'Fatura?Baslangictarihi=2024-02-29');
  });
  for (final entry in {
    'Fatura': const SatisFaturaListPage(),
    'FaturaAlis': const AlisFaturaList(),
    'Irsaliye': const IrsaliyeListPage(),
    'IrsaliyeAlis': const AlisIrsaliyeList(),
    'Siparis': const SatisSiparisList(),
    'Teklif': const TeklifListPage(sales: true),
    'TeklifAlis': const TeklifListPage(sales: false),
    'SiparisAlis': const AlisSiparisList(),
  }.entries) {
    testWidgets('${entry.key} tarih filtresi', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final claims = base64Url.encode(utf8.encode('{"G127-134H-4323":"17"}'));
      final token = 'header.$claims.signature';
      SharedPreferences.setMockInitialValues({'token_final': token});
      AuthorizationSession.instance.activate([
        for (final m in [301, 302, 401, 402, 501, 502, 601, 602])
          {
            'Subeid': 1,
            'Modulaltid': m,
            'TumunuOkuma': true,
            'Guncelleme': m == 302
          }
      ],
          branch: 1,
          company: 1,
          environment: ApiConfig.serverType.name,
          account: 'date',
          token: token);
      addTearDown(AuthorizationSession.instance.reset);
      final urls = <Uri>[];
      final invoice = entry.key.startsWith('Fatura');
      final now = DateTime.now();
      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(home: entry.value));
        await tester.pumpAndSettle();
        if (invoice) {
          expect(urls.single.toString(),
              endsWith('/${FaturaTarihAraligi.sonUcAy().yol(entry.key)}'));
        }
        Future<void> apply(Finder choice) async {
          expect(find.byType(FaturaTarihFiltresi), findsNothing);
          await tester.tap(find.byTooltip('Filtreler'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(choice);
          await tester.pumpAndSettle();
          await tester.tap(choice);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Uygula'));
          await tester.pumpAndSettle();
        }

        if (!invoice) {
          final label = entry.key.startsWith('Teklif')
              ? 'teklif'
              : entry.key.startsWith('Siparis')
                  ? 'sipariş'
                  : 'irsaliye';
          expect(find.textContaining('1 $label'), findsOneWidget);
          expect(find.text('BUGUN1'), findsOneWidget);
          expect(find.text('ESKI1'), findsNothing);
          await apply(find.text('Tüm tarihler'));
          expect(find.text('ESKI1'), findsOneWidget);
          expect(find.textContaining('2 $label'), findsOneWidget);
          await apply(find.text('Son 3 ay'));
          expect(find.text('ESKI1'), findsNothing);
          expect(find.text('BUGUN1'), findsOneWidget);
          expect(urls, hasLength(1));
          return;
        }
        await apply(find.text('Bugün'));
        final today = DateTime.now().toIso8601String().split('T').first;
        expect(urls.last.queryParameters,
            {'Baslangictarihi': today, 'Bitistarihi': today});
        await apply(find.byTooltip('Başlangıç tarihi temizle'));
        expect(urls.last.queryParameters, {'Bitistarihi': today});
        await apply(find.text('Tüm tarihler'));
        expect(urls.last.hasQuery, isFalse);
        expect(find.byType(FaturaTarihFiltresi), findsNothing);
      },
          () => MockClient((request) async {
                if (request.url.path.endsWith('/${entry.key}')) {
                  urls.add(request.url);
                }
                return http.Response(
                    jsonEncode({
                      'Data': [
                        if (!invoice)
                          for (final days in [0, 150])
                            {
                              'Id': 'doc-$days',
                              'Kayityapankulid': 17,
                              'Tarih': now
                                  .subtract(Duration(days: days))
                                  .toIso8601String(),
                              'Belgeserino': days == 0 ? 'BUGUN1' : 'ESKI1',
                              'Belgedurum': 1,
                              'Geneltoplam': 100,
                              'Cari': {'Id': 1, 'Ad': 'Test'},
                            }
                      ]
                    }),
                    200,
                    headers: {
                      'content-type': 'application/json; charset=utf-8'
                    });
              }));
    });
  }
}
