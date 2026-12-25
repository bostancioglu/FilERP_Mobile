import 'dart:convert';
import 'package:FilERP/services/auth/authorized_http.dart' as http;
import '../../helpers/response.dart';
import '../../helpers/belge_turu_couples.dart';
import '../../config/api_config.dart';
import '../../models/entities/finans/tahsilat/tahsilat_dto.dart';
import '../../models/entities/finans/tahsilat/tahsilat_create_dto.dart';
import '../../models/entities/finans/tahsilat/tahsilat_update_dto.dart';
import '../../models/entities/finans/tahsilat/kredikartisozlesme_dto.dart';
import '../../models/entities/finans/banka/bankahesap_dto.dart';
import '../../models/entities/finans/kasa_islem/kasa_dto.dart';
import '../../models/entities/cari/cari_dto_lite.dart';
import '../../models/entities/helper/doviz_dto.dart';
import '../../models/entities/plasiyer/plasiyer_dto.dart';
import '../../models/entities/proje/proje_dto.dart';
import '../../models/entities/yonetim/belge_seri_dto.dart';
import '../auth/authorization_session.dart';
import '../auth/operation_visibility.dart';
import '../cache/document_lookup_service.dart';
import '../cache/list_cache_service.dart';
import '../offline/offline_service.dart';

class TahsilatService {
  static const queueType = 'tahsilat_full';
  static const confirmationRequired =
      'Gönderim sonucu belirsiz. Tahsilatı tekrar oluşturmadan önce sunucudaki kayıtları kontrol edin.';

  Future<List<T>> _lookup<T>(
          String token, String path, T Function(Map<String, dynamic>) parse,
          {bool? offline, String? cacheKey}) =>
      DocumentLookupService.get(token, path, parse,
          offline: offline ?? OfflineService.instance.useOfflineData,
          cacheKey: cacheKey);

  Future<List<CariDtoLite>> customers(String token) {
    if (AuthorizationSession.instance.can(201, Access.read)) {
      return _lookup(token, 'Cari', CariDtoLite.fromJson,
          cacheKey: 'cari_list');
    }
    return _lookup(token, 'Cari/AllWithoutAuth', CariDtoLite.fromJson);
  }

  Future<List<DovizDto>> currencies(String token) =>
      _lookup(token, 'Doviz', DovizDto.fromJson);

  Future<List<ProjeDto>> projects(String token) =>
      _lookup(token, 'Proje/AllWithoutAuth', ProjeDto.fromJson);

  Future<List<PlasiyerDto>> salespeople(String token) =>
      _lookup(token, 'Plasiyer/AllWithoutAuth', PlasiyerDto.fromJson);

  Future<List<KasaDto>> cashRegisters(String token) =>
      _lookup(token, 'Kasa/AllWithoutAuth', KasaDto.fromJson);

  Future<List<BankahesapDto>> bankAccounts(String token) =>
      _lookup(token, 'Bankahesap/AllWithoutAuth', BankahesapDto.fromJson);

  Future<List<KredikartisozlesmeDto>> cardContracts(String token, int bankId) =>
      _lookup(token, 'Kredikartisozlesme/AllByBankahesapidWithoutAuth/$bankId',
          KredikartisozlesmeDto.fromJson);

  Future<List<BelgeSeriDto>> series(String token, {bool online = false}) =>
      DocumentLookupService.get(
          token,
          'Belgeseri/AllWithoutAuthByBelgeTuru/${BelgeTuruCouples.tahsilat}',
          BelgeSeriDto.fromJson,
          offline: !online && OfflineService.instance.useOfflineData,
          allowStale: !online);

  Future<void> prepareLists(String token) async {
    Future<List<T>> load<T>(Future<List<T>> Function() fetch) async {
      try {
        return await fetch();
      } catch (_) {
        return [];
      }
    }

    await Future.wait([
      load(() => customers(token)),
      load(() => currencies(token)),
      load(() => projects(token)),
      load(() => salespeople(token)),
      load(() => cashRegisters(token)),
      load(() => series(token)),
      load(() => cachedList(token)),
      () async {
        final banks = await load(() => bankAccounts(token));
        for (final bank in banks) {
          if (AuthorizationSession.instance.activeToken != token) break;
          if (bank.Id case final int id) {
            await load(() => cardContracts(token, id));
          }
        }
      }(),
    ]);
  }

