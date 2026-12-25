import 'package:FilERP/helpers/ui_feedback.dart';
import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/theme/erp_motion.dart';
import 'package:FilERP/theme/theme_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'report_center_screens_test.dart' as previews;

void main() {
  setUpAll(() async {
    for (final e in {
      'Roboto': 'assets/fonts/Roboto-Regular.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf'
    }.entries) {
      await (FontLoader(e.key)..addFont(rootBundle.load(e.value))).load();
    }
  });
  tearDown(() => animationsEnabled.value = true);

  const missing = 'Lütfen cari seçiniz!';
  final boundary = GlobalKey();

  Future<BuildContext> open(WidgetTester tester,
      {Brightness brightness = Brightness.light}) async {
    tester.view.physicalSize = const Size(360, 240);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late BuildContext context;
    await tester.pumpWidget(RepaintBoundary(
        key: boundary,
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            builder: ErpMotion.applyPreference,
            theme: AppTheme.build(brightness, design: ErpDesign.atlas),
            home: Scaffold(body: Builder(builder: (c) {
              context = c;
              return const SizedBox.expand();
            })))));
    return context;
  }

  double top(WidgetTester tester, [String text = missing]) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('a warning drops in, rings and leaves', (tester) async {
    final context = await open(tester);
    var finished = false;
    UiFeedback.showWarning(context, missing).then((_) => finished = true);
    await tester.pump();
    expect(top(tester), lessThan(0));
    await tester.pump(const Duration(milliseconds: 60));
    final entering = top(tester);
    await previews.captureReport(tester, boundary, 'feedback_1');
    await tester.pump(const Duration(milliseconds: 260));
    expect(top(tester), greaterThan(entering));
    await previews.captureReport(tester, boundary, 'feedback_2');
    await tester.pump(const Duration(milliseconds: 100));
    await previews.captureReport(tester, boundary, 'feedback_3');
    await tester.pumpAndSettle();
    final rest = top(tester);
    expect(rest, greaterThan(16));
    await previews.captureReport(tester, boundary, 'feedback_4');
    // It stays its full time, then leaves upwards.
    await tester.pump(const Duration(milliseconds: 1500));
    expect(top(tester), rest);
    for (var i = 0; i < 40 && find.text(missing).evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text(missing), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    expect(finished, isTrue);
  });

  testWidgets('with animations off it appears and disappears at once',
      (tester) async {
    animationsEnabled.value = false;
    final context = await open(tester);
    var finished = false;
    UiFeedback.showWarning(context, missing).then((_) => finished = true);
    await tester.pump();
    final rest = top(tester);
    expect(rest, greaterThan(16));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pump(const Duration(milliseconds: 100));
    expect(top(tester), rest);
    await tester.pump(const Duration(milliseconds: 2850));
    expect(find.text(missing), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(find.text(missing), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    expect(finished, isTrue);
  });

  testWidgets('repeating a message shakes the same card and keeps it longer',
      (tester) async {
    final context = await open(tester);
    var finished = 0;
    UiFeedback.showWarning(context, missing).then((_) => finished++);
    await tester.pumpAndSettle();
    final rest = tester.getTopLeft(find.text(missing));
    await tester.pump(const Duration(milliseconds: 1500));
    UiFeedback.showWarning(context, missing).then((_) => finished++);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.text(missing), findsOneWidget);
    expect(tester.getTopLeft(find.text(missing)).dx, isNot(rest.dx));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.text(missing)), rest);
    // The first call returns on its own time without taking the card away.
    await tester.pump(const Duration(milliseconds: 1200));
    expect(finished, 1);
    expect(find.text(missing), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(finished, 2);
    expect(find.text(missing), findsNothing);
  });

  testWidgets('a new message replaces the old one', (tester) async {
    final context = await open(tester);
    UiFeedback.showWarning(context, missing);
    UiFeedback.showError(context, 'Aynı anda');
    await tester.pump();
    expect(find.text(missing), findsNothing);
    expect(find.text('Aynı anda'), findsOneWidget);
    await tester.pumpAndSettle();
    UiFeedback.showSaved(context, 'Kaydedildi');
    await tester.pumpAndSettle();
    expect(find.text('Aynı anda'), findsNothing);
    expect(find.text('Kaydedildi'), findsOneWidget);
    expect(find.byType(ErpCheck), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Kaydedildi'), findsNothing);
  });

  for (final gesture in ['tap', 'swipe', 'small drag']) {
    testWidgets('$gesture on the card', (tester) async {
      final context = await open(tester);
      UiFeedback.showError(context, 'Sunucu hatası');
      await tester.pumpAndSettle();
      final card = find.text('Sunucu hatası');
      final rest = top(tester, 'Sunucu hatası');
      if (gesture == 'tap') {
        await tester.tap(card);
      } else {
        await tester.timedDrag(card, Offset(0, gesture == 'swipe' ? -70 : 30),
            const Duration(milliseconds: 300));
      }
      await tester.pumpAndSettle();
      if (gesture == 'small drag') {
        expect(top(tester, 'Sunucu hatası'), rest);
      } else {
        expect(card, findsNothing);
      }
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a long server message fits in the dark theme', (tester) async {
    final context = await open(tester, brightness: Brightness.dark);
    UiFeedback.showException(
        context,
        Exception('Cari risk limiti aşıldığı için belge kaydedilemedi. '
            'Limit: 50.000,00 TL, bakiye: 61.250,00 TL.'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await previews.captureReport(tester, boundary, 'feedback_error');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
  });
}
