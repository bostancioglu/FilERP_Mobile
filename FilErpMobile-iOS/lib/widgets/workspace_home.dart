import 'home_brand_icon.dart';
import 'package:FilERP/theme/home_motion.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/auth/menu_access.dart';
import '../services/offline/offline_service.dart';
import 'admin_dashboard_button.dart';
import 'home_shortcuts.dart';
import 'home_summary_motion.dart';
import '../theme/erp_motion.dart';

class HomeActivity {
  const HomeActivity(this.date, this.action, this.description, this.amount);
  final DateTime date;
  final String action, description;
  final double? amount;
}

class WorkspaceHome extends StatefulWidget {
  const WorkspaceHome(
      {super.key,
      required this.field,
      required this.user,
      required this.company,
      required this.branch,
      required this.actions,
      required this.shortcuts,
      required this.sales,
      required this.collections,
      required this.loading,
      required this.trend,
      this.summaryLoading = false,
      this.period = HomePeriod.day,
      required this.onPeriod,
      required this.recent,
      required this.refresh});
  final bool field, loading, summaryLoading;
  final HomePeriod period;
  final ValueChanged<HomePeriod> onPeriod;
  final String user, company, branch;
  final Map<String, VoidCallback> actions;
  final List<HomeShortcut> shortcuts;
  final double? sales, collections;
  final List<double> trend;
  final List<HomeActivity> recent;
  final Future<void> Function() refresh;
  @override
  State<WorkspaceHome> createState() => _WorkspaceHomeState();
}

class _WorkspaceHomeState extends State<WorkspaceHome> {
  bool hidden = false;
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  final money =
      NumberFormat.currency(locale: 'tr_TR', symbol: '₺', decimalDigits: 2);
  String amount(double? value) => hidden
      ? '••••'
      : value == null
          ? (widget.loading || widget.summaryLoading ? '…' : '—')
          : money.format(value);
  ColorScheme get colors => Theme.of(context).colorScheme;

