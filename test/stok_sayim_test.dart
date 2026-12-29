import 'package:hive_flutter/hive_flutter.dart';
import 'package:FilERP/services/cache/list_cache_service.dart';
import 'package:FilERP/services/offline/offline_service.dart';
import 'package:FilERP/services/stok/stok_sayim_service.dart';
import 'dart:convert';
import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/theme/theme_controller.dart';
import 'report_center_screens_test.dart' as previews;

import 'package:FilERP/models/entities/depo/depo_dto.dart';
import 'package:FilERP/pages/rapor/ortak/rapor_sayfasi.dart';
import 'package:FilERP/pages/rapor/rapor_tanimlari.dart';
import 'package:FilERP/pages/stok/stok_sayim_page.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/services/auth/menu_access.dart';
import 'package:FilERP/widgets/permission_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const users = [
  {'Id': 17, 'Ad': 'Minas', 'Soyad': 'Bostancı'},
  {'Id': 18, 'Ad': 'Ayşe', 'Soyad': 'Kars'},
];

void main() {
  final offline = OfflineService.instance;
  setUpAll(() async {
    for (final box in ['list_cache', 'offline_queue', 'barcode_scan_history']) {
      await Hive.openBox<String>(box, bytes: Uint8List(0));
    }
    await ListCacheService.instance.init();
    SharedPreferences.setMockInitialValues({});
    final channels =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    channels.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (_) async => ['wifi']);
    channels.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
        (_) async => null);
    await offline.init();
    for (final e in {
      'Roboto': 'assets/fonts/Roboto-Regular.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf'
    }.entries) {
      await (FontLoader(e.key)..addFont(rootBundle.load(e.value))).load();
    }
  });
  tearDownAll(() async {
    offline.dispose();
    await Hive.close();
  });
  for (final readOnly in [true, false]) {
    testWidgets('Count management and line permissions readOnly=$readOnly',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final claims = base64Url.encode(utf8.encode('{"G127-134H-4323":17}'));
      final token = 'fixture.$claims.signature';
      final auth = AuthorizationSession.instance;
      auth.activate([
        {
          'Subeid': 1,
          'Modulaltid': 115,
          'TumunuOkuma': true,
          'Ekleme': !readOnly,
          'Guncelleme': !readOnly,
          'Silme': !readOnly
        }
      ],
          branch: 1,
          company: 1,
          environment: 'canli',
          account: 'manage',
          token: token);
      addTearDown(auth.reset);
      SharedPreferences.setMockInitialValues({'token_final': token});
      var status = readOnly ? 1 : 4;
      var done = readOnly ? 0 : 1;
      var deleted = false;
      final writes = <String>[];
      final product = {
        'Id': 4,
        'Kod': 'ST-01',
        'Ad': 'Fileto',
        'Temelolcubrid': 1,
        'Temelolcubr': {'Id': 1, 'Kod': 'AD'}
      };
      final rows = <Map<String, dynamic>>[
        {
          'Id': 9,
          'Depoid': 7,
          'Projeid': 6,
          'Stokid': 4,
          'Olcubrid': 1,
          'Miktar': 2,
          'Stok': product,
          'Olcubr': {'Kod': 'AD'}
        }
      ];
      await http.runWithClient(() async {
        final service = StokSayimService(token);
        await expectLater(
            service.manage('abc', CountAction.draft), throwsException);
        expect(writes, isEmpty);
        final boundary = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(
            key: boundary,
            child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme:
                    AppTheme.build(Brightness.light, design: ErpDesign.atlas),
                home: const StokSayimPage())));
        await tester.pumpAndSettle();
        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        final menu = find.byTooltip('Belge işlemleri');
        await tap(find.text('SYM2026000000001'));
        final line = (await service.lines('abc')).single;
        if (readOnly) {
          expect(menu, findsNothing);
          expect(find.text('Kalem Ekle'), findsNothing);
          expect(find.byTooltip('Miktarı düzenle'), findsNothing);
          expect(find.byTooltip('Kalemi sil'), findsNothing);
          for (final action in CountAction.values) {
            await expectLater(service.manage('abc', action), throwsException);
          }
          await expectLater(service.deleteLine('abc', line), throwsException);
          await expectLater(
              service.saveLine('abc', line, original: line), throwsException);
          expect(writes, isEmpty);
          return;
        }
        Future<void> action(String label, {bool cancel = false}) async {
          await tap(menu);
          await tap(find.text(label));
          await tap(cancel ? find.text('Vazgeç') : find.text(label).last);
        }

        await action('Aktarımı Geri Al', cancel: true);
        expect(writes, isEmpty);
        await action('Aktarımı Geri Al');
        expect(status, 1);
        await action('Pasif Yap');
        expect(status, 2);
        await action('Aktif Yap');
        await action('Taslağa Çek');
        expect(done, 0);
        await previews.captureReport(tester, boundary, 'sayim_manage');
        rows.single['Miktar'] = 3;
        await expectLater(service.deleteLine('abc', line), throwsException);
        rows.single['Miktar'] = 2;
        await tap(find.byTooltip('Kalemi sil'));
        await tap(find.text('Sil'));
        expect(rows, isEmpty);
        await tap(find.text('Kalem Ekle'));
        await tap(find.textContaining('Fileto').last);
        await tester.enterText(find.byType(TextFormField), '4,5');
        await tester.pumpAndSettle();
        await tap(find.text('Kaydet'));
        expect(rows.single['Miktar'], 4.5);
        expect(rows.single['Stoksayimid'], 'abc');
        expect(rows.single['Projeid'], 6);
        expect(rows.single['Depoid'], 7);
        await action('Belgeyi Sil', cancel: true);
        expect(deleted, isFalse);
        await action('Belgeyi Sil');
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(deleted, isTrue);
        expect(find.text('SYM2026000000001'), findsNothing);
        expect(writes, [
          'DELETE Stoksayim/Stoksayimiptal/abc',
          'PUT Stoksayim/SetSayimdurumAktiforPasif/abc/2',
          'PUT Stoksayim/SetSayimdurumAktiforPasif/abc/1',
          'PUT Stoksayim/BacktoDraft/abc',
          'DELETE Stoksayimhareket/RemoveSingle/9',
          'POST Stoksayimhareket/SaveSingle',
          'DELETE Stoksayim/RemoveWithItems/abc',
        ]);
      },
          () => MockClient((req) async {
                final path = req.url.path.replaceFirst('/api/', '');
                if (req.method != 'GET') writes.add('${req.method} $path');
                Object? data;
                switch (path) {
                  case 'Stoksayim':
                    data = [
                      if (!deleted)
                        {
                          'Id': 'abc',
                          'Belgeserino': 'SYM2026000000001',
                          'Tarih': DateTime.now().toIso8601String(),
                          'Kayityapankulid': 17,
                          'Depoid': 7,
                          'Projeid': 6,
                          'Sayimdurum': status,
                          'Belgedurum': done
                        }
                    ];
                  case 'Stoksayimhareket/GetAllByStoksayimId/abc':
                    data = rows;
                  case 'Stoksayim/Stoksayimiptal/abc':
                  case 'Stoksayim/SetSayimdurumAktiforPasif/abc/1':
                    status = 1;
                  case 'Stoksayim/SetSayimdurumAktiforPasif/abc/2':
                    status = 2;
                  case 'Stoksayim/BacktoDraft/abc':
                    done = 0;
                  case 'Stoksayim/RemoveWithItems/abc':
                    deleted = true;
                  case 'Stoksayimhareket/RemoveSingle/9':
                    rows.clear();
                  case 'Stok/AllWithoutAuth':
                    data = [product];
                  case 'Stok/WithoutAuth/4':
                    data = product;
                  case 'Stoksayimhareket/SaveSingle':
                    rows.add({
                      ...jsonDecode(req.body) as Map<String, dynamic>,
                      'Id': 10,
                      'Stok': product
                    });
                    data = 10;
                  default:
                    fail(path);
                }
                return http.Response(jsonEncode({'Data': data}), 200, headers: {
                  'content-type': 'application/json; charset=utf-8'
                });
              }));
    });
  }

  testWidgets(
      'Merge counts from two terminals only after confirmation and depot validation',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final claims = base64Url.encode(utf8.encode('{"G127-134H-4323":17}'));
    final token = 'fixture.$claims.signature';
    final auth = AuthorizationSession.instance;
    auth.activate([
      {'Subeid': 1, 'Modulaltid': 115, 'TumunuOkuma': true, 'Ekleme': true}
    ],
        branch: 1,
        company: 1,
        environment: 'canli',
        account: 'merge',
        token: token);
    addTearDown(auth.reset);
    SharedPreferences.setMockInitialValues({'token_final': token});
    var complete = false;
    var merged = false;
    final posts = <Map>[];
    final countDate = DateTime.now();
    Map row(String id,
            {int depot = 7, int owner = 17, int status = 1, int done = 1}) =>
        {
          'Id': id,
          'Belgeserino': 'SYM202600000000$id',
          'Depoid': depot,
          'Depo': {'Ad': depot == 7 ? 'Merkez Depo' : 'Araç'},
          'Kayityapankulid': owner,
          'Sorumlukullanici': {'Kullaniciadi': owner == 17 ? 'Minas' : 'Kars'},
          'Tarih': countDate.toIso8601String(),
          'Sayimdurum': status,
          'Belgedurum': done
        };
    await http.runWithClient(() async {
      final service = StokSayimService(token);
      expect((await service.mergeCandidates()).map((r) => r.s('Id')),
          isNot(contains('2')));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(
          'show_own_operations_protected:${auth.cacheScope}', false);
      for (final pair in [
        {'1'},
        {'1', '2'},
        {'1', '3'},
        {'1', '4'}
      ]) {
        await expectLater(service.mergeCounts(7, pair, 'SYM'), throwsException);
      }
      expect(posts, isEmpty);
      final boundary = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
          key: boundary,
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.build(Brightness.light, design: ErpDesign.atlas),
              home: const StokSayimPage())));
      await tester.pumpAndSettle();
      Future<void> tap(String value) async {
        await tester.tap(find.text(value));
        await tester.pumpAndSettle();
      }

      expect(find.text('SYM2026000000004'), findsNothing);
      for (final option in ['Tüm tarihler', 'Sıfırla']) {
        await tester.tap(find.byTooltip('Filtreler'));
        await tester.pumpAndSettle();
        await tap(option);
        await tap('Uygula');
        expect(find.text('SYM2026000000004'),
            option == 'Sıfırla' ? findsNothing : findsOneWidget);
      }
      await tap('Sayımları Birleştir');
      expect(find.text('SYM2026000000003'), findsNothing);
      expect(find.text('SYM2026000000004'), findsNothing);
      await tap('Tamamla');
      expect(complete, isFalse);
      await tap('Sayımı Tamamla');
      expect(complete, isTrue);
      await tap('SYM2026000000001');
      await tap('SYM2026000000002');
      await previews.captureReport(tester, boundary, 'sayim_merge');
      await tap('Birleştir (2)');
      await previews.captureReport(tester, boundary, 'sayim_merge_details');
      expect(posts, isEmpty);
      await tap('Vazgeç');
      await tap('Birleştir (2)');
      await tap('Birleştir');
      expect(posts.single['stoksayimIdList'], ['1', '2']);
      expect(posts.single['Sorumlukullaniciid'], 17);
      expect(posts.single['Aciklama'], '2 sayım birleştirildi');
      await expectLater(
          service.mergeCounts(7, {for (var i = 0; i < 11; i++) '$i'}, 'SYM'),
          throwsException);
      expect(posts.single['Belgeserino'], 'SYM${DateTime.now().year}000000005');
      expect(find.text('Sayım Farkı'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('SYM2026000000005'), findsOneWidget);
      await expectLater(
          service.mergeCounts(7, {'1', '2'}, 'SYM'), throwsException);
      expect(posts, hasLength(1));
    },
        () => MockClient((req) async {
              final path = req.url.path.replaceFirst('/api/', '');
              Object? data;
              switch (path) {
                case 'Stoksayim':
                  data = [
                    if (merged) row('5', done: 0),
                    row('1', status: merged ? 3 : 1),
                    row('2',
                        owner: 18,
                        done: complete ? 1 : 0,
                        status: merged ? 3 : 1),
                    row('3', depot: 8),
                    {
                      ...row('4', status: 3),
                      'Tarih': DateTime.now().subtract(const Duration(days: 150)).toIso8601String(),
                    }
                  ];
                case 'Stoksayim/Complete/2':
                  expect(req.method, 'PUT');
                  complete = true;
                case 'Kullanici/AllWithoutAuth':
                  data = users;
                case 'Belgeseri/AllWithoutAuthByBelgeTuru/15':
                  data = [
                    {'Id': 1, 'Seri': 'SYM'}
                  ];
                case final numberPath
                    when numberPath
                        .startsWith('Stoksayim/GetNewStoksayimNo/SYM/'):
                  data = '000000005';
                case 'Stoksayim/Stoksayimbirlestir':
                  expect(req.method, 'POST');
                  posts.add(jsonDecode(req.body) as Map);
                  merged = true;
                  data = '5';
                case 'Stoksayim/Stoksayimozet/5':
                  data = [];
                default:
                  fail(path);
              }
              return http.Response(jsonEncode({'Data': data}), 200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }));
  });

  for (final reset in [false, true]) {
    testWidgets(
        'Count transfer requires confirmed current preview reset=$reset',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final claims = base64Url.encode(utf8.encode('{"G127-134H-4323":17}'));
      final token = 'fixture.$claims.signature';
      final auth = AuthorizationSession.instance;
      auth.activate([
        {'Subeid': 1, 'Modulaltid': 115, 'TumunuOkuma': true, 'Ekleme': true}
      ],
          branch: 1,
          company: 1,
          environment: 'canli',
          account: 'transfer',
          token: token);
      addTearDown(auth.reset);
      SharedPreferences.setMockInitialValues({'token_final': token});
      bool done = false;
      int balance = 10;
      final transfers = <String>[];
      await http.runWithClient(() async {
        final boundary = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(
            key: boundary,
            child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme:
                    AppTheme.build(Brightness.light, design: ErpDesign.atlas),
                home: const StokSayimPage())));
        await tester.pumpAndSettle();
        Future<void> tap(String label) async {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }

        await tester.tap(find.byTooltip('Sayım Farkını Gör'));
        await tester.pumpAndSettle();
        const transfer = 'Stok Hareketlerine Aktar';
        expect(find.text(transfer), findsNothing);
        await tap('Sayımı Tamamla');
        await tap('Tamamla');
        expect(done, isTrue);
        expect(find.textContaining('Sıfırlanacak'), findsNothing);
        if (reset) {
          await tap('Sayılmayanları sıfırla');
          expect(
              find.textContaining('Sayılmadı · Sıfırlanacak'), findsOneWidget);
          await previews.captureReport(tester, boundary, 'sayim_transfer');
        }
        await tap(transfer);
        await tap('Vazgeç');
        expect(transfers, isEmpty);
        await tap(transfer);
        balance = 11;
        await tap('Aktar');
        expect(find.textContaining('Sayım farkları değişti'), findsOneWidget);
        expect(transfers, isEmpty);
        await tap('Tekrar Dene');
        expect(find.textContaining('Fark: +1 AD'), findsOneWidget);
        await tap(transfer);
        await tap('Aktar');
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(transfers, ['Stoksayim/Stokhareketlereaktar/abc/$reset']);
        expect(find.textContaining('İşlendi'), findsOneWidget);
        await tester.tap(find.byTooltip('Sayım Farkını Gör'));
        await tester.pumpAndSettle();
        expect(find.text(transfer), findsNothing);
        expect(find.text('Sayımı Tamamla'), findsNothing);
      },
          () => MockClient((req) async {
                final path = req.url.path.replaceFirst('/api/', '');
                Object? data;
                switch (path) {
                  case 'Stoksayim':
                    data = [
                      {
                        'Id': 'abc',
                        'Belgeserino': 'SYM2026000000001',
                        'Tarih': DateTime.now().toIso8601String(),
                        'Kayityapankulid': 17,
                        'Depoid': 7,
                        'Sayimdurum': transfers.isEmpty ? 1 : 4,
                        'Belgedurum': done ? 1 : 0
                      }
                    ];
                  case 'Stoksayim/Complete/abc':
                    expect(req.method, 'PUT');
                    done = true;
                  case 'Stoksayim/Stoksayimozet/abc':
                  case 'Stoksayim/Stoksayimozetwithsifirlama/abc':
                    data = [
                      {
                        'Stokkodu': 'ST-01',
                        'Stokadi': 'Piliç Fileto',
                        'Depoadi': 'Merkez Depo',
                        'Bakiyemiktar': balance,
                        'sayimmiktar': 12,
                        'farkmiktar': 12 - balance,
                        'Temelolcubrkod': 'AD',
                        'Sayimdurum': 'Sayim'
                      },
                      if (path.contains('withsifirlama'))
                        {
                          'Stokkodu': 'ST-02',
                          'Stokadi': 'Piliç But',
                          'Depoadi': 'Merkez Depo',
                          'Bakiyemiktar': 4,
                          'sayimmiktar': 0,
                          'farkmiktar': -4,
                          'Temelolcubrkod': 'AD',
                          'Sayimdurum': 'Sayilmamis'
                        }
                    ];
                  case final url when url.contains('Stokhareketlereaktar'):
                    expect(req.method, 'POST');
                    expect(jsonDecode(req.body), isEmpty);
                    transfers.add(path);
                    return http.Response('', 204);
                  default:
                    fail(path);
                }
                return http.Response(jsonEncode({'Data': data}), 200, headers: {
                  'content-type': 'application/json; charset=utf-8'
                });
              }));
    });
  }
  for (final (design, local) in [
    for (final value in ErpDesign.values) (value, false),
    (ErpDesign.atlas, true)
  ]) {
    final compact = design != ErpDesign.modern;
    final dark = design == ErpDesign.pusula || design == ErpDesign.modern;
    testWidgets(
        '${design.name} offline=$local terminal scans are editable and saved as a count with differences',
        (tester) async {
      tester.view.physicalSize =
          compact ? const Size(320, 640) : const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final claims = base64Url.encode(utf8.encode('{"G127-134H-4323":17}'));
      final token = 'fixture.$claims.signature';
      SharedPreferences.setMockInitialValues({
        'token_final': token,
        'barcode_input_mode': 'keyboard',
        'barcode_read_sound': false,
      });
      const terminal = MethodChannel('filerp/barcode_device');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
          terminal, (_) async => ['Urovo', 'DT50']);
      addTearDown(() => messenger.setMockMethodCallHandler(terminal, null));
      final auth = AuthorizationSession.instance;
      auth.activate([
        {
          'Subeid': 1,
          'Modulaltid': 115,
          'TumunuOkuma': true,
          'Ekleme': true,
          'Guncelleme': true,
        },
      ],
          branch: 1,
          company: 1,
          environment: 'canli',
          account: local ? 'remote-depot' : 'count',
          token: token);
      addTearDown(auth.reset);
      expect(MenuAccess.readable('Stok Sayımı'), isTrue);

      final requests = <http.Request>[];
      num quantity = 2.5;
      final date = DateTime.now();
      const id = 'd339d766-751e-4d33-a753-94b375ea7874';
      await http.runWithClient(() async {
        final boundary = GlobalKey();
        Future<void> capture(String step) => previews.captureReport(
            tester, boundary, 'sayim_${design.name}_$step');
        await tester.pumpWidget(RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.build(dark ? Brightness.dark : Brightness.light,
                  design: design),
              home: const PermissionPage(child: StokSayimPage()),
            )));
        await tester.pumpAndSettle();
        if (local) {
          await tester.tap(find.byTooltip('Çevrim dışına hazırla'));
          await tester.pumpAndSettle();
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          await offline.setOfflineMode(true);
          await tester.pumpAndSettle();
          requests.clear();
        }
        await tester.tap(find.text('Yeni Sayım'));
        await tester.pumpAndSettle();
        final depot = find.byType(DropdownButtonFormField<DepoDto>);
        await tester.tap(depot);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Merkez Depo').last);
        await tester.pumpAndSettle();

        final project =
            find.widgetWithText(DropdownButtonFormField<int>, 'Proje');
        final series = find.byType(DropdownButtonFormField<String>);
        for (final (upper, lower) in [(depot, project), (project, series)]) {
          expect(tester.getTopLeft(lower).dy - tester.getBottomLeft(upper).dy,
              greaterThanOrEqualTo(12));
        }
        await capture('form');
        final scan = find.widgetWithText(OutlinedButton, 'Barkod Okut');
        expect(tester.widget<OutlinedButton>(scan).onPressed, isNotNull);
        await tester.tap(scan);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        // The count's own text fields stay mounted below the scan sheet.
        final barcode = find.byType(TextField).last;
        expect(barcode, findsOneWidget,
            reason: [
              for (final request in requests) request.url.path,
              for (final widget in tester.widgetList<Text>(find.byType(Text)))
                if (widget.data != null) widget.data!,
            ].join('\n'));
        for (var i = 0; i < 2; i++) {
          await tester.enterText(barcode, '8690000001234');
          await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
          await tester.pumpAndSettle();
        }
        if (local) {
          final draft =
              offline.getLocalDocuments(StokSayimService.queueType).single;
          expect(draft.status, 'draft');
          expect(draft.payload['raw'], hasLength(2));
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await tester.pageBack();
          await tester.pumpAndSettle();
          await tester.runAsync(() => offline.storeCount(
              draft.localId, draft.ownerScope, {
            ...draft.payload,
            'date': date.subtract(const Duration(days: 150)).toIso8601String(),
          }, draft: true));
          await tester.tap(find.byTooltip('Yenile'));
          await tester.pumpAndSettle();
          expect(find.textContaining('Devam et'), findsNothing);
          await tester.tap(find.byTooltip('Filtreler'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Tüm tarihler'));
          await tester.tap(find.text('Tüm tarihler'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Uygula'));
          await tester.pumpAndSettle();
          expect(find.textContaining('Devam et'), findsOneWidget);
          await tester.runAsync(() => offline.storeCount(
              draft.localId, draft.ownerScope, draft.payload, draft: true));
          await tester.tap(find.textContaining('Devam et'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Devam Et (2 barkod)'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Kaydet'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tamam'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        if (local) {
          expect(find.textContaining('birim aktarımda'), findsOneWidget);
        } else {
          expect(find.text('2 KOLİ'), findsOneWidget);
        }

        final edit = find.byTooltip('Miktarı düzenle');
        await tester.ensureVisible(edit);
        await tester.pumpAndSettle();
        expect(
            tester.getTopLeft(edit).dy,
            greaterThanOrEqualTo(
                tester.getBottomLeft(find.textContaining('Dondurulmuş')).dy));
        await capture('lines');
        await tester.tap(find.byTooltip('Miktarı düzenle'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), '2,5');
        await tester.tap(find.text('Kaydet'));
        await tester.pumpAndSettle();
        if (local) {
          await tester.tap(find.byTooltip('Taslak Kaydet'));
          await tester.pumpAndSettle();
          expect(requests, isEmpty);
          await offline.setOfflineMode(false);
          await tester.pumpAndSettle();
          expect(requests.where((r) => r.method == 'POST'), isEmpty);
          await offline.setOfflineMode(true);
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining('Devam et'));
          await tester.pumpAndSettle();
          expect(find.textContaining('2,5 '), findsOneWidget);
          await tester.tap(find.text('Bitir ve Aktarıma Al'));
          await tester.pumpAndSettle();
          expect(find.textContaining('Aktarım bekliyor'), findsOneWidget);
          expect(offline.getPending(), hasLength(1));
          await offline.setOfflineMode(false);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          expect(offline.getLocalDocuments(StokSayimService.queueType), isEmpty,
              reason: offline
                  .getLocalDocuments(StokSayimService.queueType)
                  .map((i) => [i.status, i.errorMessage])
                  .join());
          await offline.syncAll();
          expect(requests.where((r) => r.method == 'POST'), hasLength(1));
          expect(find.textContaining('Aktarım bekliyor'), findsNothing);
          return;
        }
        await tester.tap(find.text('Kaydet ve Farkı Gör'));
        await tester.pumpAndSettle();

        await capture('difference');
        expect(find.text('Sayım Farkı'), findsOneWidget);
        expect(find.textContaining('Sistem: 36 AD'), findsOneWidget);
        expect(find.textContaining('Sayılan: 30 AD'), findsOneWidget);
        expect(find.textContaining('Fark: -6 AD'), findsOneWidget);
        expect(
            requests.where((r) => r.url.path.contains('Stokhareketlereaktar')),
            isEmpty);

        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Miktarı düzenle'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), '3');
        await tester.tap(find.text('Kaydet'));
        await tester.pumpAndSettle();
        expect(find.text('3 KOLİ'), findsOneWidget);
        expect(requests.where((r) => r.method == 'POST'), hasLength(1));
        expect(requests.where((r) => r.method == 'PUT'), hasLength(1));
        expect(tester.takeException(), isNull);
      },
          () => MockClient((request) async {
                requests.add(request);
                final endpoint = request.url.path.replaceFirst('/api/', '');
                Object? data;
                switch (endpoint) {
                  case 'Stoksayim':
                    data = [
                      if (requests
                          .any((r) => r.url.path.endsWith('/SaveWithItems')))
                        {
                          'Id': id,
                          'Tarih': DateTime.now().toIso8601String(),
                          'Kayityapankulid': 17,
                          'Depoid': 7,
                          'Sayimdurum': 1,
                          'Belgedurum': 0
                        }
                    ];
                  case 'Depo/AllBySubeidWithoutAuth/1':
                    data = [
                      {'Id': 7, 'Ad': 'Merkez Depo', 'Dinamikdepo': false}
                    ];
                  case 'Proje/AllWithoutAuth':
                    data = [
                      {'Id': 6, 'Ad': 'Genel'}
                    ];
                  case 'Kullanici/AllWithoutAuth':
                    data = users;
                  case 'Belgeseri/AllWithoutAuthByBelgeTuru/15':
                    data = [
                      {'Id': 1, 'Seri': 'SYM'}
                    ];
                  case 'Stok/AllWithoutAuth':
                    data = [
                      {
                        'Id': 4,
                        'Kod': 'ST-01',
                        'Ad': 'Dondurulmuş Piliç Göğüs Fileto 1000 g',
                        'Barkodlar': '8690000001234',
                      }
                    ];
                  case 'Stok/WithoutAuth/4':
                    data = {
                      'Id': 4,
                      'Kod': 'ST-01',
                      'Ad': 'Dondurulmuş Piliç Göğüs Fileto 1000 g',
                      'Temelolcubrid': 1,
                      'Stokbarkod': [
                        {
                          'Barkod': '8690000001234',
                          'Olcubrid': 9,
                          'Olcubr': {'Kod': 'KOLİ'}
                        },
                      ],
                    };
                  case final path
                      when path ==
                          'Stoksayim/GetNewStoksayimNo/SYM/${date.year}':
                    data = '000000001';
                  case 'Stoksayim/SaveWithItems':
                    final body = jsonDecode(request.body) as Map;
                    expectSync(body['Depoid'], 7);
                    expectSync(body['Projeid'], 6);
                    expectSync(body['Sorumlukullaniciid'], 17);
                    expectSync(body['Belgeno'], '000000001');
                    expectSync(body['Stoksayimhareket'], [
                      {
                        'Stokid': 4,
                        'Olcubrid': 9,
                        'Depoid': 7,
                        'Projeid': 6,
                        'Depoadresid': null,
                        'Stokozelliksabitid': null,
                        'Aciklama': null,
                        'Miktar': 2.5,
                      },
                    ]);
                    data = id;
                  case 'Stoksayimhareket/GetAllByStoksayimId/$id':
                    data = [
                      {
                        'Id': 19,
                        'Stokid': 4,
                        'Olcubrid': 9,
                        'Depoid': 7,
                        'Projeid': 6,
                        'Miktar': quantity,
                        'Stok': {
                          'Kod': 'ST-01',
                          'Ad': 'Dondurulmuş Piliç Göğüs Fileto 1000 g'
                        },
                        'Olcubr': {'Kod': 'KOLİ'},
                      }
                    ];
                  case 'Stoksayim/Stoksayimozet/$id':
                    data = [
                      {
                        'Stokkodu': 'ST-01',
                        'Stokadi': 'Dondurulmuş Piliç Göğüs Fileto 1000 g',
                        'Bakiyemiktar': 36,
                        'sayimmiktar': 30,
                        'farkmiktar': -6,
                        'Temelolcubrkod': 'AD',
                      }
                    ];
                  case 'Stoksayimhareket/UpdateSingle':
                    final body = jsonDecode(request.body) as Map;
                    expect(body['Id'], 19);
                    expect(body['Olcubrid'], 9);
                    quantity = body['Miktar'] as num;
                  default:
                    fail('Beklenmeyen istek: ${request.method} $endpoint');
                }
                return http.Response(jsonEncode({'Data': data}), 200, headers: {
                  'content-type': 'application/json; charset=utf-8'
                });
              }));
    });
  }
  testWidgets('count header, lines and audit match the web screens',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final claims = base64Url.encode(utf8.encode('{"G127-134H-4323":17}'));
    final token = 'fixture.$claims.signature';
    final auth = AuthorizationSession.instance;
    auth.activate([
      {
        'Subeid': 1,
        'Modulaltid': 115,
        'TumunuOkuma': true,
        'Ekleme': true,
        'Guncelleme': true,
        'Silme': true
      }
    ],
        branch: 1,
        company: 1,
        environment: 'canli',
        account: 'parity',
        token: token);
    addTearDown(auth.reset);
    SharedPreferences.setMockInitialValues({'token_final': token});
    final year = DateTime.now().year;
    const depots = [
      {'Id': 7, 'Kod': 'MRK', 'Ad': 'Merkez Depo', 'Dinamikdepo': false},
      {'Id': 8, 'Kod': 'SOG', 'Ad': 'Soğuk Depo', 'Dinamikdepo': true},
    ];
    const projects = [
      {'Id': 6, 'Kod': 'GNL', 'Ad': 'Genel'},
      {'Id': 5, 'Kod': 'SBE', 'Ad': 'Şube', 'Tur': 3},
      {'Id': 1, 'Kod': 'ANA', 'Ad': 'Ana Grup', 'Tur': 1},
    ];
    const product = {
      'Id': 4,
      'Kod': 'ST-01',
      'Ad': 'Piliç Fileto',
      'Temelolcubrid': 1,
      'Temelolcubr': {'Id': 1, 'Kod': 'AD'},
    };
    Map? created;
    Map? header;
    final lineUpdates = <Map>[];
    await http.runWithClient(() async {
      final boundary = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
          key: boundary,
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.build(Brightness.light, design: ErpDesign.atlas),
              home: const StokSayimPage())));
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> pick(Finder field, String option) async {
        await tap(field);
        await tester.tap(find.text(option).last);
        await tester.pumpAndSettle();
      }

      Finder field(String label) => find.widgetWithText(TextField, label);
      Finder intField(String label) =>
          find.widgetWithText(DropdownButtonFormField<int>, label);

      await tap(find.text('Yeni Sayım'));
      await pick(find.byType(DropdownButtonFormField<DepoDto>), 'Merkez Depo');
      expect(find.text('Minas Bostancı'), findsOneWidget);
      expect(find.text('000000012'), findsOneWidget);
      await tap(find.text('Minas Bostancı'));
      await tap(find.text('Ayşe Kars'));
      await tester.ensureVisible(field('Belge No'));
      await tester.enterText(field('Belge No'), '123');
      await tester.ensureVisible(field('Açıklama'));
      await tester.enterText(field('Açıklama'), 'Yıl sonu sayımı');
      await tester.pumpAndSettle();
      expect(find.text('000000123'), findsOneWidget);
      await previews.captureReport(tester, boundary, 'sayim_parity_header');

      // Manual line in another depot with an address, project and note.
      await tap(find.text('Kalem Ekle'));
      await tap(find.textContaining('Piliç Fileto').last);
      await tester.enterText(find.byType(TextFormField), '4,5');
      await pick(intField('Depo'), 'Soğuk Depo');
      await tap(find.text('Kaydet'));
      expect(find.text('Depo adresi seçin'), findsOneWidget);
      await pick(
          find.widgetWithText(DropdownButtonFormField<String>, 'Depo adresi'),
          'A1 Raf 1');
      await tap(intField('Proje').last);
      expect(find.text('Ana Grup'), findsNothing);
      await tester.tap(find.text('Şube').last);
      await tester.pumpAndSettle();
      await tester.enterText(field('Açıklama').last, 'Üst raf');
      await previews.captureReport(tester, boundary, 'sayim_parity_line');
      await tap(find.text('Kaydet'));
      expect(find.text('Soğuk Depo · Şube'), findsOneWidget);
      expect(find.text('Üst raf'), findsOneWidget);

      // The same stock again asks first, and may still be listed twice.
      await tap(find.text('Kalem Ekle'));
      await tap(find.textContaining('Piliç Fileto').last);
      expect(find.textContaining('listede zaten kayıt var'), findsOneWidget);
      await tap(find.text('Vazgeç'));
      expect(find.text('Sayım Kalemleri (1)'), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        await tap(find.text('Kalem Ekle'));
        await tap(find.textContaining('Piliç Fileto').last);
        await tap(find.text('Yine de Ekle'));
        await tap(find.text('Kaydet'));
      }
      expect(find.text('Sayım Kalemleri (3)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await previews.captureReport(tester, boundary, 'sayim_parity_lines');

      await tap(find.text('Kaydet ve Farkı Gör'));
      expect(created!['Belgeserino'], 'SYM${year}000000123');
      expect(created!['Belgeyil'], year);
      expect(created!['Sorumlukullaniciid'], 18);
      expect(created!['Aciklama'], 'Yıl sonu sayımı');
      expect(created!['Depoid'], 7);
      final sent = (created!['Stoksayimhareket'] as List).cast<Map>();
      expect(sent, hasLength(3));
      expect(sent.first, {
        'Stokid': 4,
        'Olcubrid': 1,
        'Depoid': 8,
        'Projeid': 5,
        'Depoadresid': 'adr-1',
        'Stokozelliksabitid': null,
        'Aciklama': 'Üst raf',
        'Miktar': 4.5,
      });
      expect(sent.last['Depoid'], 7);
      expect(sent.last['Miktar'], 1);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Saved drafts: header edit, audit details and line edit.
      await tap(find.text('Belge Bilgileri'));
      await tester.ensureVisible(field('Açıklama'));
      await tester.enterText(field('Açıklama'), 'Düzeltildi');
      await tester.pumpAndSettle();
      await previews.captureReport(tester, boundary, 'sayim_parity_draft');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Değişiklikler kaydedilmedi'), findsOneWidget);
      await tap(find.text('Vazgeç'));
      await tap(find.text('Bilgileri Kaydet'));
      expect(header, {
        'Id': 'doc',
        'Projeid': 6,
        'Depoid': 7,
        'Sorumlukullaniciid': 18,
        'Tarih': created!['Tarih'],
        'Aciklama': 'Düzeltildi',
      });
      await tap(find.text('Kayıt Bilgileri'));
      expect(find.textContaining('Minas Bostancı'), findsOneWidget);
      expect(find.textContaining('20.12.2026'), findsOneWidget);
      await previews.captureReport(tester, boundary, 'sayim_parity_audit');
      await tap(find.text('Kapat'));
      await tap(find.text('Belge Bilgileri'));
      await tap(find.byTooltip('Kalem işlemleri').first);
      expect(find.text('Barkod Yazdır'), findsOneWidget);
      await tap(find.text('Kayıt Bilgileri').last);
      expect(find.textContaining('Ayşe Kars'), findsWidgets);
      await tap(find.text('Kapat'));
      await tap(find.byTooltip('Miktarı düzenle').first);
      await tester.enterText(find.byType(TextFormField), '7');
      await tap(find.text('Kaydet'));
      expect(lineUpdates.single['Depoid'], 8);
      expect(lineUpdates.single['Depoadresid'], 'adr-1');
      expect(lineUpdates.single['Miktar'], 7);
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.textContaining('Ayşe Kars'), findsOneWidget);
      expect(find.text('Taslak'), findsOneWidget);
      expect(find.text('Aktif'), findsOneWidget);
      await previews.captureReport(tester, boundary, 'sayim_parity_list');
      await tester.enterText(find.byType(TextField), 'AYŞE');
      await tester.pumpAndSettle();
      expect(find.text('SYM${year}000000123'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'olmayan');
      await tester.pumpAndSettle();
      expect(find.text('SYM${year}000000123'), findsNothing);
      expect(find.text('Aramaya uyan sayım yok.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
        () => MockClient((req) async {
              final path = req.url.path.replaceFirst('/api/', '');
              Object? data;
              List<Map<String, dynamic>> saved() => [
                    for (final (i, row)
                        in ((created?['Stoksayimhareket'] as List?) ?? [])
                            .cast<Map<String, dynamic>>()
                            .indexed)
                      {
                        ...row,
                        'Id': 30 + i,
                        'Stok': product,
                        'Olcubr': {'Kod': 'AD'},
                        'Depo':
                            depots.firstWhere((d) => d['Id'] == row['Depoid']),
                        'Proje': projects
                            .firstWhere((p) => p['Id'] == row['Projeid']),
                      }
                  ];
              switch (path) {
                case 'Stoksayim':
                  data = [
                    if (created != null)
                      {
                        ...created!,
                        ...?header,
                        'Id': 'doc',
                        'Kayityapankulid': 17,
                        'Belgedurum': 0,
                        'Sayimdurum': 1,
                        'Depo': depots.first,
                        'Proje': projects.first,
                        'Sorumlukullanici': users.last,
                      }
                  ];
                case 'Depo/AllBySubeidWithoutAuth/1':
                  data = depots;
                case 'Depoadres/AllWithoutAuthByDepoid/8':
                  data = [
                    {'Id': 'adr-1', 'Kod': 'A1', 'Ad': 'Raf 1'}
                  ];
                case 'Proje/AllWithoutAuth':
                  data = projects;
                case 'Kullanici/AllWithoutAuth':
                  data = users;
                case 'Belgeseri/AllWithoutAuthByBelgeTuru/15':
                  data = [
                    {'Id': 1, 'Seri': 'SYM'}
                  ];
                case 'Stok/AllWithoutAuth':
                  data = [product];
                case 'Stok/WithoutAuth/4':
                  data = product;
                case final url when url.contains('GetNewStoksayimNo'):
                  data = '000000012';
                case 'Stoksayim/SaveWithItems':
                  created = jsonDecode(req.body) as Map<String, dynamic>;
                  data = 'doc';
                case 'Stoksayim/UpdateSingle':
                  expect(req.method, 'PUT');
                  header = jsonDecode(req.body) as Map<String, dynamic>;
                case 'Stoksayimhareket/UpdateSingle':
                  lineUpdates.add(jsonDecode(req.body) as Map);
                case 'Stoksayimhareket/GetAllByStoksayimId/doc':
                  data = saved();
                case 'Stoksayim/StoksayimFull/doc':
                case 'Stoksayimhareket/GetById/30':
                  data = {
                    'Kayityapankul': users[path.endsWith('doc') ? 0 : 1],
                    'Kayittarihi': '2026-12-20T09:30:00',
                  };
                case 'Stoksayim/Stoksayimozet/doc':
                  data = [];
                default:
                  fail(path);
              }
              return http.Response(jsonEncode({'Data': data}), 200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }));
  });

  for (final allowed in [true, false]) {
    testWidgets('count difference report follows permission 5079 $allowed',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const token = 'fixture.e30.signature';
      final auth = AuthorizationSession.instance;
      // Stock count access alone does not open the cost report.
      auth.activate([
        {'Subeid': 1, 'Modulaltid': allowed ? 5079 : 115, 'TumunuOkuma': true}
      ],
          branch: 1,
          company: 1,
          environment: 'canli',
          account: 'report',
          token: token);
      addTearDown(auth.reset);
      SharedPreferences.setMockInitialValues({'token_final': token});
      expect(MenuAccess.visible(stokSayimFarkTanim.baslik), allowed);
      expect(MenuAccess.modules('Stok Sayımı'), [115]);
      final paths = <String>[];
      await http.runWithClient(() async {
        final boundary = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(
            key: boundary,
            child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme:
                    AppTheme.build(Brightness.light, design: ErpDesign.atlas),
                home: PermissionPage(
                    child: RaporSayfasi(tanim: stokSayimFarkTanim)))));
        await tester.pumpAndSettle();
        if (!allowed) {
          expect(paths, isEmpty);
          return;
        }
        expect(paths, ['VW_Stoksayimfark']);
        expect(find.textContaining('Piliç Fileto'), findsOneWidget);
        await previews.captureReport(tester, boundary, 'sayim_fark_raporu');
        await tester.tap(find.byIcon(Icons.tune_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Proje').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('GNL - Genel').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sorgula').last);
        await tester.pumpAndSettle();
        expect(paths.last, 'VW_Stoksayimfark/ByProjeid/6');
        await tester.tap(find.byIcon(Icons.tune_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Temizle'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sorgula').last);
        await tester.pumpAndSettle();
        expect(paths.last, 'VW_Stoksayimfark');
        expect(tester.takeException(), isNull);
      },
          () => MockClient((req) async {
                final path = req.url.path.replaceFirst('/api/', '');
                paths.add(path);
                final data = path.startsWith('Proje')
                    ? [
                        {'Id': 6, 'Kod': 'GNL', 'Ad': 'Genel', 'Tur': 3}
                      ]
                    : [
                        {
                          'Stokkodu': 'ST-01',
                          'Stokadi': 'Piliç Fileto',
                          'Sayimtarihi': '2026-12-20',
                          'Projekodu': 'GNL',
                          'Projeadi': 'Genel',
                          'Temelolcubrad': 'Adet',
                          'Depokodu': 'MRK',
                          'Depoadi': 'Merkez Depo',
                          'Girismiktar': 40,
                          'Cikismiktar': 4,
                          'Bakiyemiktar': 36,
                          'sayimmiktar': 30,
                          'farkmiktar': -6,
                          'Brimmaliyet': 12.5,
                          'Sayimfarkmaliyeti': -75
                        }
                      ];
                return http.Response(jsonEncode({'Data': data}), 200, headers: {
                  'content-type': 'application/json; charset=utf-8'
                });
              }));
    });
  }

  test('older drafts upload with their original defaults', () async {
    final auth = AuthorizationSession.instance;
    final token =
        'fixture.${base64Url.encode(utf8.encode('{"G127-134H-4323":17}'))}.signature';
    SharedPreferences.setMockInitialValues({'token_final': token});
    addTearDown(auth.reset);
    auth.activate([
      {'Subeid': 1, 'Modulaltid': 115, 'TumunuOkuma': true, 'Ekleme': true}
    ],
        branch: 1,
        company: 1,
        environment: 'canli',
        account: 'old',
        token: token);
    late Map body;
    final data = <String, dynamic>{
      'date': '2025-12-30T00:00:00',
      'depotId': 7,
      'projectId': 6,
      'userId': 17,
      'series': 'SYM',
      'raw': <String>[],
      'lines': [
        {
          'Stokid': 4,
          'Olcubrid': 1,
          'Depoid': 7,
          'Projeid': 6,
          'Miktar': 2,
          'label': 'Kalem',
          'unit': 'AD'
        }
      ]
    };
    await http.runWithClient(
        () => StokSayimService(token).sendLocal(data, () async {}),
        () => MockClient((req) async {
              final path = req.url.path.replaceFirst('/api/', '');
              if (path == 'Stoksayim/GetNewStoksayimNo/SYM/2025') {
                return http.Response('{"Data":"000000003"}', 200);
              }
              expect(path, 'Stoksayim/SaveWithItems');
              body = jsonDecode(req.body) as Map;
              return http.Response('{"Data":"id"}', 200);
            }));
    expect(body['Belgeserino'], 'SYM2025000000003');
    expect(body['Sorumlukullaniciid'], 17);
    expect(body['Aciklama'], isNull);
  });

  test(
      'scoped drafts survive reconnect and lost response reuses the original reference',
      () async {
    final auth = AuthorizationSession.instance;
    final token =
        'fixture.${base64Url.encode(utf8.encode('{"G127-134H-4323":17}'))}.signature';
    SharedPreferences.setMockInitialValues(
        {'token_final': token, 'sube_id': 1});
    addTearDown(auth.reset);
    void activate(String account, int branch) {
      auth.activate([
        {
          'Subeid': branch,
          'Modulaltid': 115,
          'TumunuOkuma': true,
          'Ekleme': true
        }
      ],
          branch: branch,
          company: 1,
          environment: 'canli',
          account: account,
          token: token);
    }

    activate('sayim', 1);
    offline.isOnline.value = false;
    const id = 'count-test';
    const line = StokSayimKalemi(
        stockId: 4,
        unitId: 9,
        depotId: 7,
        projectId: 6,
        addressId: 'A',
        variantId: 42,
        label: 'Kalem',
        unit: 'KOLİ',
        quantity: 2.5);
    final payload = <String, dynamic>{
      'date': '2026-12-31T00:00:00',
      'depotId': 7,
      'projectId': 6,
      'userId': 17,
      'series': null,
      'raw': <String>[],
      'lines': [line.toLocal()]
    };
    await offline.storeCount(id, auth.cacheScope, payload, draft: true);
    final scope = auth.cacheScope;
    activate('sayim', 2);
    expect(offline.countById(id), isNull);
    expect(offline.getLocalDocuments(StokSayimService.queueType), isEmpty);
    activate('other', 1);
    expect(offline.countById(id), isNull);
    await expectLater(offline.storeCount(id, scope, payload, draft: false),
        throwsA(anything));
    activate('sayim', 1);
    expect(offline.countById(id)!.status, 'draft');
    await offline.storeCount(id, scope, payload, draft: false);
    final calls = <String>[];
    await http.runWithClient(() async {
      offline.isOnline.value = true;
      await offline.syncAll(localDocumentsOnly: true);
      expect(offline.countById(id)!.status, 'pending');
      expect(offline.countById(id)!.payload['number'], '000000006');
      expect(
          offline.startDocumentEdit(StokSayimService.queueType, id), isFalse);
      await offline.syncAll(localDocumentsOnly: true);
      expect(offline.countById(id)!.status, 'sent',
          reason: offline.countById(id)!.errorMessage);
      expect(offline.countById(id)!.payload['serverId'], 'server-document');
      expect(
          calls.where((path) => path.endsWith('SaveWithItems')), hasLength(1));
      expect(calls.where((path) => path.contains('GetNewStoksayimNo')),
          hasLength(1));
    },
        () => MockClient((request) async {
              final path = request.url.path.replaceFirst('/api/', '');
              calls.add(path);
              Object result;
              switch (path) {
                case 'Belgeseri/AllWithoutAuthByBelgeTuru/15':
                  result = [
                    {'Id': 1, 'Seri': 'SYM'}
                  ];
                case 'Stoksayim/GetNewStoksayimNo/SYM/2026':
                  result = '000000006';
                case 'Stoksayim/SaveWithItems':
                  throw http.ClientException('connection lost after write');
                case 'Stoksayim':
                  result = [
                    {
                      'Id': 'server-document',
                      'Belgeserino': 'SYM2026000000006',
                      'Depoid': 7,
                      'Sorumlukullaniciid': 17
                    }
                  ];
                case 'Stoksayimhareket/GetAllByStoksayimId/server-document':
                  result = [
                    {'Id': 404, ...line.toApi(line.quantity)}
                  ];
                default:
                  fail('unexpected $path');
              }
              return http.Response(jsonEncode({'Data': result}), 200);
            }));
  });

  // A failed or superseded upload must never leave a count that can only be
  // deleted from the device.
  for (final scenario in ['500', '502', 'taken', 'conflict']) {
    test('failed count upload stays recoverable $scenario', () async {
      final auth = AuthorizationSession.instance;
      final token =
          'fixture.${base64Url.encode(utf8.encode('{"G127-134H-4323":17}'))}.signature';
      SharedPreferences.setMockInitialValues(
          {'token_final': token, 'sube_id': 1});
      addTearDown(auth.reset);
      auth.activate([
        {'Subeid': 1, 'Modulaltid': 115, 'TumunuOkuma': true, 'Ekleme': true}
      ],
          branch: 1,
          company: 1,
          environment: 'canli',
          account: 'recover',
          token: token);
      offline.isOnline.value = false;
      final id = 'recover-$scenario';
      const line = StokSayimKalemi(
          stockId: 4,
          unitId: 9,
          depotId: 7,
          projectId: 6,
          label: 'Kalem',
          unit: 'AD',
          quantity: 2);
      await offline.storeCount(
          id,
          auth.cacheScope,
          {
            'date': '2026-12-20T00:00:00',
            'depotId': 7,
            'projectId': 6,
            'userId': 17,
            'series': 'SYM',
            'raw': <String>[],
            'lines': [line.toLocal()]
          },
          draft: false);
      final posted = <String>[];
      final lost = scenario == 'taken' || scenario == 'conflict';
      await http.runWithClient(() async {
        offline.isOnline.value = true;
        await offline.syncAll(localDocumentsOnly: true, onlyId: id);
        if (lost) {
          expect(offline.countById(id)!.status, 'pending');
          await offline.syncAll(localDocumentsOnly: true, onlyId: id);
        } else {
          final failed = offline.countById(id)!;
          expect(failed.status, 'error');
          // Only a definitive API answer unlocks the count for editing.
          expect(offline.startDocumentEdit(StokSayimService.queueType, id),
              scenario == '500');
          offline.endDocumentEdit(id);
          await offline.retryItem(id);
        }
        if (scenario == 'conflict') {
          final conflict = offline.countById(id)!;
          expect(conflict.status, 'error');
          expect(conflict.payload['numberConflict'], isTrue);
          await offline.retryItem(id);
          expect(posted, hasLength(1));
          await offline.retryItem(id, newNumber: true);
        }
        final sent = offline.countById(id)!;
        expect(sent.status, 'sent', reason: sent.errorMessage);
        expect(sent.payload['serverId'], 'server-id');
        expect(posted, [
          'SYM2026000000006',
          lost ? 'SYM2026000000007' : 'SYM2026000000006'
        ]);
      },
          () => MockClient((request) async {
                final path = request.url.path.replaceFirst('/api/', '');
                http.Response ok(Object data) =>
                    http.Response(jsonEncode({'Data': data}), 200);
                if (path.contains('GetNewStoksayimNo')) {
                  return ok(
                      lost && posted.isNotEmpty ? '000000007' : '000000006');
                }
                if (path == 'Stoksayim/SaveWithItems') {
                  posted.add((jsonDecode(request.body) as Map)['Belgeserino']
                      as String);
                  if (posted.length > 1) return ok('server-id');
                  if (lost) throw http.ClientException('connection lost');
                  return http.Response('{}', int.parse(scenario));
                }
                if (path == 'Stoksayim') {
                  return ok([
                    if (lost)
                      {
                        'Id': 'other',
                        'Belgeserino': 'SYM2026000000006',
                        'Depoid': 7,
                        'Sorumlukullaniciid': 17,
                        'Kayityapankulid': scenario == 'taken' ? 99 : 17
                      }
                  ]);
                }
                if (path == 'Stoksayimhareket/GetAllByStoksayimId/other') {
                  return ok([
                    {'Id': 1, ...line.toApi(5)}
                  ]);
                }
                fail('unexpected $path');
              }));
    });
  }
}
