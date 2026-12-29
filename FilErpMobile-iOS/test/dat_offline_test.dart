import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:intl/intl.dart';

import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/helpers/arac_yukleme_barkod_adedi.dart';
import 'package:FilERP/helpers/satis_fatura_fis_helper.dart';
import 'package:FilERP/helpers/varsayilan_depo_helper.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/models/entities/depo/depo_dto.dart';
import 'package:FilERP/models/entities/fatura/faturahareket_dto.dart';
import 'package:FilERP/services/fatura/fatura_service.dart';
import 'package:FilERP/pages/depo/dat/arac_yukle_ekle_page.dart';
import 'package:FilERP/pages/depo/dat/dat_list_page.dart';
import 'package:FilERP/pages/fatura/Satisfaturasi/satisfatura_list.dart';
import 'package:FilERP/services/fatura/satis_fatura_offline_service.dart';
import 'package:FilERP/services/cache/list_cache_service.dart';
import 'package:FilERP/services/offline/offline_service.dart';
import 'package:FilERP/services/rapor/rapor_service.dart';
import 'package:FilERP/services/yazici/yazici_sablon_service.dart';
import 'package:FilERP/widgets/erp_transfer_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory storage;
  final offline = OfflineService.instance;

  setUpAll(() async {
    storage = await Directory.systemTemp.createTemp('dat-offline-');
    Hive.init(storage.path);
    await ListCacheService.instance.init();
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (_) async => ['none'],
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
      (_) async => null,
    );
    await offline.init();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'token_final': 'offline-test',
      'sube_id': 1,
      'sube_adi': 'Merkez',
    });
    offline.isOnline.value = false;
  });

  tearDownAll(() async {
    offline.dispose();
    await Hive.close();
    await storage.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
  }

  Future<void> applyDates(WidgetTester tester, String preset) async {
    await tester.tap(find.byTooltip('Filtreler'));
    await settle(tester);
    await tester.ensureVisible(find.text(preset));
    await tester.pumpAndSettle();
    await tester.tap(find.text(preset));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Uygula'));
    await settle(tester);
  }

  for (final (label, vehicle, unload) in [
    ('Yeni Transfer', false, false),
    ('Araç Yükle', true, false),
    ('Araç Boşalt', true, true),
  ]) {
    testWidgets('$label offline draft lifecycle',
        (tester) async {
      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
          home: DatListPage(aracYukleme: vehicle && !unload, aracBosaltma: unload),
        ));
        await settle(tester);
        expect(find.text('Çevrim dışısınız.'), findsOneWidget);

        await tester.tap(find.text(label));
        await settle(tester);
        expect(find.text('Geçici No'), findsOneWidget);
        final number = tester
            .widgetList<TextFormField>(find.byType(TextFormField))
            .map((field) => field.controller?.text ?? '')
            .singleWhere((value) => value.startsWith('Y-'));

        await tester.runAsync(() async {
          await tester.tap(find.text('Kaydet'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await settle(tester);
        expect(find.text(number), findsOneWidget);
        expect(find.text('Çevrim dışı taslak'), findsOneWidget);
        final item = offline.getLocalDatDocuments().single;
        expect(item.payload['aracYukleme'], vehicle);
        expect(item.payload['aracBosaltma'] == true, unload);

        await tester.tap(find.byType(ErpTransferCard));
        await settle(tester);
        expect(find.text(number), findsOneWidget);
        final description = find.byType(TextFormField).last;
        await tester.ensureVisible(description);
        await tester.enterText(description, 'Çevrim dışı düzenlendi');
        tester.testTextInput.hide();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.text('Kaydet'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await settle(tester);
        final updated = offline.getLocalDatDocuments().single;
        expect(updated.localId, item.localId);
        expect(updated.payload['dat']['aciklama'],
            unload ? '[Araç Boşalt] Çevrim dışı düzenlendi'
                : vehicle ? '[Araç Yükle] Çevrim dışı düzenlendi'
                    : 'Çevrim dışı düzenlendi');

        final oldDate = DateTime.now().subtract(const Duration(days: 150));
        await tester.runAsync(() => offline.updateQueueItem(updated.localId, {
          ...updated.payload,
          'dat': {
            ...updated.payload['dat'] as Map,
            'tarih': oldDate.toIso8601String(),
          },
        }, draft: true));
        await settle(tester);
        expect(find.text(number), findsNothing);
        await applyDates(tester, 'Tüm tarihler');
        expect(find.text(number), findsOneWidget);

        await tester.tap(find.byTooltip('Transfer işlemleri'));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.text('Sil'));
        });
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.text('Evet'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await settle(tester);
        expect(offline.getLocalDatDocuments(), isEmpty);
        expect(find.text('Çevrim dışısınız.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
          () => MockClient((request) {
                fail('Çevrim dışı ekranda ağ isteği yapıldı: ${request.url}');
              }));
    });
  }

  testWidgets('vehicle list reloads after returning and deleting',
      (tester) async {
    final claims = base64Url.encode(utf8.encode('{"G127-134H-4323":17}'));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token_final', 'fixture.$claims.signature');
    offline.isOnline.value = true;
    var listRequests = 0;
    var deleted = false;
    final document = {
      'Id': 'draft-1',
      'Tarih': DateTime.now().toIso8601String(),
      'Kayityapankulid': 17,
      'Belgeserino': 'DPO-1',
      'Aciklama': '[Araç Yükle]',
      'Belgedurum': 0,
      'Dathareket': [],
    };

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
        home: DatListPage(aracYukleme: true),
      ));
      await settle(tester);
      expect(listRequests, 1);
      expect(find.text('DPO-1'), findsOneWidget);
      expect(find.text('DPO-2'), findsNothing);
      expect(find.text('DPO-3'), findsNothing);

      expect(find.text('DPO-OLD'), findsNothing);
      await applyDates(tester, 'Tüm tarihler');
      expect(find.text('DPO-OLD'), findsOneWidget);
      expect(find.text('DPO-3'), findsNothing);
      await applyDates(tester, 'Son 3 ay');
      expect(find.text('DPO-OLD'), findsNothing);
      expect(listRequests, 1);

      await tester.tap(find.text('Araç Yükle'));
      await settle(tester);
      await tester.pageBack();
      await settle(tester);
      expect(listRequests, 2);

      await tester.tap(find.byTooltip('Transfer işlemleri'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Sil'));
      });
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Evet'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await settle(tester);
      expect(deleted, isTrue);
      expect(listRequests, 3);
      expect(find.text('DPO-1'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((request) async {
              final path = request.url.path;
              if (request.method == 'DELETE' &&
                  path.endsWith('/Dat/RemoveWithItems/draft-1')) {
                deleted = true;
                return http.Response('', 204);
              }
              if (path.endsWith('/Dat')) {
                listRequests++;
                return http.Response(
                    jsonEncode({
                      'Data': [
                        if (!deleted) document,
                        {
                          ...document,
                          'Id': 'old-load',
                          'Belgeserino': 'DPO-OLD',
                          'Tarih': DateTime.now().subtract(const Duration(days: 150)).toIso8601String(),
                        },
                        {'Id': 'generic', 'Belgeserino': 'DPO-2', 'Belgedurum': 0},
                        {'Id': 'unload', 'Belgeserino': 'DPO-3', 'Aciklama': '[Araç Boşalt]', 'Belgedurum': 0},
                      ],
                    }),
                    200, headers: {'content-type': 'application/json; charset=utf-8'});
              }
              return http.Response('Not available in fixture', 404);
            }));
  });

  for (final unload in [false, true]) {
    testWidgets('vehicle uses configured depots offline (unload: $unload)',
      (tester) async {
    await tester.runAsync(() async {
      await ListCacheService.instance.save(
        'dat_lookup:Depo/AllBySubeidWithoutAuth/1',
        [
          {'Id': 1, 'Kod': 'A', 'Ad': 'Genel Depo'},
          {'Id': 2, 'Kod': 'B', 'Ad': 'Merkez'},
          {'Id': 3, 'Kod': 'C', 'Ad': 'Araç'},
        ],
      );
      await VarsayilanDepoHelper.setSecilenId(3);
      await VarsayilanDepoHelper.setCikisId(2);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
          MaterialApp(home: AracYukleEklePage(aracBosaltma: unload)));
      await settle(tester);
      final depolar = find.text(unload
          ? 'Çıkış (Plasiyer): C Araç   -   Giriş (Merkez): B Merkez'
          : 'Merkez Depo: B Merkez   -   Plasiyer Depo: C Araç');
      await tester.scrollUntilVisible(depolar, 150,
          scrollable: find
              .descendant(
                  of: find.byType(ListView), matching: find.byType(Scrollable))
              .first);
      expect(depolar, findsOneWidget);
      expect(
          find.textContaining('Ayarlar’dan Plasiyer Depo seçin'), findsNothing);
    },
        () => MockClient((request) {
              fail('Çevrim dışı ekranda ağ isteği yapıldı: ${request.url}');
            }));
  });

  }

  testWidgets('previews a saved unload document offline', (tester) async {
    await tester.runAsync(() async {
      await ListCacheService.instance.save('dat_lookup:Depo/AllBySubeidWithoutAuth/1', [
        {'Id': 2, 'Kod': 'B', 'Ad': 'Merkez'},
        {'Id': 3, 'Kod': 'C', 'Ad': 'Araç'},
      ]);
      await offline.enqueue('dat_full', {
        'aracYukleme': true,
        'aracBosaltma': true,
        'dat': {
          'belgeno': 'Y-TAVUK',
          'gidecegisubeid': 1,
          'aciklama': '[Araç Boşalt]',
        },
        'kalemler': [
          {
            'stokid': 7,
            'cikacagidepoid': 3,
            'gidecegidepoid': 2,
            'miktar': 1.25,
            'olcubrid': 5,
            'barkodAdedi': 1,
            'Stok': {'Id': 7, 'Kod': 'ST01', 'Ad': 'Tavuk'},
            'Olcubr': {'Id': 5, 'Ad': 'kg'},
          },
        ],
      }, draft: true);
    });
    final item = offline.getLocalDatDocuments().single;
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
          home: DatListPage(aracBosaltma: true)));
      await settle(tester);
      await tester.tap(find.text('Y-TAVUK'));
      await settle(tester);
      await tester.tap(find.byTooltip('Boşaltma Fişi Yazdır'));
      await settle(tester);

      expect(find.text('Araç Boşaltma Fişi'), findsOneWidget);
      final preview = tester
          .widget<Text>(find.textContaining('Boşaltılan Ürünler')).data!;
      expect(preview, contains('Çıkış (Plasiyer): Araç'));
      expect(preview, contains('Giriş (Merkez): Merkez'));
      expect(preview, contains('ST01 - Tavuk'));
      expect(preview, matches(r'Toplam Miktar +1,25 kg'));
      expect(preview, contains('1,25 kg'));
      expect(preview, contains('Kalan stok bilgisi alınamadı.'));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => offline.deleteItem(item.localId));
    }, () => MockClient((request) {
      fail('Çevrim dışı ekranda ağ isteği yapıldı: ${request.url}');
    }));
  });

  test('DAT readers can query the vehicle depot balance', () async {
    AuthorizationSession.instance.activate(
      [{'Subeid': 1, 'Modulaltid': 801, 'TumunuOkuma': true}],
      branch: 1,
      company: 1,
      environment: ApiConfig.serverType.name,
      account: 'depot-balance',
    );
    await http.runWithClient(() async {
      final kalan = (await RaporService().getDepoBakiye(3)).single;
      expect(kalan.stokid, 7);
      expect(kalan.olcubrid, 5);
      expect(kalan.olcubr, 'kg');
      expect(kalan.toplamBakiyemiktar, 8.125);
    }, () => MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, endsWith('/VW_Stokbakiyesubedepo/ByDepoid/3'));
      return http.Response(
          '{"Data":[{"Stokid":7,"Kod":"ST01","Ad":"Tavuk","Olcubrid":5,"Olcubr":"kg","Bakiye":8.125}]}',
          200);
    }));
  });

  testWidgets('online unload receipt shows the remaining vehicle balance',
      (tester) async {
    AuthorizationSession.instance.activate(
      [{'Subeid': 1, 'Modulaltid': 801, 'TumunuOkuma': true}],
      branch: 1,
      company: 1,
      environment: ApiConfig.serverType.name,
      account: 'depot-balance',
    );
    offline.isOnline.value = true;
    var bakiyeIstekleri = 0;
    await http.runWithClient(() async {
      await tester.runAsync(() async {
        await tester.pumpWidget(const MaterialApp(
          home: AracYukleEklePage(datId: 'unload', aracBosaltma: true),
        ));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await settle(tester);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Boşaltma Fişi Yazdır'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await settle(tester);

      final preview = tester
          .widget<Text>(find.textContaining('Araçta Kalan Ürünler')).data!;
      expect(bakiyeIstekleri, 1);
      expect(preview, contains('ST02 - Yumurta'));
      expect(preview, matches(r'Miktar +12 Adet'));
      expect(preview, isNot(contains('alınamadı')));
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/VW_Stokbakiyesubedepo/ByDepoid/3')) {
        bakiyeIstekleri++;
        return http.Response(
            '{"Data":[{"Stokid":8,"Kod":"ST02","Ad":"Yumurta","Olcubr":"Adet","Bakiye":12}]}',
            200);
      }
      if (path.endsWith('/Dat/DatFull/unload')) {
        return http.Response(jsonEncode({
          'Data': {
            'Id': 'unload',
            'Belgeserino': 'DPO-4',
            'Belgedurum': 1,
            'Gidecegisubeid': 1,
            'Dathareket': [
              {
                'Stokid': 7, 'Stok': {'Id': 7, 'Kod': 'ST01', 'Ad': 'Tavuk'},
                'Miktar': 3, 'Olcubrid': 5, 'Olcubr': {'Id': 5, 'Ad': 'kg'},
                'Cikacagidepoid': 3, 'Cikacagidepo': {'Id': 3, 'Ad': 'Arac'},
                'Gidecegidepoid': 2, 'Gidecegidepo': {'Id': 2, 'Ad': 'Merkez'},
              },
            ],
          },
        }), 200);
      }
      return http.Response('{"Data":[]}', 200);
    }));
  });

  test('vehicle prefers the saved depot and rejects the same depot', () {
    final depolar = [
      DepoDto()..id = 1,
      DepoDto()..id = 2,
      DepoDto()..id = 3,
    ];
    expect(
      VarsayilanDepoHelper.aracDepolariniSec(
        cikisDepolari: depolar,
        sevkDepolari: depolar,
        plasiyerDeposu: 3,
        varsayilanDepo: 2,
        varsayilanCikis: 1,
      ),
      (cikis: 1, sevk: 2),
    );
    expect(
      VarsayilanDepoHelper.aracDepolariniSec(
        cikisDepolari: depolar,
        sevkDepolari: depolar,
        plasiyerDeposu: 99,
        varsayilanDepo: 2,
        varsayilanCikis: 2,
      ),
      (cikis: null, sevk: 2),
    );
  });

  test('warehouse settings return for the same account and branch only',
      () async {
    void login(String account, int branch) {
      AuthorizationSession.instance.activate(
        [],
        branch: branch,
        company: 1,
        environment: ApiConfig.serverType.name,
        account: account,
      );
    }

    final depolar = [DepoDto()..id = 1, DepoDto()..id = 2];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('varsayilan_depo_id', 99);
    login('firma:birinci', 1);
    expect(await VarsayilanDepoHelper.getSecilenId(), isNull);
    await VarsayilanDepoHelper.setCikisId(1);
    await VarsayilanDepoHelper.setSecilenId(2);

    login('firma:ikinci', 1);
    expect(await VarsayilanDepoHelper.getSecilenId(), isNull);
    expect(await VarsayilanDepoHelper.getCikisId(depolar), isNull);
    await VarsayilanDepoHelper.setSecilenId(1);

    login('firma:birinci', 2);
    expect(await VarsayilanDepoHelper.getSecilenId(), isNull);
    expect(await VarsayilanDepoHelper.getCikisId(depolar), isNull);

    login('firma:birinci', 1);
    expect(await VarsayilanDepoHelper.getSecilenId(), 2);
    expect(await VarsayilanDepoHelper.getCikisId(depolar), 1);

    login('firma:ikinci', 1);
    expect(await VarsayilanDepoHelper.getSecilenId(), 1);
  });

  testWidgets('sales invoices can be saved, reopened and deleted offline',
      (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: SatisFaturaListPage()));
      await settle(tester);
      expect(find.text('Çevrim dışısınız.'), findsOneWidget);
      await tester.tap(find.text('Yeni Fatura'));
      await settle(tester);
      expect(find.text('Geçici No'), findsOneWidget);
      final number = tester
          .widgetList<TextFormField>(find.byType(TextFormField))
          .map((field) => field.controller?.text ?? '')
          .singleWhere((value) => value.startsWith('Y-'));

      Future<void> save() async {
        await tester.tap(find.text('Kaydet'));
        await settle(tester);
        await tester.runAsync(() async {
          await tester.tap(find.descendant(
              of: find.byType(AlertDialog), matching: find.text('Kaydet')));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await settle(tester);
      }

      await save();
      expect(find.text('Çevrim dışı taslak'), findsOneWidget);
      expect(find.text(number), findsOneWidget);
      final first =
          offline.getLocalDocuments(SatisFaturaOfflineService.queueType).single;
      await tester.tap(find.text(number));
      await settle(tester);
      expect(find.text('Fatura Düzenle'), findsOneWidget);
      await save();
      expect(
          offline
              .getLocalDocuments(SatisFaturaOfflineService.queueType)
              .single
              .localId,
          first.localId);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Yerel fatura işlemleri'));
      });
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Sil'));
      });
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Sil'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await settle(tester);
      expect(find.text(number), findsNothing);
      expect(offline.getLocalDocuments(SatisFaturaOfflineService.queueType),
          isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((request) {
              fail('Çevrim dışı ekranda ağ isteği yapıldı: ${request.url}');
            }));
  });

  testWidgets('prints a saved local sales invoice without ERP access',
      (tester) async {
    final date = DateTime.now().subtract(const Duration(days: 150));
    final settings = YaziciSablonService.instance;
    await settings.setFaturaFisBoslugu(ust: true, satir: 2);
    await settings.setFaturaFisBoslugu(ust: false, satir: 0);
    await tester.runAsync(() => offline.enqueue(
        SatisFaturaOfflineService.queueType,
        {
          'header': {
            'belgeno': 'Y-TEST-PRINT',
            'cariid': 12,
            'dovizid': 1,
            'tarih': date.toIso8601String(),
          },
          'eskiBakiye': -100.0,
          'bakiyeCariId': 12,
          'cari': {'Id': 12, 'Ad': 'TEST CARI'},
          'kalemler': [
            {
              'stokid': 1,
              'miktar': 48.012,
              'olcubrid': 2,
              'Olcubr': {'Id': 2, 'Ad': 'kg'},
              'barkodAdedi': 8,
              'fiyat': 15,
              'bruttutar': 720.18,
              'Stok': {'Id': 1, 'Kod': '28003', 'Ad': 'TEST URUN'},
            },
          ],
        },
        draft: true));
    final item =
        offline.getLocalDocuments(SatisFaturaOfflineService.queueType).single;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('groons.web.app/print');
    final jobs = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'connectionstatus') return true;
      expect(call.method, 'writebytes');
      jobs.add(latin1.decode(List<int>.from(call.arguments as List)));
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: SatisFaturaListPage()));
      await settle(tester);
      expect(find.text('Y-TEST-PRINT'), findsNothing);
      await tester.tap(find.byTooltip('Filtreler'));
      await settle(tester);
      await tester.ensureVisible(find.text('Tüm tarihler'));
      await settle(tester);
      await tester.tap(find.text('Tüm tarihler'));
      await settle(tester);
      await tester.tap(find.text('Uygula'));
      await settle(tester);
      await tester.tap(find.text('Y-TEST-PRINT'));
      await settle(tester);
      await tester.tap(find.text('Kaydet'));
      await settle(tester);
      expect(offline.getLocalDocuments(SatisFaturaOfflineService.queueType)
          .single.localId, item.localId);
      await tester.tap(find.text('Yazdır'));
      await settle(tester);
      expect(find.text('Satış Faturası Önizleme'), findsOneWidget);
      expect(jobs, isEmpty);
      final preview = tester.widget<Text>(find.textContaining('TEST URUN')).data!;
      expect(preview, startsWith('\n\n'));
      expect(preview, isNot(endsWith('\n')));
      expect(preview, contains('28003 - TEST URUN'));
      expect(preview, contains(DateFormat('dd.MM.yyyy').format(date)));
      expect(preview, contains('48,012 kg'));
      expect(preview, contains(RegExp(r'Toplam Koli +8')));
      expect(preview, contains(RegExp(r'Eski Bakiye +100,00 TL A')));
      expect(preview, contains(RegExp(r'Yeni Bakiye +620,18 TL B')));
      expect(preview, isNot(contains('TASLAK')));
      expect(preview, isNot(contains('Basım')));
      await tester.tap(find.text('Yazdır'));
      await settle(tester);
      expect(jobs.single, contains('Y-TEST-PRINT'));
      expect(jobs.single, contains('TEST CARI'));
      expect(jobs.single, contains('28003 - TEST URUN'));
      expect(jobs.single, contains('48,012 kg'));
      expect(jobs.single, contains('Toplam Koli'));
      expect(jobs.single, isNot(contains('TASLAK')));
      await tester.runAsync(() async {
        await tester.tap(find.text('Kaydet'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await settle(tester);
      expect(find.text('Y-TEST-PRINT'), findsOneWidget);
      final saved =
          offline.getLocalDocuments(SatisFaturaOfflineService.queueType).single;
      expect(saved.localId, item.localId);
      expect((saved.payload['kalemler'] as List).single['paketadedi'], 8);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((request) {
              fail('Yerel fiş yazdırılırken ağ isteği yapıldı: ${request.url}');
            }));
    await tester.runAsync(() => offline.deleteItem(item.localId));
  });

  test('sales line rejection exposes only the price validation message',
      () async {
    final session = AuthorizationSession.instance;
    session.activate(
      [{'Subeid': 1, 'Modulaltid': 301, 'Ekleme': true}],
      branch: 1,
      company: 1,
      environment: ApiConfig.serverType.name,
      account: 'price-test',
    );
    const message =
        '28003 stokunun satış birim fiyatı 190,00 maksimum fiyatından yüksek olamaz.';
    await http.runWithClient(() async {
      await expectLater(
        FaturaService().saveRowSingle('offline-test', FaturahareketDto()),
        throwsA(isA<FaturaKalemKayitHatasi>()
            .having((error) => error.toString(), 'mesaj', message)),
      );
    }, () => MockClient((request) async {
      expect(request.url.path, endsWith('/Faturahareket/SaveSingle'));
      return http.Response.bytes(
        utf8.encode(jsonEncode({'Data': null, 'Errors': [message]})),
        400,
      );
    }));
  });

  test('spaces out sales line requests even after a rejected line', () async {
    AuthorizationSession.instance.activate(
      [{'Subeid': 1, 'Modulaltid': 301, 'Ekleme': true}],
      branch: 1,
      company: 1,
      environment: ApiConfig.serverType.name,
      account: 'paced-sales',
    );
    final timer = Stopwatch()..start();
    final requests = <int>[];
    Duration? lastResponse;
    await http.runWithClient(() async {
      final first = FaturaService().saveRowSingle(
          'offline-test', FaturahareketDto()..stokid = 1);
      final rejected = expectLater(first, throwsA(isA<FaturaKalemKayitHatasi>()));
      final second = FaturaService().saveRowSingle(
          'offline-test', FaturahareketDto()..stokid = 2);
      final third = FaturaService().saveRowSingle(
          'offline-test', FaturahareketDto()..stokid = 3);
      await Future.wait([
        rejected,
        expectLater(second, completion('2')),
        expectLater(third, completion('3')),
      ]);
    }, () => MockClient((request) async {
      final stok = jsonDecode(request.body)['stokid'] as int;
      if (lastResponse != null) {
        expect(timer.elapsed - lastResponse!,
            greaterThanOrEqualTo(const Duration(milliseconds: 690)));
      }
      requests.add(stok);
      lastResponse = timer.elapsed;
      if (stok == 1) {
        return http.Response.bytes(
            utf8.encode('{"Errors":["Fiyat hatası"]}'), 400);
      }
      return http.Response(jsonEncode({'Data': stok}), 201);
    }));
    expect(requests, [1, 2, 3]);
  });

  test('queued sales invoice obtains its number and sends all lines together',
      () async {
    await offline.clearSent();
    await offline.enqueue(SatisFaturaOfflineService.queueType, {
      'header': {
        'belgeno': 'Y-TEST',
        'belgeyil': 2026,
        'cariid': 12,
      },
      'kalemler': [
        {
          'stokid': 1,
          'miktar': 48.012,
          'barkodAdedi': 8,
          'kdvorani': 0.2,
          'Stok': {'Ad': 'Tavuk'},
          'faturaid': 'discard',
        }
      ],
    });
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      offline.isOnline.value = true;
      await offline.syncAll();
    },
        () => MockClient((request) async {
              requests.add(request);
              final path = request.url.path;
              if (path.contains('/Belgeseri/')) {
                return http.Response(
                    '{"Data":[{"Seri":"SFT","Ebelgetip":2}]}', 200);
              }
              if (path.endsWith('/Fatura/GetNewFaturaNo/SFT/2026')) {
                return http.Response('{"Data":"000000021"}', 200);
              }
              if (path.endsWith('/Fatura/SaveWithItems')) {
                final body = jsonDecode(request.body) as Map;
                expect(body['gibbelgeno'], 'SFT2026000000021');
                expect(body['belgeno'], '000000021');
                expect(body['ebelgetip'], 2);
                expect(body['faturahareket'], [
                  {'stokid': 1, 'miktar': 48.012, 'kdvorani': 0.2, 'paketadedi': 8}
                ]);
                return http.Response('{"Data":"server-invoice"}', 201);
              }
              fail('Beklenmeyen istek: ${request.url}');
            }));
    expect(requests.where((request) => request.method == 'POST'), hasLength(1));
    expect(offline.getLocalDocuments(SatisFaturaOfflineService.queueType),
        isEmpty);
    expect(offline.getAll().single.status, 'sent');
    expect(await SatisFaturaFisHelper.koliAdetleri('server-invoice'), {1: 8});
    await offline.clearSent();
  });

  test('DAT waits while being edited and sends a complete document together',
      () async {
    final dat = {
      'belgeno': 'Y-TEST',
      'belgeyil': 2026,
      'subeid': 1,
      'gidecegisubeid': 2,
    };
    await offline.enqueue('dat_full', {
      'dat': dat,
      'kalemler': [
        {'datid': '', 'stokid': 1, 'olcubrid': 4, 'miktar': 3}
      ],
    });
    final localId = offline.getLocalDatDocuments().single.localId;
    expect(offline.startDatEdit(localId), isTrue);
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      offline.isOnline.value = true;
      await offline.syncAll();
      expect(requests, isEmpty);
      offline.isOnline.value = false;
      await offline.updateQueueItem(localId, {
        'dat': {...dat, 'aciklama': 'Düzenlenen kayıt'},
        'aracYukleme': true,
        'kalemler': [
          {
            'datid': '',
            'stokid': 1,
            'olcubrid': 4,
            'miktar': 5,
            'barkodAdedi': 3
          }
        ],
      });
      final sent = Completer<void>();
      void checkSent() {
        if (!sent.isCompleted && offline.getAll().single.status == 'sent') {
          sent.complete();
        }
      }

      offline.datQueueChanges.addListener(checkSent);
      try {
        offline.isOnline.value = true;
        offline.endDatEdit(localId);
        await sent.future.timeout(const Duration(seconds: 3));
      } finally {
        offline.datQueueChanges.removeListener(checkSent);
      }
    },
        () => MockClient((request) async {
              requests.add(request);
              final path = request.url.path;
              if (path.contains('/Belgeseri/')) {
                return http.Response('{"Data":[{"Seri":"DPO"}]}', 200);
              }
              if (path.endsWith('/GetNewDatNo/DPO/2026')) {
                return http.Response('{"Data":"000000021"}', 200);
              }
              if (path.endsWith('/Dat/SaveWithItems')) {
                final data = jsonDecode(request.body) as Map;
                expect(data['belgeno'], '000000021');
                expect(data['belgeseri'], 'DPO');
                expect(data['aciklama'], '[Araç Yükle] Düzenlenen kayıt');
                expect(data['dathareket'], [
                  {
                    'stokid': 1,
                    'olcubrid': 4,
                    'miktar': 5,
                    'paketadedi': 3,
                    'cikacagisubeid': 1,
                    'gidecegisubeid': 2
                  }
                ]);
                return http.Response('{"Data":"server-id"}', 201);
              }
              fail('Beklenmeyen istek: ${request.url}');
            }));
    expect(requests.where((request) => request.method == 'POST'), hasLength(1));
    expect(offline.getLocalDatDocuments(), isEmpty);
    expect(offline.getAll().single.status, 'sent');
    expect(await AracYuklemeBarkodAdedi.oku('server-id'), {1: 3});
  });
}
