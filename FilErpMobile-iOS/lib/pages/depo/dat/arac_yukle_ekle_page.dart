import 'package:FilERP/widgets/belge_no_alani.dart';
import 'package:FilERP/theme/erp_motion.dart';
import 'package:FilERP/widgets/erp_save_progress.dart';
import 'package:FilERP/widgets/erp_form_field.dart';
import '../../../helpers/arac_yukleme_barkod_adedi.dart';
import '../../../helpers/barcode_read_feedback.dart';
import '../../../helpers/terminal_barcode_keys.dart';
import '../../../helpers/weighted_barcode_helper.dart';
import '../../../helpers/warehouse_line_fields.dart';
import 'package:FilERP/widgets/erp_dialog_action.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/widgets/permission_page.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/erp_page_style.dart';
import '../../../widgets/erp_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

import '../../../models/entities/depo/dat_dto.dart';
import '../../../models/entities/depo/dathareket_dto.dart';
import '../../../models/entities/depo/depo_dto.dart';
import '../../../models/entities/stok/stok_list_dto.dart';
import '../../../models/entities/stok/stok_dto.dart';
import '../../../models/entities/proje/proje_dto.dart';
import '../../../models/entities/plasiyer/plasiyer_dto.dart';
import '../../../models/entities/referans/referans_dto.dart';
import '../../../models/entities/yonetim/belge_seri_dto.dart';
import '../../../services/depo/dat/dat_service.dart';
import '../../../services/rapor/rapor_service.dart';
import '../../../services/offline/offline_service.dart';
import '../../../services/yazici/bluetooth_print_service.dart' show AracYuklemeSatir;
import '../../../helpers/ui_feedback.dart';
import '../../../helpers/response.dart';
import '../../../helpers/arac_yukleme_fis_helper.dart';
import '../../../helpers/varsayilan_proje_helper.dart';
import '../../../helpers/varsayilan_depo_helper.dart';
import '../../../helpers/kullanici_plasiyer_helper.dart';
import '../../../helpers/hata_sesi.dart';
import '../../../helpers/number_format_helper.dart';
import '../../../helpers/belge_turu_couples.dart';
import '../../../widgets/dat/dat_kalem_form_sheet.dart';
import '../../../widgets/barcode_keyboard_field.dart';
import '../../../widgets/quick_barcode_scan_sheet.dart';
import '../../../widgets/barcode_scanner_sheet.dart';
import '../../../widgets/erp_selector.dart';

class AracYukleEklePage extends StatefulWidget {
  final String? datId;

  /// Offline kuyruktaki bir kaydı düzenlemek için kullanılır
  final OfflineQueueItem? queueItem;
  final bool aracBosaltma;

  const AracYukleEklePage({
    super.key,
    this.datId,
    this.queueItem,
    this.aracBosaltma = false,
  });
  @override
  State<AracYukleEklePage> createState() => _AracYukleEklePageState();
}

