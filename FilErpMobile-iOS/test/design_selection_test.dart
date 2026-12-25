import 'package:FilERP/widgets/home_brand_icon.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/theme/theme_controller.dart';
import 'package:FilERP/pages/ayarlar/tema_secim_page.dart';
import 'package:FilERP/pages/ana_sayfa_yeni_tasarim_page.dart';
import 'package:FilERP/services/cache/list_cache_service.dart';
import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/services/offline/offline_service.dart';
import 'report_center_screens_test.dart' as previews;

void main() {
  late Directory cache;
  setUpAll(() async {
    cache = await Directory.systemTemp.createTemp('design_selection_');
    Hive.init(cache.path);
    SharedPreferences.setMockInitialValues({});
    await ListCacheService.instance.init();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (call) async => call.method == 'check' ? ['none'] : null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
        (_) async => null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('filerp/barcode_device'), (_) async => ['Samsung']);
    await OfflineService.instance.init();
    for (final e in {
      'Roboto': 'assets/fonts/Roboto-Regular.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf'
    }.entries) {
      await (FontLoader(e.key)..addFont(rootBundle.load(e.value))).load();
    }
  });
  tearDownAll(() async {
    OfflineService.instance.dispose();
    await Hive.close();
    await cache.delete(recursive: true);
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({'token_final': 'preview'});
    await ThemeController.load();
  });
  testWidgets('Design and brightness are selected, restored and reversible',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final boundary = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
        key: boundary,
        child: AnimatedBuilder(
            animation: Listenable.merge([designNotifier, themeNotifier]),
            builder: (_, __) => MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.build(Brightness.light,
                      design: designNotifier.value),
                  darkTheme: AppTheme.build(Brightness.dark,
                      design: designNotifier.value),
                  themeMode: themeNotifier.value,
                  home: const TemaSecimPage(),
                ))));
    await tester.tap(find.byKey(const ValueKey('design-modern')));
    await tester.pumpAndSettle();
    expect(designNotifier.value, ErpDesign.modern);
    await tester.ensureVisible(find.text('Koyu'));
    await tester.tap(find.text('Koyu'));
    await tester.pumpAndSettle();
    expect(themeNotifier.value, ThemeMode.dark);
    await previews.captureReport(tester, boundary, 'design_selection_dark');
    designNotifier.value = ErpDesign.classic;
    themeNotifier.value = ThemeMode.light;
    await ThemeController.load();
    expect(designNotifier.value, ErpDesign.modern);
    expect(themeNotifier.value, ThemeMode.dark);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('design-classic')));
    await tester.tap(find.byKey(const ValueKey('design-classic')));
    await tester.pumpAndSettle();
    expect(designNotifier.value, ErpDesign.classic);
    expect(tester.takeException(), isNull);
  });
  testWidgets('adds both vehicle transfers to quick access', (tester) async {
    final session = AuthorizationSession.instance;
    addTearDown(session.reset);
    session.activate(
      [
        {'Subeid': 1, 'Modulaltid': 801, 'TumunuOkuma': true, 'Ekleme': true}
      ],
      branch: 1,
      company: 1,
      environment: ApiConfig.serverType.name,
      account: 'quick-vehicles',
    );
    var opened = '';
    const shortcuts = ['Araç Yükle', 'Araç Boşalt'];

    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
        home: AnaSayfaYeniTasarimPage(
          kullanici: 'AracTest',
          firma: 'Firma',
          sube: 'Merkez',
          aksiyonlar: {
            for (final name in shortcuts) name: () => opened = name,
          },
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('modern-quick-edit')));
      await tester.pumpAndSettle();
      for (final name in shortcuts) {
        await tester.tap(find.widgetWithText(CheckboxListTile, name));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('modern_quick_access_v1_AracTest_layout'),
          ['small:Araç Yükle', 'small:Araç Boşalt']);
      for (final name in shortcuts) {
        await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('modern-quick-list')),
          matching: find.text(name),
        ));
        await tester.pumpAndSettle();
        expect(opened, name);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((_) async => http.Response('{"Data":[]}', 200)));
  });

  testWidgets('Modern lower cards are configured separately from quick access',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'modern_quick_access_v1_demo_layout': ['small:Tahsilat'],
    });
    const shortcuts = ['Fatura', 'Cari', 'Tahsilat'];
    var opened = '';
    final app = MaterialApp(
      home: AnaSayfaYeniTasarimPage(
        kullanici: 'demo',
        firma: 'Firma',
        sube: 'Merkez',
        aksiyonlar: {
          for (final name in shortcuts) name: () => opened = name,
        },
      ),
    );
    await http.runWithClient(() async {
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      final edit = find.byKey(const ValueKey('modern-large-cards-edit'));
      await tester.ensureVisible(edit);
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(find.text('Büyük Kartları Düzenle'), findsOneWidget);
      expect(find.byType(DropdownButton<bool>), findsNothing);
      final tahsilat = find.widgetWithText(CheckboxListTile, 'Tahsilat');
      await tester.ensureVisible(tahsilat);
      await tester.pumpAndSettle();
      await tester.tap(tahsilat);
      await tester.pumpAndSettle();
      for (final title in ['Cari', 'Fatura']) {
        final up = find.byTooltip('$title yukarı taşı');
        await tester.ensureVisible(up);
        await tester.pumpAndSettle();
        await tester.tap(up);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('modern_home_cards_v1_demo_layout'),
          ['large:Fatura', 'large:Cari', 'large:Tahsilat']);
      expect(prefs.getStringList('modern_quick_access_v1_demo_layout'),
          ['small:Tahsilat']);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      final lowerTahsilat =
          find.byKey(const ValueKey('home-large-card-Tahsilat'));
      final lowerCari = find.byKey(const ValueKey('home-large-card-Cari'));
      final lowerFatura = find.byKey(const ValueKey('home-large-card-Fatura'));
      expect(
          tester.getTopLeft(lowerFatura).dy, tester.getTopLeft(lowerCari).dy);
      expect(tester.getTopLeft(lowerFatura).dx,
          lessThan(tester.getTopLeft(lowerCari).dx));
      final pair = find.byKey(const ValueKey('home-card-pair-0'));
      final single = find.byKey(const ValueKey('home-card-pair-1'));
      final quick = find.byKey(const ValueKey('home-quick-frame'));
      expect(find.descendant(of: pair, matching: find.text('Fatura ve Cari')),
          findsOneWidget);
      BoxDecoration frame(Finder panel) =>
          tester.widget<Container>(panel).decoration as BoxDecoration;
      expect(frame(pair).border, isNotNull);
      expect(frame(pair).border, frame(single).border);
      expect(frame(pair).border, frame(quick).border);
      expect(frame(pair).color, frame(single).color);
      final inset = tester.widget<Container>(single).padding!.horizontal +
          frame(single).padding.horizontal;
      expect(tester.getSize(lowerTahsilat).width,
          closeTo(tester.getSize(single).width - inset, .01));
      await tester.ensureVisible(lowerTahsilat);
      await tester.pumpAndSettle();
      await tester.tap(lowerTahsilat);
      expect(opened, 'Tahsilat');
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((_) async => http.Response('{"Data":[]}', 200)));
  });

  for (final brightness in Brightness.values) {
    testWidgets('Modern quick access edits and persists ${brightness.name}',
        (tester) async {
      final selected = [
        'Fatura',
        'Stok',
        'Cari',
        'Teklif',
        'İrsaliye',
        'Sipariş',
        'Ambar G/Ç'
      ];
      SharedPreferences.setMockInitialValues(
          {'modern_quick_access_v1_demo': selected});
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final boundary = GlobalKey();
      var opened = '';
      final app = RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(brightness, design: ErpDesign.modern),
            home: AnaSayfaYeniTasarimPage(
                kullanici: 'demo',
                firma: 'Örnek Şirket',
                sube: 'Merkez',
                aksiyonlar: {
                  for (final title in [
                    ...selected,
                    'Finans',
                    'Depo',
                    'Raporlama'
                  ])
                    title: () => opened = title
                }),
          ));
      await http.runWithClient(() async {
        await tester.runAsync(() async {
          await tester.pumpWidget(app);
          await Future<void>.delayed(const Duration(milliseconds: 1200));
        });
        await tester.pumpAndSettle();
        final fatura = find.byKey(const ValueKey('home-shortcut-Fatura'));
        final stok = find.byKey(const ValueKey('home-shortcut-Stok'));
        expect(
            (tester.getTopLeft(fatura).dy - tester.getTopLeft(stok).dy).abs(),
            lessThan(1));
        await previews.captureReport(
            tester, boundary, 'modern_quick_access_${brightness.name}');
        final last = find.byKey(const ValueKey('home-shortcut-Ambar G/Ç'));
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        await tester.tap(last);
        await tester.pumpAndSettle();
        expect(opened, 'Ambar G/Ç');
        final edit = find.byKey(const ValueKey('modern-quick-edit'));
        await tester.ensureVisible(edit);
        await tester.pumpAndSettle();
        await tester.tap(edit);
        await tester.pumpAndSettle();
        for (final label in ['Stok', 'Finans']) {
          final tile = find.widgetWithText(CheckboxListTile, label);
          await tester.ensureVisible(tile);
          await tester.pumpAndSettle();
          await tester.tap(tile);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Kaydet'));
        await tester.pumpAndSettle();
        final prefs = await SharedPreferences.getInstance();
        final saved =
            prefs.getStringList('modern_quick_access_v1_demo_layout')!;
        expect(saved, contains('small:Finans'));
        expect(saved, isNot(contains('small:Stok')));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() async {
          await tester.pumpWidget(app);
          await Future<void>.delayed(const Duration(milliseconds: 1200));
        });
        await tester.pumpAndSettle();
        expect(stok, findsNothing);
        expect(
            find.byKey(const ValueKey('home-shortcut-Finans')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
          () => MockClient((_) async => http.Response('{"Data":[]}', 200,
              headers: {'content-type': 'application/json; charset=utf-8'})));
    });

    testWidgets('Modern home and filtered module actions ${brightness.name}',
        (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final boundary = GlobalKey();
      var opened = '';
      await http.runWithClient(() async {
        await tester.runAsync(() async {
          await tester.pumpWidget(RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AppTheme.build(brightness, design: ErpDesign.modern),
                home: AnaSayfaYeniTasarimPage(
                    kullanici: 'demo',
                    firma: 'FilERP Ticaret',
                    sube: 'Kars',
                    aksiyonlar: {
                      for (final title in [
                        'Fatura',
                        'Teklif',
                        'Sipariş',
                        'Ayarlar'
                      ])
                        title: () => opened = title
                    }),
              )));
          for (var frame = 0; frame < 10; frame++) {
            await tester.pump();
            await Future<void>.delayed(const Duration(milliseconds: 250));
          }
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(HomeBrandIcon)), const Size.square(28));
        expect(tester.getTopLeft(find.byType(TextField)).dy, 64);
        await previews.captureReport(
            tester, boundary, 'design_modern_home_${brightness.name}');
        for (final title in ['Fatura', 'Teklif', 'Sipariş']) {
          await tester.enterText(find.byType(TextField), title);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(find.text(title).last);
          await tester.tap(find.text(title).last);
          await tester.pumpAndSettle();
          expect(opened, title);
        }
        await tester.tap(find.text('Ayarlar'));
        await tester.pumpAndSettle();
        expect(opened, 'Ayarlar');
      },
          () => MockClient((request) async => http.Response('{"Data":[]}', 200,
              headers: {'content-type': 'application/json'})));
    });
  }
  for (final design in [ErpDesign.atlas, ErpDesign.pusula]) {
    for (final brightness in Brightness.values) {
      testWidgets('${design.title} ${brightness.name} shortcuts and navigation',
          (tester) async {
        final session = AuthorizationSession.instance;
        addTearDown(session.reset);
        session.activate([
          for (final id in [101, 115, 201, 301, 801, 1025, 5101])
            {'Subeid': 1, 'Modulaltid': id, 'TumunuOkuma': true, 'Ekleme': true}
        ],
            branch: 1,
            company: 1,
            environment: ApiConfig.serverType.name,
            account: 'themes');
        final prefsForTest = await SharedPreferences.getInstance();
        final payload =
            base64Url.encode(utf8.encode(jsonEncode({'G127-134H-4323': 42})));
        await prefsForTest.setString('token_final', 'test.$payload.token');
        final now = DateTime.now();
        String time(int hour) =>
            DateTime(now.year, now.month, now.day, hour).toIso8601String();
        await tester.runAsync(() async {
          await ListCacheService.instance.save('dat_lookup:Fatura', [
            for (final hour in [8, 9, 10, 11, 12])
              {
                'Id': 'f$hour',
                'Kayityapankulid': 42,
                'Tarih': time(hour),
                'Belgedurum': 1,
                'Geneltoplam': <int>[8250, 1500, 17250, 13500, 8250][hour - 8],
                'Cari': {'Ad': hour == 12 ? 'Kars Market' : 'Misan Gıda'}
              },
            {
              'Id': 'other',
              'Kayityapankulid': 13,
              'Tarih': time(13),
              'Belgedurum': 1,
              'Geneltoplam': 500
            },
          ]);
          await ListCacheService.instance.save('dat_lookup:Tahsilat', [
            {
              'Id': 't1',
              'Kayityapankulid': 42,
              'Tarih': time(13),
              'Tahsilattutari': 32500,
              'Cari': {'Ad': 'Deniz Gıda'}
            }
          ]);
        });
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(const MaterialApp(home: TemaSecimPage()));
        final tile = find.byKey(ValueKey('design-${design.name}'));
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();
        await ThemeController.setMode(
            brightness == Brightness.light ? ThemeMode.light : ThemeMode.dark);
        designNotifier.value = ErpDesign.classic;
        await ThemeController.load();
        expect(designNotifier.value, design);
        final theme = AppTheme.build(brightness, design: design);
        expect(theme.extension<ErpDesignStyle>()!.design, design);
        var opened = '';
        final boundary = GlobalKey();
        await http.runWithClient(() async {
          await tester.pumpWidget(RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: theme,
                  home: Scaffold(
                      body: AnaSayfaYeniTasarimPage(
                    design: design,
                    kullanici: 'Yunus B',
                    firma: 'Misan Gıda',
                    sube: 'Merkez Şube',
                    aksiyonlar: {
                      for (final title in [
                        'Satış Faturası',
                        'Tahsilat',
                        'Stok',
                        'Fatura',
                        'Cari',
                        'Araç Yükle',
                        'Araç Boşalt',
                        'Stok Sayımı',
                        'Barkod Okut',
                        'Teklif',
                        'Raporlama',
                        'Ayarlar'
                      ])
                        title: () => opened = title
                    },
                  )))));
          if (const bool.fromEnvironment('HOME_PREVIEW') &&
              (design == ErpDesign.atlas) == (brightness == Brightness.light)) {
            tester.view.physicalSize = const Size(390, 854);
            for (var frame = 0; frame < 35; frame++) {
              await tester.pump(const Duration(milliseconds: 40));
              await previews.captureReport(
                  tester, boundary, 'entry_${design.name}_$frame');
            }
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final logo = find.byType(HomeBrandIcon);
          expect(tester.getSize(logo), const Size.square(28));
          expect(tester.getCenter(logo).dy, 30);
          expect(tester.getTopRight(logo).dx,
              lessThan(tester.getTopLeft(find.text('FilERP', findRichText: true).first).dx));
          await tester.runAsync(() async {
            await precacheImage(const ResizeImage(AssetImage('assets/images/logo_filerp.png'), width: 112),tester.element(logo));
          });
          await tester.pumpAndSettle();
          if (design == ErpDesign.atlas) {
            expect(find.text('₺16.250,00'), findsOneWidget);
            tester.view.physicalSize = const Size(390, 854);
            await tester.pumpAndSettle();
          }
          await previews.captureReport(
              tester, boundary, 'home_${design.name}_${brightness.name}');
          expect(find.text('₺48.750,00'), findsOneWidget);
          expect(find.text('₺32.500,00'), findsWidgets);
          final field = design == ErpDesign.pusula;
          final target = field ? 'Barkod Okut' : 'Cari';
          await tester.tap(find.text(target).first);
          expect(opened, target);
          await tester.tap(find.text('İşlemler'));
          await tester.pumpAndSettle();
          expect(find.text('Teklif'), findsNothing);
          await tester
              .tap(find.widgetWithText(ListTile, 'Satış Faturası').last);
          await tester.pumpAndSettle();
          expect(opened, 'Satış Faturası');
          await tester.tap(find.byKey(const ValueKey('workspace-edit')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Kaydet'));
          await tester.pumpAndSettle();
          final prefs = await SharedPreferences.getInstance();
          expect(prefs.getStringList('${design.name}_quick_v1_Yunus B_layout'),
              contains(field ? 'large:Cari' : 'small:Cari'));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        }, () => MockClient((_) async => http.Response('{"Data":[]}', 200)));
      });
    }
  }
}
