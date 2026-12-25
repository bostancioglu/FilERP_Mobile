import '../widgets/home_brand_icon.dart';
import '../theme/erp_motion.dart';
import 'package:FilERP/theme/home_motion.dart';
import '../theme/theme_controller.dart';
import '../widgets/workspace_home.dart';
import '../models/entities/fatura/fatura_list_dto.dart';
import '../models/entities/depo/dat_dto.dart';
import '../widgets/admin_dashboard_button.dart';
import '../widgets/home_shortcuts.dart';
import '../widgets/home_summary_motion.dart';
import 'package:FilERP/services/auth/menu_access.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/widgets/corporate_menu_icon.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/kullanici_plasiyer_helper.dart';
import '../services/depo/dat/dat_service.dart';
import '../services/fatura/fatura_service.dart';
import '../services/irsaliye/irsaliye_service.dart';
import '../services/offline/offline_service.dart';
import '../services/rapor/rapor_api.dart';
import '../services/rapor/tahsilat_rapor_service.dart';
import '../services/auth/operation_visibility.dart';
import '../services/finans/negotiable_collection_service.dart';
import '../models/entities/finans/tahsilat/tahsilat_dto.dart';
import '../services/siparis/siparis_service.dart';
import 'rapor/ortak/rapor_modelleri.dart';

/// FilERP Modern ana sayfası; modül işlemleri HomePage üzerinden açılır.
class AnaSayfaYeniTasarimPage extends StatefulWidget {
  final ErpDesign design;
  final String kullanici;
  final String firma;
  final String sube;
  final Map<String, VoidCallback> aksiyonlar;

  const AnaSayfaYeniTasarimPage({
    super.key,
    this.design = ErpDesign.modern,
    required this.kullanici,
    required this.firma,
    required this.sube,
    required this.aksiyonlar,
  });

  @override
  State<AnaSayfaYeniTasarimPage> createState() =>
      _AnaSayfaYeniTasarimPageState();
}

class _Modul {
  final String ad, alt, ikon;
  final Color renk;
  const _Modul(this.ad, this.alt, this.ikon, this.renk);
}

class _Grup {
  final String baslik;
  final List<_Modul> moduller;
  const _Grup(this.baslik, this.moduller);
}

/// Hızlı düğme görünümü (modül adı → etiket, ikon, renk)
class _Hizli {
  final String etiket;
  final IconData ikon;
  const _Hizli(this.etiket, this.ikon);
}

/// Açık / koyu tema renkleri
class _Renk {
  final bool koyu;
  final Color zemin, kart, yazi, soluk, ayrac;
  const _Renk._(
      this.koyu, this.zemin, this.kart, this.yazi, this.soluk, this.ayrac);

  factory _Renk.of(BuildContext c) => Theme.of(c).brightness == Brightness.dark
      ? const _Renk._(true, Color(0xFF0F1420), Color(0xFF1B2233),
          Color(0xFFF3F4F6), Color(0xFF9CA3AF), Color(0xFF2A3347))
      : const _Renk._(false, Color(0xFFF4F6FB), Colors.white, Color(0xFF111827),
          Color(0xFF6B7280), Color(0xFFE5E7EB));
}

const _lacivert = Color(0xFF14213D);
const _indigo = Color(0xFF3949AB);

const _gruplar = <_Grup>[
  _Grup('Satış', [
    _Modul('Fatura', 'Satış ve alış faturaları', 'fatura', Color(0xFF2563EB)),
    _Modul('İrsaliye', 'Sevk ve alış irsaliyeleri', 'satis_irsaliyesi',
        Color(0xFF0EA5A4)),
    _Modul(
        'Sipariş', 'Alış / satış siparişleri', 'siparisler', Color(0xFF7C3AED)),
    _Modul(
        'Teklif', 'Satış ve alış teklifleri', 'siparisler', Color(0xFF3949AB)),
  ]),
  _Grup('Stok ve Depo', [
    _Modul('Stok', 'Stok kartları ve bakiye', 'stok', Color(0xFFF59E0B)),
    _Modul(
        'Stok Sayımı', 'Barkodla sayım ve farklar', 'stok', Color(0xFFF59E0B)),
    _Modul('Depo', 'DAT ve araç transferleri', 'dat', Color(0xFF16A34A)),
    _Modul('Ambar G/Ç', 'Ambar giriş / çıkış', 'ambargc', Color(0xFFEA580C)),
  ]),
  _Grup('Finans ve Cari', [
    _Modul('Finans', 'Kasa, banka, çek, senet', 'finansnew', Color(0xFF0891B2)),
    _Modul('Cari', 'Müşteri / tedarikçi', 'cari', Color(0xFFDB2777)),
  ]),
  _Grup('Analiz', [
    _Modul('Raporlama', 'Plasiyer özeti, ekstre, Z raporu', 'raporlama',
        Color(0xFF4F46E5)),
  ]),
];

