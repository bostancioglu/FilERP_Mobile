import 'dart:convert';

import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/models/entities/fatura/fatura_tarih_araligi.dart';
import 'package:FilERP/pages/cari/ozel_hesap_kapatma_page.dart';
import 'package:FilERP/pages/cari/cari_detay_page.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/widgets/permission_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'permission_fixtures.dart';

void main() {
  const closureId = '21545e7f-7561-4904-9dd1-9ebbd9c265d0';
  const screen = MaterialApp(
    home: PermissionPage(child: CariDetayPage(cariId: 9)),
  );

  http.Response response(Object data) => http.Response(
        jsonEncode({'Data': data}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Map<String, dynamic> row(String id, String number, String side, int currency,
          int total, num closed) =>
      {
        'Id': id,
        'Belgeserino': number,
        'Borcalacak': side,
        'Dovizid': currency,
        'Tutar': total,
        'Kapatilantutar': closed,
        'Doviz': {'Birim': currency == 1 ? 'TRY' : 'EUR'},
      };

  setUp(() {
    SharedPreferences.setMockInitialValues({'token_final': 'test-token'});
    grantAdministratorFixture(token: 'test-token');
  });

  testWidgets('a partial closure can be saved and undone with confirmation',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var historyRequests = 0;
    var movementRequests = 0;
    var deletes = 0;
    Map<String, dynamic>? saved;
    await http.runWithClient(() async {
      await tester.pumpWidget(screen);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Özel Hesap Kapatma'));
      await tester.pumpAndSettle();
      expect(find.text('Borç: FAT-1\nAlacak: TAHS-1'), findsOneWidget);
      await tester.tap(find.text('Yeni Kapatma'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Filtreler'), findsNothing);
      await tester.tap(find.text('Borç hareketi'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('FAT-1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alacak hareketi'));
      await tester.pumpAndSettle();
      expect(find.textContaining('EUR-1'), findsNothing);
      await tester.tap(find.textContaining('TAHS-1'));
      await tester.pumpAndSettle();
      expect(find.text('60,00'), findsOneWidget);
      final amount = find.widgetWithText(TextField, 'Kapatılacak tutar (TL)');
      await tester.enterText(amount, '61');
      await tester.tap(find.text('Kapatmayı Kaydet'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tutar 0 ile 60,00 TL'), findsOneWidget);
      expect(saved, isNull);

      await tester.enterText(amount, '20,50');
      await tester.tap(find.text('Kapatmayı Kaydet'));
      await tester.pumpAndSettle();
      expect(find.text('Kapatmayı onayla'), findsOneWidget);
      expect(saved, isNull);
      await tester.tap(find.text('Onayla'));
      await tester.pumpAndSettle();

      expect(find.text('Kapatma kaydedildi.'), findsOneWidget);
      expect(find.text('20,50 TL'), findsOneWidget);

      await tester.tap(find.byTooltip('Geri Al'));
      await tester.pumpAndSettle();
      expect(find.text('Kapatma geri alınsın mı?'), findsOneWidget);
      expect(find.textContaining('Tutar: 20,50 TL'), findsOneWidget);
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      expect(deletes, 0);
      expect(find.text('20,50 TL'), findsOneWidget);

      await tester.tap(find.byTooltip('Geri Al'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Geri Al'));
      await tester.pumpAndSettle();
      expect(deletes, 1);
      expect(find.text('Kapatma geri alındı.'), findsOneWidget);
      expect(find.text('20,50 TL'), findsNothing);
      expect(find.text('20,00 TL'), findsOneWidget);

      await tester.tap(find.text('Yeni Kapatma'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alacak hareketi'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Kalan 60,00 TL'), findsOneWidget);
    },
        () => MockClient((request) async {
              expect(request.headers['authorization'], 'Bearer test-token');
              switch (request.url.path) {
                case '/api/Cari/CariFull/9':
                  return response(
                      {'Id': 9, 'Ad': 'Örnek cari', 'Hesaptipi': 1});
                case '/api/Carihareket/AllByCariidAsync/9':
                  movementRequests++;
                  final closed = saved != null && deletes == 0 ? 40.5 : 20;
                  return response([
                    row('debt', 'FAT-1', 'B', 1, 100, closed),
                    row('credit', 'TAHS-1', 'A', 1, 80, closed),
                    row('other-credit', 'EUR-1', 'A', 2, 100, 0),
                  ]);
                case '/api/Ozelhesapkapatma/GetAllByCariid/9':
                  historyRequests++;
                  return response([
                    {
                      'Borccarihareketid': 'debt',
                      'Alacakcarihareketid': 'credit',
                      'Kayittarihi': DateTime.now().toIso8601String(),
                      'Tutar': 20
                    },
                    if (saved != null && deletes == 0)
                      {
                        ...saved!,
                        'Id': closureId,
                        'Kayittarihi': DateTime.now().toIso8601String()
                      },
                  ]);
                case '/api/Ozelhesapkapatma/$closureId':
                  expect(request.method, 'DELETE');
                  deletes++;
                  return http.Response('', 204);
                default:
                  expect(request.url.path, '/api/Ozelhesapkapatma');
                  expect(request.method, 'POST');
                  saved = jsonDecode(request.body) as Map<String, dynamic>;
                  return response({'Id': closureId});
              }
            }));
    expect(historyRequests, 3);
    expect(movementRequests, 4);
    expect(saved, containsPair('Tutar', 20.5));
    expect(saved, containsPair('Borccarihareketid', 'debt'));
    expect(saved, containsPair('Alacakcarihareketid', 'credit'));
  });

  testWidgets('history filters closure dates independently of movements',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final range = FaturaTarihAraligi.sonUcAy();
    final start = range.baslangic!;
    final end = range.bitis!;
    var calls = 0;
    Map<String, dynamic> closure(int amount, DateTime? date,
            {DateTime? updated}) =>
        {
          'Borccarihareketid': 'debt',
          'Alacakcarihareketid': 'credit',
          'Tutar': amount,
          'Kayittarihi': date?.toIso8601String(),
          'Islemtarihi': updated?.toIso8601String(),
        };
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
          home: OzelHesapKapatmaPage(cariId: 9, cariAdi: 'Test')));
      await tester.pumpAndSettle();
      expect(find.text('Son 3 ay'), findsNothing);
      expect(find.text('10,00 TL'), findsOneWidget);
      expect(find.text('20,00 TL'), findsOneWidget);
      expect(find.text('30,00 TL'), findsNothing);
      expect(find.text('40,00 TL'), findsNothing);
      Future<void> apply(String label) async {
        await tester.tap(find.byTooltip('Filtreler'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Uygula'));
        await tester.pumpAndSettle();
      }

      await apply('Bugün');
      expect(find.text('10,00 TL'), findsNothing);
      expect(find.text('20,00 TL'), findsOneWidget);
      await apply('Tüm tarihler');
      expect(find.text('30,00 TL'), findsOneWidget);
      expect(find.text('40,00 TL'), findsOneWidget);
      await apply('Sıfırla');
      expect(find.text('10,00 TL'), findsOneWidget);
      expect(find.text('30,00 TL'), findsNothing);
      expect(calls, 2);
    },
        () => MockClient((request) async {
              calls++;
              expect(request.method, 'GET');
              if (request.url.path.contains('/Ozelhesapkapatma/')) {
                return response([
                  closure(10, start),
                  closure(20, null,
                      updated: DateTime(
                          end.year, end.month, end.day, 23, 59, 59, 999)),
                  closure(30, DateTime(start.year, start.month, start.day - 1),
                      updated: end),
                  closure(40, null),
                ]);
              }
              return response([]);
            }));
  });

  testWidgets('read permission shows history without mutation actions',
      (tester) async {
    AuthorizationSession.instance.activate([
      {'Subeid': 1, 'Modulaltid': 201, 'TumunuOkuma': true},
      {'Subeid': 1, 'Modulaltid': 208, 'TumunuOkuma': true},
    ],
        branch: 1,
        company: 1,
        environment: ApiConfig.serverType.name,
        account: 'fixture:read',
        token: 'test-token');

    await http.runWithClient(() async {
      await tester.pumpWidget(screen);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Özel Hesap Kapatma'));
      await tester.pumpAndSettle();
      expect(find.text('20,00 TL'), findsOneWidget);
      expect(find.text('Yeni Kapatma'), findsNothing);
      expect(find.byTooltip('Geri Al'), findsNothing);
    },
        () => MockClient((request) async {
              expect(request.method, 'GET');
              if (request.url.path == '/api/Cari/CariFull/9') {
                return response({'Id': 9, 'Ad': 'Örnek cari', 'Hesaptipi': 1});
              }
              return response(
                  request.url.path.startsWith('/api/Ozelhesapkapatma/')
                      ? [
                          {
                            'Id': closureId,
                            'Borccarihareketid': 'debt',
                            'Alacakcarihareketid': 'credit',
                            'Kayittarihi': DateTime.now().toIso8601String(),
                            'Tutar': 20,
                          }
                        ]
                      : []);
            }));
  });
}
