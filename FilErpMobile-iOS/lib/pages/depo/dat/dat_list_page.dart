import 'package:FilERP/models/entities/fatura/fatura_tarih_araligi.dart';
import 'package:FilERP/widgets/document_filter_button.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/widgets/permission_page.dart';
import '../../../widgets/erp_page_style.dart';
import '../../../widgets/erp_transfer_card.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

import '../../../models/entities/depo/dat_dto.dart';
import '../../../models/entities/firma/sube_dto.dart';
import '../../../services/depo/dat/dat_service.dart';
import '../../../services/offline/offline_service.dart';
import '../../../helpers/ui_feedback.dart';
import '../../../helpers/response.dart';
import '../../../widgets/yetki_hatasi_widget.dart';
import '../../../helpers/belge_durum_helper.dart';
import '../../ayarlar/ayarlar_page.dart';
import 'arac_yukle_ekle_page.dart';
import 'dat_ekle_page.dart';
import 'rapor/malzeme_ambar_durum_raporu.dart';

class DatListPage extends StatefulWidget {
  /// true: "Araç Yüklemeleri" — DAT ile aynı veri, kayıtlar Araç Yükleme ekranında açılır/eklenir.
  final bool aracYukleme;

  final bool aracBosaltma;

  const DatListPage({
    super.key,
    this.aracYukleme = false,
    this.aracBosaltma = false,
  });

  @override
  State<DatListPage> createState() => _DatListPageState();
}

