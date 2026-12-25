import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:FilERP/services/auth/authorized_http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/api_config.dart';
import '../../helpers/arac_yukleme_barkod_adedi.dart';
import '../../helpers/satis_fatura_fis_helper.dart';
import '../../helpers/response.dart';
import '../../models/entities/depo/dat_dto.dart';
import '../auth/authorization_session.dart';
import '../stok/stok_sayim_service.dart';
import '../depo/dat/dat_service.dart';
import '../fatura/fatura_service.dart';
import '../fatura/satis_fatura_offline_service.dart';
import '../finans/tahsilat_service.dart';
import '../finans/negotiable_collection_service.dart';

/// Tek bir kuyruk kaydı
class OfflineQueueItem {
  final String localId;
  final String type; // "dat_full" | ...
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final String? ownerScope;
  String status; // "draft" | "pending" | "sent" | "error"
  String? errorMessage;

  OfflineQueueItem({
    required this.localId,
    required this.type,
    required this.payload,
    required this.createdAt,
    this.ownerScope,
    this.status = 'pending',
    this.errorMessage,
  });

  factory OfflineQueueItem.fromJson(Map<String, dynamic> j) => OfflineQueueItem(
        localId: j['localId'] as String,
        type: j['type'] as String,
        payload: Map<String, dynamic>.from(j['payload'] as Map),
        createdAt: DateTime.parse(j['createdAt'] as String),
        ownerScope: j['ownerScope'] as String?,
        status: j['status'] as String? ?? 'pending',
        errorMessage: j['errorMessage'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'localId': localId,
        'type': type,
        'payload': payload,
        'createdAt': createdAt.toIso8601String(),
        'ownerScope': ownerScope,
        'status': status,
        'errorMessage': errorMessage,
      };
}

class BarcodeScanHistoryItem {
  final String localId;
  final int? belgeTuru;
  final String moduleKey;
  final String? belgeNo;
  final DateTime createdAt;
  final List<String> rawBarcodes;
  final List<Map<String, dynamic>> summary;

  BarcodeScanHistoryItem({
    required this.localId,
    required this.belgeTuru,
    required this.moduleKey,
    required this.belgeNo,
    required this.createdAt,
    required this.rawBarcodes,
    required this.summary,
  });

