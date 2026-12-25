import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/helpers/varsayilan_depo_helper.dart';
import 'package:FilERP/pages/home_page.dart';
import 'package:FilERP/pages/login/sirket_sube_secim_page.dart';
import 'package:FilERP/models/entities/yonetim/sube_dto.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/services/login/login_service.dart';
import 'package:FilERP/services/cache/list_cache_service.dart';
import 'package:FilERP/services/depo/dat/dat_service.dart';
import 'package:FilERP/services/fatura/satis_fatura_offline_service.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/theme/theme_controller.dart';
import 'package:FilERP/widgets/permission_page.dart';

Map<String, dynamic> branch(int id) => {
      'Id': id,
      'Ad': id == 1 ? 'Merkez' : 'Kars',
      'Sirketid': 3,
      'Sirket': {
        'Id': 3,
        'Ad': 'Test Şirketi',
        'Efaturaentegratorsifre': 'never-cache-secret'
      }
    };
final user = {
  'Id': 42,
  'Firmaid': 5,
  'Kullaniciadi': 'demo',
  'Firma': {'Ad': 'Test Firma'},
  'Yetki': [
    {'Subeid': 1, 'Modulaltid': 101, 'TumunuOkuma': true, 'Sube': branch(1)},
    {'Subeid': 2, 'Modulaltid': 301, 'TumunuOkuma': true, 'Sube': branch(2)},
  ]
};
http.Response data(dynamic value) =>
    http.Response(jsonEncode({'Data': value}), 200,
        headers: {'content-type': 'application/json; charset=utf-8'});