  void operations() {
    showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
            child: FractionallySizedBox(
                heightFactor: .8,
                child: Column(children: [
                  Text('İşlemler', style: Theme.of(sheet).textTheme.titleLarge),
                  Expanded(
                      child: ListView(children: [
                    for (final item in widget.shortcuts)
                      ListTile(
                          leading: Icon(item.icon, color: colors.primary),
                          title: Text(item.label),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () {
                            Navigator.pop(sheet);
                            item.onTap();
                          }),
                  ]))
                ]))));
  }

  @override
  Widget build(BuildContext context) {
    final field = widget.field;
    final offline = OfflineService.instance;
    final actions = widget.actions;
    final ids = widget.shortcuts.map((a) => a.id).toSet();
    final defaults = (field
            ? [
                'Satış Faturası',
                'Tahsilat',
                'Araç Yükle',
                'Araç Boşalt',
                'Stok Sayımı',
                'Cari'
              ]
            : ['Fatura', 'Cari', 'Tahsilat', 'Stok'])
        .where(ids.contains)
        .toList();
    final reports = ids.contains('Raporlama');
    return SafeArea(
        bottom: false,
        child: Column(children: [
          Expanded(
              child: RefreshIndicator(
                  onRefresh: widget.refresh,
                  child: ListView(
                      controller: scroll,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                      children: [
                        HomeStage(.04,
                            height: -18,
                            child: Row(children: [
                              const HomeBrandIcon(),
                              const SizedBox(width: 8),
                              Expanded(
                                  child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Text.rich(
                                          TextSpan(text: 'Fil', children: [
                                            TextSpan(
                                                text: 'ERP',
                                                style: TextStyle(
                                                    color: field
                                                        ? colors.primary
                                                        : Theme.of(context)
                                                                    .brightness ==
                                                                Brightness.dark
                                                            ? Colors.white
                                                            : const Color(
                                                                0xFFC4132B)))
                                          ]),
                                          style: TextStyle(
                                              fontSize: 27,
                                              letterSpacing: -1,
                                              fontWeight: FontWeight.w900,
                                              color: colors.onSurface)))),
                              const AdminDashboardButton(),
                              PopupMenuButton<String>(
                                  tooltip: widget.user.isEmpty
                                      ? 'Hesap'
                                      : widget.user,
                                  onSelected: (id) => actions[id]?.call(),
                                  itemBuilder: (_) => [
                                        PopupMenuItem(
                                            enabled: false,
                                            child: Text(widget.user)),
                                        for (final item in const {
                                          'Tema': 'Açık/Koyu Tema',
                                          'Yazıcı': 'Yazıcı Ayarları',
                                          'Ayarlar': 'Ayarlar',
                                          'Çıkış': 'Çıkış'
                                        }.entries)
                                          PopupMenuItem(
                                              value: item.key,
                                              child: Text(item.value)),
                                      ],
                                  child: Padding(
                                      padding: const EdgeInsets.all(5),
                                      child: CircleAvatar(
                                          radius: 19,
                                          backgroundColor:
                                              colors.primaryContainer,
                                          foregroundColor:
                                              colors.onPrimaryContainer,
                                          child: Text(
                                              widget.user
                                                  .trim()
                                                  .split(RegExp(r'\s+'))
                                                  .where((s) => s.isNotEmpty)
                                                  .take(2)
                                                  .map((s) => s.characters.first
                                                      .toUpperCase())
                                                  .join(),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))))),
                            ])),
                        const Divider(),
                        HomeStage(.10,
                            height: -12,
                            child: Row(children: [
                              Expanded(
                                  child: InkWell(
                                      key: const ValueKey('branch-switch'),
                                      onTap: actions['Şube Değiştir'],
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(children: [
                                              Flexible(
                                                  child: Text(widget.company,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                          fontSize: 19,
                                                          fontWeight: FontWeight
                                                              .w800))),
                                              const Icon(Icons.expand_more)
                                            ]),
                                            Text(widget.branch,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    color: colors
                                                        .onSurfaceVariant))
                                          ]))),
                              ListenableBuilder(
                                  listenable: Listenable.merge(
                                      [offline.isOnline, offline.offlineMode]),
                                  builder: (_, __) => Row(children: [
                                        Icon(Icons.circle,
                                            size: 10,
                                            color: offline.useOfflineData
                                                ? Colors.orange
                                                : const Color(0xFF10B981)),
                                        const SizedBox(width: 5),
                                        Text(
                                            offline.useOfflineData
                                                ? 'Çevrim dışı'
                                                : 'Çevrimiçi',
                                            style:
                                                const TextStyle(fontSize: 12))
                                      ])),
                            ])),
                        const SizedBox(height: 16),
                        HomeStage(.16,
                            scale: .9, spring: true, child: summary()),
                        if (field &&
                            ids.contains('Stok') &&
                            MenuAccess.readable('Stok') &&
                            actions.containsKey('Barkod Okut')) ...[
                          const SizedBox(height: 14),
                          HomeStage(.23,
                              scale: .95,
                              child: FilledButton.icon(
                                  onPressed: actions['Barkod Okut'],
                                  icon: const Icon(Icons.barcode_reader,
                                      size: 29),
                                  label: const Text('Barkod Okut',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 19)),
                                  style: FilledButton.styleFrom(
                                      minimumSize: const Size.fromHeight(58)))),
                        ],
                        const SizedBox(height: 12),
                        if (ids.isNotEmpty)
                          HomeShortcuts(
                              fieldLayout: field,
                              legacyKey:
                                  "${field ? 'pusula' : 'atlas'}_quick_v1_${widget.user}",
                              defaults: defaults.isEmpty
                                  ? ids.take(field ? 6 : 4).toList()
                                  : defaults,
                              actions: widget.shortcuts,
                              editKey: const ValueKey('workspace-edit'),
                              gridKey: const ValueKey('workspace-grid')),
                        const SizedBox(height: 14),
                        if (!field) HomeStage(.48, child: activity()),
                        HomeStage(.54, child: ValueListenableBuilder<int>(
                            valueListenable: offline.pendingCount,
                            builder: (_, n, __) => TextButton.icon(
                                onPressed: actions['Ayarlar'],
                                icon: Icon(n > 0
                                    ? Icons.cloud_upload_outlined
                                    : Icons.cloud_done_outlined),
                                label: Text(n > 0
                                    ? '$n kayıt aktarılmayı bekliyor'
                                    : 'Bekleyen kayıt yok')))),
                      ]))),
          HomeStage(.6,
              height: 36,
              spring: true,
              child: NavigationBar(
                  height: 64,
                  backgroundColor: colors.surface,
                  indicatorColor: colors.primary.withValues(alpha: .14),
                  selectedIndex: 0,
                  onDestinationSelected: (index) {
                    if (index == 0) {
                      scroll.animateTo(0,
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOut);
                      widget.refresh();
                    }
                    if (index == 1) {
                      operations();
                    }
                    if (index >= 2) {
                      actions[index == 2 && reports ? 'Raporlama' : 'Ayarlar']
                          ?.call();
                    }
                  },
                  destinations: [
                    const NavigationDestination(
                        icon: Icon(Icons.home_outlined),
                        selectedIcon: Icon(Icons.home_rounded),
                        label: 'Ana Sayfa'),
                    const NavigationDestination(
                        icon: Icon(Icons.grid_view_rounded), label: 'İşlemler'),
                    if (reports)
                      const NavigationDestination(
                          icon: Icon(Icons.bar_chart_rounded),
                          label: 'Raporlar'),
                    const NavigationDestination(
                        icon: Icon(Icons.settings_outlined), label: 'Ayarlar'),
                  ]))
        ]));
  }

  Widget summary() {
    final field = widget.field;
    final fg = field ? colors.onSurface : Colors.white;
    final sales = widget.sales, collections = widget.collections;
    Widget metric(String title, double? value, {bool hero = false}) => Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(color: fg.withValues(alpha: .85))),
          const SizedBox(height: 3),
          FittedBox(
              fit: BoxFit.scaleDown,
              child: HomeDataReveal(
                  child: Text(amount(value),
                      style: TextStyle(
                          color: fg,
                          fontSize: hero ? 30 : 20,
                          fontWeight: FontWeight.w800)))),
        ]));
    final eye = IconButton(
        tooltip: hidden ? 'Tutarları göster' : 'Tutarları gizle',
        onPressed: () => setState(() => hidden = !hidden),
        icon: Icon(
            hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            color: fg,
            size: 21));
    return Container(
        padding: EdgeInsets.fromLTRB(16, field ? 14 : 10, 12, 16),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: field ? colors.surface : const Color(0xFF0C2652),
            border: Border.all(
                color:
                    field ? colors.outlineVariant : const Color(0xFF254471))),
        child: Column(children: [
          if (!field) ...[
            Row(children: [
              Expanded(
                  child: HomePeriodSwitch(
                      value: widget.period,
                      onChanged: widget.onPeriod,
                      foreground: Colors.white70,
                      track: Colors.white.withValues(alpha: .08),
                      pill: Colors.white,
                      selectedForeground: const Color(0xFF0C2652))),
              const SizedBox(width: 4),
              eye
            ]),
            const SizedBox(height: 10),
            Row(children: [
              metric('Satış', sales, hero: true),
              if (!hidden && widget.trend.length > 1) ...[
                const SizedBox(width: 12),
                Flexible(
                    child: Tooltip(
                        message: widget.period == HomePeriod.day
                            ? 'Fatura sırasına göre birikimli satış'
                            : 'Günlere göre birikimli satış',
                        child: HomeSalesChart(widget.trend,
                            dimmed: widget.summaryLoading)))
              ]
            ]),
            const Divider(height: 26, color: Colors.white24),
          ] else ...[
            HomePeriodSwitch(
                value: widget.period,
                onChanged: widget.onPeriod,
                foreground: colors.onSurfaceVariant,
                track: colors.onSurface.withValues(alpha: .06),
                pill: colors.primary,
                selectedForeground: colors.onPrimary),
            const SizedBox(height: 12),
          ],
          Row(children: [
            if (field) metric('Satış', sales),
            if (field) const SizedBox(width: 8),
            metric('Tahsilat', collections),
            if (field)
              eye
            else ...[
              const SizedBox(width: 10),
              metric(
                  'Fark',
                  sales == null || collections == null
                      ? null
                      : sales - collections)
            ]
          ])
        ]));
  }

  Widget activity() {
    final items = widget.recent;
    final visible = items.take(3);
    final shown = <Object, int>{};
    // Stable per document, so a refresh only animates rows that are new.
    Key rowKey(HomeActivity item) {
      final id = (item.date, item.action, item.description);
      return ValueKey((id, shown[id] = (shown[id] ?? 0) + 1));
    }

    Widget row(HomeActivity item) {
      final sale = item.action == 'Satış Faturası',
          collection = item.action == 'Tahsilat';
      final color = collection
          ? (Theme.of(context).brightness == Brightness.dark
              ? Colors.tealAccent
              : Colors.teal.shade800)
          : colors.primary;
      return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          minLeadingWidth: 0,
          horizontalTitleGap: 10,
          leading: CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: .12),
              child: Icon(
                  sale
                      ? Icons.receipt_long_outlined
                      : collection
                          ? Icons.payments_outlined
                          : Icons.local_shipping_outlined,
                  color: color,
                  size: 20)),
          title: Text(item.action,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
          subtitle: Text(item.description,
              maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: ConstrainedBox(
              constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .3),
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                      item.amount == null
                          ? DateFormat('HH:mm').format(item.date)
                          : amount(item.amount),
                      style: const TextStyle(fontWeight: FontWeight.bold)))),
          onTap: widget.actions[item.action]);
    }

    return Card(
        margin: EdgeInsets.zero,
        child: Column(children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 6),
              child: Row(children: [
                Expanded(
                    child: Text('Son İşlemler',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold))),
                if (items.length > 3)
                  TextButton(
                      onPressed: () => setState(() => expanded = !expanded),
                      child: Text(expanded ? 'Daralt' : 'Tümü'))
              ])),
          if (widget.loading)
            const LinearProgressIndicator()
          else if (items.isEmpty)
            const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Bugün gösterilecek işlem yok.')),
          AnimatedSize(
              duration: ErpMotion.reduced(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              curve: ErpMotion.easeOut,
              alignment: Alignment.topCenter,
              child: Column(children: [
                for (final (index, item)
                    in (expanded ? items : visible).indexed)
                  ErpReveal(
                      key: rowKey(item),
                      order: index < 3 ? index : index - 3,
                      child: Column(
                          children: [const Divider(height: 1), row(item)])),
              ])),
        ]));
  }

  bool expanded = false;
}
