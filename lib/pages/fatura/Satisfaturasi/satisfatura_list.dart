import '../../../models/entities/fatura/fatura_tarih_araligi.dart';
import 'package:FilERP/widgets/erp_expand_card.dart';
import 'satisfatura_detay_page.dart';
import 'package:FilERP/widgets/document_filter_button.dart';
import 'package:FilERP/widgets/document_list_actions.dart';
import 'package:FilERP/services/ebelge/portal_service.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/widgets/permission_page.dart';
import 'package:FilERP/helpers/electronic_document_filter.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/invoice_modern_ui.dart';
import 'package:flutter/material.dart';
import '../../../widgets/erp_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

import '../../../models/entities/fatura/fatura_list_dto.dart';
import '../../../models/entities/fatura/fatura_create_dto.dart';
import '../../../services/cache/document_connection_error.dart';
import '../../../services/fatura/satis_fatura_offline_service.dart';
import '../../../services/offline/offline_service.dart';
import '../../../services/fatura/fatura_service.dart';
import '../../../helpers/ui_feedback.dart';
import '../../../helpers/response.dart';
import '../../../widgets/yetki_hatasi_widget.dart';
import '../../../helpers/para_birimi_helper.dart';
import '../../../helpers/belge_durum_helper.dart';
import '../../../helpers/stokhareket_couples.dart';
import 'fatura_ekle_page.dart';

class SatisFaturaListPage extends StatefulWidget {
  const SatisFaturaListPage({super.key});

  @override
  State<SatisFaturaListPage> createState() => _SatisFaturaListPageState();
}

class _SatisFaturaListPageState extends State<SatisFaturaListPage> {
  bool get _modern => ErpDesignStyle.modern(context);
  ColorScheme get _scheme => Theme.of(context).colorScheme;
  Color get _accent => _scheme.primary;
  Color get _surface => Theme.of(context).scaffoldBackgroundColor;

  final service = FaturaService();
  bool loading = false;
  bool _yetkiHatasi = false;
  bool _serverUnavailable = false;
  int _loadRevision = 0;
  final _offline = OfflineService.instance;
  List<OfflineQueueItem> _localRows = [];
  List<OfflineQueueItem> get _localDocuments => _localRows.where((item) {
    final header = item.payload['header'] as Map;
    final date = DateTime.tryParse(header['tarih']?.toString() ?? '');
    return _tarih.kapsar(date ?? item.createdAt);
  }).toList();
  List<FaturaListDto> list = [];
  final TextEditingController searchCtrl = TextEditingController();
  FaturaTarihAraligi _tarih = FaturaTarihAraligi.sonUcAy();
  int? belgeDurumFilter;
  int? efaturaFilter; // null=tümü, 3=E-Belge, 1=Portala Gönderildi

  final NumberFormat moneyFmt = NumberFormat.currency(
    locale: 'tr_TR',
    symbol: '',
    decimalDigits: 2,
  );

  @override
  void initState() {
    super.initState();
    _offline.datQueueChanges.addListener(_refreshLocalDocuments);
    _offline.isOnline.addListener(_connectionChanged);
    _offline.offlineMode.addListener(_connectionChanged);
    _offline.isSyncing.addListener(_syncChanged);
    _refreshLocalDocuments();
    _offline.schedulePendingDocuments();
    load();
  }

  @override
  void dispose() {
    searchCtrl.dispose();
    _offline.datQueueChanges.removeListener(_refreshLocalDocuments);
    _offline.isOnline.removeListener(_connectionChanged);
    _offline.offlineMode.removeListener(_connectionChanged);
    _offline.isSyncing.removeListener(_syncChanged);
    super.dispose();
  }

  void _refreshLocalDocuments() {
    if (mounted) {
      setState(() {
        _localRows =
            _offline.getLocalDocuments(SatisFaturaOfflineService.queueType);
      });
    }
  }

  void _connectionChanged() => load();

  void _syncChanged() {
    if (!_offline.isSyncing.value && !_offline.useOfflineData) load();
  }