Future<SharedPreferences> seed() async {
  SharedPreferences.setMockInitialValues({
    'firma_id': 5,
    'sirket_id': 3,
    'sube_id': 1,
    'token': 'initial',
    'firma_adi': 'Test Firma',
    'sirket_adi': 'Test Şirketi',
    'sube_adi': 'Merkez',
    'kullanici_adi': 'demo',
    'dev_username': 'remembered',
    'dev_password': 'fake-saved-password',
    'printer_mac': 'printer',
    'varsayilan_depo_id': 10,
    'varsayilan_proje_id': 20
  });
  await AuthorizationSession.instance.login(user);
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('token_final', 'old-active');
  await AuthorizationSession.instance.selectBranch(3, 1);
  return prefs;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final e in {
      'Roboto': 'assets/fonts/Roboto-Regular.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf'
    }.entries) {
      await (FontLoader(e.key)..addFont(rootBundle.load(e.value))).load();
    }
  });
  test(
      'SS reuses current server session, filters grants and restores branch defaults',
      () async {
    final prefs = await seed();
    final oldScope = AuthorizationSession.instance.cacheScope;
    final headers = <String?>[];
    await http.runWithClient(() async {
      await LoginService().loginSirketSube(3, 2);
      expect(AuthorizationSession.instance.can(101), false);
      expect(AuthorizationSession.instance.can(301, Access.read), true);
      expect(AuthorizationSession.instance.cacheScope, isNot(oldScope));
      expect(prefs.getInt('varsayilan_depo_id'), null);
      expect(prefs.getInt('varsayilan_proje_id'), null);
      await prefs.setInt('varsayilan_depo_id', 22);
      await LoginService().loginSirketSube(3, 1);
      expect(prefs.getInt('varsayilan_depo_id'), 10);
      expect(prefs.getInt('varsayilan_proje_id'), 20);
      expect(prefs.getString('token'), 'initial');
      expect(prefs.getString('dev_password'), 'fake-saved-password');
    },
        () => MockClient((r) async {
              expect(r.url.path, endsWith('/Login/SS'));
              headers.add(r.headers['Authorization']);
              return data({
                'Token': headers.length == 1 ? 'new-active' : 'back-active'
              });
            }));
    expect(headers, ['Bearer old-active', 'Bearer new-active']);
  });
  test(
      'SS initializes the assigned salesperson depot and preserves a selection',
      () async {
    await seed();
    final payload = base64Url.encode(utf8.encode(jsonEncode({
      'G129-134F-4323': jsonEncode({'Plasiyermi': true, 'Plasiyerid': 17}),
    })));
    final token = 'header.$payload.signature';
    var depotRequests = 0;

    await http.runWithClient(() async {
      final service = LoginService();
      await service.loginSirketSube(3, 1);
      expect(await VarsayilanDepoHelper.getSecilenId(), 31);

      await VarsayilanDepoHelper.setSecilenId(42);
      await service.loginSirketSube(3, 1);
      expect(await VarsayilanDepoHelper.getSecilenId(), 42);

      final result = await service.loginSirketSube(3, 2);
      expect(result?['Data']['Token'], token);
      expect(await VarsayilanDepoHelper.getSecilenId(), isNull);

      await service.loginSirketSube(3, 1);
      expect(await VarsayilanDepoHelper.getSecilenId(), 42);
    },
        () => MockClient((request) async {
              if (request.url.path.endsWith('/Login/SS'))
                return data({'Token': token});

              if (request.url.path.endsWith('/Stok/AllWithoutAuth')) {
                return data([]);
              }
              expect(request.headers['Authorization'], 'Bearer $token');
              depotRequests++;
              if (request.url.path.endsWith('/Depo/AllBySubeid/2')) {
                return http.Response('Unavailable', 503);
              }
              expect(request.url.path, endsWith('/Depo/AllBySubeid/1'));
              return data([
                {
                  'Id': 12,
                  'Subeid': 1,
                  'Plasiyerid': 17,
                  'Plasiyerdeposu': false
                },
                {
                  'Id': 21,
                  'Subeid': 2,
                  'Plasiyerid': 17,
                  'Plasiyerdeposu': true
                },
                {
                  'Id': 30,
                  'Subeid': 1,
                  'Plasiyerid': 18,
                  'Plasiyerdeposu': true
                },
                {
                  'Id': 31,
                  'Subeid': 1,
                  'Plasiyerid': 17,
                  'Plasiyerdeposu': true
                },
              ]);
            }));
    expect(depotRequests, 2);
  });

  test(
      'salesperson login prefetches scoped customer and stock lists in background',
      () async {
    final temporary =
        await Directory.systemTemp.createTemp('filerp-login-cache');
    Hive.init(temporary.path);
    await ListCacheService.instance.init();
    try {
      await seed();
      await AuthorizationSession.instance.login({
        ...user,
        'Yetki': [
          (user['Yetki'] as List).first,
          {'Subeid': 1, 'Modulaltid': 301, 'Ekleme': true, 'Sube': branch(1)},
        ],
      });
      final payload = base64Url.encode(utf8.encode(jsonEncode({
        'G129-134F-4323': jsonEncode({'Plasiyermi': true, 'Plasiyerid': 17}),
      })));
      final token = 'header.$payload.signature';
      final customers = Completer<http.Response>();
      final stocks = Completer<http.Response>();
      final requests = <String>[];
      final customerStarted = Completer<void>();
      final stockStarted = Completer<void>();

      await http.runWithClient(() async {
        final result = await LoginService()
            .loginSirketSube(3, 1)
            .timeout(const Duration(seconds: 2));
        expect(result?['Data']['Token'], token);
        await Future.wait([customerStarted.future, stockStarted.future])
            .timeout(const Duration(seconds: 2));
        expect(requests,
            containsAll(['Cari/AllWithoutAuth', 'Stok/AllWithoutAuth']));
        final scope = AuthorizationSession.instance.cacheScope!;
        final box = Hive.box<String>('list_cache');
        final cached = Future.wait([
          box.watch(key: '$scope|dat_lookup:Cari/AllWithoutAuth').first,
          box.watch(key: '$scope|dat_lookup:Stok/AllWithoutAuth').first,
        ]);
        customers.complete(data([
          {'Id': 12, 'Ad': 'Test Cari'}
        ]));
        stocks.complete(data([
          {'Id': 34, 'Ad': 'Test Stok'}
        ]));
        await cached.timeout(const Duration(seconds: 2));
        final cachedCustomers =
            await SatisFaturaOfflineService().customers(token, offline: true);
        final cachedStocks = await DatService().getStocks(token, offline: true);
        expect(cachedCustomers.single.Id, 12);
        expect(cachedStocks.single.Id, 34);
      },
          () => MockClient((request) async {
                final path = request.url.path;
                if (path.endsWith('/Login/SS')) return data({'Token': token});
                if (path.endsWith('/Depo/AllBySubeid/1')) return data([]);
                expect(request.headers['Authorization'], 'Bearer $token');
                if (path.endsWith('/Cari/AllWithoutAuth')) {
                  requests.add('Cari/AllWithoutAuth');
                  customerStarted.complete();
                  return customers.future;
                }
                if (path.endsWith('/Stok/AllWithoutAuth')) {
                  requests.add('Stok/AllWithoutAuth');
                  stockStarted.complete();
                  return stocks.future;
                }
                fail('Beklenmeyen ağ isteği: ${request.url}');
              }));
    } finally {
      await Hive.close();
      await temporary.delete(recursive: true);
    }
  });

  test(
      'remembers only an authorized branch for the same account and environment',
      () async {
    final prefs = await seed();
    final service = LoginService();
    var loginUser = <String, dynamic>{...user, 'Token': 'fresh-login'};
    final environment = ApiConfig.serverType;
    await http.runWithClient(() async {
      await service.loginSirketSube(3, 2);
      await service.logout('active');
      expect(prefs.getInt('sube_id'), isNull);

      await service.login('demo', 'fake-password');
      expect(await service.rememberedBranch(), (companyId: 3, branchId: 2));

      loginUser = {...loginUser, 'Id': 99};
      await service.login('other', 'fake-password');
      expect(await service.rememberedBranch(), isNull);

      loginUser = {
        ...user,
        'Token': 'fresh-login',
        'Yetki': [(user['Yetki'] as List).first]
      };
      await service.login('demo', 'fake-password');
      expect(await service.rememberedBranch(), isNull);

      loginUser = {...user, 'Token': 'fresh-login'};
      await ApiConfig.setServer(
          environment == ServerType.canli ? ServerType.test : ServerType.canli,
          save: false);
      try {
        await service.login('demo', 'fake-password');
        expect(await service.rememberedBranch(), isNull);
      } finally {
        await ApiConfig.setServer(environment, save: false);
      }
    },
        () => MockClient((request) async {
              if (request.url.path.endsWith('/Login/Login'))
                return data(loginUser);
              if (request.url.path.endsWith('/Login/SS'))
                return data({'Token': 'active'});
              return http.Response('{}', 200);
            }));
  });

  testWidgets(
      'prefills the remembered branch and waits for the user to continue',
      (tester) async {
    await seed();
    final service = LoginService();
    final currentUser = await service.branchSelectionUser();
    final lists = service.extractSirketSubeLists(currentUser);
    final attempts = <Map<String, dynamic>>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
        home: SirketSubeSecimPage(
          sirketler: List.from(lists['Sirketler']),
          subeler: List.from(lists['Subeler']),
          kullaniciDetay: currentUser,
          initialCompanyId: 3,
          initialBranchId: 2,
        ),
      ));
      await tester.pumpAndSettle();
      expect(attempts, isEmpty);
      expect(find.text('Kars'), findsOneWidget);
      await tester.tap(find.text('Devam Et'));
      await tester.pumpAndSettle();
    },
        () => MockClient((request) async {
              expect(request.url.path, endsWith('/Login/SS'));
              attempts.add(Map<String, dynamic>.from(jsonDecode(request.body)));
              return http.Response('{}', 403);
            }));
    expect(attempts, [
      {'Sid': 3, 'Suid': 2}
    ]);
    expect(find.byType(SirketSubeSecimPage), findsOneWidget);
    expect(find.text('Şube girişi başarısız.'), findsOneWidget);
  });

  for (final response in [http.Response('{}', 400), data({})]) {
    test(
        'failed or incomplete SS preserves active identity ${response.statusCode}',
        () async {
      final prefs = await seed();
      final revision = AuthorizationSession.instance.revision;
      await http.runWithClient(() async {
        await LoginService().loginSirketSube(3, 2);
      }, () => MockClient((_) async => response));
      expect(prefs.getString('token_final'), 'old-active');
      expect(prefs.getInt('sube_id'), 1);
      expect(AuthorizationSession.instance.signedIn, true);
      expect(AuthorizationSession.instance.can(101, Access.read), true);
      expect(AuthorizationSession.instance.revision, revision);
      expect(prefs.getInt('varsayilan_depo_id'), 10);
    });
  }
  test(
      'legacy sessions recover only granted branch IDs and retain no nested secrets',
      () async {
    final prefs = await seed();
    final envelope = jsonDecode(prefs.getString('permission_login_v1')!) as Map;
    envelope.remove('branchChoices');
    await prefs.setString('permission_login_v1', jsonEncode(envelope));
    final requests = <String>[];
    await http.runWithClient(() async {
      final recovered = await LoginService().branchSelectionUser();
      expect(recovered.yetkiler!.map((r) => r.subeId), [1, 2]);
      await LoginService().branchSelectionUser();
    },
        () => MockClient((r) async {
              requests.add(r.url.path);
              return data(branch(int.parse(r.url.path.split('/').last)));
            }));
    expect(requests.length, 2);
    expect(prefs.getString('permission_login_v1'),
        isNot(contains('never-cache-secret')));
    await http.runWithClient(() async {
      await expectLater(LoginService().loginSirketSube(3, 99), throwsException);
    },
        () => MockClient((_) async {
              fail('Unauthorized branch must not reach API');
            }));
  });
  for (final design in ErpDesign.values) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'header opens selection, cancel preserves session, success clears old routes ${design.name} ${brightness.name}',
          (tester) async {
        final prefs = await seed();
        designNotifier.value = design;
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final requests = <http.Request>[];
        await http.runWithClient(() async {
          await tester.pumpWidget(MaterialApp(
              theme: AppTheme.build(brightness, design: design),
              home: const PermissionPage(child: HomePage())));
          await flush(tester);
          await tester.tap(find.byKey(const ValueKey('branch-switch')));
          await flush(tester);
          expect(find.byType(SirketSubeSecimPage), findsOneWidget);
          final initial = tester.widget<DropdownButtonFormField<SubeDto>>(
              find.byType(DropdownButtonFormField<SubeDto>));
          expect(initial.initialValue?.id, 1);
          expect(find.text('Giriş Ekranı'), findsNothing);
          await tester.tap(find.text('Vazgeç'));
          await tester.pumpAndSettle();
          expect(prefs.getString('token_final'), 'old-active');
          expect(requests, isEmpty);
          await tester.tap(find.byKey(const ValueKey('branch-switch')));
          await flush(tester);
          await tester.tap(find.byType(DropdownButtonFormField<SubeDto>));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Kars').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Şubeyi Değiştir'));
          await flush(tester);
          expect(requests.length, 1);
          expect(requests.single.url.path, endsWith('/Login/SS'));
          expect(requests.single.headers['Authorization'], 'Bearer old-active');
          expect(jsonDecode(requests.single.body), {'Sid': 3, 'Suid': 2});
          expect(find.byType(SirketSubeSecimPage), findsNothing);
          expect(find.byType(HomePage), findsOneWidget);
          expect(find.textContaining('Kars'), findsOneWidget);
          expect(find.text('Yetkisiz İşlem'), findsNothing);
          expect(Navigator.of(tester.element(find.byType(HomePage))).canPop(),
              false);
          expect(prefs.getInt('sube_id'), 2);
          expect(prefs.getString('token_final'), 'new-active');
          expect(prefs.getString('dev_password'), 'fake-saved-password');
          expect(prefs.getString('printer_mac'), 'printer');
          expect(AuthorizationSession.instance.can(101), false);
          expect(AuthorizationSession.instance.can(301, Access.read), true);
          expect(tester.takeException(), null);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
            () => MockClient((r) async {
                  if (r.method == 'GET') {
                    expect(r.headers['Authorization'], 'Bearer new-active');
                    return data([]);
                  }
                  requests.add(r);
                  expect(r.url.path, endsWith('/Login/SS'));
                  return data({'Token': 'new-active'});
                }));
      });
    }
  }
}

Future<void> flush(WidgetTester tester) async {
  await tester.pump();
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
  await tester.pumpAndSettle();
}
