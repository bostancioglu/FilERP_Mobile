import 'package:FilERP/theme/home_motion.dart';
import 'home_shortcuts.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/services/auth/menu_access.dart';
import 'package:flutter/material.dart';

class DashboardModule {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;
  final List<int>? requiredModules;
  const DashboardModule(this.title, this.subtitle, this.icon, this.onTap,
      {this.requiredModules});
}

class MobileDashboard extends StatelessWidget {
  final String userName;
  final String company;
  final String branch;
  final List<DashboardModule> sales;
  final List<DashboardModule> inventory;
  final List<DashboardModule> finance;
  final List<DashboardModule> financeShortcuts;
  final VoidCallback onReports;
  const MobileDashboard(
      {super.key,
      required this.userName,
      required this.company,
      required this.branch,
      required this.sales,
      required this.inventory,
      required this.finance,
      this.financeShortcuts = const [],
      required this.onReports});

  String get _storageKey => 'dashboard_quick_access_v1_${userName}';
  List<DashboardModule> get _modules => [
        ...sales,
        ...inventory,
        ...finance,
        ...financeShortcuts,
        DashboardModule('Raporlar', '', Icons.insights_rounded, onReports),
      ]
          .where((m) => AuthorizationSession.instance
              .any(m.requiredModules ?? MenuAccess.modules(m.title)))
          .toList();
  List<String> get _defaults => [
        if (sales.isNotEmpty) sales.first.title,
        if (finance.isNotEmpty) finance.last.title,
        if (inventory.isNotEmpty) inventory.first.title,
      ];
  @override
  Widget build(BuildContext context) {
    return HomeMotion(
        child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        HomeShortcuts(
          legacyKey: _storageKey,
          defaults: _defaults,
          editKey: const ValueKey('quick-access-edit'),
          gridKey: const ValueKey('quick-access-grid'),
          actions: [
            for (final module in _modules)
              HomeShortcut(
                  module.title, module.title, module.icon, module.onTap),
          ],
        ),
        const SizedBox(height: 18),
        HomeShortcuts.largeCards(
          legacyKey: 'dashboard_home_cards_v1_$userName',
          defaults: [
            for (final module in [...sales, ...inventory, ...finance])
              module.title,
            'Raporlar',
          ],
          editKey: const ValueKey('dashboard-large-cards-edit'),
          gridKey: const ValueKey('dashboard-large-cards'),
          actions: [
            for (final module in _modules)
              HomeShortcut(
                module.title,
                module.title == 'Raporlar' ? 'Rapor Merkezi' : module.title,
                module.icon,
                module.onTap,
                subtitle: module.subtitle,
              ),
          ],
        ),
      ],
    ));
  }
}
