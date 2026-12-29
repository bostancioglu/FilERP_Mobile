import 'dart:convert';

import 'package:FilERP/pages/finans/odeme/odeme_liste_page.dart';
import 'package:FilERP/services/finans/odeme_service.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/widgets/permission_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'permission_fixtures.dart';

void main() {
  const invoiceId = '6709f51c-b2f5-4bc9-855e-b428db73e158';
  final token = 'fixture.${base64Url.encode(utf8.encode('{"G127-134H-4323":17}'))}.signature';
  const paymentId = '32ec69d9-d52f-472b-8c3b-5bcd25a79cb7';
  const invoice = OdemeKaynakFatura(
    id: invoiceId,
    number: 'FAT2026000000001',
    customerId: 15,
    customerName: 'Tedarikçi',
    currencyId: 1,
    projectId: 4,
    salespersonId: 6,
    total: 300,
    completed: true,
  );
  http.Response response(Object data) => http.Response(
        jsonEncode({'Data': data}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  setUp(() {
    SharedPreferences.setMockInitialValues({'token_final': token});
    grantAdministratorFixture(token: token);
  });

  testWidgets('linked payments can be created, edited and deleted',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map<String, dynamic>? saved;
    var linkedRequests = 0;
    var updates = 0;
    var deletes = 0;
    var deleted = false;
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
          home: PermissionPage(child: OdemeListePage(fatura: invoice))));
      await tester.pumpAndSettle();
      expect(find.text('FAT2026000000001'), findsOneWidget);
      expect(find.text('Ödeme kaydı bulunamadı.'), findsOneWidget);
      await tester.tap(find.text('Yeni Ödeme'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Kasa').hitTestable(), 150,
          scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Kasa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ana kasa'));
      await tester.pumpAndSettle();

      final amount = find.widgetWithText(TextFormField, 'Tutar (TRY)');
      await tester.ensureVisible(amount);
      await tester.enterText(amount, '301');
      final save = find.text('Ödemeyi Kaydet');
      await tester.scrollUntilVisible(save.hitTestable(), 150,
          scrollable: find.byType(Scrollable).last);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Ödeme tutarı faturanın kalan bakiyesini aşamaz.'),
          findsOneWidget);
      expect(saved, isNull);

      await tester.scrollUntilVisible(amount.hitTestable(), -150,
          scrollable: find.byType(Scrollable).last);
      await tester.enterText(amount, '125,50');
      await tester.scrollUntilVisible(save.hitTestable(), 150,
          scrollable: find.byType(Scrollable).last);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Ödemeler'), findsOneWidget);
      expect(find.text('125,50 TL'), findsOneWidget);

      await tester.tap(find.byTooltip('Ödeme işlemleri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Düzenle'));
      await tester.pumpAndSettle();
      expect(find.text('Ödemeyi Düzenle'), findsOneWidget);
      expect(find.text('125,50'), findsOneWidget);
      expect(find.text('Ödeme belge serisi'), findsNothing);
      await tester.ensureVisible(amount);
      await tester.enterText(amount, '290');
      final update = find.text('Değişiklikleri Kaydet');
      await tester.scrollUntilVisible(update.hitTestable(), 150,
          scrollable: find.byType(Scrollable).last);
      await tester.tap(update);
      await tester.pumpAndSettle();
      expect(find.text('290,00 TL'), findsOneWidget);
      expect(updates, 1);

      await tester.tap(find.byTooltip('Ödeme işlemleri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sil'));
      await tester.pumpAndSettle();
      expect(find.text('Ödeme silinsin mi?'), findsOneWidget);
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      expect(deletes, 0);

      await tester.tap(find.byTooltip('Ödeme işlemleri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sil'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sil'));
      await tester.pumpAndSettle();
      expect(deletes, 1);
      expect(find.text('Ödeme kaydı bulunamadı.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    },
        () => MockClient((request) async {
              expect(request.headers['authorization'], 'Bearer $token');
              switch (request.url.path) {
                case '/api/Odeme/AllByBelgeid/$invoiceId':
                  linkedRequests++;
                  return response(saved == null || deleted ? [] : [saved!]);
                case '/api/Doviz':
                  return response([
                    {'Id': 1, 'Birim': 'TRY'}
                  ]);
                case '/api/Proje/AllWithoutAuth':
                  return response([
                    {'Id': 4, 'Ad': 'Proje', 'Tur': 3}
                  ]);
                case '/api/Plasiyer/AllWithoutAuth':
                  return response([
                    {'Id': 6, 'Adsoyad': 'Plasiyer'}
                  ]);
                case '/api/Kasa/AllWithoutAuth':
                  return response([
                    {'Id': 2, 'Ad': 'Ana kasa'}
                  ]);
                case '/api/Bankahesap/AllWithoutAuth':
                  return response([]);
                case '/api/Belgeseri/AllWithoutAuthByBelgeTuru/73':
                  return response([
                    {'Id': 8, 'Seri': 'ODM'}
                  ]);
                case '/api/Odeme/Odeme/$paymentId':
                  expect(request.method, 'GET');
                  return response(saved!);
                case '/api/Odeme/$paymentId':
                  expect(request.method, 'DELETE');
                  deletes++;
                  deleted = true;
                  return http.Response('', 204);
                case '/api/Odeme':
                  final payload =
                      jsonDecode(request.body) as Map<String, dynamic>;
                  if (request.method == 'PUT') {
                    updates++;
                    expect(payload, containsPair('Id', paymentId));
                    expect(payload, containsPair('Odemetutari', 290.0));
                    expect(payload.containsKey('Islembelgeid'), isFalse);
                    expect(payload.containsKey('Belgeno'), isFalse);
                    saved!.addAll(payload);
                    return http.Response('', 204);
                  }
                  expect(request.method, 'POST');
                  expect(payload, containsPair('Odemetutari', 125.50));
                  saved = {...payload, 'Id': paymentId, 'Kayityapankulid': 17};
                  return response(paymentId);
                default:
                  expect(request.url.path,
                      startsWith('/api/Odeme/GetNewOdemeNo/ODM/'));
                  return response('000000001');
              }
            }));

    expect(linkedRequests, 7);
    expect(saved, containsPair('Islembelgeid', invoiceId));
    expect(saved, containsPair('Islembelgeturu', 2));
    expect(saved, containsPair('Cariid', 15));
    expect(saved, containsPair('Kasaid', 2));
    expect(saved, containsPair('Odemetutari', 290.0));
    expect(saved!.containsKey('Tahsilattutari'), isFalse);
  });

  testWidgets('users with read permission only cannot change a payment',
      (tester) async {
    AuthorizationSession.instance.activate([
      {'Subeid': 1, 'Modulaltid': 1027, 'TumunuOkuma': true},
    ],
        branch: 1,
        company: 1,
        environment: ApiConfig.serverType.name,
        account: 'fixture:read',
        token: token);
    await http.runWithClient(() async {
      await tester.pumpWidget(
          const MaterialApp(home: PermissionPage(child: OdemeListePage())));
      await tester.pumpAndSettle();
      expect(find.text('ODM2026000000001'), findsOneWidget);
      expect(find.text('ODM-OLD'), findsNothing);
      await tester.tap(find.byTooltip('Filtreler'));
      await tester.pumpAndSettle();
      expect(find.text('Belge Durumu'), findsNothing);
      await tester.tap(find.text('Tüm tarihler'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Uygula'));
      await tester.pumpAndSettle();
      expect(find.text('ODM-OLD'), findsOneWidget);
      expect(find.byTooltip('Ödeme işlemleri'), findsNothing);
      expect(find.text('Yeni Ödeme'), findsNothing);
    },
        () => MockClient((request) async {
              expect(request.method, 'GET');
              expect(request.url.path, '/api/Odeme');
              return response([
                {
                  'Id': paymentId,
                  'Kayityapankulid': 17,
                  'Belgeserino': 'ODM2026000000001',
                  'Tarih': DateTime.now().toIso8601String(),
                  'Odemetutari': 5
                },
                {
                  'Id': 'old',
                  'Kayityapankulid': 17,
                  'Belgeserino': 'ODM-OLD',
                  'Tarih': DateTime.now().subtract(const Duration(days: 150)).toIso8601String(),
                  'Odemetutari': 10
                },
              ]);
            }));
  });
}
