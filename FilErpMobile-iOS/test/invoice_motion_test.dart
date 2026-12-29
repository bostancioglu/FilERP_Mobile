import 'dart:convert';

import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/pages/fatura/Satisfaturasi/satisfatura_detay_page.dart';
import 'package:FilERP/pages/fatura/Satisfaturasi/satisfatura_list.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/theme/erp_motion.dart';
import 'package:FilERP/theme/theme_controller.dart';
import 'package:FilERP/widgets/erp_sheet.dart';
import 'package:FilERP/widgets/fatura/fatura_kalem_form_sheet.dart';
import 'package:FilERP/widgets/invoice_modern_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_period_test.dart' show frame;

String signIn() {
  final claims =
      base64Url.encode(utf8.encode(jsonEncode({'G127-134H-4323': '17'})));
  final token = 'header.$claims.signature';
  SharedPreferences.setMockInitialValues({'token_final': token});
  AuthorizationSession.instance.activate([
    for (final id in [101, 115, 201, 301, 1025, 5101])
      {
        'Subeid': 1,
        'Modulaltid': id,
        'TumunuOkuma': true,
        'Ekleme': true,
        'Degistirme': true
      }
  ],
      branch: 1,
      company: 1,
      environment: ApiConfig.serverType.name,
      account: 'firma:17',
      token: token);
  return token;
}

Map<String, dynamic> invoice(int i) => {
      'Id': 'f$i',
      'Tarih': DateTime.now().subtract(Duration(days: i)).toIso8601String(),
      'Belgeserino': 'SF-10$i',
      'Kayityapankulid': 17,
      'Belgedurum': 1,
      'Dovizid': 1,
      'Geneltoplam': 1500.0 * (i + 1),
      'Cari': {'Id': i, 'Kod': 'C$i', 'Ad': 'Müşteri ${i + 1}'},
      'Faturahareket': []
    };

