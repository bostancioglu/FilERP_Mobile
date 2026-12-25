import 'package:FilERP/theme/home_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/theme/erp_motion.dart';
import 'package:FilERP/theme/theme_controller.dart';

void main() {
  for (final reduced in [true, false]) {
    testWidgets('Home stages and delayed figures, reduced=$reduced',
        (tester) async {
      Widget build(bool loading) => MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Directionality(
              textDirection: TextDirection.ltr,
              child: HomeMotion(
                  loading: loading,
                  child: Column(children: [
                    const HomeStage(.3, child: Text('Action')),
                    if (!loading)
                      const HomeDataReveal(child: Text('₺16.250,00')),
                  ]))));
      await tester.pumpWidget(build(true));
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity,
          reduced ? 1 : 0);
      await tester.pumpAndSettle();
      await tester.pumpWidget(build(false));
      await tester.pump(const Duration(milliseconds: 140));
      expect(tester.widget<Opacity>(find.byType(Opacity).first).opacity, 1);
      expect(tester.widget<Opacity>(find.byType(Opacity).last).opacity,
          reduced ? 1 : lessThan(1));
      expect(find.text('₺16.250,00'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.pumpWidget(build(false));
      expect(tester.widget<Opacity>(find.byType(Opacity).last).opacity, 1);
    });
  }

  testWidgets('home accepts touches at once and settles within 740 ms',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: HomeMotion(
            child: Scaffold(
                body: HomeStage(.6,
                    height: 36,
                    spring: true,
                    child: TextButton(
                        onPressed: () => taps++,
                        child: const Text('Menü')))))));
    // Its final place: the stage itself still sits a little lower.
    await tester.tapAt(const Offset(30, 24));
    expect(taps, 1);
    final stage = find
        .ancestor(of: find.text('Menü'), matching: find.byType(Opacity))
        .last;
    expect(tester.widget<Opacity>(stage).opacity, 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 740));
    expect(tester.widget<Opacity>(stage).opacity, 1);
  });

  for (final design in ErpDesign.values) {
    test('shared transition timing: ${design.name}', () {
      for (final brightness in Brightness.values) {
        final theme = AppTheme.build(brightness, design: design);
        for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
          final transitions = theme.pageTransitionsTheme.builders[platform]!;
          expect(transitions.transitionDuration, ErpMotion.page);
          expect(transitions.reverseTransitionDuration, ErpMotion.back);
        }
      }
    });
  }
  for (final reduced in [false, true]) {
    testWidgets('staggered entry and touch feedback, reduced=$reduced',
        (tester) async {
      var taps = 0;
      await tester.pumpWidget(MaterialApp(
          home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(
                  body: Column(children: [
                const ErpReveal(child: Text('A')),
                ErpReveal(
                    order: 3,
                    child: ErpPress(
                        child: TextButton(
                            onPressed: () => taps++, child: const Text('B'))))
              ])))));
      await tester.pump(const Duration(milliseconds: 80));
      double opacity(String label) => tester
          .widget<Opacity>(find
              .ancestor(of: find.text(label), matching: find.byType(Opacity))
              .first)
          .opacity;
      expect(opacity('A'), reduced ? 1 : greaterThan(0));
      expect(opacity('B'), reduced ? 1 : 0);
      await tester.pumpAndSettle();
      final touch = await tester.startGesture(tester.getCenter(find.text('B')));
      await tester.pump();
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
          reduced ? 1 : lessThan(1));
      await touch.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
    });
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets('push and back on $platform, reduced=$reduced',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
            theme:
                AppTheme.build(Brightness.light).copyWith(platform: platform),
            builder: (context, child) => MediaQuery(
                data:
                    MediaQuery.of(context).copyWith(disableAnimations: reduced),
                child: child!),
            home: Builder(
                builder: (context) => Scaffold(
                    body: TextButton(
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    const Scaffold(body: Text('detail')))),
                        child: const Text('open'))))));
        await tester.tap(find.text('open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final x = tester.getTopLeft(find.text('detail')).dx;
        if (reduced) expect(x, closeTo(0, .01));
        if (!reduced && platform == TargetPlatform.iOS)
          expect(x, greaterThan(0));
        await tester.pumpAndSettle();
        if (platform == TargetPlatform.iOS) {
          await tester.dragFrom(const Offset(1, 200), const Offset(650, 0));
        } else {
          await tester.binding.handlePopRoute();
        }
        await tester.pumpAndSettle();
        expect(find.text('open'), findsOneWidget);
      });
    }
  }
}
