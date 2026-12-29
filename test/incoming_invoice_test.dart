import 'dart:convert';

import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/models/entities/fatura/fatura_tarih_araligi.dart';
import 'package:FilERP/pages/fatura/Alisfaturasi/gelen_faturalar_page.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/widgets/permission_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'permission_fixtures.dart';

void main() {
  const screen = MaterialApp(
    home: PermissionPage(child: GelenFaturalarPage()),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({'token_final': 'test-token'});
    grantAdministratorFixture(token: 'test-token');
  });

  testWidgets('filters incoming invoices and follows the backend cursor',
      (tester) async {
    await ApiConfig.setServer(ServerType.test, save: false);
    addTearDown(() => ApiConfig.setServer(ServerType.canli, save: false));
    await (await SharedPreferences.getInstance())
        .setString('token_final', 'test-token');
    grantAdministratorFixture(token: 'test-token');
    final queries = <Map<String, dynamic>>[];

    await http.runWithClient(() async {
      await tester.pumpWidget(screen);
      await tester.pumpAndSettle();
      expect(find.text('FAT-1'), findsOneWidget);

      final range = FaturaTarihAraligi.sonUcAy();
      expect(DateTime.parse(queries.single['Baslangic']), range.baslangic);
      expect(DateUtils.dateOnly(DateTime.parse(queries.single['Bitis'])),
          range.bitis);
      expect(find.text('Son 3 ay'), findsNothing);
      await tester.tap(find.byTooltip('Filtreler'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Son 3 ay'))
              .selected,
          isTrue);
      await tester.enterText(find.byType(TextFormField), '1234');
      await tester.tap(find.text('Uygula'));
      await tester.pumpAndSettle();
      expect(find.text('VKN 10, TCKN 11 haneli olmalı.'), findsOneWidget);
      expect(queries, hasLength(1));

      await tester.enterText(find.byType(TextFormField), '1234567890');
      await tester.tap(find.text('Bugün'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eşleşmeyen').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Uygula'));
      await tester.pumpAndSettle();

      expect(find.text('FAT-2'), findsOneWidget);
      await tester.tap(find.text('Daha fazla göster'));
      await tester.pumpAndSettle();
      expect(find.text('FAT-2'), findsOneWidget);
      expect(find.text('FAT-3'), findsOneWidget);
      for (final query in queries.skip(1)) {
        expect(DateTime.parse(query['Baslangic']), range.bitis);
        expect(query['Bitis'], queries.first['Bitis']);
      }
      expect(find.text('Daha fazla göster'), findsNothing);
    },
        () => MockClient((request) async {
              expect(request.method, 'POST');
              expect(request.url.toString(),
                  '${ApiConfig.baseUrl}/EBelge/alis-fatura/cari-liste');
              expect(request.headers['authorization'], 'Bearer test-token');
              final query = jsonDecode(request.body) as Map<String, dynamic>;
              queries.add(query);
              final n = queries.length;
              return http.Response(
                jsonEncode({
                  'Data': {
                    'AfterValue': n == 3 ? 0 : 42,
                    'Belgeler': [
                      {
                        'Ettn': 'ettn-$n',
                        'Belgeno': 'FAT-$n',
                        'Cariadi': 'Örnek Cari',
                        'Tarih': '2026-11-25T00:00:00',
                        'Tutar': 4512.75,
                        'Doviz': 'TRY',
                        'Eslestirildi': n == 1,
                      },
                    ],
                  },
                }),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }));

    expect(queries.map((query) => query['AfterValue']), [0, 0, 42]);
    expect(queries.map((query) => query['VknTckn']),
        ['', '1234567890', '1234567890']);
    expect(queries.map((query) => query['Eslestirmedurum']), [0, 2, 2]);
    expect(queries.last['Belgeturu'], 1);
    expect(queries.last['Limit'], 50);
    expect(queries.last['Baslangic'], endsWith('T00:00:00.000'));
    expect(queries.last['Bitis'], endsWith('T23:59:59.999999'));
  });

  testWidgets('dismiss, apply all dates and reset incoming invoice filters',
      (tester) async {
    final queries = <Map<String, dynamic>>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(screen);
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Filtreler'));
      await tap(find.text('Bugün'));
      Navigator.of(tester.element(find.text('Bugün'))).pop();
      await tester.pumpAndSettle();
      expect(queries, hasLength(1));
      await tap(find.byTooltip('Filtreler'));
      expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Son 3 ay'))
              .selected,
          isTrue);
      await tap(find.text('Tüm tarihler'));
      await tap(find.text('Eşleşen'));
      await tap(find.text('Uygula'));
      expect(DateTime.parse(queries.last['Baslangic']), DateTime(2000));
      expect(queries.last['Bitis'], queries.first['Bitis']);
      expect(queries.last['Eslestirmedurum'], 1);
      await tap(find.byTooltip('Filtreler'));
      await tap(find.text('Sıfırla'));
      await tap(find.text('Uygula'));
      expect(queries, hasLength(3));
      expect(queries.last, queries.first);
    },
        () => MockClient((request) async {
              queries.add(jsonDecode(request.body) as Map<String, dynamic>);
              return http.Response('{"Data":{"Belgeler":[]}}', 200);
            }));
  });

  testWidgets(
      'blocks the screen for users without purchase invoice read access',
      (tester) async {
    AuthorizationSession.instance.activate([],
        branch: 1,
        company: 1,
        environment: ApiConfig.serverType.name,
        account: 'fixture:denied');
    await tester.pumpWidget(screen);
    expect(find.text('Yetkisiz İşlem'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
  });
}