const _hizliTanim = <String, _Hizli>{
  'Fatura': _Hizli('Fatura', Icons.receipt_long_rounded),
  'Finans': _Hizli('Finans', Icons.payments_rounded),
  'Tahsilat': _Hizli('Tahsilat', Icons.payments_outlined),
  'Çek': _Hizli('Çek', Icons.receipt_outlined),
  'Senet': _Hizli('Senet', Icons.description_outlined),
  'Kasa': _Hizli('Kasa', Icons.account_balance_wallet_outlined),
  'Banka': _Hizli('Banka', Icons.account_balance_outlined),
  'Ödemeler': _Hizli('Ödemeler', Icons.price_check_outlined),
  'Depo': _Hizli('Depo', Icons.local_shipping_rounded),
  'Araç Yükle': _Hizli('Araç Yükle', Icons.local_shipping_rounded),
  'Araç Boşalt': _Hizli('Araç Boşalt', Icons.move_to_inbox_outlined),
  'Raporlama': _Hizli('Raporlar', Icons.person_pin_circle_rounded),
  'Stok': _Hizli('Stok\nSorgu', Icons.inventory_2_rounded),
  'Stok Sayımı': _Hizli('Stok Sayımı', Icons.fact_check_outlined),
  'Cari': _Hizli('Cari\nHesaplar', Icons.business_rounded),
  'İrsaliye': _Hizli('İrsaliye', Icons.local_shipping_outlined),
  'Sipariş': _Hizli('Sipariş', Icons.assignment_rounded),
  'Teklif': _Hizli('Teklif', Icons.request_quote_outlined),
  'Ambar G/Ç': _Hizli('Ambar\nG/Ç', Icons.warehouse_rounded),
};

const _varsayilanHizli = ['Fatura', 'Finans', 'Depo', 'Raporlama'];
const _kullanimAnahtari = 'ana_sayfa_modul_kullanim';

class _AnaSayfaYeniTasarimPageState extends State<AnaSayfaYeniTasarimPage> {
  String _ara = '';
  String get _hizliAnahtari => 'modern_quick_access_v1_${widget.kullanici}';

  @override
  void dispose() {
    AuthorizationSession.instance.removeListener(_permissionsChanged);
    OperationVisibility.changes.removeListener(_permissionsChanged);
    OfflineService.instance.pendingCount.removeListener(_reloadSummary);
    OfflineService.instance.isOnline.removeListener(_reloadSummary);
    OfflineService.instance.offlineMode.removeListener(_reloadSummary);
    super.dispose();
  }

  // Sık kullanılanlar
  Map<String, int> _kullanim = {};

  // Günün özeti (null = alınamadı)
  bool _ozetYukleniyor = true;
  int _summaryRequest = 0;
  double? _satis, _tahsilat;
  HomePeriod _donem = HomePeriod.day;
  bool _donemYukleniyor = false;
  // Bu oturumda alınmış dönem özetleri; yenileme ve yetki değişiminde boşalır.
  final _donemOzetleri =
      <HomePeriod, ({double satis, double tahsilat, List<double> trend})>{};
  List<HomeActivity> _recent = const [];
  List<double> _trend = const [];

  // Rozetler: modül adı → taslak belge sayısı
  final Map<String, int> _taslak = {};

  late _Renk _t;

  @override
  void initState() {
    super.initState();
    AuthorizationSession.instance.addListener(_permissionsChanged);
    OperationVisibility.changes.addListener(_permissionsChanged);
    OfflineService.instance.pendingCount.addListener(_reloadSummary);
    OfflineService.instance.isOnline.addListener(_reloadSummary);
    OfflineService.instance.offlineMode.addListener(_reloadSummary);
    _kullanimYukle();
    _verileriYukle();
  }

