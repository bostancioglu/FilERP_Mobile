import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/pages/ana_sayfa_yeni_tasarim_page.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/theme/theme_controller.dart';
import 'package:FilERP/widgets/home_summary_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Writes frames only when HOME_FRAMES names a folder.
Future<void> frame(WidgetTester tester, GlobalKey key, String name) async {
  final folder = Platform.environment['HOME_FRAMES'];
  if (folder == null) return;
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject() as RenderRepaintBoundary)
            .toImage(pixelRatio: 1.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$folder/$name.png').writeAsBytes(data!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    for (final e in {
      'Roboto': 'assets/fonts/Roboto-Regular.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf'
    }.entries) {
      await (FontLoader(e.key)..addFont(rootBundle.load(e.value))).load();
    }
  });

  test('periods start on the day, on Monday and on the first', () {
    final sunday = DateTime(2026, 3, 1, 15);
    expect(HomePeriod.day.start(sunday), DateTime(2026, 3, 1));
    expect(HomePeriod.week.start(sunday), DateTime(2026, 2, 23));
    expect(HomePeriod.month.start(sunday), DateTime(2026, 3, 1));
    expect(
        HomePeriod.week.start(DateTime(2026, 12, 21)), DateTime(2026, 12, 21));
  });

  test('trend runs per invoice in a day and per calendar day otherwise', () {
    final now = DateTime(2026, 12, 23, 18);
    final sales = [
      (date: DateTime(2026, 12, 23, 12), amount: 5.0),
      (date: DateTime(2026, 12, 23, 9), amount: 10.0),
    ];
    expect(homeTrend(HomePeriod.day, now, sales), [0, 10, 15]);
    expect(
        homeTrend(HomePeriod.week, now,
            [...sales, (date: DateTime(2026, 12, 21), amount: 100.0)]),
        [0, 100, 100, 115]);
  });

  for (final design in [ErpDesign.atlas, ErpDesign.pusula, ErpDesign.modern]) {
    testWidgets('${design.name}: period shows its own totals', (tester) async {
      final claims =
          base64Url.encode(utf8.encode(jsonEncode({'G127-134H-4323': '17'})));
      final token = 'header.$claims.signature';
      SharedPreferences.setMockInitialValues({'token_final': token});
      addTearDown(AuthorizationSession.instance.reset);
      AuthorizationSession.instance.activate([
        for (final id in [101, 115, 201, 301, 1025, 5101])
          {'Subeid': 1, 'Modulaltid': id, 'TumunuOkuma': true, 'Ekleme': true}
      ],
          branch: 1,
          company: 1,
          environment: ApiConfig.serverType.name,
          account: 'firma:17',
          token: token);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final now = DateTime.now();
      final today = HomePeriod.day.start(now);
      // Before every period but inside the list the server returns.
      final old = DateTime(now.year, now.month - 2, 10);
      final documents = [
        (today, 1000.0),
        (today.add(const Duration(minutes: 1)), 250.5),
        (HomePeriod.week.start(now), 4000.0),
        (HomePeriod.month.start(now), 20000.0),
        (old, 700000.0),
      ];
      double expected(HomePeriod period) => documents
          .where((d) => !d.$1.isBefore(period.start(now)))
          .fold(0, (sum, d) => sum + d.$2);
      final format = design == ErpDesign.modern
          ? NumberFormat('#,##0.00', 'tr_TR')
          : NumberFormat.currency(
              locale: 'tr_TR', symbol: '₺', decimalDigits: 2);
      Finder total(HomePeriod period) =>
          find.textContaining(format.format(expected(period)));

      var invoiceRequests = 0;
      final boundary = GlobalKey();
      await http.runWithClient(() async {
        await tester.pumpWidget(RepaintBoundary(
            key: boundary,
            child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AppTheme.build(Brightness.light, design: design),
                home: Scaffold(
                    body: AnaSayfaYeniTasarimPage(
                  design: design,
                  kullanici: 'Demo Kullanıcı',
                  firma: 'Örnek Şirket',
                  sube: 'Merkez',
                  aksiyonlar: {
                    for (final name in [
                      'Satış Faturası',
                      'Fatura',
                      'Cari',
                      'Tahsilat',
                      'Stok',
                      'Ayarlar'
                    ])
                      name: () {}
                  },
                )))));
        for (final ms in [0, 60, 90, 120, 180, 300]) {
          await tester.pump(Duration(milliseconds: ms));
          await frame(tester, boundary, '${design.name}-open-$ms');
        }
        await tester.pumpAndSettle();
        await frame(tester, boundary, '${design.name}-settled');
        expect(tester.takeException(), isNull);
        expect(total(HomePeriod.day), findsWidgets);

        final month = find.byKey(const ValueKey('home-period-month'));
        await tester.tap(month);
        await tester.pump();
        // The day total never appears under the new period.
        if (expected(HomePeriod.month) != expected(HomePeriod.day)) {
          expect(total(HomePeriod.day), findsNothing);
        }
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 80));
          await frame(tester, boundary, '${design.name}-month-$i');
        }
        await tester.pumpAndSettle();
        await frame(tester, boundary, '${design.name}-month-settled');
        expect(total(HomePeriod.month), findsWidgets);

        // Leaving a period while it loads must not show its result later.
        await tester.tap(find.byKey(const ValueKey('home-period-week')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('home-period-day')));
        await tester.pumpAndSettle();
        expect(total(HomePeriod.day), findsWidgets);
        final before = invoiceRequests;
        await tester.tap(month);
        await tester.pumpAndSettle();
        expect(total(HomePeriod.month), findsWidgets);
        expect(invoiceRequests, before, reason: 'a loaded period is reused');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
          () => MockClient((request) async {
                final last = request.url.path.split('/').last;
                if (last == 'Fatura') invoiceRequests++;
                final rows = switch (last) {
                  'Fatura' => [
                      for (final (index, d) in documents.indexed)
                        {
                          'Id': 'f$index',
                          'Tarih': d.$1.toIso8601String(),
                          'Kayityapankulid': 17,
                          'Belgedurum': 1,
                          'Geneltoplam': d.$2,
                          'Cari': {'Ad': 'Müşteri ${index + 1}'}
                        }
                    ],
                  'Tahsilat' => [
                      {
                        'Id': 't1',
                        'Tarih': today.toIso8601String(),
                        'Kayityapankulid': 17,
                        'Tip': 3,
                        'Tahsilattutari': 220
                      }
                    ],
                  _ => <Map<String, dynamic>>[],
                };
                return http.Response(jsonEncode({'Data': rows}), 200, headers: {
                  'content-type': 'application/json; charset=utf-8'
                });
              }));
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('reduced motion switches the chart and pill at once',
      (tester) async {
    Widget app(HomePeriod period, List<double> values) => MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Column(children: [
              HomePeriodSwitch(
                  value: period,
                  onChanged: (_) {},
                  foreground: Colors.black,
                  track: Colors.white,
                  pill: Colors.blue,
                  selectedForeground: Colors.white),
              HomeSalesChart(values),
            ])));
    await tester.pumpWidget(app(HomePeriod.day, [0, 1]));
    await tester.pumpWidget(app(HomePeriod.month, [0, 5, 2]));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