class _DatListPageState extends State<DatListPage> {
  ColorScheme get _scheme => Theme.of(context).colorScheme;
  Color get _primary => _scheme.primary;
  Color get _accent => _scheme.primary;
  Color get _surface => Theme.of(context).scaffoldBackgroundColor;
  Color get _offlineColor => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFFCD34D)
      : const Color(0xFF9A6700);

  final _service = DatService();
  bool _loading = false;
  bool _yetkiHatasi = false;
  bool _serverUnavailable = false;
  int _loadRevision = 0;
  final _offline = OfflineService.instance;
  List<DatDto> _list = [];
  List<OfflineQueueItem> _offlineItems = [];
  Map<int, String> _subeMap = {}; // id → ad
  final _searchCtrl = TextEditingController();
  int? _durumFilter;
  FaturaTarihAraligi _tarih = FaturaTarihAraligi.sonUcAy();

  final _dateFmt = DateFormat('dd.MM.yyyy');

  bool get _bosalt => widget.aracBosaltma;
  bool get _arac => widget.aracYukleme || _bosalt;
  AracTransferTuru? get _aracTuru => _bosalt
      ? AracTransferTuru.bosaltma
      : widget.aracYukleme ? AracTransferTuru.yukleme : null;
  String get _ad => _bosalt ? 'Araç Boşaltma' : _arac ? 'Araç Yükleme' : 'DAT';

  Widget _yeniSayfa() => _arac
      ? AracYukleEklePage(aracBosaltma: _bosalt)
      : const DatEklePage();

  Widget _duzenleSayfa({DatDto? belge, OfflineQueueItem? queueItem}) {
    final tur = _aracTuru ??
        AracTransferTuru.aciklamadan(belge?.aciklama);
    return tur != null
        ? AracYukleEklePage(datId: belge?.id, queueItem: queueItem,
            aracBosaltma: tur == AracTransferTuru.bosaltma)
        : DatEklePage(datId: belge?.id, queueItem: queueItem);
  }

  Future<void> _belgeyiAc(Widget sayfa) async {
    await Navigator.push(
        context, PermissionMaterialPageRoute(builder: (_) => sayfa));
    if (!mounted) return;
    _refreshOffline();
    await _load();
  }

  @override
  void initState() {
    super.initState();
    _offline.datQueueChanges.addListener(_refreshOffline);
    _offline.isOnline.addListener(_connectionChanged);
    _offline.offlineMode.addListener(_connectionChanged);
    _offline.isSyncing.addListener(_syncChanged);
    _refreshOffline();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _offline.datQueueChanges.removeListener(_refreshOffline);
    _offline.isOnline.removeListener(_connectionChanged);
    _offline.offlineMode.removeListener(_connectionChanged);
    _offline.isSyncing.removeListener(_syncChanged);
    super.dispose();
  }

  void _refreshOffline() {
    if (!mounted) return;
    setState(() {
      _offlineItems = _offline.getLocalDatDocuments().where((item) {
        final tur = item.payload['aracBosaltma'] == true
            ? AracTransferTuru.bosaltma
            : item.payload['aracYukleme'] == true ? AracTransferTuru.yukleme : null;
        return tur == _aracTuru;
      }).toList();
    });
  }

  void _connectionChanged() {
    if (mounted) _load();
  }

  void _syncChanged() {
    if (mounted && !_offline.isSyncing.value && !_offline.useOfflineData) {
      _load();
    }
  }

  Future<void> _load() async {
    final revision = ++_loadRevision;
    final offline = _offline.useOfflineData;
    setState(() {
      _loading = !offline;
      _yetkiHatasi = false;
      _serverUnavailable = offline;
      if (offline) _list = [];
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString("token_final") ?? "";
      final branches = _service
          .getBranches(token, offline: offline)
          .catchError((_) => <SubeDto>[]);
      final list = offline ? <DatDto>[] : await _service.getList(token);
      final subeler = await branches;
      if (!mounted || revision != _loadRevision) return;
      _subeMap = {
        if (prefs.getInt('sube_id') case final int id)
          id: prefs.getString('sube_adi') ?? 'Aktif Şube',
        for (final s in subeler)
          if (s.id != null) s.id!: s.ad ?? ''
      };
      _list = list;
    } catch (e) {
      if (!mounted || revision != _loadRevision) return;
      if (e is YetkiHatasi) {
        _yetkiHatasi = true;
      } else if (_offline.useOfflineData || isDocumentConnectionError(e)) {
        _serverUnavailable = true;
        _list = [];
      } else {
        UiFeedback.showException(context, e);
      }
    } finally {
      if (mounted && revision == _loadRevision) {
        setState(() => _loading = false);
      }
    }
  }

  List<DatDto> get _filtered {
    final q = _searchCtrl.text.toLowerCase().trim();
    return _list.where((d) {
      if (!_tarih.kapsar(d.tarih)) return false;
      if (_arac && AracTransferTuru.aciklamadan(d.aciklama) != _aracTuru) {
        return false;
      }
      final matchSearch = q.isEmpty ||
          (d.belgeserino ?? '').toLowerCase().contains(q) ||
          (d.sube?.ad ?? '').toLowerCase().contains(q) ||
          (d.gidecegisube?.ad ?? '').toLowerCase().contains(q) ||
          (d.belgeno ?? '').toLowerCase().contains(q) ||
          (d.aciklama ?? '').toLowerCase().contains(q);
      final matchDurum = _durumFilter == null || d.belgedurum == _durumFilter;
      return matchSearch && matchDurum;
    }).toList()
      ..sort(
          (a, b) => (b.tarih ?? DateTime(0)).compareTo(a.tarih ?? DateTime(0)));
  }

  DateTime _offlineDate(OfflineQueueItem item) {
    final dat = item.payload['dat'] as Map;
    return DateTime.tryParse(dat['tarih']?.toString() ?? '') ?? item.createdAt;
  }

  Widget _filterButton() => DocumentFilterButton(
      dateRange: _tarih,
      status: _durumFilter,
      onApply: (selection) => setState(() {
            _tarih = selection.dateRange!;
            _durumFilter = selection.status;
          }));

  @override
  Widget build(BuildContext context) {
    final rows = _filtered;
    final localRows = _offlineItems
        .where((item) => _tarih.kapsar(_offlineDate(item)))
        .toList();
    return Scaffold(
      backgroundColor: _surface,
      appBar: _buildAppBar(),
      floatingActionButton: PermissionAction(
          modules: const [801],
          access: Access.create,
          child: FloatingActionButton.extended(
            backgroundColor: _accent,
            foregroundColor: _scheme.onPrimary,
            icon: const Icon(Icons.add_rounded),
            label: Text(_bosalt ? "Araç Boşalt" : _arac ? "Araç Yükle" : "Yeni Transfer",
                style: const TextStyle(
                    fontFamily: 'Roboto', fontWeight: FontWeight.bold)),
            onPressed: () => _belgeyiAc(_yeniSayfa()),
          )),
      body: _yetkiHatasi
          ? const YetkiHatasiWidget()
          : Column(
              children: [
                _buildFilterBar(),
                Expanded(
                  child: _loading && localRows.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : !_serverUnavailable &&
                              rows.isEmpty &&
                              localRows.isEmpty
                          ? _buildEmpty()
                          : RefreshIndicator(
                              onRefresh: _load,
                              child: ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding:
                                    const EdgeInsets.fromLTRB(16, 8, 16, 80),
                                children: [
                                  if (_serverUnavailable)
                                    const ListTile(
                                      leading: Icon(Icons.cloud_off_outlined),
                                      title: Text('Çevrim dışısınız.'),
                                      subtitle: Text(
                                          'Sunucudaki belgeler şu anda alınamıyor.'),
                                    ),
                                  ...localRows.map(_buildOfflineCard),
                                  ...rows.map(_buildCard),
                                ],
                              ),
                            ),
                ),
              ],
            ),
    );
  }

  AppBar _buildAppBar() {
    return ErpPageAppBar(
      context: context,
      backgroundColor: _scheme.surface,
      foregroundColor: _scheme.onSurface,
      elevation: 0,
      title: Text(_bosalt ? "Araç Boşaltmaları" : _arac ? "Araç Yüklemeleri" : "Depo Transferleri",
          style: const TextStyle(
              fontFamily: 'Roboto', fontWeight: FontWeight.bold, fontSize: 17)),
      actions: [
        // Bekleyen offline kayıt sayacı
        ValueListenableBuilder<int>(
          valueListenable: OfflineService.instance.pendingCount,
          builder: (_, count, __) => count > 0
              ? IconButton(
                  tooltip:
                      "$count $_ad bekliyor — sync için tıkla",
                  onPressed: () => Navigator.push(
                      context,
                      PermissionMaterialPageRoute(
                          builder: (_) => const AyarlarPage())),
                  icon: Badge(
                    label: Text("$count",
                        style: const TextStyle(
                            fontFamily: 'Roboto', fontSize: 10)),
                    child: const Icon(Icons.cloud_upload_outlined),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        IconButton(
          icon: const Icon(Icons.bar_chart_rounded),
          onPressed: _openRaporlarMenu,
          tooltip: "Raporlar",
        ),
        IconButton(
          icon: const Icon(Icons.refresh_rounded),
          onPressed: _load,
          tooltip: "Yenile",
        ),
      ],
    );
  }

  void _openRaporlarMenu() {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Raporlar",
                    style: TextStyle(
                        fontFamily: 'Roboto',
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: _primary)),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                        color: _accent.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10)),
                    child:
                        Icon(Icons.warehouse_rounded, color: _accent, size: 20),
                  ),
                  title: const Text("Malzeme Ambar Durum Raporu",
                      style: TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600)),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                        context,
                        PermissionMaterialPageRoute(
                            builder: (_) => const MalzemeAmbarDurumRaporu()));
                  },
                ),
                const SizedBox(height: 4),
              ]),
        ),
      ),
    );
  }

  Widget _buildFilterBar() => Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: TextField(
          controller: _searchCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
              hintText: 'Belge No veya Şube',
              prefixIcon: Icon(Icons.search_rounded),
              suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                if (_searchCtrl.text.isNotEmpty)
                  IconButton(
                      tooltip: 'Aramayı temizle',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {});
                      }),
                _filterButton(),
              ]))));

  Widget _buildOfflineCard(OfflineQueueItem item) {
    final dat = item.payload['dat'] as Map<String, dynamic>;
    final belgeNo = dat['belgeno']?.toString() ?? '';
    final seri = dat['belgeseri']?.toString() ?? '';
    final number =
        belgeNo.startsWith('Y-') || seri.isEmpty ? belgeNo : '$seri-$belgeNo';
    final sending = _offline.isSending(item);
    final status = sending
        ? 'Gönderiliyor'
        : switch (item.status) {
            'draft' => 'Çevrim dışı taslak',
            'error' => 'Gönderilemedi',
            _ => 'Gönderim bekliyor',
          };
    final cikisSube = _subeMap[dat['subeid'] as int?] ?? '-';
    final girisSube = _subeMap[dat['gidecegisubeid'] as int?] ?? '-';
    final kalemSayisi = (item.payload['kalemler'] as List?)?.length ?? 0;

    return ErpTransferCard(
        number: number.isEmpty ? _ad : number,
        date: _dateFmt.format(_offlineDate(item)),
        source: cikisSube,
        target: girisSube,
        status: status,
        statusColor: _offlineColor,
        itemCount: kalemSayisi,
        offline: true,
        onMenu: () {
          if (!sending) _showOfflineKartMenu(item);
        },
        onTap: () {
          if (!sending) _belgeyiAc(_duzenleSayfa(queueItem: item));
        });
  }

  void _showOfflineKartMenu(OfflineQueueItem item) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(top: 12, bottom: 8),
            decoration: BoxDecoration(
                color: _scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2))),
        if (item.errorMessage != null)
          ListTile(
            leading: Icon(Icons.info_outline, color: _offlineColor),
            title: Text(item.errorMessage!),
          ),
        ListTile(
          leading: const Icon(Icons.edit_outlined, color: Colors.blue),
          title: const Text("Düzenle"),
          onTap: () async {
            Navigator.pop(context);
            await _belgeyiAc(_duzenleSayfa(queueItem: item));
          },
        ),
        if (!_offline.useOfflineData && item.status != 'draft')
          ListTile(
            leading: const Icon(Icons.sync_rounded, color: Colors.green),
            title: const Text("Şimdi Gönder"),
            onTap: () async {
              Navigator.pop(context);
              await OfflineService.instance.retryItem(item.localId);
              if (mounted) _load();
            },
          ),
        ListTile(
          leading: Icon(Icons.delete_outline, color: Colors.red.shade600),
          title: Text("Sil",
              style:
                  TextStyle(fontFamily: 'Roboto', color: Colors.red.shade600)),
          onTap: () async {
            Navigator.pop(context);
            final ok = await UiFeedback.confirm(context,
                title: "Offline $_ad Sil",
                message:
                    "Bu kayıt henüz gönderilmedi. Silinirse kaybolur. Emin misiniz?",
                destructive: true);
            if (ok == true) {
              await _offline.deleteItem(item.localId);
              if (mounted) await _load();
            }
          },
        ),
        const SizedBox(height: 8),
      ])),
    );
  }

  Widget _buildCard(DatDto d) => ErpTransferCard(
        number: d.belgeserino ?? '-',
        date: d.tarih == null ? '-' : _dateFmt.format(d.tarih!),
        source: d.sube?.ad ?? _subeMap[d.subeid] ?? '-',
        target: d.gidecegisube?.ad ?? _subeMap[d.gidecegisubeid] ?? '-',
        status: BelgeDurumHelper.adById(d.belgedurum),
        statusColor: BelgeDurumHelper.renkById(d.belgedurum),
        itemCount: d.dathareket.length,
        onMenu: () => _showKartMenu(context, d),
        onTap: () => _belgeyiAc(_duzenleSayfa(belge: d)),
      );

  void _showKartMenu(BuildContext context, DatDto d) {
    final taslak = (d.belgedurum ?? 0) == 0;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              decoration: BoxDecoration(
                  color: _scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2))),
          // Düzenle ve Sil sadece taslak belgede göster
          if (taslak) ...[
            ListTile(
              leading: const Icon(Icons.edit_outlined, color: Colors.blue),
              title: const Text("Düzenle"),
              onTap: () async {
                Navigator.pop(context);
                await _belgeyiAc(_duzenleSayfa(belge: d));
              },
            ),
          ],
          ListTile(
            leading: Icon(
              taslak ? Icons.check_circle_outline_rounded : Icons.undo_rounded,
              color: taslak ? _scheme.primary : Colors.orange.shade700,
            ),
            title: Text(
              taslak ? "Belgeyi Tamamla" : "Taslağa Çek",
              style: TextStyle(
                  fontFamily: 'Roboto',
                  color: taslak ? _scheme.primary : Colors.orange.shade700),
            ),
            onTap: () async {
              Navigator.pop(context);
              await _belgeDurumDegistir(d, taslak ? 1 : 0);
            },
          ),
          // Sil sadece taslak belgede göster
          if (taslak)
            ListTile(
              leading: Icon(Icons.delete_outline, color: Colors.red.shade600),
              title: Text("Sil",
                  style: TextStyle(
                      fontFamily: 'Roboto', color: Colors.red.shade600)),
              onTap: () async {
                Navigator.pop(context);
                await _silDat(d);
              },
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Future<void> _belgeDurumDegistir(DatDto d, int yeniDurum) async {
    final taslakaMi = yeniDurum == 0;
    final onay = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: taslakaMi
                    ? _scheme.primaryContainer
                    : _scheme.primaryContainer,
              ),
              child: Icon(
                taslakaMi
                    ? Icons.undo_rounded
                    : Icons.check_circle_outline_rounded,
                size: 36,
                color: taslakaMi ? Colors.orange.shade700 : _scheme.primary,
              ),
            ),
            const SizedBox(height: 12),
            Text(taslakaMi ? "Taslağa Çek" : "Belgeyi Tamamla",
                style: const TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Text(
              taslakaMi
                  ? "${d.belgeserino ?? d.belgeno ?? 'Bu kayıt'} taslak durumuna alınacak."
                  : "${d.belgeserino ?? d.belgeno ?? 'Bu kayıt'} tamamlandı olarak işaretlenecek.",
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 13,
                  color: _scheme.onSurfaceVariant,
                  height: 1.5),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: OutlinedButton(
                onPressed: () => Navigator.pop(context, false),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text("Vazgeç"),
              )),
              const SizedBox(width: 12),
              Expanded(
                  child: PermissionAction(
                      modules: const [801],
                      access: Access.create,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: taslakaMi
                              ? Colors.orange.shade700
                              : _scheme.primary,
                          foregroundColor: _scheme.onPrimary,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          elevation: 0,
                        ),
                        child: Text(taslakaMi ? "Taslağa Çek" : "Tamamla",
                            style: const TextStyle(
                                fontFamily: 'Roboto',
                                fontWeight: FontWeight.bold)),
                      ))),
            ]),
          ]),
        ),
      ),
    );

    if (onay != true || !mounted) return;

    // ── Offline mod veya internet yoksa kuyruğa al ─────────────────────
    final manuelOffline = await OfflineService.instance.getOfflineMode();
    final internetYok = !OfflineService.instance.isOnline.value;
    if (manuelOffline || internetYok) {
      await OfflineService.instance.enqueue('dat_status_change', {
        'datId': d.id!,
        'durum': yeniDurum,
      });
      if (!mounted) return;
      UiFeedback.showSuccess(
          context,
          taslakaMi
              ? "Taslağa çekme kuyruğa alındı"
              : "Tamamlama kuyruğa alındı");
      return;
    }

    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => Center(
                child: Card(
              shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(20))),
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    Text(taslakaMi ? "Taslağa alınıyor..." : "Tamamlanıyor...",
                        style: const TextStyle(
                            fontFamily: 'Roboto',
                            fontSize: 14,
                            fontWeight: FontWeight.w500)),
                  ])),
            )));

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString("token_final") ?? "";
      await _service.belgeDurumGuncelle(token, d.id!, yeniDurum);
      if (!mounted) return;
      Navigator.of(context).pop();
      if (taslakaMi) {
        UiFeedback.showWarning(context, "$_ad taslağa alındı");
      } else {
        UiFeedback.showUpdated(context, "$_ad tamamlandı");
      }
      _load();
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      UiFeedback.showException(context, e);
    }
  }

  Future<void> _silDat(DatDto d) async {
    final confirm = await UiFeedback.confirm(
      context,
      title: "$_ad Sil",
      message:
          "${d.belgeserino ?? d.belgeno ?? 'Bu kayıt'} silinecek. Emin misiniz?",
      destructive: true,
    );
    if (confirm != true || !mounted) return;

    // ── Offline mod veya internet yoksa kuyruğa al ─────────────────────
    final manuelOffline = await OfflineService.instance.getOfflineMode();
    final internetYok = !OfflineService.instance.isOnline.value;
    if (manuelOffline || internetYok) {
      await _offline.enqueue('dat_delete', {'datId': d.id!});
      if (!mounted) return;
      UiFeedback.showSuccess(context, "Silme işlemi kuyruğa alındı");
      await _load();
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString("token_final") ?? "";
      await _service.deleteDat(token, d.id!);
      if (mounted) {
        setState(() => _list = _list.where((item) => item.id != d.id).toList());
        UiFeedback.showDeleted(context, "$_ad silindi");
        await _load();
      }
    } catch (e) {
      if (mounted) UiFeedback.showException(context, e);
    }
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(_arac ? Icons.local_shipping_rounded : Icons.swap_horiz_rounded,
              size: 64, color: _scheme.outlineVariant),
          const SizedBox(height: 12),
          Text(_arac ? "$_ad bulunamadı" : "Transfer bulunamadı",
              style: TextStyle(
                  fontFamily: 'Roboto',
                  color: _scheme.onSurfaceVariant,
                  fontSize: 16)),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text("Yenile"),
          ),
        ],
      ),
    );
  }
}
