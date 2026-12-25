import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:FilERP/pages/irsaliye/Alis/alisirsaliye_ekle_page.dart';
import 'package:FilERP/services/cache/list_cache_service.dart';
import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/theme/erp_motion.dart';
import 'package:FilERP/theme/theme_controller.dart';
import 'package:FilERP/widgets/erp_save_progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_period_test.dart' show frame;

const documentId = '11111111-1111-1111-1111-111111111111';

/// The painted shape inside the save button.
Finder get shape => find.descendant(
    of: find.byType(ErpSaveButton),
    matching: find.byWidgetPredicate(
        (w) => w is AnimatedContainer && w.clipBehavior == Clip.antiAlias));
Finder inButton(Finder f) =>
    find.descendant(of: find.byType(ErpSaveButton), matching: f);

void main() {
  late Directory cache;
  setUpAll(() async {
    cache = await Directory.systemTemp.createTemp('filerp_save_button_');
    Hive.init(cache.path);
    await ListCacheService.instance.init();
    for (final e in {
      'Roboto': 'assets/fonts/Roboto-Regular.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf'
    }.entries) {
      await (FontLoader(e.key)..addFont(rootBundle.load(e.value))).load();
    }
  });
  tearDownAll(() async {
    await Hive.close();
    await cache.delete(recursive: true);
  });

  for (final design in ErpDesign.values) {
    for (final reduced in [false, true]) {
      testWidgets('${design.name} reduced=$reduced: shrinks, waits, confirms',
          (tester) async {
        final semantics = tester.ensureSemantics();
        final key = GlobalKey<ErpSaveButtonState>();
        var taps = 0;
        late ErpSaveProgress progress;
        Widget app(bool shown) => MaterialApp(
            theme: AppTheme.build(Brightness.light, design: design),
            builder: (context, child) => MediaQuery(
                data:
                    MediaQuery.of(context).copyWith(disableAnimations: reduced),
                child: child!),
            home: Builder(
                builder: (context) => Scaffold(
                    body: Center(
                        child: !shown
                            ? const SizedBox.shrink()
                            : SizedBox(
                                width: 320,
                                height: 44,
                                child: ErpSaveButton(
                                    key: key,
                                    child: FilledButton.icon(
                                        onPressed: () {
                                          taps++;
                                          progress = ErpSaveProgress(context,
                                              button: key);
                                        },
                                        icon: const Icon(Icons.save_outlined),
                                        label: const Text('Kaydet'))))))));
        await tester.pumpWidget(app(true));
        final button = find.byType(FilledButton);
        expect(tester.getSize(button), const Size(320, 44));

        await tester.tap(find.text('Kaydet'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump(const Duration(milliseconds: 320));
        expect(tester.getSize(shape).width, reduced ? 320 : 44);
        expect(find.bySemanticsLabel('Kaydediliyor...'), findsOneWidget);
        // Locked: neither a second tap nor back gets through.
        await tester.tapAt(tester.getCenter(find.byType(ErpSaveButton)));
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(taps, 1);
        expect(inButton(find.byType(ErpCheck)), findsNothing);

        await tester.pump(ErpSaveButtonState.slowAfter);
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.getSize(shape).width, 320);
        expect(inButton(find.text('Kaydediliyor...')), findsOneWidget);

        // A failure gives the button back.
        progress.close();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(inButton(find.text('Kaydediliyor...')), findsNothing);
        await tester.tap(find.text('Kaydet'));
        expect(taps, 2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));

        unawaited(progress.finish(finalSave: true));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(inButton(find.byType(ErpCheck)), findsOneWidget);
        expect(inButton(find.text('Kaydedildi')), findsOneWidget);
        expect(tester.getSize(shape).width, 320);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 300));
        // Still green, and a late tap does not save again.
        expect(inButton(find.text('Kaydedildi')), findsOneWidget);
        await tester.tapAt(tester.getCenter(find.byType(ErpSaveButton)));
        expect(taps, 2);

        // The button may leave the page while the request is running.
        progress.close();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('Kaydet'));
        await tester.pump();
        await tester.pumpWidget(app(false));
        progress.close();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(find.byType(ModalBarrier), findsOneWidget); // the page's own
        semantics.dispose();
      });
    }
  }

  testWidgets('Ayarlar > Animasyonlar kapatılınca buton daralmaz',
      (tester) async {
    addTearDown(() => animationsEnabled.value = true);
    final key = GlobalKey<ErpSaveButtonState>();
    late BuildContext page;
    // Aynı sarmalayıcı main.dart içinde bütün uygulamayı sarar.
    await tester.pumpWidget(ValueListenableBuilder(
        valueListenable: animationsEnabled,
        builder: (_, __, ___) => MaterialApp(
            theme: AppTheme.build(Brightness.light, design: ErpDesign.classic),
            builder: ErpMotion.applyPreference,
            home: Scaffold(
                body: Center(
                    child: SizedBox(
                        width: 320,
                        height: 44,
                        child: Builder(builder: (context) {
                          page = context;
                          return ErpSaveButton(
                              key: key,
                              child: FilledButton(
                                  onPressed: () {},
                                  child: const Text('Kaydet')));
                        })))))));
    for (final enabled in [true, false, true]) {
      animationsEnabled.value = enabled;
      await tester.pumpAndSettle();
      final progress = ErpSaveProgress(page, button: key);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 320));
      expect(tester.getSize(shape).width, enabled ? 44 : 320);
      expect(inButton(find.byType(CircularProgressIndicator)),
          enabled ? findsOneWidget : findsNothing);
      progress.close();
      await tester.pumpAndSettle();
    }
  });

  for (final outcome in ['saved', 'save fails', 'completion fails']) {
    testWidgets('waybill page, complete document: $outcome', (tester) async {
      SharedPreferences.setMockInitialValues(
          {'token_final': 'fixture', 'sube_id': 1});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final boundary = GlobalKey();
      final record = outcome == 'saved';
      final writes = <String>[];
      var answer = Completer<http.Response>();
      Future<void> settle() async {
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await http.runWithClient(() async {
        // The list cache writes to disk, which needs real time.
        await tester.runAsync(() async {
          await tester.pumpWidget(RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme:
                      AppTheme.build(Brightness.light, design: ErpDesign.atlas),
                  initialRoute: '/edit',
                  routes: {
                    '/': (_) => const Scaffold(body: Text('Liste')),
                    '/edit': (_) =>
                        const AlisIrsaliyeEklePage(irsaliyeId: documentId),
                  })));
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await settle();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Özet'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kaydet').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Belgeyi Tamamla'));
        await tester.pump();
        for (var i = 0; i < 7; i++) {
          await tester.pump(const Duration(milliseconds: 60));
          if (record) await frame(tester, boundary, 'save-$i');
        }
        await settle();
        expect(writes, hasLength(1));
        expect(writes.single, endsWith('/UpdateSingle'));
        expect(tester.getSize(shape).width, tester.getSize(shape).height);
        if (record) await frame(tester, boundary, 'save-busy');

        final first = answer;
        answer = Completer();
        first.complete(http.Response('', outcome == 'save fails' ? 500 : 204));
        await settle();
        if (outcome == 'save fails') {
          await settle();
          // The status must not be sent after a failed save.
          expect(writes, hasLength(1));
        } else {
          expect(writes, hasLength(2));
          expect(inButton(find.byType(ErpCheck)), findsNothing);
          answer.complete(
              http.Response('', outcome == 'completion fails' ? 500 : 204));
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump();
        }
        if (outcome == 'saved') {
          for (var i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 80));
            await frame(tester, boundary, 'saved-$i');
          }
          expect(inButton(find.text('Tamamlandı')), findsOneWidget);
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 80));
            await frame(tester, boundary, 'leave-$i');
          }
          await tester.pumpAndSettle();
          expect(find.text('Liste'), findsOneWidget);
        } else {
          await settle();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.byType(AlisIrsaliyeEklePage), findsOneWidget);
          expect(inButton(find.byType(ErpCheck)), findsNothing);
          expect(
              inButton(find.byType(CircularProgressIndicator)), findsNothing);
          // Usable again.
          await tester.tap(find.text('Kaydet').last);
          await tester.pumpAndSettle();
          expect(find.text('Belgeyi Tamamla'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
          () => MockClient((request) async {
                final path = request.url.path;
                if (request.method != 'GET') {
                  writes.add(path);
                  return answer.future;
                }
                Object data = [];
                const customer = {'Id': 1, 'Ad': 'Test Müşterisi', 'Kod': 'C1'};
                if (path.endsWith('/Cari')) data = [customer];
                if (path.endsWith('/Doviz')) {
                  data = [
                    {'Id': 1, 'Ad': 'Türk Lirası', 'Birim': 'TRY'}
                  ];
                }
                if (path.contains('IrsaliyeFull')) {
                  data = {
                    'Id': documentId,
                    'Cariid': 1,
                    'Cari': customer,
                    'Belgedurum': 0,
                    'Belgeseri': 'TEST',
                    'Belgeyil': 2026,
                    'Belgeno': '1',
                    'Kdvdahil': false,
                    'Tarih': '2026-11-06',
                    'Belgetipi': 1,
                    'Dovizid': 1,
                    'Kur': 1,
                    'Irsaliyehareket': [
                      {
                        'Id': 21,
                        'Stokid': 1,
                        'Stok': {'Id': 1, 'Ad': 'Ürün', 'Kod': 'ST.001'},
                        'Olcubrcarpim': 1,
                        'Miktar': 10,
                        'Fiyat': 100,
                        'Kdvorani': 20,
                        'Tutar': 1200
                      }
                    ]
                  };
                }
                return http.Response(jsonEncode({'Data': data}), 200, headers: {
                  'content-type': 'application/json; charset=utf-8'
                });
              }));
    });
  }
}
