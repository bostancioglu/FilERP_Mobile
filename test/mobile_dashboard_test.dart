import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/widgets/mobile_dashboard.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    final font = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'));
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await font.load();
    await icons.load();
  });
  for (final brightness in Brightness.values) {
    testWidgets('Dashboard works at narrow width in $brightness',
        (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var opened = false;
      final module = DashboardModule('Fatura', 'Satış ve alış belgeleri',
          Icons.receipt_outlined, () => opened = true);
      await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(brightness),
          home: Scaffold(
            body: MobileDashboard(
                userName: 'Kars',
                company: 'Örnek Şirket',
                branch: 'Merkez',
                sales: [module],
                inventory: [
                  DashboardModule(
                      'Stok', 'Ürünler', Icons.inventory_2_outlined, () {})
                ],
                finance: [
                  DashboardModule(
                      'Cari', 'Müşteriler', Icons.people_outline, () {})
                ],
                onReports: () {}),
          )));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('ÇALIŞMA ALANINIZ'), findsNothing);
      expect(find.text('Merhaba, Kars'), findsNothing);
      expect(find.text('Günlük işlerinize devam edin'), findsNothing);
      expect(find.text('Satış ve alış belgeleri'), findsOneWidget);
      await tester.tap(find.text('Fatura').first);
      expect(opened, isTrue);
      await tester.tap(find.byKey(const ValueKey('quick-access-edit')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Cari'));
      await tester.pumpAndSettle();
      final report = find.widgetWithText(CheckboxListTile, 'Raporlar');
      await tester.ensureVisible(report);
      await tester.tap(report);
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('dashboard_quick_access_v1_Kars_layout'),
          ['small:Fatura', 'small:Stok', 'small:Raporlar']);
      expect(find.text('Cari'), findsOneWidget);
      expect(find.text('Raporlar'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick-access-edit')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Stok'));
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      expect(prefs.getStringList('dashboard_quick_access_v1_Kars_layout'),
          ['small:Fatura', 'small:Stok', 'small:Raporlar']);
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      expect(find.text('Cari'), findsOneWidget);
      expect(find.text('Raporlar'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Rapor Merkezi'), findsOneWidget);
    });
    testWidgets('Quick access wraps and renders a single strip in $brightness',
        (tester) async {
      final columns = brightness == Brightness.dark ? 3 : 4;
      final total = columns * 2 + 1;
      final titles = List.generate(total, (i) => 'Kart ${i + 1}');
      SharedPreferences.setMockInitialValues(
          {'dashboard_quick_access_v1_Kars': titles});
      tester.view.physicalSize = Size(columns == 3 ? 320 : 390, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var opened = false;
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.build(brightness),
          home: Scaffold(
              body: MobileDashboard(
            userName: 'Kars',
            company: '',
            branch: '',
            sales: [
              for (final title in titles)
                DashboardModule(title, '', Icons.receipt_outlined,
                    () => opened = title == 'Kart $total',
                    requiredModules: const [301])
            ],
            inventory: const [],
            finance: const [],
            onReports: () {},
          ))));
      await tester.pumpAndSettle();
      final grid = find.byKey(const ValueKey('quick-access-grid'));
      final viewport = tester.getRect(grid);
      Rect card(String title) => tester.getRect(find
          .ancestor(
              of: find.descendant(of: grid, matching: find.text(title)),
              matching: find.byType(InkWell))
          .first);
      expect(card('Kart 1').top, card('Kart 2').top);
      expect(card('Kart 2').top, card('Kart $columns').top);
      expect(card('Kart 2').left, greaterThan(card('Kart 1').left));
      expect(card('Kart $columns').left, greaterThan(card('Kart 2').left));
      expect(card('Kart ${columns + 1}').top, greaterThan(card('Kart 1').bottom));
      expect(card('Kart ${columns + 1}').left, card('Kart 1').left);
      final sixthCard = tester.getRect(find
          .ancestor(
              of: find.descendant(of: grid, matching: find.text('Kart 6')),
              matching: find.byType(InkWell))
          .first);
      expect(sixthCard.right, lessThanOrEqualTo(viewport.right + .01));
      expect(sixthCard.left, greaterThan(viewport.left));
      expect(card('Kart $total').width, closeTo(viewport.width, 0.01));
      final last = find.byKey(ValueKey('home-shortcut-Kart $total'));
      await tester.ensureVisible(last);
      await tester.tap(last);
      expect(opened, true);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Finance shortcuts have independent sizes and saved order',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? opened;
    final app = MaterialApp(
      home: Scaffold(
        body: MobileDashboard(
          userName: 'Finance',
          company: '',
          branch: '',
          sales: const [],
          inventory: const [],
          finance: [DashboardModule('Cari', '', Icons.business, () {})],
          financeShortcuts: [
            for (final name in ['Tahsilat', 'Çek', 'Senet'])
              DashboardModule(name, '', Icons.payments, () => opened = name),
          ],
          onReports: () {},
        ),
      ),
    );
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick-access-edit')));
    await tester.pumpAndSettle();
    for (final title in ['Tahsilat', 'Çek', 'Senet']) {
      final option = find.widgetWithText(CheckboxListTile, title);
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
    }
    for (final title in ['Cari', 'Tahsilat', 'Çek']) {
      final size = find.byKey(ValueKey('shortcut-size-$title'));
      await tester.ensureVisible(size);
      await tester.tap(size);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Büyük kart').last);
      await tester.pumpAndSettle();
    }
    final up = find.byTooltip('Tahsilat yukarı taşı');
    await tester.ensureVisible(up);
    await tester.tap(up);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('dashboard_quick_access_v1_Finance_layout'),
        ['large:Tahsilat', 'large:Cari', 'large:Çek', 'small:Senet']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    Finder card(String title) => find.byKey(ValueKey('home-shortcut-$title'));
    final width =
        tester.getSize(find.byKey(const ValueKey('quick-access-grid'))).width;
    expect(tester.getTopLeft(card('Tahsilat')).dy,
        tester.getTopLeft(card('Cari')).dy);
    expect(tester.getTopLeft(card('Tahsilat')).dx,
        lessThan(tester.getTopLeft(card('Cari')).dx));
    expect(tester.getTopLeft(card('Çek')).dy,
        greaterThan(tester.getBottomLeft(card('Cari')).dy));
    expect(tester.getSize(card('Çek')).width, width);
    expect(tester.getSize(card('Senet')).width, width);
    await tester.tap(card('Tahsilat'));
    expect(opened, 'Tahsilat');

    final largeEdit = find.byKey(const ValueKey('dashboard-large-cards-edit'));
    await tester.ensureVisible(largeEdit);
    await tester.pumpAndSettle();
    await tester.tap(largeEdit);
    await tester.pumpAndSettle();
    final tahsilat = find.widgetWithText(CheckboxListTile, 'Tahsilat');
    await tester.ensureVisible(tahsilat);
    await tester.pumpAndSettle();
    await tester.tap(tahsilat);
    await tester.pumpAndSettle();
    final upTahsilat = find.byTooltip('Tahsilat yukarı taşı');
    await tester.ensureVisible(upTahsilat);
    await tester.pumpAndSettle();
    await tester.tap(upTahsilat);
    await tester.pumpAndSettle();
    await tester.tap(upTahsilat);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(prefs.getStringList('dashboard_home_cards_v1_Finance_layout'),
        ['large:Tahsilat', 'large:Cari', 'large:Raporlar']);
    expect(prefs.getStringList('dashboard_quick_access_v1_Finance_layout'),
        ['large:Tahsilat', 'large:Cari', 'large:Çek', 'small:Senet']);
    expect(tester.takeException(), isNull);
  });
}