  /// [quiet] keeps the current rows on screen until the new ones arrive.
  Future<void> load({bool quiet = false}) async {
    if (!mounted) return;
    final revision = ++_loadRevision;
    final offline = _offline.useOfflineData;
    setState(() {
      loading = !offline && !(quiet && list.isNotEmpty);
      _yetkiHatasi = false;
      _serverUnavailable = offline;
      if (offline) list = [];
    });
    if (offline) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString("token_final") ?? "";
      final rows = await service
          .getSatisFaturaList(token, tarih: _tarih)
          .timeout(const Duration(seconds: 8));
      if (mounted && revision == _loadRevision) list = rows;
    } catch (e) {
      if (!mounted || revision != _loadRevision) return;
      if (e is YetkiHatasi) {
        _yetkiHatasi = true;
      } else if (isDocumentConnectionError(e)) {
        _serverUnavailable = true;
        list = [];
      } else {
        UiFeedback.showException(context, e);
      }
    } finally {
      if (mounted && revision == _loadRevision) setState(() => loading = false);
    }
  }

  Future<void> _openEditor(FaturaEklePage page) async {
    await Navigator.push(
        context, PermissionMaterialPageRoute(builder: (_) => page));
    if (mounted) await load();
  }

  Widget _localCard(OfflineQueueItem item) {
    final fatura = item.payload['header'] as Map;
    final cari = item.payload['cari'] as Map?;
    final number = fatura['belgeno'] as String? ?? 'Satış Faturası';
    final sending = _offline.isSending(item);
    final status = sending
        ? 'Gönderiliyor'
        : switch (item.status) {
            'draft' => 'Çevrim dışı taslak',
            'error' => 'Gönderilemedi',
            _ => 'Gönderim bekliyor',
          };
    void open() => _openEditor(FaturaEklePage(queueItem: item));
    return InvoiceDocumentCard(
      number: number,
      date: fmtDate(DateTime.tryParse(fatura['tarih']?.toString() ?? '')),
      customer: cari?['Ad'] as String? ?? 'Cari bilgisi yok',
      customerCode: cari?['Kod'] as String? ?? '',
      amount:
          '${moneyFmt.format((fatura['doviztoplam'] ?? fatura['geneltoplam'] ?? 0) as num)} '
          '${ParaBirimiHelper.sembolById(fatura['dovizid'] as int?)}',
      status: status,
      statusColor: item.status == 'error' ? _scheme.error : _accent,
      icon: Icons.cloud_off_outlined,
      note: item.errorMessage ?? fatura['aciklama'] as String?,
      onTap: sending ? null : open,
      action: sending
          ? null
          : PopupMenuButton<String>(
              tooltip: 'Yerel fatura işlemleri',
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Düzenle')),
                if (!_offline.useOfflineData && item.status != 'draft')
                  const PopupMenuItem(
                      value: 'send', child: Text('Şimdi Gönder')),
                const PopupMenuItem(value: 'delete', child: Text('Sil')),
              ],
              onSelected: (action) async {
                if (action == 'edit') {
                  open();
                } else if (action == 'send') {
                  await _offline.retryItem(item.localId);
                } else {
                  final confirm = await UiFeedback.confirm(context,
                      title: 'Yerel Faturayı Sil',
                      message: '$number cihazdan silinecek. Emin misiniz?',
                      confirmLabel: 'Sil',
                      destructive: true);
                  if (!confirm || !mounted) return;
                  await _offline.deleteItem(item.localId);
                  if (mounted) await load();
                }
              },
            ),
    );
  }

  String fmtDate(DateTime? d) {
    if (d == null) return "-";
    return "${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}";
  }

  List<FaturaListDto> get filteredList {
    final q = searchCtrl.text.toLowerCase().trim();
    return list.where((f) {
      final matchSearch = q.isEmpty ||
          (f.belgeserino ?? "").toLowerCase().contains(q) ||
          (f.cari?.Ad ?? "").toLowerCase().contains(q) ||
          (f.cari?.Kod ?? "").toLowerCase().contains(q) ||
          (f.aciklama ?? "").toLowerCase().contains(q);
      final matchDurum =
          belgeDurumFilter == null || f.belgedurum == belgeDurumFilter;
      final matchEfatura =
          ElectronicDocumentFilter.matches(f.efaturadurum, efaturaFilter);
      return matchSearch && matchDurum && matchEfatura;
    }).toList()
      ..sort((a, b) {
        final tarihCmp =
            (b.tarih ?? DateTime(0)).compareTo(a.tarih ?? DateTime(0));
        if (tarihCmp != 0) return tarihCmp;
        return (b.belgeserino ?? '').compareTo(a.belgeserino ?? '');
      });
  }

  Widget _filterButton() => DocumentFilterButton(
      dateRange: _tarih,
      status: belgeDurumFilter,
      electronic: efaturaFilter,
      showElectronic: true,
      onApply: (selection) {
        final range = selection.dateRange!;
        final changed = range.baslangic != _tarih.baslangic || range.bitis != _tarih.bitis;
        setState(() {
          belgeDurumFilter = selection.status;
          efaturaFilter = selection.electronic;
          _tarih = range;
          if (changed) list = [];
        });
        if (changed) load();
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _surface,
      appBar: _buildAppBar(),
      body: _yetkiHatasi
          ? const YetkiHatasiWidget()
          : Column(
              children: [
                _buildSearchBar(),
                _buildSummaryBar(),
                Expanded(
                  child: loading && _localDocuments.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : !_serverUnavailable &&
                              filteredList.isEmpty &&
                              _localDocuments.isEmpty
                          ? _buildEmpty()
                          : RefreshIndicator(
                              onRefresh: load,
                              color: _accent,
                              child: ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding:
                                    const EdgeInsets.fromLTRB(12, 4, 12, 100),
                                children: [
                                  if (_serverUnavailable)
                                    const ListTile(
                                      leading: Icon(Icons.cloud_off_outlined),
                                      title: Text('Çevrim dışısınız.'),
                                      subtitle: Text(
                                          'Sunucudaki faturalar şu anda alınamıyor.'),
                                    ),
                                  ..._localDocuments.map(_localCard),
                                  ...filteredList.map(_buildCard),
                                ],
                              ),
                            ),
                ),
              ],
            ),
      floatingActionButton: PermissionAction(
          modules: const [301],
          access: Access.create,
          child: FloatingActionButton.extended(
            onPressed: () => _openEditor(const FaturaEklePage()),
            backgroundColor: _accent,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            icon: const Icon(Icons.add),
            label: const Text("Yeni Fatura",
                style: TextStyle(fontWeight: FontWeight.bold)),
          )),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: Text(
        "Satış Faturaları",
        style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: _modern ? Colors.white : _scheme.onSurface),
      ),
      backgroundColor: _modern ? const Color(0xFF14213D) : _scheme.surface,
      foregroundColor: _modern ? Colors.white : _scheme.onSurface,
      elevation: 0,
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh_rounded),
          onPressed: load,
          tooltip: "Yenile",
        ),
      ],
    );
  }

  Widget _buildSearchBar() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        child: TextField(
          controller: searchCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: _modern
                ? 'Fatura / Cari'
                : 'Fatura no, cari veya açıklama ara...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
              if (searchCtrl.text.isNotEmpty)
                IconButton(
                    tooltip: 'Aramayı temizle',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      searchCtrl.clear();
                      setState(() {});
                    }),
              _filterButton(),
            ]),
          ),
        ),
      );

  Widget _buildSummaryBar() => _modern
      ? Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: Row(children: [
            Text('${filteredList.length} Belge',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _scheme.onSurface)),
            const Spacer(),
            Text(
                '${filteredList.where((f) => f.belgedurum == 0).length} Taslak',
                style:
                    TextStyle(fontSize: 11, color: _scheme.onSurfaceVariant)),
          ]))
      : ErpListOverview(count: '${filteredList.length} fatura listeleniyor');

  Widget _buildCard(FaturaListDto f) {
    final isDoviz = f.dovizId != null && f.dovizId != 1;
    final toplam = isDoviz
        ? (f.dovizToplam ?? f.sonGenelToplam ?? f.genelToplam ?? 0)
        : (f.sonGenelToplam ?? f.genelToplam ?? 0);
    return ErpExpandCard(
        key: f.id == null ? null : ValueKey('fatura-${f.id}'),
        settings: RouteSettings(name: '/satis-fatura-detay', arguments: f.id),
        page: (_) => const SatisFaturaDetayPage(),
        margin: EdgeInsets.only(bottom: _modern ? 10 : 8),
        radius: _modern ? 18 : 14,
        onClosed: () => load(quiet: true),
        card: (_, open) => InvoiceDocumentCard(
              number: f.belgeserino ?? '-',
              date: fmtDate(f.tarih),
              customer: f.cari?.Ad ?? 'Cari bilgisi yok',
              customerCode: f.cari?.Kod ?? '',
              amount:
                  '${moneyFmt.format(toplam)} ${ParaBirimiHelper.sembolById(f.dovizId)}',
              status: BelgeDurumHelper.adById(f.belgedurum),
              statusColor: BelgeDurumHelper.renkById(f.belgedurum),
              icon: Icons.receipt_long_outlined,
              note: f.aciklama,
              electronicStatus: (f.efaturadurum ?? 0) > 0
                  ? StokHareketCouples.efaturaDurumAdi(f.efaturadurum)
                  : null,
              action: _belgeIslemleri(f),
              onTap: open,
            ));
  }

  Widget _belgeIslemleri(FaturaListDto f) => DocumentListActions(
      module: 301,
      id: f.id ?? '',
      number: f.belgeserino ?? 'Fatura',
      status: f.belgedurum ?? 0,
      electronicStatus: f.efaturadurum ?? 0,
      document: PortalDocument.invoice,
      onStatusChange: (status) => _durumDegistir(f, status),
      onRefresh: load,
      onEdit: () => _duzenle(f),
      onDelete: () => _sil(f));

  Future<void> _duzenle(FaturaListDto f) async {
    if (f.id == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final detay = await service.getFaturaDetay(
          prefs.getString('token_final') ?? '', f.id!);
      if (!mounted) return;
      await _openEditor(FaturaEklePage(
        faturaId: f.id,
        mevcutFatura: FaturaCreateDto.fromFaturaDto(detay),
        mevcutKalemler: detay.faturahareket,
      ));
    } catch (error) {
      if (mounted) UiFeedback.showException(context, error);
    }
  }

  Future<void> _sil(FaturaListDto f) async {
    final confirmed = await UiFeedback.confirm(context,
        title: 'Fatura Sil',
        message: '${f.belgeserino ?? "Fatura"} silinecek. Emin misiniz?',
        confirmLabel: 'Sil',
        destructive: true);
    if (!confirmed || !mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await service.deleteFatura(prefs.getString('token_final') ?? '', f.id!);
      if (!mounted) return;
      UiFeedback.showDeleted(context, 'Fatura silindi');
      await load();
    } catch (error) {
      if (mounted) UiFeedback.showException(context, error);
    }
  }

  Future<void> _durumDegistir(FaturaListDto f, int status) async {
    final draft = status == 0;
    final confirmed = await UiFeedback.confirm(context,
        title: draft ? 'Taslağa Çek' : 'Belgeyi Tamamla',
        message:
            '${f.belgeserino ?? "Fatura"} ${draft ? "taslak durumuna alınacak" : "tamamlanacak"}. Emin misiniz?',
        confirmLabel: draft ? 'Taslağa Çek' : 'Tamamla',
        cancelLabel: 'Vazgeç');
    if (!confirmed || !mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await service.belgeDurumGuncelle(
          prefs.getString('token_final') ?? '', f.id!, status);
      if (!mounted) return;
      UiFeedback.showUpdated(
          context, draft ? 'Fatura taslağa alındı' : 'Fatura tamamlandı');
      await load();
    } catch (error) {
      if (mounted) UiFeedback.showException(context, error);
    }
  }

  Widget _buildEmpty() {
    return ListView(
      children: [
        const SizedBox(height: 80),
        Center(
          child: Column(
            children: [
              Icon(Icons.receipt_long_outlined,
                  size: 64, color: _scheme.outlineVariant),
              const SizedBox(height: 16),
              Text(
                searchCtrl.text.isNotEmpty || belgeDurumFilter != null
                    ? "Arama kriterlerine uygun fatura bulunamadı"
                    : "Henüz fatura yok",
                style: TextStyle(
                    fontSize: 15,
                    color: _scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              Text(
                "Yeni fatura eklemek için + butonuna basın",
                style: TextStyle(fontSize: 13, color: _scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
