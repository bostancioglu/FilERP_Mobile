import 'dart:convert';

import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/helpers/response.dart';
import 'package:FilERP/pages/ana_sayfa_yeni_tasarim_page.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/services/auth/operation_visibility.dart';
import 'package:FilERP/services/fatura/fatura_service.dart';
import 'package:FilERP/services/rapor/rapor_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const password = 'Fixture-only-927';

  String login(int id, {int branch = 1, bool admin = false}) {
    final claims = base64Url.encode(utf8.encode(jsonEncode({
      'G127-134H-4323': '$id',
    })));
    final token = 'header.$claims.signature';
    AuthorizationSession.instance.activate(
      [
        for (final module in [301, 5048, 1025, 5101])
          {'Subeid': branch, 'Modulaltid': module, 'TumunuOkuma': true}
      ],
      branch: branch,
      company: 1,
      environment: ApiConfig.serverType.name,
      account: 'firma:$id',
      token: token,
      isAdmin: admin,
    );
    return token;
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(AuthorizationSession.instance.reset);

  test('defaults to own operations and keeps preference per account and branch',
      () async {
    final token = login(17);
    final filter = await OperationVisibility.load(token);
    expect(filter.onlyMine, isTrue);
    expect(filter.allowsOwner(17), isTrue);
    expect(filter.allowsOwner(18), isFalse);
    expect(filter.allowsOwner(null), isFalse);
    await expectLater(
        OperationVisibility.setPassword(password), throwsA(isA<YetkiHatasi>()));
    await expectLater(
        OperationVisibility.setEnabled(false), throwsA(isA<YetkiHatasi>()));
    login(99, admin: true);
    await OperationVisibility.setPassword(password);
    login(17);
    await expectLater(OperationVisibility.setEnabled(false, password: 'wrong'),
        throwsA(isA<YetkiHatasi>()));
    expect(await OperationVisibility.enabled(), isTrue);
    await OperationVisibility.setEnabled(false, password: password);
    expect((await OperationVisibility.load(token)).allowsOwner(18), isTrue);
    expect(
        await OperationVisibility.load(login(17, branch: 2))
            .then((v) => v.onlyMine),
        isTrue);
    expect(await OperationVisibility.load(login(18)).then((v) => v.onlyMine),
        isTrue);
    login(17);
    expect(await OperationVisibility.enabled(), isFalse);
    await OperationVisibility.setEnabled(true);
    expect(await OperationVisibility.enabled(), isTrue);
  });

  test('invoice lists match the backend creator ID', () async {
    final token = login(17, admin: true);
    await OperationVisibility.setPassword(password);
    await http.runWithClient(() async {
      final service = FaturaService();
      final rows = await service.getSatisFaturaList(token);
      expect(rows.map((r) => r.id), ['own']);
      await OperationVisibility.setEnabled(false, password: password);
      expect((await service.getSatisFaturaList(token)).map((r) => r.id),
          ['own', 'other', 'unknown']);
    },
        () => MockClient((_) async => http.Response(
            jsonEncode({
              'Data': [
                {'Id': 'own', 'Kayityapankulid': 17},
                {'Id': 'other', 'Kayityapankulid': 18},
                {'Id': 'unknown'},
              ],
            }),
            200)));
  });

  test('uses the existing server user filter for report rows without a creator',
      () async {
    final token = login(17);
    SharedPreferences.setMockInitialValues({'token_final': token});
    await http.runWithClient(() async {
      final rows =
          await RaporApi.post('VW_Faturairsaliyeicmali/Query', {'Cariid': 4});
      expect(rows.map((r) => r.s('Belgeid')), ['own']);
      expect(rows.fold(0.0, (sum, r) => sum + r.d('Geneltoplam')), 25);
    },
        () => MockClient((request) async {
              if (request.method == 'GET') {
                expect(request.url.path,
                    endsWith('/VW_Kullaniciislemleri/ByKayityapankulid/17'));
                return http.Response(
                    '{"Data":[{"Belgeid":"own","Kayityapankulid":17}]}', 200);
              }
              expect(jsonDecode(request.body)['Cariid'], 4);
              return http.Response(
                  '{"Data":[{"Belgeid":"own","Geneltoplam":25},{"Belgeid":"other","Geneltoplam":50}]}',
                  200);
            }));
  });

  testWidgets('home totals owned sales and all collection methods once',
      (tester) async {
    final token = login(17);
    SharedPreferences.setMockInitialValues({'token_final': token});
    final today = DateTime.now().toIso8601String();
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
        home: AnaSayfaYeniTasarimPage(
          kullanici: 'Örnek',
          firma: 'FilERP',
          sube: 'Merkez',
          aksiyonlar: {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('1.000,00 ₺'), findsOneWidget);
      expect(find.text('300,00 ₺'), findsOneWidget);
      expect(find.text('700,00 ₺'), findsOneWidget);
    },
        () => MockClient((request) async {
              final path = request.url.path;
              final rows = switch (path.split('/').last) {
                'Fatura' => [
                    {
                      'Tarih': today,
                      'Kayityapankulid': 17,
                      'Belgedurum': 1,
                      'Geneltoplam': 1000
                    },
                    {
                      'Tarih': today,
                      'Kayityapankulid': 18,
                      'Belgedurum': 1,
                      'Geneltoplam': 9999
                    },
                  ],
                'Tahsilat' => [
                    {
                      'Tarih': today,
                      'Kayityapankulid': 17,
                      'Tip': 3,
                      'Tahsilattutari': 220
                    },
                    {
                      'Tarih': today,
                      'Kayityapankulid': 18,
                      'Tip': 2,
                      'Tahsilattutari': 999
                    },
                  ],
                'Query' when path.contains('VW_Finanskasahareket') => [
                    {
                      'Kayityapankulid': 17,
                      'Belgeturu': 72,
                      'Giriscikis': 1,
                      'Tutar': 220
                    },
                    {
                      'Kayityapankulid': 17,
                      'Islemtipi': 1,
                      'Giriscikis': 1,
                      'Tutar': 80
                    },
                    {
                      'Kayityapankulid': 17,
                      'Islemtipi': 2,
                      'Giriscikis': 1,
                      'Tutar': 999
                    },
                  ],
                _ => <Map<String, dynamic>>[],
              };
              return http.Response(jsonEncode({'Data': rows}), 200);
            }));
    await tester.pump(const Duration(milliseconds: 700));
  });
}
