import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:FilERP/theme/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/theme/erp_motion.dart';
import 'package:FilERP/widgets/erp_save_progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app(Widget child, {bool reduced = false}) => MaterialApp(
      theme: AppTheme.build(Brightness.light),
      builder: (context, content) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: content!,
      ),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets(
      'Automatic motion follows hardware, manual choice survives restart',
      (tester) async {
    const channel = MethodChannel('filerp/barcode_device');
    final messenger = tester.binding.defaultBinaryMessenger;
    var identity = ['M3 Mobile', 'M3', 'SM15'];
    messenger.setMockMethodCallHandler(channel, (_) async => identity);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    SharedPreferences.setMockInitialValues({'barcode_input_mode': 'keyboard'});
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await ThemeController.load();
    expect(animationsEnabled.value, isFalse);
    await ThemeController.setAnimations(true);
    await ThemeController.load();
    expect(animationsEnabled.value, isTrue);
    await ThemeController.setAnimationMode(AnimationMode.automatic);
    expect(animationsEnabled.value, isFalse);
    identity = ['Urovo', 'DT50'];
    await ThemeController.load();
    expect(animationsEnabled.value, isFalse);
    identity = ['Samsung', 'Galaxy'];
    await ThemeController.load();
    expect(animationsEnabled.value, isTrue);
    await ThemeController.setAnimations(false);
    await ThemeController.load();
    expect(animationsEnabled.value, isFalse);
    identity = ['M3'];
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await ThemeController.load();
    expect(animationsEnabled.value, isFalse);
    await ThemeController.setAnimationMode(AnimationMode.automatic);
    await ThemeController.load();
    expect(animationsEnabled.value, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('preference survives reload and respects system reduced motion',
      (tester) async {
    const channel = MethodChannel('filerp/barcode_device');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => ['Samsung']);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    await ThemeController.load();
    addTearDown(() => animationsEnabled.value = true);
    expect(animationsEnabled.value, isTrue);
    Widget build(bool system) => MediaQuery(
          data: MediaQueryData(disableAnimations: system),
          child: ValueListenableBuilder<bool>(
            valueListenable: animationsEnabled,
            builder: (_, enabled, __) => MaterialApp(
              builder: ErpMotion.applyPreference,
              home: Builder(
                  builder: (context) => TextButton(
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (ctx) => Text(
                                  ErpMotion.reduced(ctx) ? 'still' : 'moving'),
                            )),
                        child: const Text('open'),
                      )),
            ),
          ),
        );
    await tester.pumpWidget(build(false));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('moving'), findsOneWidget);
    await ThemeController.setAnimations(false);
    await tester.pumpAndSettle();
    expect(find.text('still'), findsOneWidget);
    expect(ErpMotion.tabDuration, Duration.zero);
    animationsEnabled.value = true;
    await ThemeController.load();
    expect(animationsEnabled.value, isFalse);
    await ThemeController.setAnimations(true);
    await tester.pumpAndSettle();
    expect(find.text('moving'), findsOneWidget);
    await tester.pumpWidget(build(true));
    await tester.pumpAndSettle();
    expect(find.text('still'), findsOneWidget);
  });

  for (final reduced in [false, true]) {
    testWidgets('press preserves hit area and action, reduced=$reduced',
        (tester) async {
      var calls = 0;
      await tester.pumpWidget(app(
          FilledButton(onPressed: () => calls++, child: const Text('Kaydet')),
          reduced: reduced));
      final button = find.byType(FilledButton);
      final rect = tester.getRect(button);
      final gesture = await tester.startGesture(rect.center);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      final scale =
          find.descendant(of: button, matching: find.byType(AnimatedScale));
      if (reduced) {
        expect(scale, findsNothing);
      } else {
        expect(tester.widget<AnimatedScale>(scale).scale,
            ErpMotion.pressedScale);
      }
      expect(tester.getRect(button), rect);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls, 1);
      if (!reduced) expect(tester.widget<AnimatedScale>(scale).scale, 1);
    });
    testWidgets('total never shows an intermediate amount, reduced=$reduced',
        (tester) async {
      Widget total(double v) =>
          app(ErpTotal(v, (n) => n.toStringAsFixed(2)), reduced: reduced);
      await tester.pumpWidget(total(2));
      expect(find.text('2.00'), findsOneWidget);
      await tester.pumpWidget(total(10));
      final label = tester.widget<Text>(find.byType(Text));
      expect(label.data, '10.00');
      await tester.pumpWidget(total(15));
      await tester.pumpAndSettle();
      expect(find.text('15.00'), findsOneWidget);
    });
  }
  for (final outcome in ['saved', 'failed', 'intermediate']) {
    testWidgets('only final confirmed writes show success: $outcome',
        (tester) async {
      var requests = 0;
      late ErpSaveProgress progress;
      await tester.pumpWidget(app(Builder(
          builder: (context) => TextButton(
              onPressed: () {
                requests++;
                progress = ErpSaveProgress(context);
              },
              child: const Text('Kaydet')))));
      await tester.tap(find.text('Kaydet'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Kaydediliyor...'), findsOneWidget);
      await tester.tapAt(tester.getCenter(find.text('Kaydet')));
      await tester.pump();
      expect(requests, 1);
      expect(find.byType(ErpCheck), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(ErpSaveStatus), findsOneWidget);
      if (outcome == 'failed') {
        progress.close();
      } else {
        progress.finish(finalSave: outcome == 'saved');
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 210));
      expect(find.byType(ErpCheck),
          outcome == 'saved' ? findsOneWidget : findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byType(ErpSaveStatus), findsNothing);
      expect(find.text('Kaydet'), findsOneWidget);
    });
  }
}