void main() {
  setUpAll(() async {
    for (final e in {
      'Roboto': 'assets/fonts/Roboto-Regular.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf'
    }.entries) {
      await (FontLoader(e.key)..addFont(rootBundle.load(e.value))).load();
    }
  });
  tearDown(AuthorizationSession.instance.reset);

  for (final design in [ErpDesign.atlas, ErpDesign.modern]) {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      for (final reduced in [false, true]) {
        testWidgets(
            'invoice card opens and closes: ${design.name} ${platform.name} reduced=$reduced',
            (tester) async {
          signIn();
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final boundary = GlobalKey();
          var lists = 0;
          final record = design == ErpDesign.atlas &&
              platform == TargetPlatform.iOS &&
              !reduced;
          await http.runWithClient(() async {
            await tester.pumpWidget(RepaintBoundary(
                key: boundary,
                child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    theme: AppTheme.build(Brightness.light, design: design)
                        .copyWith(platform: platform),
                    builder: (context, child) => MediaQuery(
                        data: MediaQuery.of(context)
                            .copyWith(disableAnimations: reduced),
                        child: child!),
                    home: const SatisFaturaListPage())));
            await tester.pumpAndSettle();
            expect(find.byType(InvoiceDocumentCard), findsNWidgets(4));
            expect(lists, 1);
            final card = find.text('SF-102');
            final before = tester.getTopLeft(card);

            await tester.tap(card);
            await tester.pump();
            for (var i = 0; i < 6; i++) {
              await tester.pump(const Duration(milliseconds: 40));
              if (record) await frame(tester, boundary, 'expand-$i');
            }
            await tester.pumpAndSettle();
            if (record) await frame(tester, boundary, 'expand-settled');
            expect(tester.takeException(), isNull);
            expect(find.byType(SatisFaturaDetayPage), findsOneWidget);
            expect(tester.getRect(find.byType(SatisFaturaDetayPage)),
                const Rect.fromLTWH(0, 0, 390, 844));
            expect(find.text('SF-102'), findsWidgets);

            // The system back button shrinks it into the same row.
            await tester.binding.handlePopRoute();
            await tester.pump();
            for (var i = 0; i < 4; i++) {
              await tester.pump(const Duration(milliseconds: 40));
              if (record) await frame(tester, boundary, 'shrink-$i');
            }
            await tester.pumpAndSettle();
            expect(find.byType(SatisFaturaDetayPage), findsNothing);
            expect(tester.getTopLeft(card), before);
            expect(lists, 2, reason: 'the list refreshes once after closing');

            if (platform == TargetPlatform.iOS) {
              // An edge swipe still goes back, and a short one is cancelled.
              await tester.tap(card);
              await tester.pumpAndSettle();
              await tester.dragFrom(const Offset(2, 400), const Offset(60, 0));
              await tester.pumpAndSettle();
              expect(find.byType(SatisFaturaDetayPage), findsOneWidget);
              await tester.dragFrom(const Offset(2, 400), const Offset(330, 0));
              await tester.pumpAndSettle();
              expect(find.byType(SatisFaturaDetayPage), findsNothing);
            }

            // Closing halfway through opening leaves nothing behind.
            await tester.tap(card);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 90));
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(find.byType(SatisFaturaDetayPage), findsNothing);
            final opacity = tester.widget<Opacity>(find
                .ancestor(
                    of: find.byType(InvoiceDocumentCard).at(2),
                    matching: find.byType(Opacity))
                .first);
            expect(opacity.opacity, 1);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
          },
              () => MockClient((request) async {
                    final path = request.url.path;
                    Object? data = [];
                    if (path.endsWith('/Fatura')) {
                      lists++;
                      data = [for (var i = 0; i < 4; i++) invoice(i)];
                    } else if (path.contains('/FaturaFull/')) {
                      data = invoice(int.parse(path.split('/f').last));
                    }
                    return http.Response(jsonEncode({'Data': data}), 200,
                        headers: {
                          'content-type': 'application/json; charset=utf-8'
                        });
                  }));
          await tester.pump(const Duration(seconds: 5));
        });
      }
    }
  }

  testWidgets('line sheet follows the finger and protects entered data',
      (tester) async {
    signIn();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final boundary = GlobalKey();
    await http.runWithClient(() async {
      late BuildContext home;
      await tester.pumpWidget(RepaintBoundary(
          key: boundary,
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.build(Brightness.light, design: ErpDesign.atlas),
              home: Scaffold(
                  appBar: AppBar(title: const Text('Satış Faturası')),
                  body: Builder(builder: (context) {
                    home = context;
                    return const SizedBox.expand();
                  })))));
      var closed = 0;
      void open() => showFaturaKalemForm(home, kdvDahil: true, stoklar: [])
          .then((value) => closed++);
      final title = find.text('Kalem Ekle');

      open();
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await frame(tester, boundary, 'sheet-open-$i');
      }
      await tester.pumpAndSettle();
      await frame(tester, boundary, 'sheet-settled');
      expect(tester.takeException(), isNull);
      final rest = tester.getTopLeft(title).dy;

      // Outside taps do nothing.
      await tester.tapAt(const Offset(200, 3));
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);

      // One to one with the finger, then back when released early.
      final touch = await tester.startGesture(tester.getCenter(title));
      await touch.moveBy(const Offset(0, 40));
      await tester.pump();
      final start = tester.getTopLeft(title).dy;
      await touch.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(tester.getTopLeft(title).dy - start, closeTo(60, .5));
      await frame(tester, boundary, 'sheet-drag');
      await tester.pump(const Duration(milliseconds: 300));
      await touch.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(title).dy, closeTo(rest, .5));
      expect(closed, 0);

      // Pulling up resists.
      final pull = await tester.startGesture(tester.getCenter(title));
      await pull.moveBy(const Offset(0, -200));
      await tester.pump();
      expect(rest - tester.getTopLeft(title).dy, inInclusiveRange(1, 24));
      await frame(tester, boundary, 'sheet-pull');
      await pull.up();
      await tester.pumpAndSettle();

      // A flick closes an untouched form.
      await tester.fling(title, const Offset(0, 150), 1500);
      await tester.pumpAndSettle();
      expect(title, findsNothing);
      expect(closed, 1);

      // Once a field was used, the same flick asks first.
      open();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '5');
      await tester.tap(find.byType(TextField).first);
      await tester.pumpAndSettle();
      await tester.fling(title, const Offset(0, 150), 1500);
      await tester.pumpAndSettle();
      expect(find.text('Kalemden Vazgeç'), findsOneWidget);
      await tester.tap(find.text('Devam Et'));
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
      expect(tester.getTopLeft(title).dy, closeTo(rest, .5));
      expect(find.text('5'), findsOneWidget);
      await tester.fling(title, const Offset(0, 150), 1500);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kapat'));
      await tester.pumpAndSettle();
      expect(title, findsNothing);
      expect(closed, 2);

      // The buttons stay above the keyboard.
      open();
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('Kalemi Kaydet')).dy,
          lessThan(844 - 320));
      await frame(tester, boundary, 'sheet-keyboard');
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((_) async => http.Response('{"Data":[]}', 200)));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('sheet returns its value and is instant with reduced motion',
      (tester) async {
    String? result;
    await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!),
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () async => result = await showErpSheet<String>(
                    context,
                    builder: (context) => TextButton(
                        onPressed: () => Navigator.pop(context, 'tamam'),
                        child: const Text('Bitir'))),
                child: const Text('Aç')))));
    await tester.tap(find.text('Aç'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Bitir'));
    await tester.pumpAndSettle();
    expect(result, 'tamam');
  });

  testWidgets('an added row plays once', (tester) async {
    var fresh = true;
    Widget app(Key key) => MaterialApp(
        home: ErpAddedRow(
            key: key,
            play: () {
              final play = fresh;
              fresh = false;
              return play;
            },
            child: const Text('Kalem')));
    await tester.pumpWidget(app(const ValueKey(1)));
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0);
    await tester.pumpAndSettle();
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
    await tester.pumpWidget(app(const ValueKey(2)));
    expect(find.byType(Opacity), findsNothing);
  });

  test('progress continues from what is shown when opening is interrupted', () {
    final progress = ErpTwoWayProgress(ErpMotion.easeOut);
    final shown = progress.at(const _At(.3, AnimationStatus.forward));
    expect(progress.at(const _At(.3, AnimationStatus.reverse)), shown);
    expect(progress.at(const _At(.1, AnimationStatus.reverse)),
        lessThan(shown));
    expect(progress.at(const _At(0, AnimationStatus.reverse)), 0);
  });
}

class _At extends Animation<double> {
  const _At(this.value, this.status);
  @override
  final double value;
  @override
  final AnimationStatus status;
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
  @override
  void addStatusListener(AnimationStatusListener listener) {}
  @override
  void removeStatusListener(AnimationStatusListener listener) {}
}