  factory BarcodeScanHistoryItem.fromJson(Map<String, dynamic> j) =>
      BarcodeScanHistoryItem(
        localId: j['localId'] as String,
        belgeTuru: j['belgeTuru'] as int?,
        moduleKey: j['moduleKey'] as String? ?? '',
        belgeNo: j['belgeNo'] as String?,
        createdAt: DateTime.parse(j['createdAt'] as String),
        rawBarcodes: (j['rawBarcodes'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        summary: (j['summary'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'localId': localId,
        'belgeTuru': belgeTuru,
        'moduleKey': moduleKey,
        'belgeNo': belgeNo,
        'createdAt': createdAt.toIso8601String(),
        'rawBarcodes': rawBarcodes,
        'summary': summary,
      };
}

/// ─── OfflineService ─────────────────────────────────────────────────────────
///
/// Kullanım:
///   await OfflineService.instance.init();          // main() içinde
///   OfflineService.instance.pendingCount.value     // bekleyen kayıt sayısı
///   OfflineService.instance.enqueue(type, payload) // kuyruğa ekle
///   OfflineService.instance.syncAll()              // elle sync başlat
/// ─────────────────────────────────────────────────────────────────────────────
class OfflineService {
  OfflineService._();
  static final OfflineService instance = OfflineService._();

  static const _boxName = 'offline_queue';
  static const _prefKey = 'offline_mode';
  static const _barcodeHistoryBoxName = 'barcode_scan_history';
  static const _kalemKaydetBekleme = Duration(milliseconds: 700);

  late Box<String> _box;
  late Box<String> _barcodeHistoryBox;
  StreamSubscription? _connectivitySub;

  bool _syncing = false;
  bool _initialized = false;
  Timer? _documentSyncTimer;
  String? _sendingId;
  final Set<String> _documentEditors = {};

  final ValueNotifier<int> datQueueChanges = ValueNotifier(0);

  bool get useOfflineData => offlineMode.value || !isOnline.value;

  bool _isLocalDocument(String type) =>
      type == StokSayimService.queueType ||
      type == 'dat_full' ||
      type == SatisFaturaOfflineService.queueType ||
      type == TahsilatService.queueType ||
      type == NegotiableCollectionService.queueType;

  List<OfflineQueueItem> getLocalDatDocuments() =>
      getLocalDocuments('dat_full');

  List<OfflineQueueItem> getLocalDocuments(String type) {
    final scope = AuthorizationSession.instance.cacheScope;
    if (scope == null) return [];
    return getAll()
        .where((item) =>
            item.type == type &&
            item.ownerScope == scope &&
            item.status != 'sent')
        .toList();
  }

  bool isSending(OfflineQueueItem item) => _sendingId == item.localId;

  bool startDatEdit(String localId) => startDocumentEdit('dat_full', localId);

  bool startDocumentEdit(String type, String localId) {
    if (!getLocalDocuments(type)
        .any((item) => item.localId == localId && !isSending(item) &&
            item.payload['sendAttempted'] != true)) {
      return false;
    }
    return _documentEditors.add(localId);
  }

  void endDatEdit(String localId) => endDocumentEdit(localId);

  void endDocumentEdit(String localId) {
    _documentEditors.remove(localId);
    _scheduleDocumentSync();
  }

  void schedulePendingDocuments() => _scheduleDocumentSync();

  void _scheduleDocumentSync({Duration delay = Duration.zero}) {
    if (!_initialized || useOfflineData ||
        _documentSyncTimer?.isActive == true ||
        !getPending().any((item) =>
            _isLocalDocument(item.type) &&
            item.ownerScope != null &&
            item.ownerScope == AuthorizationSession.instance.cacheScope &&
            !_documentEditors.contains(item.localId))) {
      return;
    }
    _documentSyncTimer = Timer(delay, () {
      if (!useOfflineData) unawaited(syncAll(localDocumentsOnly: true));
    });
  }

  /// Bekleyen kayıt sayısı — UI bu ValueNotifier'ı dinler
  final ValueNotifier<int> pendingCount = ValueNotifier(0);

  /// Sync işlemi devam ediyor mu — UI bu ValueNotifier'ı dinler
  final ValueNotifier<bool> isSyncing = ValueNotifier(false);

  /// Anlık ağ bağlantısı var mı
  final ValueNotifier<bool> isOnline = ValueNotifier(true);

  /// Offline mod açık mı — UI bu ValueNotifier'ı dinler
  final ValueNotifier<bool> offlineMode = ValueNotifier(false);
  final ValueNotifier<int> barcodeHistoryCount = ValueNotifier(0);

  // ─── init ────────────────────────────────────────────────────────────────
  Future<void> init() async {
    _box = await Hive.openBox<String>(_boxName);
    _barcodeHistoryBox = await Hive.openBox<String>(_barcodeHistoryBoxName);
    _refreshCount();
    _refreshBarcodeHistoryCount();

    // Offline mod başlangıç değerini oku
    final prefs = await SharedPreferences.getInstance();
    offlineMode.value = prefs.getBool(_prefKey) ?? false;

    // Bağlantı durumunu dinle
    final connectivity = Connectivity();
    final result = await connectivity.checkConnectivity();
    isOnline.value = _connected(result);

    _connectivitySub = connectivity.onConnectivityChanged.listen((results) {
      final online = _connected(results);
      isOnline.value = online;
      if (online && !_syncing) syncAll();
    });
    _initialized = true;
    _scheduleDocumentSync();
  }

  bool _connected(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  void dispose() {
    _connectivitySub?.cancel();
    _documentSyncTimer?.cancel();
    datQueueChanges.dispose();
    pendingCount.dispose();
    isSyncing.dispose();
    isOnline.dispose();
    barcodeHistoryCount.dispose();
  }

  // ─── Offline Mode pref ──────────────────────────────────────────────────
  Future<bool> getOfflineMode() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_prefKey) ?? false;
  }

  Future<void> setOfflineMode(bool val) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_prefKey, val);
    offlineMode.value = val;
    // Online'a geçince otomatik sync
    if (!val && isOnline.value) syncAll();
  }

  // ─── Kuyruk işlemleri ────────────────────────────────────────────────────
  // One stable local key from the first scan through the final upload.
  Future<void> storeCount(String id, String? scope, Map<String, dynamic> payload,
      {required bool draft}) async {
    final auth = AuthorizationSession.instance;
    if (scope == null || scope != auth.cacheScope) throw const YetkiHatasi();
    auth.require(115, Access.create);
    final previous = _readItem(id);
    if (previous != null && (previous.type != StokSayimService.queueType ||
        previous.ownerScope != scope || previous.payload['sendAttempted'] == true ||
        isSending(previous) || previous.status == 'sent' ||
        previous.status == 'pending')) {
      throw StateError('Sayım artık düzenlenemiyor.');
    }
    if (draft && (payload['raw'] as List).isEmpty && (payload['lines'] as List).isEmpty) {
      if(previous!=null){
        await _box.delete(id);
        _refreshCount();
      }
      return;
    }
    final item = OfflineQueueItem(localId:id,type:StokSayimService.queueType,
      ownerScope:scope, createdAt:previous?.createdAt ?? DateTime.now(),
      status:draft?'draft':'pending',payload:payload);
    await _box.put(id,jsonEncode(item.toJson()));
    if (!draft || previous == null || previous.status != 'draft') _refreshCount();
    if (!draft) _scheduleDocumentSync();
  }

  OfflineQueueItem? countById(String id) {
    final item = _readItem(id);
    return item?.type == StokSayimService.queueType &&
        item?.ownerScope == AuthorizationSession.instance.cacheScope ? item : null;
  }

  Future<void> enqueue(String type, Map<String, dynamic> payload,
      {bool draft = false}) async {
    final item = OfflineQueueItem(
      localId: DateTime.now().microsecondsSinceEpoch.toString(),
      type: type,
      payload: payload,
      createdAt: DateTime.now(),
      ownerScope: AuthorizationSession.instance.cacheScope,
      status: draft ? 'draft' : 'pending',
    );
    if (_isLocalDocument(type) && item.ownerScope == null) {
      throw StateError('Yerel kayıt için oturum gerekli.');
    }
    await _box.put(item.localId, jsonEncode(item.toJson()));
    _refreshCount();
    if (_isLocalDocument(type)) _scheduleDocumentSync();
  }

  List<OfflineQueueItem> getAll() {
    if (!_initialized && !Hive.isBoxOpen(_boxName)) return [];
    final items = <OfflineQueueItem>[];
    for (final raw in _box.values) {
      try {
        final item = OfflineQueueItem.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        if ((item.type == StokSayimService.queueType ||
             item.type == TahsilatService.queueType ||
             item.type == NegotiableCollectionService.queueType) &&
            item.ownerScope != AuthorizationSession.instance.cacheScope) {
          continue;
        }
        items.add(item);
      } catch (_) {}
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  List<OfflineQueueItem> getPending() =>
      getAll().where((i) => i.status == 'pending').toList();

  Future<void> deleteItem(String localId) async {
    final item = _readItem(localId);
    if (item != null &&
        _isLocalDocument(item.type) &&
        (isSending(item) ||
            (item.type == NegotiableCollectionService.queueType &&
                (item.payload['sendAttempted'] == true ||
                    item.payload['serverId'] != null)) ||
            _documentEditors.contains(localId) ||
            item.ownerScope != AuthorizationSession.instance.cacheScope))
      return;
    await _box.delete(localId);
    _refreshCount();
  }

  Future<void> clearSent() async {
    final keys = <String>[];
    for (final key in _box.keys) {
      final raw = _box.get(key as String);
      if (raw == null) continue;
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        if (m['status'] == 'sent') keys.add(key);
      } catch (_) {}
    }
    await _box.deleteAll(keys);
    _refreshCount();
  }

  void _refreshCount() {
    pendingCount.value = getPending().length;
    datQueueChanges.value++;
  }

  Future<void> saveBarcodeScanHistory({
    required int? belgeTuru,
    required String moduleKey,
    String? belgeNo,
    required List<String> rawBarcodes,
    required List<Map<String, dynamic>> summary,
  }) async {
    final item = BarcodeScanHistoryItem(
      localId: DateTime.now().microsecondsSinceEpoch.toString(),
      belgeTuru: belgeTuru,
      moduleKey: moduleKey,
      belgeNo: belgeNo,
      createdAt: DateTime.now(),
      rawBarcodes: rawBarcodes,
      summary: summary,
    );
    await _barcodeHistoryBox.put(item.localId, jsonEncode(item.toJson()));
    _refreshBarcodeHistoryCount();
  }

  List<BarcodeScanHistoryItem> getBarcodeScanHistory({
    int? belgeTuru,
    String? moduleKey,
  }) {
    final items = <BarcodeScanHistoryItem>[];
    for (final raw in _barcodeHistoryBox.values) {
      try {
        final item = BarcodeScanHistoryItem.fromJson(
            jsonDecode(raw) as Map<String, dynamic>);
        final belgeUygun = belgeTuru == null || item.belgeTuru == belgeTuru;
        final modulUygun = moduleKey == null || item.moduleKey == moduleKey;
        if (belgeUygun && modulUygun) {
          items.add(item);
        }
      } catch (_) {}
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  Future<void> deleteBarcodeScanHistoryItem(String localId) async {
    await _barcodeHistoryBox.delete(localId);
    _refreshBarcodeHistoryCount();
  }

  void _refreshBarcodeHistoryCount() {
    barcodeHistoryCount.value = _barcodeHistoryBox.length;
  }

  // ─── Sync ────────────────────────────────────────────────────────────────
  Future<void> syncAll({bool localDocumentsOnly = false, String? onlyId}) async {
    if (_syncing || useOfflineData) return;
    _syncing = true;
    isSyncing.value = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token_final') ?? '';
      final subeId = prefs.getInt('sube_id') ?? 0;
      if (token.isEmpty) return;

      final pending = getPending()
          .where((item) => onlyId == null || item.localId == onlyId)
          .where((item) => !localDocumentsOnly || _isLocalDocument(item.type))
          .toList();
      for (int i = 0; i < pending.length; i++) {
        if (useOfflineData) break;
        final item = _readItem(pending[i].localId);
        if (item == null ||
            item.status != 'pending' ||
            item.ownerScope == null ||
            item.ownerScope != AuthorizationSession.instance.cacheScope ||
            _documentEditors.contains(item.localId)) continue;

        _sendingId = item.localId;
        if (_isLocalDocument(item.type)) datQueueChanges.value++;
        try {
          await _process(token, subeId, item);
          item.status = 'sent';
          item.errorMessage = null;
        } catch (e) {
          if (_isLocalDocument(item.type) && isDocumentConnectionError(e)) {
            item.status = 'pending';
          } else {
            item.status = 'error';
            item.errorMessage = e.toString();
          }
        }
        await _box.put(item.localId, jsonEncode(item.toJson()));
        _sendingId = null;
        if (_isLocalDocument(item.type)) datQueueChanges.value++;
        // Sunucuyu aşırı yüklememek için işlemler arası 1 sn bekle
        if (i < pending.length - 1) {
          await Future.delayed(const Duration(seconds: 1));
        }
      }
    } finally {
      _sendingId = null;
      _refreshCount();
      _syncing = false;
      isSyncing.value = false;
      _scheduleDocumentSync(delay: const Duration(seconds: 20));
    }
  }

  OfflineQueueItem? _readItem(String localId) {
    final raw = _box.get(localId);
    return raw == null
        ? null
        : OfflineQueueItem.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  /// [newNumber]: yalnızca numarası çakışan sayım için, kullanıcı onayıyla.
  Future<void> retryItem(String localId, {bool newNumber = false}) async {
    final item = _readItem(localId);
    if (item == null || item.status == 'draft' || isSending(item)) return;
    // Sayım, tekrar göndermeden önce belgeyi sunucuda arar; tekrar güvenlidir.
    final count = item.type == StokSayimService.queueType;
    if (item.payload['sendAttempted'] == true && !count) return;
    if (_isLocalDocument(item.type) &&
        (item.status == 'sent' ||
            _documentEditors.contains(localId) ||
            item.ownerScope != AuthorizationSession.instance.cacheScope)) {
      return;
    }
    if (newNumber && count && item.payload['numberConflict'] == true) {
      item.payload
        ..remove('sendAttempted')
        ..remove('number')
        ..remove('manualNumber')
        ..remove('numberConflict');
    }
    item.status = 'pending';
    item.errorMessage = null;
    await _box.put(localId, jsonEncode(item.toJson()));
    _refreshCount();
    await syncAll();
  }

  Future<void> updateQueueItem(String localId, Map<String, dynamic> newPayload,
      {bool draft = false}) async {
    final item = _readItem(localId);
    if (item == null ||
        item.status == 'sent' ||
        item.payload['sendAttempted'] == true ||
        isSending(item) ||
        item.ownerScope == null ||
        item.ownerScope != AuthorizationSession.instance.cacheScope) {
      throw StateError('Yerel kayıt artık düzenlenemiyor.');
    }
    final updated = OfflineQueueItem(
      localId: item.localId,
      type: item.type,
      payload: {
        ...newPayload,
        if (item.payload['sendNumber'] != null)
          'sendNumber': item.payload['sendNumber'],
        if (item.payload['sendSeries'] != null)
          'sendSeries': item.payload['sendSeries'],
        if (item.payload['sendYear'] != null)
          'sendYear': item.payload['sendYear'],
        if (item.payload['sendElectronicType'] != null)
          'sendElectronicType': item.payload['sendElectronicType'],
      },
      createdAt: item.createdAt,
      ownerScope: item.ownerScope,
      status: draft ? 'draft' : 'pending',
    );
    await _box.put(localId, jsonEncode(updated.toJson()));
    _refreshCount();
    if (_isLocalDocument(item.type)) _scheduleDocumentSync();
  }

  // ─── İşlem türleri ───────────────────────────────────────────────────────
  //
  // 'dat_full' / 'dat_status_change' / 'dat_delete': DAT modülüne özel,
  // belge numarası yeniden çekme gibi ek iş mantığı içerdiği için bespoke.
  //
  // Diğer TÜM modüller (Cari, Stok, Fatura, İrsaliye, Sipariş, Kasa/Banka
  // Hareket, Çek, Tahsilat, AmbarGC, ...) bu ikisinden birini kullanır —
  // ayrı bir case/handler yazmaya gerek yok, sayfa sadece doğru payload
  // şekliyle enqueue() çağırır:
  //
  //   'single_full' → { 'endpoint': '/Cari', 'body': dto.toJson() }
  //       Tek istekte kaydedilen her şey için (tekil kayıt ya da
  //       SaveWithItems gibi kalemleri zaten içinde barındıran istekler).
  //
  //   'header_hareket_full' → {
  //       'headerEndpoint': '/Fatura/SaveSingle',
  //       'hareketEndpoint': '/Faturahareket/SaveSingle',
  //       'headerIdField': 'faturaid',       // kalem DTO'sundaki üst belge id alanı
  //       'header': {...},                    // üst belge body'si
  //       'kalemler': [{...}, {...}],          // kalem body'leri (headerIdField hariç doldurulmuş)
  //     }
  //       Üst belge + kalem listesi şeklinde kaydedilen belgeler için.
  //       Üst belge kaydedilir, dönen Id kalemlerin headerIdField alanına
  //       yazılır, kalemler sırayla kaydedilir (DAT ile aynı akış).
  Future<void> _process(String token, int subeId, OfflineQueueItem item) async {
    switch (item.type) {
      case StokSayimService.queueType:
        await StokSayimService(token).sendLocal(item.payload,
            () => _box.put(item.localId, jsonEncode(item.toJson())));
        break;
      case 'dat_full':
        await _processDatFull(token, subeId, item);
        break;
      case SatisFaturaOfflineService.queueType:
        await _processSalesInvoice(token, subeId, item);
        break;
      case TahsilatService.queueType:
        await _processTahsilat(token, item);
        break;
      case NegotiableCollectionService.queueType:
        final kind = NegotiableCollection.values.byName(item.payload['kind'] as String);
        await NegotiableCollectionService(kind).send(token, item,
            () => _box.put(item.localId, jsonEncode(item.toJson())));
        break;
      case 'dat_status_change':
        await _processDatStatusChange(token, item.payload);
        break;
      case 'dat_delete':
        await DatService().deleteDat(token, item.payload['datId'] as String);
        break;
      case 'single_full':
        await _processSingleFull(token, item.payload);
        break;
      case 'header_hareket_full':
        await _processHeaderHareketFull(token, item.payload);
        break;
      default:
        throw Exception('Bilinmeyen kuyruk tipi: ${item.type}');
    }
  }

  Map<String, String> _headers(String token) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

  /// Tek istekte kaydedilen genel amaçlı kayıtlar (Cari, Stok, Kasa/Banka
  /// Hareket, Kasa/Banka Tanım, Tahsilat, SaveWithItems ile giden Çekler vb.)
  ///
  /// `payload['method']` opsiyoneldir: 'POST' (varsayılan, yeni kayıt) veya
  /// 'PUT' (düzenleme) — online akışta hangisi kullanılıyorsa offline
  /// kuyruğa da aynısı yazılmalı, aksi halde düzenleme senkronda yeni kayıt
  /// olarak POST edilir.
  Future<void> _processSingleFull(
      String token, Map<String, dynamic> payload) async {
    final endpoint = payload['endpoint'] as String;
    final method = (payload['method'] as String?)?.toUpperCase() ?? 'POST';
    final body = Map<String, dynamic>.from(payload['body'] as Map);
    final uri = Uri.parse('$_apiBase$endpoint');
    final res = method == 'PUT'
        ? await http.put(uri, headers: _headers(token), body: jsonEncode(body))
        : await http.post(uri,
            headers: _headers(token), body: jsonEncode(body));
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw Exception('Kayıt başarısız (HTTP ${res.statusCode}): ${res.body}');
    }
  }

  /// Üst belge + kalem listesi şeklindeki kayıtlar (Fatura, İrsaliye, Sipariş,
  /// AmbarGC, Çek üst bilgi+hareket ekranları vb.)
  Future<void> _processHeaderHareketFull(
      String token, Map<String, dynamic> payload) async {
    final headerEndpoint = payload['headerEndpoint'] as String;
    final hareketEndpoint = payload['hareketEndpoint'] as String;
    final headerIdField = payload['headerIdField'] as String;
    final header = Map<String, dynamic>.from(payload['header'] as Map);
    final kalemler = (payload['kalemler'] as List).cast<dynamic>();

    final headerRes = await http.post(
      Uri.parse('$_apiBase$headerEndpoint'),
      headers: _headers(token),
      body: jsonEncode(header),
    );
    if (headerRes.statusCode != 200 && headerRes.statusCode != 201) {
      throw Exception(
          'Belge kaydı başarısız (HTTP ${headerRes.statusCode}): ${headerRes.body}');
    }
    final decoded = jsonDecode(utf8.decode(headerRes.bodyBytes));
    final headerId =
        decoded is Map ? (decoded['Data'] ?? decoded['data']) : null;
    if (headerId == null)
      throw Exception('Belge kaydedildi ama dönen Id okunamadı.');

    for (int i = 0; i < kalemler.length; i++) {
      final km = Map<String, dynamic>.from(kalemler[i] as Map);
      km[headerIdField] = headerId;
      final kRes = await http.post(
        Uri.parse('$_apiBase$hareketEndpoint'),
        headers: _headers(token),
        body: jsonEncode(km),
      );
      if (kRes.statusCode != 200 && kRes.statusCode != 201) {
        throw Exception(
            '${i + 1}. kalem kaydı başarısız (HTTP ${kRes.statusCode}): ${kRes.body}');
      }
      if (i < kalemler.length - 1) {
        await Future.delayed(_kalemKaydetBekleme);
      }
    }
  }

  String get _apiBase => ApiConfig.baseUrl;

  Future<void> _processTahsilat(String token, OfflineQueueItem item) async {
    final service = TahsilatService();
    final payload = item.payload;
    final body = Map<String, dynamic>.from(payload['body'] as Map);
    final update = payload['update'] == true;
    if (payload['sendAttempted'] == true) {
      throw StateError(TahsilatService.confirmationRequired);
    }
    if (!update) {
      var series = (body['Belgeseri'] as String?)?.trim() ?? '';
      if (series.isEmpty) {
        final options = await service.series(token, online: true);
        series = options.map((entry) => entry.seri?.trim() ?? '')
            .firstWhere((entry) => entry.isNotEmpty, orElse: () => '');
      }
      if (series.isEmpty) throw StateError('Tahsilat belge serisi bulunamadı.');
      final year = body['Belgeyil'] as int? ?? item.createdAt.year;
      final number = await service.getNewTahsilatNo(token, series, year)
          .timeout(const Duration(seconds: 8));
      if (!RegExp(r'^\d{9}$').hasMatch(number)) {
        throw StateError('Tahsilat belge numarası alınamadı.');
      }
      body.addAll({
        'Belgeseri': series,
        'Belgeyil': year,
        'Belgeno': number,
        'Belgeserino': '$series$year$number',
      });
    }
    if (item.ownerScope != AuthorizationSession.instance.cacheScope) {
      throw const YetkiHatasi();
    }
    // POST creates related cash/bank and customer entries. Persist the attempt
    // before sending so a lost response cannot result in a second POST.
    payload['sendAttempted'] = true;
    await _box.put(item.localId, jsonEncode(item.toJson()));
    try {
      await service.sendRecord(token, body, update: update)
          .timeout(const Duration(seconds: 15));
    } on TahsilatRequestError catch (error) {
      if (!error.rejected) throw StateError(TahsilatService.confirmationRequired);
      payload.remove('sendAttempted');
      rethrow;
    } on YetkiHatasi {
      payload.remove('sendAttempted');
      rethrow;
    } catch (_) {
      throw StateError(TahsilatService.confirmationRequired);
    }
  }

  Future<void> _processDatFull(
      String token, int subeId, OfflineQueueItem item) async {
    final svc = DatService();
    final payload = item.payload;
    final dat = Map<String, dynamic>.from(payload['dat'] as Map);
    if (payload['aracYukleme'] == true) {
      final tur = payload['aracBosaltma'] == true
          ? AracTransferTuru.bosaltma
          : AracTransferTuru.yukleme;
      final aciklama = tur.aciklamaOlustur(dat['aciklama'] as String?);
      if (aciklama.length <= 100) dat['aciklama'] = aciklama;
    }
    var seri = (payload['sendSeries'] ?? dat['belgeseri']) as String?;
    final yil =
        (payload['sendYear'] ?? dat['belgeyil']) as int? ?? item.createdAt.year;
    if (seri == null || seri.trim().isEmpty) {
      seri = (await svc.getSeries(token, allowStale: false))
          .map((entry) => entry.seri?.trim())
          .whereType<String>()
          .where((value) => value.isNotEmpty)
          .firstOrNull;
    }
    if (seri == null) throw StateError('DAT için belge serisi bulunamadı.');
    final reservedNo = payload['sendNumber'] as String?;

    final kalemler = <Map<String, dynamic>>[];
    final stockUnits = <int, int?>{};
    final barkodAdetleri = <int, int>{};
    for (final raw in payload['kalemler'] as List) {
      final kalem = Map<String, dynamic>.from(raw as Map)
        ..remove('datid')
        ..remove('barkodAdedi')
        ..remove('Stok')
        ..remove('Olcubr')
        ..['cikacagisubeid'] = subeId
        ..['gidecegisubeid'] = dat['gidecegisubeid'];
      if (kalem['olcubrid'] == null && kalem['stokid'] is int) {
        final stockId = kalem['stokid'] as int;
        if (!stockUnits.containsKey(stockId)) {
          final stok = await svc.getStock(token, stockId, allowStale: false);
          stockUnits[stockId] =
              stok?.Temelolcubr?.Id ?? stok?.Stokolcubr.firstOrNull?.Olcubr?.Id;
        }
        final unit = stockUnits[stockId];
        if (unit == null)
          throw StateError('Stok ölçü birimi alınamadı ($stockId).');
        kalem['olcubrid'] = unit;
      }
      final stokId = kalem['stokid'];
      final barkodAdedi = kalem['paketadedi'] ?? (raw as Map)['barkodAdedi'];
      if (stokId is int && barkodAdedi is int && barkodAdedi > 0) {
        kalem['paketadedi'] = barkodAdedi;
        barkodAdetleri[stokId] = (barkodAdetleri[stokId] ?? 0) + barkodAdedi;
      }
      kalemler.add(kalem);
    }
    if (kalemler.isEmpty) throw StateError('Belgeye en az bir kalem ekleyin.');
    if (item.ownerScope != AuthorizationSession.instance.cacheScope) {
      throw const YetkiHatasi();
    }

    // A response can be lost after commit. Reuse the same server number on
    // retry so the server's document-number check can reject a duplicate.
    final no = reservedNo ?? await svc.getNewDatNo(token, seri, yil);
    payload['sendNumber'] = no;
    payload['sendSeries'] = seri;
    payload['sendYear'] = yil;
    await _box.put(item.localId, jsonEncode(item.toJson()));
    try {
      final datId = await svc.saveWithItems(token, {
        ...dat,
        'belgeseri': seri,
        'belgeyil': yil,
        'belgeno': no,
        'dathareket': kalemler,
      });
      if (datId != null &&
          item.ownerScope == AuthorizationSession.instance.cacheScope) {
        await AracYuklemeBarkodAdedi.ekle(datId, barkodAdetleri);
      }
    } on DatSaveRejected {
      if (reservedNo == null) {
        payload.remove('sendNumber');
        payload.remove('sendSeries');
        payload.remove('sendYear');
      }
      rethrow;
    }
  }

  Future<void> _processSalesInvoice(
      String token, int subeId, OfflineQueueItem item) async {
    final service = SatisFaturaOfflineService();
    final payload = item.payload;
    final header = Map<String, dynamic>.from(payload['header'] as Map);
    var series = (payload['sendSeries'] ?? header['belgeseri']) as String?;
    final year = (payload['sendYear'] ?? header['belgeyil']) as int? ??
        item.createdAt.year;
    if (series == null || series.trim().isEmpty) {
      final defaultSeries =
          (await service.series(token, offline: false, allowStale: false))
              .where((entry) => (entry.seri?.trim().length ?? 0) == 3)
              .firstOrNull;
      series = defaultSeries?.seri?.trim();
      header['ebelgetip'] = defaultSeries?.ebelgetip ?? 0;
    }
    if (series == null)
      throw StateError('Satış faturası belge serisi bulunamadı.');
    final localLines = (payload['kalemler'] as List).cast<Map>();
    final koli = <int, int>{};
    for (final line in localLines) {
      final id = line['stokid'];
      final adet = line['paketadedi'] ?? line['barkodAdedi'];
      if (id is int && adet is int && adet > 0) {
        koli.update(id, (toplam) => toplam + adet, ifAbsent: () => adet);
      }
    }
    final lines = [
      for (final line in localLines)
        Map<String, dynamic>.from(line)
          ..remove('faturaid')
          ..remove('id')
          ..remove('Stok')
          ..remove('Olcubr')
          ..remove('Olcubr2')
          ..update('paketadedi', (adet) => adet,
              ifAbsent: () => line['barkodAdedi'])
          ..remove('barkodAdedi')
          ..removeWhere((key, value) => key == 'paketadedi' && value == null),
    ];
    if (lines.isEmpty) throw StateError('Faturaya en az bir kalem ekleyin.');

    final reservedNo = payload['sendNumber'] as String?;
    final number = reservedNo ??
        await FaturaService()
            .getNewFaturaNo(token, series, year)
            .timeout(const Duration(seconds: 8));
    if (number.trim().isEmpty) throw StateError('Fatura numarası alınamadı.');
    if (item.ownerScope != AuthorizationSession.instance.cacheScope) {
      throw const YetkiHatasi();
    }
    payload['sendNumber'] = number;
    payload['sendSeries'] = series;
    payload['sendYear'] = year;
    payload['sendElectronicType'] ??= header['ebelgetip'];
    await _box.put(item.localId, jsonEncode(item.toJson()));
    try {
      final id = await service.saveWithItems(token, {
        ...header,
        'subeid': subeId,
        'belgeseri': series,
        'belgeyil': year,
        'belgeno': number,
        'belgeserino': '$series$year$number',
        'gibbelgeno': '$series$year$number',
        'ebelgetip': payload['sendElectronicType'] ?? header['ebelgetip'],
        'faturahareket': lines,
      });
      if (id != null && item.ownerScope == AuthorizationSession.instance.cacheScope) {
        await SatisFaturaFisHelper.koliAdetleriniKaydet(id, koli);
      }
    } on FaturaSaveRejected {
      if (reservedNo == null) {
        payload.remove('sendNumber');
        payload.remove('sendSeries');
        payload.remove('sendYear');
        payload.remove('sendElectronicType');
      }
      rethrow;
    }
  }

  Future<void> _processDatStatusChange(
      String token, Map<String, dynamic> payload) async {
    final datId = payload['datId'] as String;
    final durum = payload['durum'] as int;
    await DatService().belgeDurumGuncelle(token, datId, durum);
  }
}
