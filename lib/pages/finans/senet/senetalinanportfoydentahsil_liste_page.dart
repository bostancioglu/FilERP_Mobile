import '../../../services/finans/negotiable_collection_service.dart';
import '../../../services/offline/offline_service.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/widgets/permission_page.dart';
import '../../../widgets/erp_page_style.dart';
import '../../../widgets/erp_ui.dart';
import 'package:flutter/material.dart';
import '../../../helpers/bordro_durum_islem.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../services/finans/senetalinanportfoydentahsil_service.dart';
import '../../../models/entities/finans/senet/senetalinanportfoydentahsil_dto.dart';
import '../../../helpers/response.dart';
import '../../../helpers/ui_feedback.dart';
import '../../../helpers/cek_couples.dart';
import '../../../widgets/yetki_hatasi_widget.dart';
import 'senetalinanportfoydentahsil_ekle_page.dart';

class SenetalinanportfoydentahsilListePage extends StatefulWidget {
  const SenetalinanportfoydentahsilListePage({super.key});

  @override
  State<SenetalinanportfoydentahsilListePage> createState() =>
      _SenetalinanportfoydentahsilListePageState();
}

class _SenetalinanportfoydentahsilListePageState
    extends State<SenetalinanportfoydentahsilListePage> {
  ColorScheme get _scheme => Theme.of(context).colorScheme;
  Color get _kDark => _scheme.onSurface;
  Color get _kBg => Theme.of(context).scaffoldBackgroundColor;
  Color get _kBlue => _scheme.primary;
  Color get _kGreen => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF6EE7B7)
      : const Color(0xFF0E7C5A);
  Color get _kGold => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFFCD34D)
      : const Color(0xFF9A6700);

  List<SenetalinanportfoydentahsilDto> _all = [];
  List<SenetalinanportfoydentahsilDto> _filtered = [];
  bool _loading = true;
  bool _yetkiHatasi = false;

  final _searchCtrl = TextEditingController();
  final _moneyFmt = NumberFormat('#,##0.00', 'tr_TR');
  final _dateFmt = DateFormat('dd.MM.yyyy');

  @override
  void initState() {
    super.initState();
    OfflineService.instance.isSyncing.addListener(_syncChanged);
    _load();
  }

  @override
  void dispose() {
    OfflineService.instance.isSyncing.removeListener(_syncChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _syncChanged() {
    if (mounted && !OfflineService.instance.isSyncing.value) _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _yetkiHatasi = false;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token_final') ?? '';
      final data = await SenetalinanportfoydentahsilService().getAll(token);
      if (!mounted) return;
      setState(() {
        _all = data;
        _filtered = List.from(data);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (e is YetkiHatasi) {
        setState(() {
          _yetkiHatasi = true;
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
        UiFeedback.showException(context, e);
      }
    }
  }

  void _search(String text) {
    final s = text.toLowerCase();
    setState(() {
      _filtered = s.isEmpty
          ? List.from(_all)
          : _all
              .where((c) =>
                  (c.KasaAd ?? '').toLowerCase().contains(s) ||
                  (c.BankahesapAd ?? '').toLowerCase().contains(s) ||
                  (c.Belgeserino ?? '').toLowerCase().contains(s))
              .toList();
    });
  }

  Future<void> _delete(SenetalinanportfoydentahsilDto c) async {
    final local = c.Id?.startsWith('local:') == true;
    if (!local && OfflineService.instance.useOfflineData) {
      UiFeedback.showError(context, 'Sunucudaki bordroyu silmek için bağlantı gerekli.');
      return;
    }
    final onay = await UiFeedback.confirm(context,
        title: 'Tahsil Bordrosu Sil',
        message:
            'Bu tahsil bordrosu silinecek, senetler tekrar beklemede duruma dönecek. Emin misiniz?',
        confirmLabel: 'Sil',
        cancelLabel: 'Vazgeç',
        destructive: true);
    if (!onay || !mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token_final') ?? '';
      if (local) {
        await OfflineService.instance.deleteItem(c.Id!.substring(6));
      } else {
        await SenetalinanportfoydentahsilService().removeWithItems(token, c.Id!);
      }
      if (!mounted) return;
      UiFeedback.showDeleted(context, 'Tahsil bordrosu silindi.');
      _load();
    } catch (e) {
      if (mounted) UiFeedback.showException(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: _buildAppBar(),
      body: _yetkiHatasi
          ? const YetkiHatasiWidget()
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  _buildSearchBar(),
                  _buildCountHeader(),
                  Expanded(child: _buildList()),
                ]),
      floatingActionButton: PermissionAction(
          modules: [1020],
          access: Access.create,
          child: FloatingActionButton.extended(
            backgroundColor: _kBlue,
            foregroundColor: _scheme.onPrimary,
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Yeni Tahsil',
                style: TextStyle(
                    fontFamily: 'Roboto', fontWeight: FontWeight.w600)),
            onPressed: () async {
              await Navigator.push(
                  context,
                  PermissionMaterialPageRoute(
                      builder: (_) =>
                          const SenetalinanportfoydentahsilEklePage()));
              _load();
            },
          )),
    );
  }

  PreferredSizeWidget _buildAppBar() => ErpPageAppBar(
        context: context,
        backgroundColor: _scheme.surface,
        foregroundColor: _kDark,
        elevation: 0,
        centerTitle: false,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Müşteri Senet Portföyden Tahsil',
              style: TextStyle(
                  fontFamily: 'Roboto',
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  color: _kDark)),
        ]),
        actions: [
          IconButton(
              tooltip: 'Yenile',
              icon: Icon(Icons.refresh_rounded, color: _kDark),
              onPressed: _load),
        ],
        bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: _scheme.surfaceContainerLow)),
      );

  Widget _buildSearchBar() => Container(
        color: _scheme.surface,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: TextField(
          controller: _searchCtrl,
          onChanged: _search,
          style: TextStyle(fontFamily: 'Roboto', fontSize: 14, color: _kDark),
          decoration: InputDecoration(
            hintText: 'Kasa, banka veya belge no...',
            hintStyle: TextStyle(
                fontFamily: 'Roboto',
                fontSize: 13,
                color: _scheme.onSurfaceVariant),
            prefixIcon: Icon(Icons.search_rounded,
                color: _scheme.onSurfaceVariant, size: 20),
            suffixIcon: _searchCtrl.text.isNotEmpty
                ? IconButton(
                    icon: Icon(Icons.close_rounded,
                        size: 18, color: _scheme.onSurfaceVariant),
                    onPressed: () {
                      _searchCtrl.clear();
                      _search('');
                    })
                : null,
            filled: true,
            fillColor: _kBg,
            contentPadding:
                const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none),
          ),
        ),
      );

  Widget _buildCountHeader() => ErpListOverview(
      count: _searchCtrl.text.isNotEmpty
          ? '${_filtered.length} sonuç bulundu'
          : '${_all.length} bordro');

  Widget _buildList() {
    if (_filtered.isEmpty) return _buildEmptyState();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      itemCount: _filtered.length,
      itemBuilder: (_, i) => _buildCard(_filtered[i]),
    );
  }

  Widget _buildEmptyState() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.savings_outlined, size: 64, color: _scheme.outlineVariant),
          const SizedBox(height: 12),
          Text('Henüz tahsil kaydı yok',
              style: TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 15,
                  color: _scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500)),
        ]),
      );

  Widget _buildCard(SenetalinanportfoydentahsilDto c) {
    const collection = NegotiableCollectionService(NegotiableCollection.portfolioNote);
    final item = collection.pendingItems
        .where((item) => c.Id == 'local:${item.localId}').firstOrNull;
    if (item != null) {
      final locked = OfflineService.instance.isSending(item) ||
          item.payload['serverId'] != null || item.payload['sendAttempted'] == true;
      return ErpDocumentCard(
        number: c.Belgeserino ?? 'Tahsil bordrosu',
        date: c.Tarih == null ? '-' : _dateFmt.format(c.Tarih!),
        customer: collection.kind.label,
        customerCode: '',
        amount: '${_moneyFmt.format(c.toplamTutar)} ₺',
        status: item.status == 'error' ? 'Gönderilemedi' : 'Gönderim bekliyor',
        statusColor: _kGold,
        icon: Icons.cloud_upload_outlined,
        onTap: item.errorMessage == null ? null
            : () => UiFeedback.showError(context, item.errorMessage!),
        action: locked || !AuthorizationSession.instance.can(collection.kind.module, Access.create)
            ? null
            : IconButton(tooltip: 'Bekleyen bordroyu sil', icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(c)),
      );
    }
    final taslak = c.Belgedurum == 0;
    final durumRenk = taslak ? _kGold : _kGreen;
    final hedef =
        c.Tahsilyeri == 1 ? (c.KasaAd ?? 'Kasa') : (c.BankahesapAd ?? 'Banka');
    void islemler() => BordroDurumIslem.goster(context,
        prefix: 'Senetalinanportfoydentahsil',
        id: c.Id!,
        taslak: taslak,
        baslik: c.Belgeserino ?? '',
        yenile: _load);
    return ErpSwipeDelete(
      key: ValueKey(c.Id),
      onDelete: !AuthorizationSession.instance.any([1020], Access.delete)
          ? null
          : () => _delete(c),
      child: ErpDocumentCard(
        number: c.Belgeserino?.isNotEmpty == true ? c.Belgeserino! : 'Bordro',
        date: c.Tarih != null ? _dateFmt.format(c.Tarih!) : '-',
        customer: hedef,
        customerCode: '',
        amount: '${_moneyFmt.format(c.toplamTutar)} ₺',
        status:
            '${BelgeDurumCouples.adByValue(c.Belgedurum)} · ${c.senetSayisi} senet',
        statusColor: durumRenk,
        icon: Icons.receipt_long_rounded,
        onTap: AuthorizationSession.instance.can(1020, Access.create)
            ? islemler
            : null,
        action: !(AuthorizationSession.instance.can(1020, Access.create) ||
                AuthorizationSession.instance.can(1020, Access.delete))
            ? null
            : PopupMenuButton<String>(
                tooltip: 'İşlemler',
                icon: Icon(Icons.more_horiz_rounded,
                    color: _scheme.onSurfaceVariant),
                onSelected: (v) {
                  if (v == 'delete') {
                    _delete(c);
                  } else {
                    islemler();
                  }
                },
                itemBuilder: (_) => [
                  if (AuthorizationSession.instance.can(1020, Access.create))
                    const PopupMenuItem(
                        value: 'status', child: Text('Bordro İşlemleri')),
                  if (AuthorizationSession.instance.any([1020], Access.delete))
                    PopupMenuItem(
                        value: 'delete',
                        child: Text('Sil',
                            style: TextStyle(
                                fontFamily: 'Roboto', color: _scheme.error))),
                ],
              ),
      ),
    );
  }
}
