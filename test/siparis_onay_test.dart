import 'dart:convert';

import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/pages/siparis/onay/siparis_onay_page.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/services/auth/menu_access.dart';
import 'package:FilERP/services/siparis/siparis_onay_service.dart';
import 'package:FilERP/widgets/permission_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const orderId = '955f7364-f1b1-49eb-8f17-c1c50f7d7bd9';

  http.Response response(Object data) => http.Response(
        jsonEncode({'Data': data}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Map<String, dynamic> order({int stage = 1, int availability = 1}) => {
        'Id': orderId,
        'Belgeserino': availability == 1 ? 'SIP-101' : 'SIP-999',
        'Cari': {'Ad': 'Örnek Cari'},
        'Onaysira': stage,
        'Onaylanabilirlik': availability,
        'Onaydurum': 0,
      };

  Map<String, dynamic> line({
    int id = 0,
    int lineId = 15,
    int previousStatus = 0,
  }) =>
      {
        'Id': id,
        'Siparisid': orderId,
        'Siparishareketid': lineId,
        'Oncekimiktar': 3.25,
        'Oncekionaydurum': previousStatus,
        if (id > 0) 'Onaydurum': 1,
        if (id > 0) 'Onaymiktar': 3.25,
        'Siparishareket': {
          'Stok': {'Ad': lineId == 15 ? 'Bilyalı Rulman' : 'Keçe'},
          'Olcubr': {'Kod': 'AD'},
          'Onaydurum': previousStatus == 3 ? 3 : (id > 0 ? 1 : 0),
        }
      };

  void grant(SiparisOnayTuru type, {bool write = true}) {
    AuthorizationSession.instance.activate([
      {
        'Subeid': 1,
        'Modulaltid': type.modul,
        'TumunuOkuma': true,
        'Ekleme': write,
        'Guncelleme': write,
      },
    ],
        branch: 1,
        company: 1,
        environment: ApiConfig.serverType.name,
        account: 'fixture:approver',
        token: 'test-token');
  }

  Widget home(SiparisOnayTuru tur) =>
      MaterialApp(home: PermissionPage(child: SiparisOnayPage(tur: tur)));

  setUp(() {
    SharedPreferences.setMockInitialValues({'token_final': 'test-token'});
  });

  for (final tur in SiparisOnayTuru.values) {
    testWidgets(
        '${tur.name} shows all pending orders by default and after reset',
        (tester) async {
      grant(tur, write: false);
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      var requests = 0;
      await http.runWithClient(() async {
        await tester.pumpWidget(home(tur));
        await tester.pumpAndSettle();
        Future<void> tap(Finder target) async {
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        void expectAll() {
          expect(find.text('ESKI'), findsOneWidget);
          expect(find.text('BUGUN'), findsOneWidget);
          expect(find.text('SIP-101'), findsOneWidget);
          expect(find.text('SIP-999'), findsNothing);
        }

        expectAll();
        expect(find.text('Tüm tarihler'), findsNothing);
        await tap(find.byTooltip('Filtreler'));
        expect(
            tester
                .widget<ChoiceChip>(
                    find.widgetWithText(ChoiceChip, 'Tüm tarihler'))
                .selected,
            isTrue);
        await tap(find.text('Bugün'));
        await tap(find.byTooltip('Filtreleri kapat'));
        expectAll();
        await tap(find.byTooltip('Filtreler'));
        await tap(find.text('Son 3 ay'));
        await tap(find.text('Uygula'));
        expect(find.text('ESKI'), findsNothing);
        expect(find.text('SIP-101'), findsNothing);
        expect(find.text('BUGUN'), findsOneWidget);
        await tap(find.byTooltip('Yenile'));
        expect(find.text('ESKI'), findsNothing);
        await tap(find.byTooltip('Filtreler'));
        await tap(find.text('Sıfırla'));
        await tap(find.text('Uygula'));
        expectAll();
        expect(requests, 2);
      },
          () => MockClient((request) async {
                requests++;
                expect(request.method, 'GET');
                expect(request.url.path,
                    '/api/${tur.controller}/GetAllSiparisForOnay');
                return response([
                  {
                    ...order(),
                    'Id': 'old',
                    'Belgeserino': 'ESKI',
                    'Tarih': DateTime(now.year - 1, now.month, now.day)
                        .toIso8601String()
                  },
                  {
                    ...order(),
                    'Id': 'today',
                    'Belgeserino': 'BUGUN',
                    'Tarih': DateTime(now.year, now.month, now.day, 23, 59, 59)
                        .toIso8601String()
                  },
                  order(),
                  order(availability: 0),
                ]);
              }));
    });

    testWidgets(
        '${tur.name} approves a line and moves the order through its stage',
        (tester) async {
      grant(tur);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final last = tur == SiparisOnayTuru.alis;
      final root = '/api/${tur.controller}';
      final advance =
          last ? 'Sipariş Onayını Tamamla' : 'Sonraki Onaycıya Gönder';
      var posted = 0;
      var advanced = 0;
      await http.runWithClient(() async {
        expect(MenuAccess.modules(tur.baslik), [tur.modul]);
        await tester.pumpWidget(home(tur));
        await tester.pumpAndSettle();
        expect(find.text('SIP-999'), findsNothing);
        await tester.tap(find.text('SIP-101'));
        await tester.pumpAndSettle();

        expect(find.text('Bilyalı Rulman'), findsOneWidget);
        expect(
            find.textContaining('Önceki aşamada reddedildi'), findsOneWidget);
        expect(
            tester
                .widget<FilledButton>(
                    find.widgetWithText(FilledButton, advance))
                .onPressed,
            isNull);
        expect(find.byTooltip('Kalemi Onayla'), findsOneWidget);
        await tester.tap(find.byTooltip('Kalemi Onayla'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Vazgeç'));
        await tester.pumpAndSettle();
        expect(posted, 0);
        await tester.tap(find.byTooltip('Kalemi Onayla'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Onayla'));
        await tester.pumpAndSettle();
        expect(posted, 1);
        expect(find.text('Kalem onaylandı.'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, advance));
        await tester.pumpAndSettle();
        expect(advanced, 0);
        await tester.tap(find.widgetWithText(FilledButton, 'Onayla'));
        await tester.pumpAndSettle();
        expect(advanced, 1);
        expect(find.text('Onay sıranız gelen sipariş bulunamadı.'),
            findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      },
          () => MockClient((request) async {
                expect(request.headers['authorization'], 'Bearer test-token');
                switch (request.url.path) {
                  case String path when path == '$root/GetAllSiparisForOnay':
                    expect(request.method, 'GET');
                    return response(
                        [if (advanced == 0) order(), order(availability: 0)]);
                  case String path
                      when path == '$root/GetSiparishareketForOnay/$orderId':
                    expect(request.method, 'GET');
                    return response([
                      line(id: posted == 0 ? 0 : 25),
                      line(lineId: 16, previousStatus: 3),
                    ]);
                  case String path
                      when path == '$root/GetLastOnaySira/$orderId':
                    return response(last ? 1 : 2);
                  case String path when path == root:
                    expect(request.method, 'POST');
                    expect(jsonDecode(request.body), {
                      'Id': 0,
                      'Siparishareketid': 15,
                      'Onaymiktar': 3.25,
                      'Aciklama': '',
                      'Onaydurum': 1,
                    });
                    posted++;
                    return response(25);
                  default:
                    expect(request.url.path,
                        '$root/SonrakiOnayciyaAktar/$orderId');
                    expect(request.method, 'PUT');
                    advanced++;
                    return http.Response('', 204);
                }
              }));
    });
  }

  testWidgets('read permission does not allow approvals', (tester) async {
    const tur = SiparisOnayTuru.satis;
    grant(tur, write: false);
    await http.runWithClient(() async {
      await tester.pumpWidget(home(tur));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SIP-101'));
      await tester.pumpAndSettle();
      expect(find.text('Bilyalı Rulman'), findsOneWidget);
      expect(find.byTooltip('Kalemi Onayla'), findsNothing);
      expect(find.text('Sipariş Onayını Tamamla'), findsNothing);
    },
        () => MockClient((request) async {
              expect(request.method, 'GET');
              if (request.url.path.endsWith('GetAllSiparisForOnay'))
                return response([order()]);
              if (request.url.path.contains('/GetSiparishareketForOnay/'))
                return response([line()]);
              return response(1);
            }));
  });

  test('a changed stage prevents posting a previously viewed line', () async {
    const tur = SiparisOnayTuru.alis;
    grant(tur);
    final service = SiparisOnayService(tur);
    await http.runWithClient(() async {
      await expectLater(
          service.kalemiOnayla(
              'test-token',
              OnayBekleyenSiparis.fromJson(order()),
              SiparisOnayKalemi.fromJson(line())),
          throwsA(predicate(
              (error) => error.toString().contains('onay sırası değişti'))));
    },
        () => MockClient((request) async {
              expect(request.method, 'GET');
              expect(request.url.path, endsWith('/GetAllSiparisForOnay'));
              return response([order(stage: 2)]);
            }));
  });
}