class _AracYukleEklePageState extends State<AracYukleEklePage>
    with SingleTickerProviderStateMixin {
  final _kaydetButonu = GlobalKey<ErpSaveButtonState>();
  ColorScheme get _scheme => Theme.of(context).colorScheme;
  Color get _positive => Theme.of(context).brightness == Brightness.dark
      ? Color(0xFF6EE7B7)
      : Color(0xFF16704A);
  Color get _primary => _scheme.onSurface;
  Color get _accent => _scheme.primary;

  static const _kalemKaydetBekleme = Duration(milliseconds: 700);

  late TabController _tabCtrl;
  final _svc = DatService();
  final _offline = OfflineService.instance;
  late final String _localNumber =
      'Y-${DateTime.now().microsecondsSinceEpoch.toRadixString(36).toUpperCase()}';
  bool _localDocument = false;
  bool _ownsQueueEditor = false;
  bool _savingLocally = false;

  bool get _keepLocal => _localDocument || widget.queueItem != null;

  bool _loading = true;
  String? _yeniDatId;
  final _dat = DatDto();
  String? _seciliSeri;
  int _seciliYil = DateTime.now().year;
  List<int> _yilListesi = [];

  List<BelgeSeriDto> _belgeSeriListesi = [];
  List<DepoDto> _depolar = []; // çıkacağı depolar (kendi şubesi)
  List<DepoDto> _gidecekDepolar = []; // gideceği depolar (seçilen şube)
  List<ProjeDto> _projeler = [];
  List<PlasiyerDto> _plasiyerler = [];
  List<ReferansDto> _referanslar = [];
  List<StokListDto> _stoklar = [];
  final List<DathareketDto> _kalemler = [];

  // Terminal barkod
  final _terminalBarcodeKeys = TerminalBarcodeKeys();

  final _belgeNoCtrl = TextEditingController();
  final _tarihCtrl = TextEditingController();
  final _teslimTarihCtrl = TextEditingController();
  final _aciklamaCtrl = TextEditingController();

  KullaniciPlasiyer _kp = KullaniciPlasiyer();
  int? _merkezDepoId;
  int? _plasiyerDepoId;

  bool get _bosalt => widget.aracBosaltma;
  AracTransferTuru get _aracTuru =>
      _bosalt ? AracTransferTuru.bosaltma : AracTransferTuru.yukleme;
  bool get _bosaltmaTamamlandi => _bosalt && _dat.belgedurum == 1;
  String get _belgeAdi => _bosalt ? 'Araç Boşaltma' : 'Araç Yükleme';
  int? get _cikisDepoId => _bosalt ? _plasiyerDepoId : _merkezDepoId;
  int? get _girisDepoId => _bosalt ? _merkezDepoId : _plasiyerDepoId;
  List<DepoDto> get _merkezDepolari => _bosalt ? _gidecekDepolar : _depolar;
  List<DepoDto> get _aracDepolari => _bosalt ? _depolar : _gidecekDepolar;

  List<DepoDto> _kalemDepolari(List<DepoDto> depolar, int? id) =>
      _bosalt ? depolar.where((depo) => depo.id == id).toList() : depolar;

  /// Bu ekranda hata olunca yüksek sesli uyarı da çalar (gürültülü ortam / el terminali).
  void _hata(String m) {
    HataSesi.cal();
    UiFeedback.showError(context, m);
  }

  void _uyari(String m) {
    HataSesi.cal();
    UiFeedback.showWarning(context, m);
  }

  // ── Çıkış uyarısı: yanlışlıkla geri basınca girilen bilgiler gitmesin ───────────
  String _ilkImza = '';
  static const _ayirac = '\u0001'; // kullanıcı metninde geçmeyen ayırıcı

  /// Üst bilgi + kalemlerin özeti. Yükleme / kayıt sonrası alınan özetten farklıysa değişiklik var demektir.
  String _imza() => [
        _tarihCtrl.text,
        _seciliSeri,
        _seciliYil,
        _dat.projeid,
        _dat.referansid,
        _dat.plasiyerid,
        _aciklamaCtrl.text,
        _kalemler
            .map((k) =>
                '${k.id}|${k.stokid}|${k.stokozelliksabitid}|${k.miktar}|${k.olcubrid}|${k.cikacagidepoid}|${k.gidecegidepoid}|${k.aciklama}')
            .join(';'),
      ].join(_ayirac);

  bool get _degisiklikVar =>
      !_bosaltmaTamamlandi && !_loading && _ilkImza.isNotEmpty &&
      _imza() != _ilkImza;

  /// Sunucuya henüz yazılmamış bir şey var mı (kaydedilmemiş kalem veya üst bilgi değişikliği)?
  bool get _kaydedilmemisVar =>
      _kalemler.any((k) => k.id == null) || _ustBilgiDegisti;

  bool get _ustBilgiDegisti {
    final k = _imza().split(_ayirac);
    final i = _ilkImza.split(_ayirac);
    // son parça kalem özeti: üst bilgi = ilk 7 parça
    for (var x = 0; x < 7 && x < k.length && x < i.length; x++) {
      if (k[x] != i[x]) return true;
    }
    return false;
  }

  Future<void> _cikisSor() async {
    final kaybolur = _kaydedilmemisVar;
    final cik = await UiFeedback.confirm(
      context,
      title: 'Sayfadan Çık',
      message: kaybolur
          ? 'Kaydedilmemiş bilgiler var. Çıkarsanız kaybolacak. Çıkmak istiyor musunuz?'
          : '$_belgeAdi taslak olarak kaydedildi ancak tamamlanmadı. Çıkmak istiyor musunuz?',
      confirmLabel: 'Çık',
      cancelLabel: 'Kal',
      destructive: kaybolur,
    );
    if (cik == true && mounted) Navigator.of(context).pop();
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_terminalBarkodHandler);
    _tabCtrl = TabController(length: 2, vsync: this, animationDuration: ErpMotion.tabDuration);
    _tabCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _yilListesi = List.generate(5, (i) => DateTime.now().year - i);
    _dat.belgeturu = BelgeTuruCouples.depolarArasiTransfer;
    _dat.tarih = DateTime.now();
    _dat.teslimtarihi = DateTime.now();
    _tarihCtrl.text = _fmtDate(DateTime.now());
    _teslimTarihCtrl.text = _fmtDate(DateTime.now());
    _aciklamaCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    final item = widget.queueItem;
    if (item != null) _ownsQueueEditor = _offline.startDatEdit(item.localId);
    _loadLookups();
  }

  @override
  void dispose() {
    if (_ownsQueueEditor) _offline.endDatEdit(widget.queueItem!.localId);
    HardwareKeyboard.instance.removeHandler(_terminalBarkodHandler);
    _tabCtrl.dispose();
    _belgeNoCtrl.dispose();
    _tarihCtrl.dispose();
    _teslimTarihCtrl.dispose();
    _aciklamaCtrl.dispose();
    super.dispose();
  }

  String _fmtDate(DateTime? d) =>
      d == null ? '' : DateFormat('dd.MM.yyyy').format(d);

  Future<void> _loadLookups() async {
    setState(() => _loading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString("token_final") ?? "";
      final subeId = prefs.getInt("sube_id") ?? 0;

      final offline = _offline.useOfflineData;
      Future<List<T>> lookUp<T>(Future<List<T>> Function() load) async {
        try {
          return await load();
        } catch (_) {
          return <T>[];
        }
      }

      final (
        belgeSeriListesiF,
        depolarF,
        projeler,
        plasiyerlerF,
        referanslarF,
        stoklarF,
      ) = await (
        lookUp(() => _svc.getSeries(token, offline: offline)),
        lookUp(() => _svc.getDepoListBySubeId(token, subeId, offline: offline)),
        lookUp(() => _svc.getProjects(token, offline: offline)),
        lookUp(() => _svc.getSalespeople(token, offline: offline)),
        lookUp(() => _svc.getReferences(token, offline: offline)),
        lookUp(() => _svc.getStocks(token, offline: offline)),
      ).wait;
      final projelerF = projeler.where((p) => p.tur == 3).toList()
        ..sort((a, b) => (a.kod ?? '').compareTo(b.kod ?? ''));

      _kp = await KullaniciPlasiyerHelper.getir();
      final varsayilanProjeId = await VarsayilanProjeHelper.pickFrom(projelerF);
      if (!mounted) return;
      setState(() {
        _belgeSeriListesi = belgeSeriListesiF;
        _depolar = depolarF;
        _projeler = projelerF;
        _plasiyerler = plasiyerlerF;
        _referanslar = referanslarF;
        _stoklar = stoklarF;
        if (projelerF.isNotEmpty && _dat.projeid == null)
          _dat.projeid = varsayilanProjeId;
        // Plasiyer kullanıcıda kendi plasiyeri (kilitli); diğerlerinde ilk plasiyer ATANMAZ, seçilir.
        if (_kp.kilitli && _dat.plasiyerid == null)
          _dat.plasiyerid = _kp.plasiyerid;
        if (_belgeSeriListesi.isNotEmpty && _seciliSeri == null) {
          _seciliSeri = _belgeSeriListesi.first.seri;
          _dat.belgeseri = _seciliSeri;
        }
        // Gideceği şube default: girişteki kendi şubesi
        if (_dat.gidecegisubeid == null && subeId > 0) {
          _dat.gidecegisubeid = subeId;
        }
      });

      if (widget.queueItem != null) {
        // Offline kuyruk kaydını düzenle
        await _loadFromQueueItem(widget.queueItem!);
      } else if (widget.datId != null) {
        await _loadMevcutDat(token);
      } else {
        await _fetchYeniDatNo();
        // Gideceği şube default seçildiyse depolarını yükle
        if (_dat.gidecegisubeid != null) {
          await _loadGidecekDepolar(_dat.gidecegisubeid!);
        }
      }
      // Kayıtlı belge açıldıysa varsayılan depolar belgenin kendi kalemlerinden alınır
      await _depoVarsayilanlariniBelirle(token,
          kalemlerdenAl: widget.datId != null || widget.queueItem != null);
      if (mounted)
        setState(() {
          _loading = false;
          _ilkImza = _imza();
        });
    } catch (e, stack) {
      debugPrint(">>> loadLookups HATA: $e\n$stack");
      if (mounted) {
        setState(() => _loading = false);
        _hata(e.toString());
      }
    }
  }

  Future<void> _depoVarsayilanlariniBelirle(String token,
      {bool kalemlerdenAl = false}) async {
    final pid = _dat.plasiyerid;
    final varsayilan = await VarsayilanDepoHelper.getSecilenId();
    final varsayilanCikis = await VarsayilanDepoHelper.getCikisId(_merkezDepolari);
    final otomatikSevk = pid == null ||
            _aracDepolari
                .any((depo) => depo.id != null && depo.id == varsayilan)
        ? null
        : await _svc.getVehicleDepot(token, pid,
            offline: _offline.useOfflineData);
    if (!mounted || pid != _dat.plasiyerid) return;
    final depolar = VarsayilanDepoHelper.aracDepolariniSec(
      cikisDepolari: _merkezDepolari,
      sevkDepolari: _aracDepolari,
      plasiyerDeposu: otomatikSevk,
      varsayilanDepo: varsayilan,
      varsayilanCikis: varsayilanCikis,
    );
    var merkez = depolar.cikis;
    var plasiyerDepo = depolar.sevk;
    if (kalemlerdenAl) {
      // Kayıtlı taslakta çıkış / sevk deposu belgenin kendi kalemlerinde yazılıdır; yetki ya da
      // şube filtresi yüzünden otomatik bulunamasa da bunlar esas alınır.
      final cikis =
          _kalemler.map((k) => k.cikacagidepoid).whereType<int>().firstOrNull;
      final sevk =
          _kalemler.map((k) => k.gidecegidepoid).whereType<int>().firstOrNull;
      merkez = (_bosalt ? sevk : cikis) ?? merkez;
      plasiyerDepo = (_bosalt ? cikis : sevk) ?? plasiyerDepo;
    }
    if (mounted) {
      setState(() {
        _plasiyerDepoId = plasiyerDepo;
        _merkezDepoId = merkez;
      });
    }
  }

  Future<void> _plasiyerDegisti() async {
    final prefs = await SharedPreferences.getInstance();
    await _depoVarsayilanlariniBelirle(prefs.getString("token_final") ?? "");
  }

  DathareketDto _yeniKalemSablonu() => DathareketDto()
    ..belgeturu = _dat.belgeturu ?? BelgeTuruCouples.depolarArasiTransfer
    ..projeid = _dat.projeid
    ..cikacagidepoid = _cikisDepoId
    ..gidecegidepoid = _girisDepoId;

  bool _dinamikMi(List<DepoDto> liste, int? id) =>
      liste.any((d) => d.id == id && d.dinamikdepo == true);

  /// Hızlı / barkodla ekleme kalem formunu atladığı için depolar önceden belli olmalı.
  bool _depoVarsayilanlariHazir() {
    if (_merkezDepoId != null &&
        _plasiyerDepoId != null &&
        _merkezDepoId != _plasiyerDepoId) return true;
    _hata(_plasiyerDepoId == null
        ? 'Ayarlar’dan Plasiyer Depo seçin.'
        : 'Ayarlar’dan farklı bir Merkez Depo seçin.');
    return false;
  }

  Future<void> _loadMevcutDat(String token) async {
    try {
      debugPrint(">>> loadMevcutDat: ${widget.datId}");
      final mevcut = await _svc.getById(token, widget.datId!);
      debugPrint(
          ">>> loadMevcutDat OK: ${mevcut.id}, kalem: ${mevcut.dathareket.length}");
      if (!mounted) return;
      setState(() {
        // Üst bilgiler
        _yeniDatId = mevcut.id;
        _dat.gidecegisubeid = mevcut.gidecegisubeid;
        _dat.projeid = mevcut.projeid;
        _dat.plasiyerid = mevcut.plasiyerid;
        _dat.referansid = mevcut.referansid;
        _dat.belgeseri = mevcut.belgeseri;
        _dat.belgeturu =
            mevcut.belgeturu ?? BelgeTuruCouples.depolarArasiTransfer;
        _dat.belgeyil = mevcut.belgeyil;
        _dat.belgeserino = mevcut.belgeserino;
        _dat.belgedurum = mevcut.belgedurum;
        _dat.belgeno = mevcut.belgeno;
        _dat.tarih = mevcut.tarih;
        _dat.teslimtarihi = mevcut.teslimtarihi;
        _dat.aciklama = _aracTuru.notuAyir(mevcut.aciklama);

        _seciliSeri = mevcut.belgeseri;
        _seciliYil = mevcut.belgeyil ?? DateTime.now().year;

        _belgeNoCtrl.text = mevcut.belgeno ?? '';
        _tarihCtrl.text = _fmtDate(mevcut.tarih);
        _teslimTarihCtrl.text = _fmtDate(mevcut.teslimtarihi);
        _aciklamaCtrl.text = _dat.aciklama ?? '';

        // Kalemler
        _kalemler.clear();
        _kalemler.addAll(mevcut.dathareket);
      });

      // Gideceği şubenin depolarını yükle
      if (mevcut.gidecegisubeid != null) {
        await _loadGidecekDepolar(mevcut.gidecegisubeid!);
      }
      _kalemDepolariniListeyeEkle();
    } catch (e, stack) {
      debugPrint(">>> loadMevcutDat HATA: $e\n$stack");
      if (mounted) _hata("$_belgeAdi yüklenemedi: $e");
    }
  }

  /// Kayıtlı belge açılırken: kalemlerin depoları liste lookup'larında yoksa (yetki / şube / plasiyer
  /// filtresi) sunucudan gelen iç içe depo bilgisiyle listelere eklenir. Böylece kalem kartı ve kalem
  /// formu çıkış / sevk depolarını boş göstermez.
  void _kalemDepolariniListeyeEkle() {
    if (!mounted) return;
    final cikis = [..._depolar];
    final giris = [..._gidecekDepolar];
    for (final k in _kalemler) {
      final c = k.cikacagidepo;
      if (c?.id != null && !cikis.any((d) => d.id == c!.id)) cikis.add(c!);
      final g = k.gidecegidepo;
      if (g?.id != null && !giris.any((d) => d.id == g!.id)) giris.add(g!);
    }
    if (cikis.length != _depolar.length ||
        giris.length != _gidecekDepolar.length) {
      setState(() {
        _depolar = cikis;
        _gidecekDepolar = giris;
      });
    }
  }

  Future<void> _loadFromQueueItem(OfflineQueueItem item) async {
    final dat = item.payload['dat'] as Map<String, dynamic>;
    final kalemlerR = item.payload['kalemler'] as List<dynamic>;

    if (!mounted) return;
    setState(() {
      _dat.gidecegisubeid = dat['gidecegisubeid'] as int?;
      _dat.projeid = dat['projeid'] as int?;
      _dat.plasiyerid = dat['plasiyerid'] as int?;
      _dat.referansid = dat['referansid'] as int?;
      _dat.belgeseri = dat['belgeseri'] as String?;
      _dat.belgeturu =
          dat['belgeturu'] as int? ?? BelgeTuruCouples.depolarArasiTransfer;
      _seciliSeri = dat['belgeseri'] as String?;
      _seciliYil = dat['belgeyil'] as int? ?? DateTime.now().year;
      _localDocument = true;
      final savedNumber = dat['belgeno'] as String?;
      _dat.belgeno = savedNumber == null || savedNumber.isEmpty
          ? _localNumber
          : savedNumber;
      _dat.tarih = dat['tarih'] != null
          ? DateTime.tryParse(dat['tarih'] as String)
          : DateTime.now();
      _dat.teslimtarihi = dat['teslimtarihi'] != null
          ? DateTime.tryParse(dat['teslimtarihi'] as String)
          : DateTime.now();
      final aciklama = dat['aciklama'] as String?;
      _dat.aciklama = _aracTuru.notuAyir(aciklama);

      _belgeNoCtrl.text = _dat.belgeno ?? '';
      _tarihCtrl.text = _fmtDate(_dat.tarih);
      _teslimTarihCtrl.text = _fmtDate(_dat.teslimtarihi);
      _aciklamaCtrl.text = _dat.aciklama ?? '';

      // Kalemleri yükle — stok adını _stoklar listesinden bul
      _kalemler.clear();
      for (final raw in kalemlerR) {
        final km = Map<String, dynamic>.from(raw as Map);
        final k = DathareketDto.fromJson(warehouseDraftJson(km));
        // Stok adını _stoklar listesinden bul
        if (k.stokid != null) {
          final s = _stoklar.where((s) => s.Id == k.stokid).firstOrNull;
          if (s != null && k.stok == null) {
            k.stok = StokDto(Id: s.Id, Kod: s.Kod, Ad: s.Ad);
          }
        }
        _kalemler.add(k);
      }
    });

    if (_dat.gidecegisubeid != null) {
      await _loadGidecekDepolar(_dat.gidecegisubeid!);
    }
  }

  Future<void> _loadGidecekDepolar(int subeId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString("token_final") ?? "";
      final list = await _svc.getDepoListBySubeId(token, subeId,
          offline: _offline.useOfflineData);
      if (mounted) setState(() => _gidecekDepolar = list);
    } catch (e) {}
  }

  // TODO(arac-yukle): Belge no burada DAT ile aynı mantıkla (seri+yıl
  // sıradaki no) çekiliyor — kullanıcı Araç Yükleme için farklı bir belge no
  // kaynağı tarif edecek, o geldiğinde bu metod güncellenecek.
  void _useLocalNumber() {
    if (_yeniDatId != null || _keepLocal) return;
    setState(() {
      _localDocument = true;
      _dat.belgeno = _localNumber;
      _belgeNoCtrl.text = _localNumber;
    });
  }

  Future<void> _fetchYeniDatNo() async {
    if (_keepLocal) return;
    final seri = _seciliSeri;
    if (_offline.useOfflineData || seri == null || seri.trim().isEmpty) {
      if (mounted) _useLocalNumber();
      return;
    }
    final yil = _seciliYil;
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString("token_final") ?? "";
      final no = await _svc.getNewDatNo(token, seri, yil);
      if (mounted && !_keepLocal && _seciliSeri == seri && _seciliYil == yil) {
        setState(() {
          _dat.belgeno = no;
          _belgeNoCtrl.text = no;
        });
      }
    } catch (_) {
      if (mounted && _seciliSeri == seri && _seciliYil == yil)
        _useLocalNumber();
    }
  }

  Future<void> _pickDate(
      DateTime? current, void Function(DateTime) onPicked) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) onPicked(picked);
  }

  Map<String, dynamic> _hareketToInsertJson(DathareketDto k, String datId) =>
      k.toWarehouseJson(datId);
  Map<String, dynamic> _hareketToUpdateJson(DathareketDto k, String datId) =>
      k.toWarehouseJson(datId, includeId: true);

  Map<String, dynamic> _datToDto(int subeId) => <String, dynamic>{
        "subeid": subeId,
        "gidecegisubeid": _dat.gidecegisubeid,
        "projeid": _dat.projeid,
        "plasiyerid": _dat.plasiyerid,
        "referansid": _dat.referansid,
        "belgeseri": _dat.belgeseri,
        "belgeyil": _seciliYil,
        "belgeno": _dat.belgeno,
        "belgeturu": _dat.belgeturu ?? BelgeTuruCouples.depolarArasiTransfer,
        "tarih": _dat.tarih?.toIso8601String(),
        "teslimtarihi": _dat.teslimtarihi?.toIso8601String(),
        "aciklama": _aracTuru.aciklamaOlustur(_dat.aciklama),
        "ebelgetip": 0,
        "kayityeri": _dat.kayityeri,
      };

  bool _terminalBarkodHandler(KeyEvent event) {
    if (!mounted || _bosaltmaTamamlandi || ModalRoute.isCurrentOf(context) == false) {
      _terminalBarcodeKeys.clear();
      return false;
    }
    final scan = _terminalBarcodeKeys.capture(event);
    final barkod = scan.barcode;
    if (barkod != null) {
      BarcodeReadFeedback.play();
      _barkodIleStokveBulKalemAc(barkod);
    }
    return scan.handled;
  }

  Future<void> _kameraIleBarkodOku() async {
    final barkod = await Navigator.push<String>(context,
        PermissionMaterialPageRoute(builder: (_) => BarcodeScannerSheet()));
    if (barkod != null && barkod.isNotEmpty && mounted) {
      _barkodIleStokveBulKalemAc(barkod);
    }
  }

  Future<void> _addDirekBarkodKalem() async {
    // Handler diyalog açıkken eventleri tüketir → geçici kapat
    HardwareKeyboard.instance.removeHandler(_terminalBarkodHandler);
    String barkod = '';
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Barkod Gir",
            style: TextStyle(fontFamily: 'Roboto', fontSize: 15)),
        content: BarcodeKeyboardField(
          decoration: InputDecoration(hintText: "Barkod veya stok kodu"),
          onChanged: (v) => barkod = v,
          onSubmitted: (v) {
            barkod = v;
            Navigator.pop(ctx);
          },
        ),
        actions: [
          ErpDialogAction(
              onPressed: () => Navigator.pop(ctx), child: Text("İptal")),
          ErpDialogAction(
              onPressed: () => Navigator.pop(ctx), child: Text("Ekle")),
        ],
      ),
    );
    HardwareKeyboard.instance.addHandler(_terminalBarkodHandler);
    if (barkod.trim().isNotEmpty && mounted) {
      _barkodIleStokveBulKalemAc(barkod.trim());
    }
  }

  Future<void> _barkodIleStokveBulKalemAc(String barkod) async {
    if (_bosaltmaTamamlandi || !_depoVarsayilanlariHazir()) return;
    if (_dat.gidecegisubeid == null) {
      if (mounted) _uyari("Kalem eklemeden önce gideceği şubeyi seçiniz!");
      return;
    }
    final match = await StockBarcodeIndex.lookup(_stoklar, barkod,
        allowPlainStockCode: true);
    if (!mounted) return;
    final eslesme = match.stock;
    if (eslesme == null) {
      if (mounted) _uyari("Barkod eşleşmedi: $barkod");
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString("token_final") ?? "";
    final subeId = prefs.getInt("sube_id") ?? 0;
    final manuelOffline = _keepLocal || _offline.offlineMode.value;
    final internetYok = !OfflineService.instance.isOnline.value;

    final k = DathareketDto()
      ..stokid = eslesme.Id
      ..stok = StokDto(Id: eslesme.Id, Kod: eslesme.Kod, Ad: eslesme.Ad)
      ..belgeturu = _dat.belgeturu ?? BelgeTuruCouples.depolarArasiTransfer
      ..projeid =
          _dat.projeid ?? (await VarsayilanProjeHelper.pickFrom(_projeler))
      ..miktar = match.quantity ?? 1.0
      ..barkodAdedi = 1
      ..cikacagisubeid = subeId
      ..gidecegisubeid = _dat.gidecegisubeid;

    await _applyQuickModeDefaults(
      k,
      token: token,
      cikisAdresCache: {},
      girisAdresCache: {},
    );
    await _tryFillOlcuBirim(k, token);

    if (manuelOffline || internetYok) {
      if (mounted) _useLocalNumber();
      if (mounted) {
        setState(() {
          _kalemler.add(k);
          _tabCtrl.animateTo(1);
        });
        UiFeedback.showSuccess(
            context, "${eslesme.Ad ?? barkod} eklendi (offline)");
      }
      return;
    }

    if (_yeniDatId == null) {
      try {
        _yeniDatId = await _svc.saveSingle(token, _datToDto(subeId));
      } catch (e) {
        if (mounted) _hata("$_belgeAdi kaydedilemedi: $e");
        return;
      }
    }
    try {
      final hId =
          await _svc.saveHareket(token, _hareketToInsertJson(k, _yeniDatId!));
      if (hId != null) {
        k.id = hId;
        await AracYuklemeBarkodAdedi.kalemDegisikliginiKaydet(_yeniDatId, yeni: k);
      }
      if (mounted) {
        setState(() {
          _kalemler.add(k);
          _tabCtrl.animateTo(1);
        });
        UiFeedback.showSuccess(context, "${eslesme.Ad ?? barkod} eklendi");
      }
    } catch (e) {
      if (mounted) _hata("Kalem kaydedilemedi: $e");
    }
  }

  Future<void> _addKalem() async {
    if (_bosalt && !_depoVarsayilanlariHazir()) return;
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString("token_final") ?? "";
    final subeId = prefs.getInt("sube_id") ?? 0;

    final k = await showDatKalemForm(context,
        stoklar: _stoklar,
        projeler: _projeler,
        cikisDepolar: _kalemDepolari(_depolar, _cikisDepoId),
        girisDepolar: _kalemDepolari(_gidecekDepolar, _girisDepoId),
        baslangic: _yeniKalemSablonu(),
        sade: true,
        hataSesi: true);
    if (k == null || !mounted) return;

    // ── Offline mod (manuel VEYA internet yok) ───────────────────────────
    final manuelOffline = _keepLocal || _offline.offlineMode.value;
    final internetYok = !OfflineService.instance.isOnline.value;
    if (manuelOffline || internetYok) {
      if (mounted) _useLocalNumber();
      if (_dat.gidecegisubeid == null) {
        _uyari("Kalem eklemeden önce gideceği şubeyi seçiniz!");
        return;
      }
      k.cikacagisubeid = subeId;
      k.gidecegisubeid = _dat.gidecegisubeid;
      if (mounted)
        setState(() {
          _kalemler.add(k);
          _tabCtrl.animateTo(1);
        });
      UiFeedback.showSuccess(context, "Kalem eklendi (offline)");
      return;
    }
    // ── Online mod ───────────────────────────────────────────────────────

    if (_yeniDatId == null) {
      if (_dat.gidecegisubeid == null) {
        _uyari("Kalem eklemeden önce gideceği şubeyi seçiniz!");
        return;
      }
      try {
        _yeniDatId = await _svc.saveSingle(token, _datToDto(subeId));
      } catch (e) {
        if (mounted) _hata("$_belgeAdi kaydedilemedi: $e");
        return;
      }
    }

    try {
      // Şube id'lerini kalem'e set et
      k.cikacagisubeid = subeId;
      k.gidecegisubeid = _dat.gidecegisubeid;
      final hId =
          await _svc.saveHareket(token, _hareketToInsertJson(k, _yeniDatId!));
      if (hId != null) k.id = hId;
      if (mounted)
        setState(() {
          _kalemler.add(k);
          _tabCtrl.animateTo(1);
        });
    } catch (e) {
      if (mounted) _hata("Kalem kaydedilemedi: $e");
    }
  }

  Future<void> _addHizliBarkodKalemler() async {
    if (_bosaltmaTamamlandi || !_depoVarsayilanlariHazir()) return;
    if (_dat.gidecegisubeid == null) {
      _uyari("Kalem eklemeden önce gideceği şubeyi seçiniz!");
      return;
    }

    final result = await showQuickBarcodeScanSheet(
      context,
      stoklar: _stoklar,
      title: "Hızlı Barkod Okut",
      hataSesi: true,
    );
    if (result == null || result.lines.isEmpty || !mounted) {
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString("token_final") ?? "";
    final subeId = prefs.getInt("sube_id") ?? 0;
    final manuelOffline = _keepLocal || _offline.offlineMode.value;
    final internetYok = !OfflineService.instance.isOnline.value;
    final yeniKalemler = <DathareketDto>[];
    final cikisAdresCache = <int, String?>{};
    final girisAdresCache = <int, String?>{};

    for (final line in result.lines) {
      final stok = line.stok;
      if (stok == null || stok.Id == null) {
        continue;
      }

      final k = DathareketDto();
      k.stokid = stok.Id;
      k.stok = StokDto(Id: stok.Id, Kod: stok.Kod, Ad: stok.Ad);
      k.belgeturu = _dat.belgeturu ?? BelgeTuruCouples.depolarArasiTransfer;
      k.projeid =
          _dat.projeid ?? (await VarsayilanProjeHelper.pickFrom(_projeler));
      k.miktar = line.quantity;
      k.barkodAdedi = line.scanCount;
      k.cikacagisubeid = subeId;
      k.gidecegisubeid = _dat.gidecegisubeid;
      await _applyQuickModeDefaults(
        k,
        token: token,
        cikisAdresCache: cikisAdresCache,
        girisAdresCache: girisAdresCache,
      );

      await _tryFillOlcuBirim(k, token);
      yeniKalemler.add(k);
    }

    await OfflineService.instance.saveBarcodeScanHistory(
      belgeTuru: _dat.belgeturu ?? BelgeTuruCouples.depolarArasiTransfer,
      moduleKey: 'dat',
      belgeNo: _dat.belgeno,
      rawBarcodes: result.rawBarcodes,
      summary: _buildBarcodeHistorySummary(result.lines),
    );

    if (yeniKalemler.isEmpty) {
      if (!mounted) {
        return;
      }
      _uyari("Eklenecek stok bulunamadı!");
      return;
    }

    if (manuelOffline || internetYok) {
      if (mounted) _useLocalNumber();
      if (mounted) {
        setState(() {
          _kalemler.addAll(yeniKalemler);
          _tabCtrl.animateTo(1);
        });
      }
      if (mounted) {
        UiFeedback.showSuccess(
            context, "${yeniKalemler.length} kalem eklendi (offline)");
      }
      return;
    }

    if (_yeniDatId == null) {
      try {
        _yeniDatId = await _svc.saveSingle(token, _datToDto(subeId));
      } catch (e) {
        if (mounted) _hata("$_belgeAdi kaydedilemedi: $e");
        return;
      }
    }

    try {
      for (int i = 0; i < yeniKalemler.length; i++) {
        final k = yeniKalemler[i];
        final hId =
            await _svc.saveHareket(token, _hareketToInsertJson(k, _yeniDatId!));
        if (hId != null) {
          k.id = hId;
          await AracYuklemeBarkodAdedi.kalemDegisikliginiKaydet(_yeniDatId, yeni: k);
        }
        await _waitBeforeNextKalemSave(i, yeniKalemler.length);
      }
      if (mounted) {
        setState(() {
          _kalemler.addAll(yeniKalemler);
          _tabCtrl.animateTo(1);
        });
      }
      if (mounted) {
        UiFeedback.showSuccess(context, "${yeniKalemler.length} kalem eklendi");
      }
    } catch (e) {
      if (mounted) _hata("Kalemler kaydedilemedi: $e");
    }
  }

  Future<void> _applyQuickModeDefaults(
    DathareketDto k, {
    required String token,
    required Map<int, String?> cikisAdresCache,
    required Map<int, String?> girisAdresCache,
  }) async {
    k.cikacagidepoid = _cikisDepoId;
    k.gidecegidepoid = _girisDepoId;

    if (token.isEmpty) {
      return;
    }

    if (k.cikacagidepoid != null && _dinamikMi(_depolar, k.cikacagidepoid)) {
      k.cikacagidepoadresid = await _firstDepoAdresId(
        token,
        k.cikacagidepoid!,
        cikisAdresCache,
      );
    }
    if (k.gidecegidepoid != null &&
        _dinamikMi(_gidecekDepolar, k.gidecegidepoid)) {
      k.gidecegidepoadresid = await _firstDepoAdresId(
        token,
        k.gidecegidepoid!,
        girisAdresCache,
      );
    }
  }

  Future<String?> _firstDepoAdresId(
    String token,
    int depoId,
    Map<int, String?> cache,
  ) async {
    if (cache.containsKey(depoId)) {
      return cache[depoId];
    }
    try {
      final adresler = await _svc.getAddresses(token, depoId,
          offline: _offline.useOfflineData);
      final firstId = adresler
          .where((a) => a.id != null && a.id!.isNotEmpty)
          .map((a) => a.id!)
          .firstOrNull;
      cache[depoId] = firstId;
      return firstId;
    } catch (_) {
      cache[depoId] = null;
      return null;
    }
  }

  List<Map<String, dynamic>> _buildBarcodeHistorySummary(
    List<QuickBarcodeLine> lines,
  ) {
    return lines
        .map((line) => <String, dynamic>{
              'barcode': line.barcode,
              'quantity': line.quantity,
              'stokId': line.stok?.Id,
              'stokKod': line.stok?.Kod,
              'stokAd': line.stok?.Ad,
            })
        .toList();
  }

  Future<void> _waitBeforeNextKalemSave(int index, int total) async {
    if (index >= total - 1) {
      return;
    }
    await Future.delayed(_kalemKaydetBekleme);
  }

  Future<void> _tryFillOlcuBirim(DathareketDto k, String token) async {
    if (k.stokid == null || token.isEmpty) {
      return;
    }
    try {
      final stok = await _svc.getStock(token, k.stokid!,
          offline: _offline.useOfflineData);
      if (stok == null) return;
      k.stok = stok;
      k.stokozelliksabitid = warehouseFeatureId(stok, k.stokozelliksabitid);
      final temel = stok.Temelolcubr;
      if (temel != null) {
        k.olcubrid = temel.Id;
        k.olcubr = temel;
        return;
      }
      final ekBirim = stok.Stokolcubr.where((s) => s.Olcubr != null)
          .map((s) => s.Olcubr!)
          .firstOrNull;
      if (ekBirim != null) {
        k.olcubrid = ekBirim.Id;
        k.olcubr = ekBirim;
      }
    } catch (_) {
      // Offline veya stok detay hatasinda olcu birimi bos kalabilir.
    }
  }

  Future<void> _editKalem(int i) async {
    final res = await showDatKalemForm(context,
        kalem: _kalemler[i],
        stoklar: _stoklar,
        projeler: _projeler,
        cikisDepolar: _kalemDepolari(_depolar, _kalemler[i].cikacagidepoid),
        girisDepolar: _kalemDepolari(_gidecekDepolar, _kalemler[i].gidecegidepoid),
        sade: true,
        hataSesi: true);
    if (res == null || !mounted) return;
    final onceki = _kalemler[i];
    setState(() => _kalemler[i] = res);
    if (res.id != null && _yeniDatId != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final token = prefs.getString("token_final") ?? "";
        final subeId = prefs.getInt("sube_id") ?? 0;
        res.cikacagisubeid = subeId;
        res.gidecegisubeid = _dat.gidecegisubeid;
        await _svc.updateHareket(token, _hareketToUpdateJson(res, _yeniDatId!));
        await AracYuklemeBarkodAdedi.kalemDegisikliginiKaydet(
            _yeniDatId, onceki: onceki, yeni: res);
        if (mounted) UiFeedback.showUpdated(context, "Kalem güncellendi");
      } catch (e) {
        if (mounted) _hata(e.toString());
      }
    }
  }

  Future<void> _deleteKalem(int i) async {
    final k = _kalemler[i];
    final confirm = await UiFeedback.confirm(context,
        title: "Kalemi Sil",
        message: "${k.stok?.Ad ?? 'Kalem'} silinecek. Emin misiniz?",
        destructive: true);
    if (confirm != true || !mounted) return;
    if (k.id != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final token = prefs.getString("token_final") ?? "";
        await _svc.deleteHareket(token, k.id!);
        await AracYuklemeBarkodAdedi.kalemDegisikliginiKaydet(_yeniDatId, onceki: k);
      } catch (e) {
        if (mounted) _hata(e.toString());
        return;
      }
    }
    if (mounted) {
      setState(() => _kalemler.removeAt(i));
      UiFeedback.showDeleted(context, "Kalem silindi");
    }
  }

  Future<void> _showKaydetDialog() async {
    if (_keepLocal || _offline.useOfflineData) {
      if (_yeniDatId != null || widget.datId != null) {
        _uyari("Sunucudaki belgeyi kaydetmek için bağlantı gerekli.");
        return;
      }
      _useLocalNumber();
      await _kaydetOffline();
      return;
    }
    if (_dat.gidecegisubeid == null) {
      _uyari("Lütfen gideceği şubeyi seçiniz!");
      return;
    }
    if (_kalemler.isEmpty) {
      _uyari("En az bir kalem eklemelisiniz!");
      return;
    }

    await showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: _primary.withOpacity(0.08), shape: BoxShape.circle),
              child: Icon(Icons.save_outlined, size: 36, color: _primary),
            ),
            SizedBox(height: 16),
            Text(_bosalt ? "Araç Boşaltmayı Kaydet" : "Araç Yüklemeyi Kaydet",
                style: TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            SizedBox(height: 8),
            Text("Nasıl kaydetmek istersiniz?",
                style: TextStyle(
                    fontFamily: 'Roboto',
                    color: _scheme.onSurfaceVariant,
                    fontSize: 13),
                textAlign: TextAlign.center),
            SizedBox(height: 24),
            // Belgeyi Tamamla
            SizedBox(
                width: double.infinity,
                child: PermissionAction(
                    modules: [801],
                    access: Access.write,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Color(0xFF2E7D32),
                        foregroundColor: _scheme.onPrimary,
                        padding: EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: Icon(Icons.check_circle_outline_rounded),
                      label: Text("Belgeyi Tamamla",
                          style: TextStyle(
                              fontFamily: 'Roboto',
                              fontWeight: FontWeight.bold,
                              fontSize: 15)),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _kaydetTamamla();
                      },
                    ))),
            SizedBox(height: 10),
            // Taslak Kaydet
            SizedBox(
                width: double.infinity,
                child: PermissionAction(
                    modules: [801],
                    access: Access.write,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _scheme.tertiary,
                        foregroundColor: _scheme.onTertiary,
                        padding: EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: Icon(Icons.save_outlined),
                      label: Text("Taslak Kaydet",
                          style: TextStyle(
                              fontFamily: 'Roboto',
                              fontWeight: FontWeight.bold,
                              fontSize: 15)),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _kaydet();
                      },
                    ))),
            SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text("İptal",
                  style: TextStyle(
                      fontFamily: 'Roboto', color: _scheme.onSurfaceVariant)),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _kaydetOffline() async {
    if (_savingLocally) return;
    _savingLocally = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final subeId = prefs.getInt("sube_id") ?? 0;
      final draft = _dat.gidecegisubeid == null ||
          _dat.projeid == null ||
          _dat.plasiyerid == null ||
          _kalemler.isEmpty ||
          _kalemler.any((line) =>
              line.stokid == null ||
              line.cikacagidepoid == null ||
              line.gidecegidepoid == null ||
              (_dinamikMi(_depolar, line.cikacagidepoid) &&
                  line.cikacagidepoadresid == null) ||
              (_dinamikMi(_gidecekDepolar, line.gidecegidepoid) &&
                  line.gidecegidepoadresid == null));
      final payload = {
        'dat': _datToDto(subeId),
        'kalemler': _kalemler
            .map((k) => {
                  ..._hareketToInsertJson(k, ''),
                  if (_bosalt && k.stok != null)
                    'Stok': {'Id': k.stok!.Id, 'Ad': k.stok!.Ad, 'Kod': k.stok!.Kod},
                  if (_bosalt && k.olcubr != null) 'Olcubr': k.olcubr!.toJson(),
                })
            .toList(),
        'aracYukleme': true,
        if (_bosalt) 'aracBosaltma': true,
      };
      final queueItem = widget.queueItem;
      if (queueItem == null) {
        await _offline.enqueue('dat_full', payload, draft: draft);
      } else {
        if (!_ownsQueueEditor)
          throw StateError('Yerel kayıt artık düzenlenemiyor.');
        await _offline.updateQueueItem(queueItem.localId, payload,
            draft: draft);
      }

      if (!mounted) return;
      UiFeedback.showSuccess(
          context,
          draft
              ? "Taslak cihaza kaydedildi. Gönderim için eksik alanları ve kalemleri tamamlayın."
              : "Belge cihaza kaydedildi. Bağlantı gelince gönderilecek.");
      Navigator.pop(context, true);
    } catch (error) {
      if (mounted) UiFeedback.showException(context, error);
    } finally {
      _savingLocally = false;
    }
  }

  Future<void> _kaydetTamamla() async {
    // pop: false — liste sayfasına ancak belge durumu da "tamamlandı" olarak
    // güncellendikten SONRA döneceğiz, aksi halde liste taslak durumuyla
    // yenilenip kullanıcı "tamamlandı" belgeyi taslak olarak görüyordu.
    final progress = ErpSaveProgress(context,
        success: 'Tamamlandı', button: _kaydetButonu);
    if (!await _kaydet(pop: false, acik: progress)) {
      progress.close();
      return;
    }
    if (!mounted) return;
    final datId = _yeniDatId;
    if (datId == null) {
      // kayıt başarısız — hata zaten gösterildi, sayfada kal
      progress.close();
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString("token_final") ?? "";
      await _svc.belgeDurumGuncelle(token, datId, 1);
      _dat.belgedurum = 1;
      if (!mounted) return;
      await progress.finish(finalSave: true);
      if (!mounted) return;
      await _teslimFisiSor();
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      progress.close();
      _hata("Tamamlama hatası: $e");
    }
  }

  /// Belge tamamlandıktan sonra teslim fişi ÖNCE EKRANDA gösterilir; yazdırmak için "Yazdır"a basılır.
  Future<void> _teslimFisiSor() async {
    await _yazdirTeslimFisi();
  }

  /// Teslim fişini ekranda gösterir (yazıcı bağlı/yakın olmasa da); "Yazdır" ile yazıcıya gönderilir.
  Future<void> _yazdirTeslimFisi() async {
    final kalemler = List<DathareketDto>.of(_kalemler);
    final depoAd = kalemler.isNotEmpty
        ? (_gidecekDepolar
                .where((d) => d.id == kalemler.first.gidecegidepoid)
                .firstOrNull
                ?.ad ??
            kalemler.first.gidecegidepo?.ad)
        : null;
    final plasiyerAd =
        _plasiyerler.where((p) => p.Id == _dat.plasiyerid).firstOrNull?.Adsoyad;
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString("token_final") ?? "";
    final adetler = await AracYuklemeBarkodAdedi.oku(_yeniDatId);
    final satirlar = await AracYuklemeFisHelper.satirlariHazirla(
      kalemler,
      token: token,
      offline: _offline.useOfflineData,
      barkodAdetleri: adetler,
    );
    List<AracYuklemeSatir>? kalan;
    String? kalanUyarisi;
    final cikisId = kalemler.firstOrNull?.cikacagidepoid;
    final cikisAd = _depolar.where((d) => d.id == cikisId).firstOrNull?.ad ??
        kalemler.firstOrNull?.cikacagidepo?.ad;
    if (_bosalt && cikisId != null && !_offline.useOfflineData &&
        kalemler.every((k) => k.cikacagidepoid == cikisId)) {
      try {
        final bakiye = await RaporService()
            .getDepoBakiye(cikisId)
            .timeout(const Duration(seconds: 5));
        final sonuc = AracYuklemeFisHelper.kalanUrunler(
          bakiye, kalemler, satirlar, tamamlandi: _bosaltmaTamamlandi,
        );
        kalan = sonuc.satirlar;
        if (sonuc.eksik) {
          kalanUyarisi = 'Bazı ürünlerin kalan miktarı hesaplanamadı.';
        }
      } on YetkiHatasi {
        kalanUyarisi = 'Araç deposu bakiyesini görme yetkisi yok.';
      } catch (_) {
        // Depo bakiyesi alınamasa da boşaltma kalemleri basılabilir.
      }
    }
    if (!mounted) return;

    await AracYuklemeFisHelper.onizleVeYazdir(
      context,
      belgeNo: _dat.belgeserino ?? _dat.belgeno ?? '-',
      tarih: _dat.tarih ?? DateTime.now(),
      depoAd: depoAd ?? '-',
      plasiyerAd: plasiyerAd ?? '-',
      satirlar: satirlar,
      bosaltma: _bosalt,
      cikisDepoAd: cikisAd,
      kalanUrunler: kalan,
      kalanUyarisi: kalanUyarisi,
      tamamlandi: _bosaltmaTamamlandi,
    );
  }

  /// [acik] verilirse kilit çağıranda kalır; başarıda kapatılmaz.
  Future<bool> _kaydet({bool pop = true, ErpSaveProgress? acik}) async {
    final progress =
        acik ?? ErpSaveProgress(context, button: _kaydetButonu);
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString("token_final") ?? "";
      final subeId = prefs.getInt("sube_id") ?? 0;

      String datId;
      if (_yeniDatId != null) {
        // Güncelleme — üst bilgiyi güncelle
        datId = _yeniDatId!;
        final dto = _datToDto(subeId);
        dto["id"] = datId;
        await _svc.updateSingle(token, dto);
      } else {
        // Yeni kayıt
        datId = await _svc.saveSingle(token, _datToDto(subeId));
        _yeniDatId = datId;
      }

      for (int i = 0; i < _kalemler.length; i++) {
        final k = _kalemler[i];
        if (k.id == null) {
          final hId =
              await _svc.saveHareket(token, _hareketToInsertJson(k, datId));
          if (hId != null) {
            k.id = hId;
            await AracYuklemeBarkodAdedi.kalemDegisikliginiKaydet(_yeniDatId, yeni: k);
          }
          await _waitBeforeNextKalemSave(i, _kalemler.length);
        }
      }

      _ilkImza = _imza();
      if (!mounted) return false;
      if (acik == null) await progress.finish(finalSave: pop);
      if (!mounted) return false;
      UiFeedback.showSaved(context, "$_belgeAdi kaydedildi");
      if (pop) Navigator.pop(context, true);
      return true;
    } catch (e) {
      if (!mounted) return false;
      progress.close();
      _hata(e.toString());
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
        canPop: !_degisiklikVar,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _cikisSor();
        },
        child: Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          appBar: ErpPageAppBar(
            context: context,
            backgroundColor: _scheme.surface,
            foregroundColor: _scheme.onSurface,
            elevation: 0,
            toolbarHeight: 44,
            title: Text(
                _bosaltmaTamamlandi
                    ? _belgeAdi
                    : widget.datId == null && !(_bosalt && widget.queueItem != null)
                        ? "Yeni $_belgeAdi"
                        : "$_belgeAdi Düzenle",
                style: TextStyle(
                    fontFamily: 'Roboto',
                    fontWeight: FontWeight.bold,
                    fontSize: 15)),
            actions: [
              IconButton(
                icon: Icon(Icons.print_rounded, size: 20),
                tooltip: _bosalt ? "Boşaltma Fişi Yazdır" : "Teslim Fişi Yazdır",
                onPressed: () {
                  if (_kalemler.isEmpty) {
                    _uyari("Yazdırılacak kalem yok.");
                    return;
                  }
                  _yazdirTeslimFisi();
                },
              ),
            ],
          ),
          body: _loading
              ? Center(child: CircularProgressIndicator())
              : Column(children: [
                  _buildTabBar(),
                  Expanded(
                      child: TabBarView(
                          controller: _tabCtrl,
                          children: [_ustBilgilerTab(), _kalemlerTab()])),
                  _buildBottomBar(),
                ]),
        ));
  }

  Widget _buildTabBar() => Container(
        color: _scheme.surface,
        child: ErpAdaptiveTabs(
            context: context,
            tabBar: TabBar(
              controller: _tabCtrl,
              indicatorColor: _accent,
              labelColor: _scheme.primary,
              unselectedLabelColor: _scheme.onSurfaceVariant,
              indicatorWeight: 3,
              labelStyle: TextStyle(
                  fontFamily: 'Roboto',
                  fontWeight: FontWeight.bold,
                  fontSize: 12),
              unselectedLabelStyle: TextStyle(
                  fontFamily: 'Roboto',
                  fontWeight: FontWeight.normal,
                  fontSize: 11),
              tabs: [
                Tab(
                    icon: Icon(Icons.info_outline_rounded, size: 16),
                    text: "Üst Bilgiler"),
                Tab(
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                      Icon(Icons.inventory_2_outlined, size: 16),
                      SizedBox(width: 6),
                      Text("Kalemler"),
                      if (_kalemler.isNotEmpty) ...[
                        SizedBox(width: 6),
                        Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                                color: _accent,
                                borderRadius: BorderRadius.circular(10)),
                            child: Text("${_kalemler.length}",
                                style: TextStyle(
                                    fontFamily: 'Roboto',
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold))),
                      ],
                    ])),
              ],
            )),
      );

  Widget _ustBilgilerTab() => ListView(padding: EdgeInsets.all(12), children: [
        _buildSectionCard(children: [
          // Tarih (tek satır, varsayılan günün tarihi; teslim tarihi aynı gün)
          _buildDateField(
              label: "Tarih",
              icon: Icons.calendar_today_outlined,
              ctrl: _tarihCtrl,
              current: _dat.tarih,
              onPicked: (d) => setState(() {
                    _dat.tarih = d;
                    _dat.teslimtarihi = d;
                    _tarihCtrl.text = _fmtDate(d);
                    _teslimTarihCtrl.text = _fmtDate(d);
                  })),
          SizedBox(height: 12),
          // Belge Seri / Yıl / No (aynı satır)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                flex: 2,
                child: _buildDropdown<String>(
                    label: "Seri",
                    value: _seciliSeri,
                    items: _belgeSeriListesi
                        .where((e) => (e.seri ?? '').trim().isNotEmpty)
                        .fold<Map<String, BelgeSeriDto>>({}, (map, e) {
                          map.putIfAbsent(e.seri!.trim(), () => e);
                          return map;
                        })
                        .values
                        .map((e) => DropdownMenuItem(
                              value: e.seri,
                              child: Text(e.seri ?? ''),
                            ))
                        .toList(),
                    onChanged: (v) {
                      setState(() {
                        _seciliSeri = v;
                        _dat.belgeseri = v;
                      });
                      _fetchYeniDatNo();
                    })),
            SizedBox(width: 8),
            Expanded(
                flex: 3,
                child: _buildDropdown<int>(
                    label: "Yıl",
                    value: _seciliYil,
                    items: _yilListesi
                        .map((e) => DropdownMenuItem(
                            value: e,
                            child: Text(e.toString(),
                                style: TextStyle(
                                    fontFamily: 'Roboto', fontSize: 13))))
                        .toList(),
                    onChanged: (v) {
                      setState(() {
                        _seciliYil = v!;
                        _dat.belgeyil = v;
                      });
                      _fetchYeniDatNo();
                    })),
            SizedBox(width: 8),
            Expanded(
                flex: 4,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _inputLabel(_keepLocal ? "Geçici No" : "Belge No"),
                      SizedBox(
                          height: 48,
                          child: BelgeNoAlani(
                              controller: _belgeNoCtrl,
                              child: TextFormField(
                            controller: _belgeNoCtrl,
                            readOnly: _keepLocal,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(9)
                            ],
                            onChanged: (v) => _dat.belgeno = belgeNoTamamla(v),
                            style:
                                TextStyle(fontFamily: 'Roboto', fontSize: 13),
                            decoration: InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 14),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(13)),
                                enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(13),
                                    borderSide: BorderSide(
                                        color: _scheme.outlineVariant))),
                          ))),
                    ])),
          ]),
          SizedBox(height: 12),
          // Proje Kodu (tek satır)
          _buildSelector<ProjeDto>(
              label: "Proje Kodu",
              value: _dat.projeid,
              items: _projeler,
              getId: (e) => e.id,
              itemText: (e) => "${e.kod ?? ''} - ${e.ad ?? ''}",
              onChanged: (v) => setState(() => _dat.projeid = v?.id)),
          SizedBox(height: 12),
          // Referans Kodu (tek satır)
          _buildSelector<ReferansDto>(
              label: "Referans Kodu",
              value: _dat.referansid,
              items: _referanslar,
              getId: (e) => e.Id,
              itemText: (e) => "${e.Kod ?? ''} - ${e.Ad ?? ''}",
              onChanged: (v) => setState(() => _dat.referansid = v?.Id)),
          // Plasiyer: plasiyer kullanıcıda otomatik (kendisi, ekranda görünmez);
          // diğer kullanıcılar seçer (sevk deposu buna göre gelir)
          if (!_kp.kilitli) ...[
            SizedBox(height: 12),
            _buildSelector<PlasiyerDto>(
                label: "Plasiyer *",
                enabled: !_bosalt || _kalemler.isEmpty,
                value: _dat.plasiyerid,
                items: _plasiyerler,
                getId: (e) => e.Id,
                itemText: (e) => "${e.Kod ?? ''} - ${e.Adsoyad ?? ''}",
                onChanged: (v) {
                  setState(() => _dat.plasiyerid = v?.Id);
                  _plasiyerDegisti();
                }),
          ],
          SizedBox(height: 12),
          // Açıklama
          _inputLabel("Açıklama"),
          TextFormField(
            controller: _aciklamaCtrl,
            maxLines: 2,
            minLines: 1,
            inputFormatters: [
              LengthLimitingTextInputFormatter(99 - _aracTuru.onEk.length),
            ],
            onChanged: (v) => _dat.aciklama = v.isEmpty ? null : v,
            style: TextStyle(fontFamily: 'Roboto', fontSize: 13),
            decoration: InputDecoration(
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: _scheme.outlineVariant)),
                hintText: "Açıklama",
                hintStyle: TextStyle(
                    fontFamily: 'Roboto',
                    color: _scheme.onSurfaceVariant,
                    fontSize: 13)),
          ),
          // Depo bilgisi (kalemlere varsayılan olarak yazılır)
          SizedBox(height: 10),
          _depoBilgiSatiri(),
        ]),
      ]);

  Widget _depoBilgiSatiri() {
    String ad(List<DepoDto> l, int? id) =>
        l
            .where((d) => d.id == id)
            .map((d) => "${d.kod ?? ''} ${d.ad ?? ''}".trim())
            .firstOrNull ??
        '-';
    if (_plasiyerDepoId == null || _merkezDepoId == null) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.warning_amber_rounded, size: 15, color: Color(0xFFEF6C00)),
        SizedBox(width: 6),
        Expanded(
            child: Text(
                _plasiyerDepoId == null
                    ? "Ayarlar’dan Plasiyer Depo seçin."
                    : "Ayarlar’dan Merkez Depo seçin.",
                style: TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 11.5,
                    color: Color(0xFF8D4E00)))),
      ]);
    }
    return Text(
        _bosalt
            ? "Çıkış (Plasiyer): ${ad(_depolar, _cikisDepoId)}   -   Giriş (Merkez): ${ad(_gidecekDepolar, _girisDepoId)}"
            : "Merkez Depo: ${ad(_depolar, _merkezDepoId)}   -   Plasiyer Depo: ${ad(_gidecekDepolar, _plasiyerDepoId)}",
        style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: 11.5,
            color: _scheme.onSurfaceVariant));
  }

  Widget _kalemlerTab() => _kalemler.isEmpty
      ? Center(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.inventory_2_outlined,
              size: 56, color: _scheme.outlineVariant),
          SizedBox(height: 12),
          Text("Henüz kalem eklenmedi",
              style: TextStyle(
                  fontFamily: 'Roboto', color: _scheme.onSurfaceVariant)),
        ]))
      : ListView.builder(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 80),
          itemCount: _kalemler.length,
          itemBuilder: (_, i) {
            final k = _kalemler[i];
            final stokAd = k.stok?.Ad ?? k.stokid?.toString() ?? '-';
            final cikisDepo = _depolar
                    .where((d) => d.id == k.cikacagidepoid)
                    .firstOrNull
                    ?.ad ??
                k.cikacagidepo?.ad ??
                '-';
            final girisDepo = _gidecekDepolar
                    .where((d) => d.id == k.gidecegidepoid)
                    .firstOrNull
                    ?.ad ??
                k.gidecegidepo?.ad ??
                '-';
            return Container(
              margin: EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                  color: _scheme.surface,
                  borderRadius: BorderRadius.circular(
                      ErpDesignStyle.modern(context) ? 18 : 12),
                  boxShadow: [
                    BoxShadow(
                        color: _scheme.onSurface.withOpacity(0.04),
                        blurRadius: 8,
                        offset: Offset(0, 2))
                  ]),
              child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Row(children: [
                    Container(
                        padding: EdgeInsets.all(8),
                        decoration: BoxDecoration(
                            color: _accent.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8)),
                        child: Icon(Icons.inventory_2_outlined,
                            color: _accent, size: 20)),
                    SizedBox(width: 10),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(stokAd,
                              style: TextStyle(
                                  fontFamily: 'Roboto',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14)),
                          SizedBox(height: 2),
                          ErpTotal(k.miktar ?? 0, (v) =>
                              "${NumberFormatHelper.format(v, decimal: 4)} ${k.olcubr?.Ad ?? ''}",
                              key: ObjectKey(k),
                              style: TextStyle(
                                  fontFamily: 'Roboto',
                                  fontSize: 12,
                                  color: _scheme.onSurfaceVariant)),
                          SizedBox(height: 4),
                          Row(children: [
                            Icon(Icons.output_rounded,
                                size: 12, color: _scheme.error),
                            SizedBox(width: 3),
                            Flexible(
                                child: Text(cikisDepo,
                                    style: TextStyle(
                                        fontFamily: 'Roboto',
                                        fontSize: 11,
                                        color: _scheme.onSurfaceVariant),
                                    overflow: TextOverflow.ellipsis)),
                            SizedBox(width: 6),
                            Icon(Icons.arrow_forward_rounded,
                                size: 12, color: _scheme.onSurfaceVariant),
                            SizedBox(width: 3),
                            Icon(Icons.input_rounded,
                                size: 12, color: _positive),
                            SizedBox(width: 3),
                            Flexible(
                                child: Text(girisDepo,
                                    style: TextStyle(
                                        fontFamily: 'Roboto',
                                        fontSize: 11,
                                        color: _scheme.onSurfaceVariant),
                                    overflow: TextOverflow.ellipsis)),
                          ]),
                        ])),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      PermissionAction(
                          modules: [801],
                          access: Access.write,
                          child: IconButton(
                              icon: Icon(Icons.edit_outlined,
                                  size: 20, color: _scheme.primary),
                              onPressed: _bosaltmaTamamlandi ? null : () => _editKalem(i))),
                      PermissionAction(
                          modules: [801],
                          access: Access.write,
                          child: IconButton(
                              icon: Icon(Icons.delete_outline,
                                  size: 20, color: _scheme.error),
                              onPressed: _bosaltmaTamamlandi ? null : () => _deleteKalem(i))),
                    ]),
                  ])),
            );
          });

  Widget _buildBottomBar() {
    if (_bosaltmaTamamlandi) return const SizedBox.shrink();
    final kaydetGoster = _tabCtrl.index == 1 || _keepLocal || _offline.useOfflineData;

    return Material(
      color: _scheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ErpEntryActions(
              iconOnly: true,
              onAdd: _addKalem,
              onQuickBarcode: _addHizliBarkodKalemler,
              onCamera: _kameraIleBarkodOku,
              onEnterBarcode: _addDirekBarkodKalem,
            ),
            if (kaydetGoster) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: PermissionAction(
                  modules: [801],
                  access: Access.write,
                  child: ErpSaveButton(key: _kaydetButonu,
                          child: FilledButton.icon(
                    onPressed: _showKaydetDialog,
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('Kaydet'),
                  )),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _buildSectionCard({required List<Widget> children}) =>
      ErpFormSection(children: children);

  Widget _inputLabel(String label) => ErpFieldLabel(label);

  Widget _buildDropdown<T>(
      {required String label,
      required T? value,
      required List<DropdownMenuItem<T>> items,
      required ValueChanged<T?> onChanged}) {
    final safeValue = items.any((e) => e.value == value) ? value : null;
    return ErpChoiceField<T>(
      label: label, value: safeValue, items: items, onChanged: onChanged,
    );
  }

  /// Rehber tarzı, tam ekran, kod/ad ile aranabilir seçici (Şube, Referans vb.)
  Widget _buildSelector<T>(
      {required String label,
      required int? value,
      required List<T> items,
      required int? Function(T) getId,
      required String Function(T) itemText,
      required ValueChanged<T?> onChanged,
      bool enabled = true}) {
    T? selected;
    for (final e in items) {
      if (getId(e) == value) {
        selected = e;
        break;
      }
    }
    final text = selected != null ? itemText(selected) : null;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _inputLabel(label),
      Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: !enabled || _bosaltmaTamamlandi ? null : () async {
            final secilen = await showErpSelector<T>(
              context: context,
              title: label,
              hintText: "$label Kodu veya Adı...",
              items: items,
              itemText: itemText,
            );
            if (secilen != null) onChanged(secilen);
          },
          child: Container(
            height: 45,
            padding: EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _scheme.outlineVariant)),
            child: Row(children: [
              Expanded(
                  child: Text(text ?? "Seçiniz",
                      style: TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 13,
                          color: text != null
                              ? _scheme.onSurface
                              : _scheme.onSurfaceVariant),
                      overflow: TextOverflow.ellipsis)),
              Icon(Icons.search_rounded,
                  size: 18, color: _scheme.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _buildDateField(
      {required String label,
      required IconData icon,
      required TextEditingController ctrl,
      required DateTime? current,
      required void Function(DateTime) onPicked}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _inputLabel(label),
      SizedBox(
          height: 48,
          child: TextFormField(
              controller: ctrl,
              readOnly: true,
              style: TextStyle(fontFamily: 'Roboto', fontSize: 13),
              decoration: InputDecoration(
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13),
                      borderSide: BorderSide(color: _scheme.outlineVariant)),
                  suffixIcon:
                      Icon(icon, size: 18, color: _scheme.onSurfaceVariant)),
              onTap: () => _pickDate(current, onPicked))),
    ]);
  }
}