  Future<List<TahsilatDto>> cachedList(String token,
      {String? documentId}) async {
    if (documentId == null) {
      return _lookup(token, 'Tahsilat', TahsilatDto.fromJson);
    }
    final path = 'Tahsilat/AllByBelgeid/$documentId';
    final key = 'tahsilat_document:$documentId';
    final rows =
        await _lookup(token, path, TahsilatDto.fromJson, cacheKey: key);
    if (rows.isNotEmpty || ListCacheService.instance.read(key) != null)
      return rows;
    final all =
        await _lookup(token, 'Tahsilat', TahsilatDto.fromJson, offline: true);
    return all.where((row) => row.Islembelgeid == documentId).toList();
  }

  Map<String, OfflineQueueItem> queuedItems({String? documentId}) => {
        for (final item in OfflineService.instance.getLocalDocuments(queueType))
          if (documentId == null ||
              item.payload['record']['Islembelgeid'] == documentId)
            (item.payload['record']['Id'] as String? ??
                'local:${item.localId}'): item,
      };

  TahsilatDto queuedRecord(String id, OfflineQueueItem item) =>
      TahsilatDto.fromJson({
        ...Map<String, dynamic>.from(item.payload['record'] as Map),
        'Id': id,
      });

  Future<void> queueRecord({
    required Map<String, dynamic> body,
    required Map<String, dynamic> record,
    required bool update,
    OfflineQueueItem? previous,
  }) async {
    AuthorizationSession.instance
        .require(1025, update ? Access.update : Access.create);
    final offline = OfflineService.instance;
    final payload = {'record': record, 'body': body, 'update': update};
    if (previous == null) {
      await offline.enqueue(queueType, payload);
    } else {
      await offline.updateQueueItem(previous.localId, payload);
    }
  }

  Map<String, String> _h(String token) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

  Future<List<TahsilatDto>> getAll(String token) async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/Tahsilat'),
      headers: _h(token),
    );
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    final List list = body['Data'] ?? [];
    final visibility = await OperationVisibility.load(token);
    return visibility.documents(list.whereType<Map<String, dynamic>>())
        .map(TahsilatDto.fromJson)
        .toList();
  }

  Future<List<TahsilatDto>> getAllByBelgeid(
      String token, String belgeid) async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/Tahsilat/AllByBelgeid/$belgeid'),
      headers: _h(token),
    );
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    final List list = body['Data'] ?? [];
    return list
        .map((e) => TahsilatDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<String> getNewTahsilatNo(String token, String seri, int yil) async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/Tahsilat/GetNewTahsilatNo/$seri/$yil'),
      headers: _h(token),
    );
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    return body['Data']?.toString() ?? '';
  }

  Future<void> create(String token, TahsilatCreateDto dto) =>
      sendRecord(token, dto.toJson());

  Future<void> sendRecord(String token, Map<String, dynamic> body,
      {bool update = false}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/Tahsilat');
    final request = update ? http.put : http.post;
    final res = await request(
      uri,
      headers: _h(token),
      body: jsonEncode(body),
    );
    if (res.statusCode != 200 && res.statusCode != (update ? 204 : 201)) {
      throw TahsilatRequestError(res.statusCode, parseApiError(res));
    }
  }

  Future<void> update(String token, TahsilatUpdateDto dto) =>
      sendRecord(token, dto.toJson(), update: true);

  Future<void> delete(String token, String id) async {
    final res = await http.delete(
      Uri.parse('${ApiConfig.baseUrl}/Tahsilat/$id'),
      headers: _h(token),
    );
    if (res.statusCode != 200 && res.statusCode != 204) {
      throw Exception(parseApiError(res));
    }
  }
}

class TahsilatRequestError implements Exception {
  final int statusCode;
  final String message;

  const TahsilatRequestError(this.statusCode, this.message);

  bool get rejected =>
      statusCode >= 400 && statusCode < 500 && statusCode != 408;

  @override
  String toString() => message;
}
