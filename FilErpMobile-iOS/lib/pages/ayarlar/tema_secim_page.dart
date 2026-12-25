import '../../theme/app_theme.dart';
import '../../widgets/erp_page_style.dart';
import 'package:flutter/material.dart';
import '../../theme/theme_controller.dart';

class TemaSecimPage extends StatelessWidget {
  const TemaSecimPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar:
            ErpPageAppBar(context: context, title: const Text('Tema Seçimi')),
        body: AnimatedBuilder(
            animation: Listenable.merge([designNotifier, themeNotifier]),
            builder: (context, _) => ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final design in ErpDesign.values)
                      Card(
                          clipBehavior: Clip.antiAlias,
                          child: RadioListTile<ErpDesign>(
                            key: ValueKey('design-${design.name}'),
                            value: design,
                            groupValue: designNotifier.value,
                            onChanged: (value) {
                              if (value != null)
                                ThemeController.setDesign(value);
                            },
                            title: Text('FilERP ${design.title}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            subtitle: Text(switch (design) {
                              ErpDesign.classic => 'Klasik menü',
                              ErpDesign.modern => 'Modüller ve kartlar',
                              ErpDesign.atlas => 'Kurumsal · Günlük özet',
                              ErpDesign.pusula =>
                                'Saha · Barkod ve büyük tuşlar',
                            }),
                            secondary: _Sample(design),
                          )),
                    const SizedBox(height: 20),
                    const Text('Görünüm',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    for (final mode in ThemeMode.values)
                      RadioListTile<ThemeMode>(
                          value: mode,
                          groupValue: themeNotifier.value,
                          title: Text(switch (mode) {
                            ThemeMode.system => 'Sistem',
                            ThemeMode.light => 'Açık',
                            ThemeMode.dark => 'Koyu'
                          }),
                          onChanged: (value) {
                            if (value != null) ThemeController.setMode(value);
                          }),
                  ],
                )),
      );
}

class _Sample extends StatelessWidget {
  final ErpDesign design;
  const _Sample(this.design);
  @override
  Widget build(BuildContext context) {
    final colors = AppTheme.build(Theme.of(context).brightness, design: design)
        .colorScheme;
    return DecoratedBox(
        decoration: BoxDecoration(
            color: colors.primary, borderRadius: BorderRadius.circular(12)),
        child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(
                switch (design) {
                  ErpDesign.classic => Icons.grid_view_rounded,
                  ErpDesign.modern => Icons.dashboard_outlined,
                  ErpDesign.atlas => Icons.insights_rounded,
                  ErpDesign.pusula => Icons.explore_outlined,
                },
                color: colors.onPrimary)));
  }
}