  void _permissionsChanged() {
    if (!mounted) return;
    setState(() {
      _ozetYukleniyor = true;
      _donemYukleniyor = false;
      _donemOzetleri.clear();
      _satis = null;
      _tahsilat = null;
      _taslak.clear();
      _recent = const [];
      _trend = const [];
    });
    _verileriYukle();
  }

  // ── Sık kullanılanlar ──────────────────────────────────────────────────────
  Future<void> _kullanimYukle() async {
    final p = await SharedPreferences.getInstance();
    final ham = p.getString(_kullanimAnahtari);
    if (ham == null) return;
    try {
      final m = (jsonDecode(ham) as Map)
          .map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
      if (mounted) setState(() => _kullanim = m);
    } catch (_) {}
  }

  Future<void> _kullanimKaydet(String ad) async {
    _kullanim[ad] = (_kullanim[ad] ?? 0) + 1;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kullanimAnahtari, jsonEncode(_kullanim));
  }

  List<String> get _hizliVarsayilanlar {
    final sirali = _kullanim.entries.where((e) => _hizliGorunur(e.key)).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final liste = [for (final e in sirali.take(4)) e.key];
    for (final v in _varsayilanHizli) {
      if (liste.length >= 4) break;
      if (_hizliGorunur(v) && !liste.contains(v)) liste.add(v);
    }
    return liste;
  }

  void _git(String ad) {
    _kullanimKaydet(ad);
    final f = widget.aksiyonlar[ad];
    if (f != null) f();
  }

  // ── Gerçek veri: günün özeti + taslak sayıları ─────────────────────────────
  Future<T?> _g<T>(Future<T> Function() getir) async {
    try {
      return await getir();
    } catch (e) {
      debugPrint('Ana sayfa verisi alınamadı: $e');
      return null;
    }
  }

  void _reloadSummary() {
    if (mounted) _yenile();
  }

  Future<void> _yenile() {
    _donemOzetleri.clear();
    return _verileriYukle();
  }

  void _donemSec(HomePeriod donem) {
    if (donem == _donem) return;
    final hazir = _donemOzetleri[donem];
    setState(() {
      _donem = donem;
      _donemYukleniyor = hazir == null;
      // Önceki dönemin tutarı yeni dönemin altında gösterilmez.
      _satis = hazir?.satis;
      _tahsilat = hazir?.tahsilat;
      if (hazir != null) _trend = hazir.trend;
    });
    if (hazir == null) _verileriYukle();
  }

  Future<void> _verileriYukle() async {
    final request = ++_summaryRequest;
    final donem = _donem;
    final revision = AuthorizationSession.instance.revision;
    final p = await SharedPreferences.getInstance();
    final token = p.getString('token_final') ?? '';
    final kp = await KullaniciPlasiyerHelper.getir();
    if (revision != AuthorizationSession.instance.revision) return;
    final now = DateTime.now();
    final bugun = DateTime(now.year, now.month, now.day);
    final baslangic = donem.start(now);
    final yarin = DateTime(now.year, now.month, now.day + 1);
    bool donemdeMi(DateTime? d) =>
        d != null && !d.isBefore(baslangic) && d.isBefore(yarin);
    bool bugunMu(DateTime? d) =>
        d != null &&
        d.year == bugun.year &&
        d.month == bugun.month &&
        d.day == bugun.day;

    const tahsilatRaporu = TahsilatRaporService();
    final salespersonId = kp.kilitli ? kp.plasiyerid : null;
    final access = AuthorizationSession.instance;
    final offline = OfflineService.instance.useOfflineData;
    final drafts = widget.design == ErpDesign.modern;
    final s = await Future.wait<Object?>([
      AuthorizationSession.instance.can(301, Access.read)
          ? _g(() => FaturaService().getSatisFaturaList(token))
          : Future.value(null),
      drafts && !offline && access.can(501, Access.read)
          ? _g(() => IrsaliyeService().getList(token))
          : Future.value(null),
      drafts && !offline && access.can(401, Access.read)
          ? _g(() => SiparisService().getSatisList(token))
          : Future.value(null),
      widget.design != ErpDesign.pusula &&
              !offline &&
              access.can(801, Access.read)
          ? _g(() => DatService().getList(token))
          : Future.value(null),
      (access.can(1025, Access.create) ||
              access.any([1025, 6000, 6001, 201, 5101, 5103], Access.read) ||
              NegotiableCollection.values.any((kind) =>
                  access.can(kind.module, Access.read) ||
                  access.can(kind.module, Access.create)))
          ? _g(() => tahsilatRaporu.documents(token,
              start: baslangic,
              end: bugun,
              salespersonId: salespersonId,
              includeUnassigned: kp.kilitli))
          : Future.value(null),
      access.any([5031, 1003, 5101], Access.read)
          ? _g(() => tahsilatRaporu.cashMovements(
              start: baslangic, end: bugun, salespersonId: salespersonId))
          : Future.value(null),
    ]);

    final faturalar = s[0] as List<FaturaListDto>?;
    final irsaliyeler = s[1] as List?;
    final siparisler = s[2] as List?;
    final datlar = s[3] as List<DatDto>?;
    final tahsilatlar = s[4] as List<TahsilatDto>?;
    final kasa = s[5] as List<RaporKayit>?;

    // Satış: seçili dönemdeki tamamlanmış satış faturaları (liste yetkisi yoksa özet görünümünden)
    double? satis;
    if (faturalar != null) {
      satis = faturalar
          .where((f) => f.belgedurum == 1 && donemdeMi(f.tarih))
          .fold<double>(0, (t, f) => t + (f.genelToplam ?? 0));
    } else if (!offline && access.can(5103, Access.read)) {
      final v = await _g(() => RaporApi.post('VW_Faturairsaliyeicmali/Query',
          RaporApi.filtre(tarih1: baslangic, tarih2: bugun)));
      if (v != null) {
        satis = v
            .where((r) => r.i('belgeturu') == 1)
            .fold<double>(0, (t, r) => t + r.d('geneltoplam'));
      }
    }

    final tahsilat = TahsilatRaporService.total(tahsilatlar, kasa);

    int taslak(List? l) =>
        l == null ? -1 : l.where((x) => x.belgedurum == 0).length;
    final t = {
      'Fatura': taslak(faturalar),
      'İrsaliye': taslak(irsaliyeler),
      'Sipariş': taslak(siparisler),
      'Depo': taslak(datlar)
    };

    if (!mounted ||
        request != _summaryRequest ||
        revision != AuthorizationSession.instance.revision) return;
    setState(() {
      if (widget.design == ErpDesign.atlas) {
        final sales = (faturalar ?? <FaturaListDto>[])
            .where((f) => f.belgedurum == 1 && bugunMu(f.tarih))
            .toList()
          ..sort((a, b) => a.tarih!.compareTo(b.tarih!));
        _recent = [
          for (final f in sales)
            HomeActivity(f.tarih!, 'Satış Faturası',
                f.cari?.Ad ?? f.belgeserino ?? '', f.genelToplam),
          if (access.can(1025, Access.read))
            for (final t in tahsilatlar ?? <TahsilatDto>[])
              if (bugunMu(t.Tarih))
                HomeActivity(t.Tarih!, 'Tahsilat',
                    t.CariAd ?? t.Belgeserino ?? '', t.Tahsilattutari),
          for (final d in datlar ?? <DatDto>[])
            if (bugunMu(d.tarih) && d.belgedurum == 1)
              HomeActivity(
                  d.tarih!,
                  switch (AracTransferTuru.aciklamadan(d.aciklama)) {
                    AracTransferTuru.yukleme => 'Araç Yükle',
                    AracTransferTuru.bosaltma => 'Araç Boşalt',
                    null => 'Depo',
                  },
                  d.belgeserino ?? '',
                  null),
        ]..sort((a, b) => b.date.compareTo(a.date));
      }
      final trend = widget.design != ErpDesign.atlas || faturalar == null
          ? const <double>[]
          : homeTrend(donem, now, [
              for (final f in faturalar)
                if (f.belgedurum == 1 && donemdeMi(f.tarih))
                  (date: f.tarih!, amount: f.genelToplam ?? 0.0)
            ]);
      if (satis != null && tahsilat != null) {
        _donemOzetleri[donem] =
            (satis: satis, tahsilat: tahsilat, trend: trend);
      }
      // Yükleme sürerken hazır başka bir döneme geçilmiş olabilir.
      if (donem == _donem) {
        _satis = satis;
        _tahsilat = tahsilat;
        _trend = trend;
        _donemYukleniyor = false;
      }
      _ozetYukleniyor = false;
      _taslak
        ..clear()
        ..addEntries(t.entries.where((e) => e.value > 0));
    });
  }

  // ── Görünüm ────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) =>
      HomeMotion(
      loading: _ozetYukleniyor || _donemYukleniyor,
      revision: _donem,
      child: _home(context));

  Widget _home(BuildContext context) {
    if (widget.design.isWorkspace) {
      final field = widget.design == ErpDesign.pusula;
      return WorkspaceHome(
        key: ValueKey(widget.design),
        field: field,
        user: widget.kullanici,
        company: widget.firma,
        branch: widget.sube,
        actions: widget.aksiyonlar,
        shortcuts: [
          if (widget.aksiyonlar.containsKey('Satış Faturası') &&
              MenuAccess.readable('Satış Faturası'))
            HomeShortcut(
                'Satış Faturası',
                'Satış Faturası',
                Icons.receipt_long_outlined,
                widget.aksiyonlar['Satış Faturası']!),
          for (final entry in _hizliTanim.entries)
            if (_hizliGorunur(entry.key))
              HomeShortcut(entry.key, entry.key, entry.value.ikon,
                  widget.aksiyonlar[entry.key]!),
        ],
        sales: _satis,
        collections: _tahsilat,
        loading: _ozetYukleniyor,
        summaryLoading: _donemYukleniyor,
        period: _donem,
        onPeriod: _donemSec,
        trend: _trend,
        recent: _recent,
        refresh: _yenile,
      );
    }
    _t = _Renk.of(context);
    final q = _ara.trim().toLowerCase();
    final gruplar = [
      for (final g in _gruplar)
        _Grup(g.baslik, [
          for (final m in g.moduller)
            if (MenuAccess.visible(m.ad) &&
                (q.isEmpty ||
                    m.ad.toLowerCase().contains(q) ||
                    m.alt.toLowerCase().contains(q)))
              m
        ]),
    ].where((g) => g.moduller.isNotEmpty).toList();

    return Scaffold(
      backgroundColor: _t.zemin,
      bottomNavigationBar: HomeStage(.60, spring: true, child: _altCubuk()),
      body: RefreshIndicator(
        onRefresh: _yenile,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
                child: HomeStage(.04, height: -20, child: _ust(context))),
            const SliverToBoxAdapter(
                child: Align(
                    alignment: Alignment.centerRight,
                    child: AdminDashboardButton())),
            SliverToBoxAdapter(
                child: q.isEmpty
                    ? HomeStage(.16, scale: .93, child: _gunOzeti())
                    : const SizedBox.shrink()),
            SliverToBoxAdapter(
                child: q.isEmpty ? _hizliIslemler() : const SizedBox.shrink()),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (q.isEmpty)
                    _anaEkranKartlari()
                  else
                    for (final g in gruplar) _grupPaneli(g),
                  if (q.isNotEmpty && gruplar.isEmpty)
                    Padding(
                        padding: const EdgeInsets.only(top: 60),
                        child: Center(
                            child: Text('Sonuç yok',
                                style: TextStyle(color: _t.soluk)))),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => widget.aksiyonlar['Çıkış']?.call(),
                    icon: const CorporateMenuIcon('Çıkış', size: 22),
                    label: const Text('Çıkış Yap'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFEF4444),
                      side: const BorderSide(color: Color(0xFFFCA5A5)),
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Üst alan ───────────────────────────────────────────────────────────────
  Widget _ust(BuildContext context) => Container(
        padding: EdgeInsets.fromLTRB(
            14, MediaQuery.of(context).padding.top + 8, 14, 12),
        decoration: const BoxDecoration(
          color: _lacivert,
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
        ),
        child: Column(children: [
          Row(children: [
            const HomeBrandIcon(),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('FilERP Mobile',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w800),
                        overflow: TextOverflow.ellipsis),
                    Tooltip(
                        message: 'Şube değiştir',
                        child: InkWell(
                            key: const ValueKey('branch-switch'),
                            onTap: widget.aksiyonlar['Şube Değiştir'],
                            child: Row(children: [
                              Expanded(
                                  child: Text(
                                      '${widget.firma} • ${widget.sube}',
                                      style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 11.5),
                                      overflow: TextOverflow.ellipsis)),
                              const Icon(Icons.expand_more_rounded,
                                  size: 16, color: Colors.white70)
                            ]))),
                  ]),
            ),
            PopupMenuButton<String>(
              tooltip: 'Hesap ve Ayarlar',
              icon: const CorporateMenuIcon('Kullanıcı',
                  size: 26, onColoredSurface: true),
              onSelected: (value) => widget.aksiyonlar[value]?.call(),
              itemBuilder: (_) => [
                for (final title in ['Ayarlar', 'Yazıcı', 'Çıkış'])
                  PopupMenuItem(
                      value: title,
                      child: Row(children: [
                        CorporateMenuIcon(title, size: 24),
                        const SizedBox(width: 10),
                        Text(title)
                      ]))
              ],
            ),
            IconButton(
              tooltip: 'Açık/Koyu Tema',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                  _t.koyu ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  color: Colors.white),
              onPressed: () => widget.aksiyonlar['Tema']?.call(),
            ),
          ]),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: TextField(
              onChanged: (v) => setState(() => _ara = v),
              style: const TextStyle(fontSize: 14, color: Color(0xFF111827)),
              decoration: InputDecoration(
                hintText: 'Modül ara…',
                hintStyle:
                    TextStyle(color: Colors.grey.shade500, fontSize: 13.5),
                prefixIcon: const Icon(Icons.search_rounded,
                    size: 20, color: Color(0xFF6B7280)),
                filled: true,
                fillColor: Colors.white,
                contentPadding: EdgeInsets.zero,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
        ]),
      );

  // ── Günün özeti (gerçek veri) ──────────────────────────────────────────────
  Widget _gunOzeti() {
    final acik =
        (_satis != null && _tahsilat != null) ? _satis! - _tahsilat! : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
            color: _t.kart, borderRadius: BorderRadius.circular(14)),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: HomePeriodSwitch(
                value: _donem,
                onChanged: _donemSec,
                foreground: _t.soluk,
                track: _t.zemin,
                pill: _indigo,
                selectedForeground: Colors.white),
          ),
          Row(children: [
            _ozet('Satış', _satis, Icons.trending_up_rounded,
                const Color(0xFF3B82F6)),
            _ayrac(),
            _ozet('Tahsilat', _tahsilat, Icons.payments_rounded,
                const Color(0xFF22C55E)),
            _ayrac(),
            _ozet('Fark', acik, Icons.hourglass_bottom_rounded,
                const Color(0xFFF59E0B)),
          ]),
        ]),
      ),
    );
  }

  Widget _ayrac() => Container(width: 1, height: 30, color: _t.ayrac);

  Widget _ozet(String ad, double? deger, IconData ikon, Color renk) => Expanded(
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(ad,
                style: TextStyle(
                    fontSize: 12.5,
                    color: _t.soluk,
                    fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 4),
          _ozetYukleniyor || _donemYukleniyor
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: Padding(
                      padding: EdgeInsets.all(2),
                      child: CircularProgressIndicator(strokeWidth: 2)))
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: HomeDataReveal(
                          child: Text(
                              deger == null ? '—' : '${rapTutar(deger)} ₺',
                              style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                  color: _t.yazi))))),
        ]),
      );

  // ── Sık kullanılanlar (hızlı işlemler) ─────────────────────────────────────
  bool _hizliGorunur(String id) =>
      _hizliTanim.containsKey(id) &&
      widget.aksiyonlar.containsKey(id) &&
      MenuAccess.visible(id);

  Widget _hizliIslemler() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: HomeShortcuts(
          legacyKey: _hizliAnahtari,
          defaults: _hizliVarsayilanlar,
          editKey: const ValueKey('modern-quick-edit'),
          gridKey: const ValueKey('modern-quick-list'),
          actions: [
            for (final entry in _hizliTanim.entries)
              if (_hizliGorunur(entry.key))
                HomeShortcut(entry.key, entry.value.etiket, entry.value.ikon,
                    () => _git(entry.key)),
          ],
        ),
      );

  Widget _anaEkranKartlari() {
    final modules = {
      for (final group in _gruplar)
        for (final module in group.moduller) module.ad: module,
    };
    return HomeShortcuts.largeCards(
      legacyKey: 'modern_home_cards_v1_${widget.kullanici}',
      defaults: modules.keys.toList(),
      editKey: const ValueKey('modern-large-cards-edit'),
      gridKey: const ValueKey('modern-large-cards'),
      actions: [
        for (final entry in _hizliTanim.entries)
          if (_hizliGorunur(entry.key))
            HomeShortcut(
                entry.key, entry.key, entry.value.ikon, () => _git(entry.key),
                subtitle: modules[entry.key]?.alt ?? ''),
      ],
    );
  }

  // ── Modül kutusu ───────────────────────────────────────────────────────────
  Widget _kart(_Modul m) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: ErpMotion.reduced(context)
            ? Duration.zero
            : const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
        builder: (_, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
                offset: Offset(0, 10 * (1 - t)), child: child)),
        child: _kartGovde(m),
      );

  // ── Grup paneli: her grup kendi düz renk alanında, kendi dizilişiyle ───────
  Widget _grupPaneli(_Grup g) {
    final renk = g.moduller.first.renk;
    final alan =
        Color.alphaBlend(renk.withOpacity(_t.koyu ? 0.18 : 0.11), _t.zemin);
    final m = g.moduller;
    Widget icerik;
    switch (g.baslik) {
      case 'Satış':
        if (m.length < 3) {
          icerik = Column(children: [
            for (final module in m)
              Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SizedBox(
                      height: 74, child: _yatayKart(module, genis: true)))
          ]);
          break;
        }
        icerik = Column(children: [
          SizedBox(
              height: 150,
              child: Row(children: [
                Expanded(flex: 5, child: _buyukKart(m[0])),
                const SizedBox(width: 8),
                Expanded(
                    flex: 6,
                    child: Column(children: [
                      Expanded(child: _yatayKart(m[1])),
                      const SizedBox(height: 8),
                      Expanded(child: _yatayKart(m[2])),
                    ])),
              ])),
          for (final module in m.skip(3))
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                    height: 74, child: _yatayKart(module, genis: true))),
        ]);
        break;
      case 'Stok ve Depo': // üç eşit dikey kutu
        icerik = Row(children: [
          for (var i = 0; i < m.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: AspectRatio(aspectRatio: 1.0, child: _kart(m[i]))),
          ],
        ]);
        break;
      case 'Finans ve Cari': // iki yatay kutu yan yana
        icerik = SizedBox(
          height: 74,
          child: Row(children: [
            for (var i = 0; i < m.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: _yatayKart(m[i])),
            ],
          ]),
        );
        break;
      default: // tek tam genişlik bant
        icerik = SizedBox(height: 74, child: _yatayKart(m[0], genis: true));
    }
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration:
          BoxDecoration(color: alan, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 0, 8),
          child: Text(g.baslik,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w800, color: _t.yazi)),
        ),
        icerik,
      ]),
    );
  }

  Widget _kartKabuk(_Modul m, Widget child) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: ErpMotion.reduced(context)
            ? Duration.zero
            : const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
        builder: (_, t, c) => Opacity(
            opacity: t,
            child:
                Transform.translate(offset: Offset(0, 10 * (1 - t)), child: c)),
        child: Material(
          color: _t.kart,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: () => _git(m.ad), child: child),
        ),
      );

  Widget _rozet(_Modul m) {
    final n = _taslak[m.ad] ?? 0;
    if (n <= 0) return const SizedBox.shrink();
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
          color: const Color(0xFFF59E0B),
          borderRadius: BorderRadius.circular(10)),
      child: Text('$n',
          textAlign: TextAlign.center,
          style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: Colors.white)),
    );
  }

  /// Satışın ana kutusu: büyük ikon, büyük ad, alt açıklama.
  Widget _buyukKart(_Modul m) => _kartKabuk(
        m,
        Stack(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  SizedBox(
                      width: 56,
                      height: 56,
                      child: CorporateMenuIcon(m.ad, size: 56)),
                  Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(m.ad,
                            style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                color: _t.yazi)),
                        const SizedBox(height: 2),
                        Text(m.alt,
                            style: TextStyle(fontSize: 11.5, color: _t.soluk),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis),
                      ]),
                ]),
          ),
          Positioned(top: 8, right: 8, child: _rozet(m)),
        ]),
      );

  /// Yatay kutu: solda ikon, sağda ad ve açıklama.
  Widget _yatayKart(_Modul m, {bool genis = false}) => _kartKabuk(
        m,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            SizedBox(
                width: genis ? 44 : 36,
                height: genis ? 44 : 36,
                child: CorporateMenuIcon(m.ad, size: genis ? 44 : 36)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.ad,
                        style: TextStyle(
                            fontSize: genis ? 16 : 14,
                            fontWeight: FontWeight.w800,
                            color: _t.yazi),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    if (genis || m.alt.length < 40)
                      Text(m.alt,
                          style: TextStyle(fontSize: 11, color: _t.soluk),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                  ]),
            ),
            _rozet(m),
            if (genis)
              Icon(Icons.arrow_forward_rounded, size: 20, color: _t.soluk),
          ]),
        ),
      );

  Widget _kartGovde(_Modul m) {
    final taslak = _taslak[m.ad] ?? 0;
    return Container(
      child: Material(
        color: _t.kart,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _git(m.ad),
          child: Stack(children: [
            Positioned.fill(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 46,
                      height: 46,
                      child: CorporateMenuIcon(m.ad, size: 56),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(m.ad,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _t.yazi)),
                      ),
                    ),
                  ]),
            ),
            if (taslak > 0)
              Positioned(
                top: 6,
                right: 6,
                child: Tooltip(
                  message: '$taslak taslak belge',
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B),
                        borderRadius: BorderRadius.circular(10)),
                    child: Text('$taslak',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white)),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  // ── Alt çubuk ──────────────────────────────────────────────────────────────
  Widget _altCubuk() => Container(
        decoration: BoxDecoration(
          color: _t.kart,
          boxShadow: const [
            BoxShadow(
                color: Color(0x14000000), blurRadius: 12, offset: Offset(0, -2))
          ],
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 58,
            child: Row(children: [
              _altOge(Icons.home_rounded, 'Ana Sayfa', true, () {}),
              if (MenuAccess.visible('Raporlar'))
                _altOge(Icons.bar_chart_rounded, 'Raporlar', false,
                    () => _git('Raporlama')),
              _altOge(Icons.settings_rounded, 'Ayarlar', false,
                  () => _git('Ayarlar')),
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: OfflineService.instance.isOnline,
                  builder: (_, online, __) => ValueListenableBuilder<int>(
                    valueListenable: OfflineService.instance.pendingCount,
                    builder: (_, bekleyen, __) {
                      final renk = !online
                          ? const Color(0xFFEF4444)
                          : (bekleyen > 0
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF22C55E));
                      return InkWell(
                        onTap: () => widget.aksiyonlar['Ayarlar']?.call(),
                        child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Badge(
                                isLabelVisible: bekleyen > 0,
                                label: Text('$bekleyen',
                                    style: const TextStyle(fontSize: 10)),
                                child: Icon(
                                    online
                                        ? Icons.cloud_done_rounded
                                        : Icons.cloud_off_rounded,
                                    size: 22,
                                    color: renk),
                              ),
                              Text(
                                  !online
                                      ? 'Çevrimdışı'
                                      : (bekleyen > 0 ? 'Bekleyen' : 'Senkron'),
                                  style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: renk)),
                            ]),
                      );
                    },
                  ),
                ),
              ),
            ]),
          ),
        ),
      );

  Widget _altOge(IconData ikon, String ad, bool secili, VoidCallback onTap) =>
      Expanded(
        child: InkWell(
          onTap: onTap,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (CorporateMenuIcon.resolve(ad) != null)
              CorporateMenuIcon(ad, size: 24, fallback: ikon)
            else
              Icon(ikon,
                  size: 22,
                  color: secili
                      ? (_t.koyu ? const Color(0xFF93A4FF) : _indigo)
                      : _t.soluk),
            Text(ad,
                style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: secili
                        ? (_t.koyu ? const Color(0xFF93A4FF) : _indigo)
                        : _t.soluk)),
          ]),
        ),
      );
}
