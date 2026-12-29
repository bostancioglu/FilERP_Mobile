import 'dart:convert';
import 'dart:io';

import 'package:FilERP/services/cache/list_cache_service.dart';
import 'package:FilERP/services/finans/tahsilat_service.dart';
import 'package:FilERP/services/finans/negotiable_collection_service.dart';
import 'package:FilERP/services/offline/offline_service.dart';
import 'package:FilERP/services/rapor/tahsilat_rapor_service.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/pages/finans/tahsilat/tahsilat_ekle_page.dart';
import 'package:FilERP/pages/finans/tahsilat/tahsilat_liste_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'permission_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const token = 'tahsilat-test';
  const documentId = '24bf3724-f02f-4709-9395-849992540e15';
  final offline = OfflineService.instance;
  final service = TahsilatService();
  late Directory storage;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    storage = await Directory.systemTemp.createTemp('tahsilat_offline_test_');
    Hive.init(storage.path);
    await ListCacheService.instance.init();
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
    SharedPreferences.setMockInitialValues(
        {'token_final': token, 'sube_id': 1});
    grantAdministratorFixture(token: token);
    offline.isOnline.value = false;
    for (final item in service.queuedItems().values) {
      await offline.deleteItem(item.localId);
    }
  });

  tearDownAll(() async {
    offline.dispose();
    await Hive.close();
    await storage.delete(recursive: true);
  });

  Future<void> queue(double amount, {OfflineQueueItem? previous, DateTime? date}) async {
    final body = {
      'Belgeyil': 2026,
      'Tarih': (date ?? DateTime.now()).toIso8601String(),
      'Plasiyerid': 6,
      'Islembelgeid': documentId,
      'Tahsilattutari': amount,
    };
    await service.queueRecord(
      body: body,
      record: {...body, 'Belgeserino': 'GÇ-123'},
      update: false,
      previous: previous,
    );
  }

  test('offline totals include only the current user’s pending collection',
      () async {
    await queue(120);
    final auth = AuthorizationSession.instance;
    auth.activate(const [],
        branch: 1,
        company: 1,
        environment: ApiConfig.serverType.name,
        account: 'other');
    final date = DateTime.now();
    const report = TahsilatRaporService();
    final otherRows = await report.documents(token, start: date, end: date);
    expect(otherRows, isEmpty);
    grantAdministratorFixture(token: token);
    final rows =
        await report.documents(token, start: date, end: date, salespersonId: 6);
    expect(rows.single.Tahsilattutari, 120);
    expect(TahsilatRaporService.total(rows, []), 120);
    await offline.deleteItem(service.queuedItems().values.single.localId);
    expect(await report.documents(token, start: date, end: date), isEmpty);
  });

  test('reports completed cheque and note collections for their salesperson',
      () async {
    final encoded = base64Url.encode(utf8.encode('{"G127-134H-4323":17}'));
    final reportToken = 'fixture.$encoded.signature';
    grantAdministratorFixture(token: reportToken);
    SharedPreferences.setMockInitialValues({'token_final': reportToken});
    offline.isOnline.value = true;
    final date = DateTime.now();
    await http.runWithClient(() async {
      final rows = await const TahsilatRaporService().documents(
        reportToken,
        start: date,
        end: date,
        salespersonId: 6,
      );
      expect(rows.map((row) => row.Tip), unorderedEquals([4, 5]));
      expect(TahsilatRaporService.total(rows, []), 250);
    },
        () => MockClient((request) async {
              final route = request.url.pathSegments.last;
              final kind = NegotiableCollection.values
                  .where((kind) => kind.endpoint == route && !kind.portfolio)
                  .firstOrNull;
              Map<String, dynamic> line(int salesperson, int amount) => {
                    kind!.instrumentField: {
                      'Plasiyerid': salesperson,
                      'Tutar': amount
                    },
                  };
              return http.Response(
                  jsonEncode({
                    'Data': [
                      if (kind != null) ...[
                        {
                          'Id': 'own-$route',
                          'Belgedurum': 1,
                          'Tarih': date.toIso8601String(),
                          'Kayityapankulid': 17,
                          kind.lineField: [line(6, 125), line(7, 999)],
                        },
                        {
                          'Id': 'other-$route',
                          'Belgedurum': 1,
                          'Tarih': date.toIso8601String(),
                          'Kayityapankulid': 18,
                          kind.lineField: [line(6, 999)],
                        },
                      ],
                    ],
                  }),
                  200);
            }));
  });

  test('offline instrument selection reuses only the current bank and owner',
      () async {
    final claims = base64Url.encode(utf8.encode('{"G127-134H-4323":17}'));
    final sessionToken = 'fixture.$claims.signature';
    grantAdministratorFixture(token: sessionToken);
    const collection = NegotiableCollectionService(NegotiableCollection.cheque);
    var requests = 0;
    await http.runWithClient(() async {
      offline.isOnline.value = true;
      expect((await collection.available(sessionToken, 4)).single['Id'], 'own');
      offline.isOnline.value = false;
      expect((await collection.available(sessionToken, 4)).single['Id'], 'own');
      expect(await collection.available(sessionToken, 5), isEmpty);
      expect(requests, 1);
    },
        () => MockClient((request) async {
              requests++;
              expect(jsonDecode(request.body)['Cirobankaid'], 4);
              return http.Response(
                  '{"Data":[{"Id":"own","Kayityapankulid":17},{"Id":"another","Kayityapankulid":18}]}',
                  200);
            }));
  });

  for (final kind in NegotiableCollection.values) {
    test(
        '${kind.name} saves offline and completes without recreating the bordro',
        () async {
      final collection = NegotiableCollectionService(kind);
      final date = DateTime.now();
      final header = {
        'Belgeseri': 'THS',
        'Belgeyil': 2026,
        'Belgeserino': 'GÇ-123',
        'Tarih': date.toIso8601String()
      };
      final lines = [
        {
          kind.instrumentIdField: 'evrak-1',
          kind.instrumentField: {'Plasiyerid': 6, 'Tutar': 85},
          if (kind.portfolio) 'Tutar': 85,
        }
      ];
      await collection.save(header, lines);
      await expectLater(collection.save(header, lines), throwsStateError);
      final report =
          await collection.report(token, date, date, salespersonId: 6);
      expect(report.single.Tahsilattutari, 85);
      expect(report.single.Tip, kind.isCheque ? 4 : 5);
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        offline.isOnline.value = true;
        await offline.syncAll();
        expect(collection.pendingItems, isEmpty);
      },
          () => MockClient((request) async {
                requests.add(request);
                if (request.method == 'GET') {
                  return http.Response('{"Data":"000000123"}', 200);
                }
                if (request.method == 'PUT') return http.Response('', 204);
                return http.Response(
                    kind.portfolio
                        ? '{"Data":"remote"}'
                        : '{"Data":{"Id":"remote"}}',
                    201);
              }));
      expect(requests.last.url.path, endsWith('/Complete/remote'));
      final post =
          requests.where((request) => request.method == 'POST').toList();
      expect(post, hasLength(kind.portfolio ? 2 : 1));
      final body = jsonDecode(post.first.body) as Map;
      expect(body['Belgeserino'], 'THS2026000000123');
      final line = kind.portfolio
          ? jsonDecode(post.last.body) as Map
          : (body[kind.lineField] as List).single as Map;
      expect(line[kind.instrumentIdField], 'evrak-1');
      expect(line.containsKey(kind.instrumentField), isFalse);
      if (kind.portfolio) expect(line[kind.headerIdField], 'remote');
    });
  }

  test('offline receipt can be reopened, changed and removed locally',
      () async {
    await queue(120);
    final entry = service.queuedItems(documentId: documentId).entries.single;
    expect(service.queuedItems(documentId: 'different'), isEmpty);
    expect(service.queuedRecord(entry.key, entry.value).Belgeserino, 'GÇ-123');
    expect(
        offline.startDocumentEdit(
            TahsilatService.queueType, entry.value.localId),
        isTrue);
    await queue(150, previous: entry.value);
    offline.endDocumentEdit(entry.value.localId);
    final updated = service.queuedItems().entries.single;
    expect(updated.key, entry.key);
    expect(
        service.queuedRecord(updated.key, updated.value).Tahsilattutari, 150);
    await offline.deleteItem(entry.value.localId);
    expect(service.queuedItems(), isEmpty);
  });

  testWidgets('tahsilat tarih aralığı çevrim dışı kayıtlara da uygulanır', (tester) async {
    await tester.runAsync(() => queue(120, date: DateTime.now().subtract(const Duration(days: 150))));
    await tester.pumpWidget(const MaterialApp(
      home: TahsilatListePage(
        kaynakBelge: TahsilatKaynakBelge(
          belgeId: documentId,
          belgeturu: 3,
          cariid: 4,
          dovizid: 1,
          projeid: 2,
          plasiyerid: 3,
          toplamTutar: 250,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gönderim bekliyor'), findsNothing);
    expect(find.textContaining('Toplam 0,00'), findsOneWidget);
    expect(find.text('130,00'), findsOneWidget);
    await tester.tap(find.byTooltip('Filtreler'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Son 3 ay')).selected, isTrue);
    for (final label in ['Tüm tarihler', 'Uygula']) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Gönderim bekliyor'), findsOneWidget);
    expect(find.textContaining('Toplam 120'), findsOneWidget);
    expect(find.text('130,00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('creates a linked cash receipt from cached choices in the UI',
      (tester) async {
    final cache = ListCacheService.instance;
    await tester.runAsync(() async {
      await cache.save('cari_list', [
        {'Id': 4, 'Ad': 'Örnek Cari'}
      ]);
      await cache.save('dat_lookup:Doviz', [
        {'Id': 1, 'Birim': 'TL'}
      ]);
      await cache.save('dat_lookup:Proje/AllWithoutAuth', [
        {'Id': 2, 'Ad': 'Merkez'}
      ]);
      await cache.save('dat_lookup:Plasiyer/AllWithoutAuth', [
        {'Id': 3, 'Adsoyad': 'Örnek Plasiyer'}
      ]);
      await cache.save('dat_lookup:Kasa/AllWithoutAuth', [
        {'Id': 5, 'Ad': 'Nakit Kasa'}
      ]);
    });
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
        home: TahsilatListePage(
          kaynakBelge: TahsilatKaynakBelge(
            belgeId: documentId,
            belgeturu: 3,
            cariid: 4,
            dovizid: 1,
            projeid: 2,
            plasiyerid: 3,
            toplamTutar: 250,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yeni Tahsilat'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widgetList<TextFormField>(find.byType(TextFormField))
              .any((field) => field.controller?.text.startsWith('GÇ-') == true),
          isTrue);
      await tester.tap(find.text('Sonraki'));
      await tester.pumpAndSettle();
      final amount = find.widgetWithText(TextFormField, 'Tutar');
      await tester.ensureVisible(amount);
      await tester.enterText(amount, '125');
      await tester.tap(find.text('Sonraki'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Kaydet'));
        await Future<void>.delayed(const Duration(milliseconds: 2400));
      });
      await tester.pumpAndSettle();
      expect(find.text('Yeni Tahsilat'), findsOneWidget);
      expect(find.textContaining('Gönderim bekliyor'), findsOneWidget);
      expect(
          service
              .queuedItems(documentId: documentId)
              .values
              .single
              .payload['body']['Tahsilattutari'],
          125);
      expect(requests, isEmpty);
    },
        () => MockClient((request) async {
              requests.add(request);
              return http.Response('', 500);
            }));
  });

  test(
      'sync asks the server for a series and number and preserves the invoice link',
      () async {
    await queue(120);
    final posts = <Map<String, dynamic>>[];
    await http.runWithClient(() async {
      offline.isOnline.value = true;
      await offline.syncAll();
      expect(service.queuedItems(), isEmpty);
      expect(posts.single['Belgeno'], '000000021');
      expect(posts.single['Belgeserino'], 'THS2026000000021');
      expect(posts.single['Islembelgeid'], documentId);
    },
        () => MockClient((request) async {
              if (request.method == 'POST') {
                posts.add(jsonDecode(request.body) as Map<String, dynamic>);
                return http.Response('{"Data":"remote-id"}', 201);
              }
              if (request.url.path.contains('/Belgeseri/')) {
                return http.Response('{"Data":[{"Seri":"THS"}]}', 200);
              }
              expect(request.url.path, endsWith('/GetNewTahsilatNo/THS/2026'));
              return http.Response('{"Data":"000000021"}', 200);
            }));
  });

  test('a lost POST response never triggers a second financial entry',
      () async {
    await queue(125);
    var posts = 0;
    await http.runWithClient(() async {
      offline.isOnline.value = true;
      await offline.syncAll();
      final failed = service.queuedItems().values.single;
      expect(failed.status, 'error');
      expect(
          failed.errorMessage, contains(TahsilatService.confirmationRequired));
      await offline.retryItem(failed.localId);
      await offline.syncAll();
      expect(posts, 1);
    },
        () => MockClient((request) async {
              if (request.method == 'POST') {
                posts++;
                throw http.ClientException('response lost');
              }
              return request.url.path.contains('/Belgeseri/')
                  ? http.Response('{"Data":[{"Seri":"THS"}]}', 200)
                  : http.Response('{"Data":"000000022"}', 200);
            }));
  });
}
