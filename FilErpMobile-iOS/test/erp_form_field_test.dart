import 'package:FilERP/theme/app_theme.dart';
import 'package:FilERP/theme/theme_controller.dart';
import 'package:FilERP/widgets/erp_form_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final design in ErpDesign.values) {
    for (final brightness in Brightness.values) {
      testWidgets('Compact fields ${design.name} ${brightness.name}',
          (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var included = true;
        var changes = 0;
        var choice = 1;
        await tester.pumpWidget(MaterialApp(
            theme: AppTheme.build(brightness, design: design),
            home: Scaffold(
                body: StatefulBuilder(
                    builder: (context, update) => Padding(
                        padding: const EdgeInsets.all(20),
                        child: Row(children: [
                          Expanded(
                              flex: 2,
                              child: ErpChoiceField<int>(
                                  label: 'Depo',
                                  value: choice,
                                  items: const [
                                    DropdownMenuItem(
                                        value: 1, child: Text('Merkez')),
                                    DropdownMenuItem(
                                        value: 2, child: Text('Araç'))
                                  ],
                                  onChanged: (v) => update(() => choice = v!))),
                          const SizedBox(width: 12),
                          Expanded(
                              child: ErpVatSwitch(
                                  compact: true,
                                  included: included,
                                  onChanged: (v) => update(() {
                                        changes++;
                                        included = v;
                                      }))),
                        ]))))));
        await tester.tap(find.text('Dahil'));
        await tester.pumpAndSettle();
        expect(changes, 1);
        expect(find.text('Hariç'), findsOneWidget);
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(included, isTrue);
        expect(changes, 2);
        await tester.tap(find.text('Merkez'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Araç').last);
        await tester.pumpAndSettle();
        expect(choice, 2);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
