import '../../auth/operation_visibility.dart';
import 'dart:convert';
import 'package:FilERP/services/auth/authorized_http.dart' as http;

import '../../../config/api_config.dart';
import '../../../helpers/belge_turu_couples.dart';
import '../../../helpers/response.dart';
import '../../../helpers/plasiyer_depo_helper.dart';
import '../../../models/entities/depo/dat_dto.dart';
import '../../../models/entities/depo/depo_dto.dart';
import '../../../models/entities/depo/depoadres_dto.dart';
import '../../../models/entities/firma/sube_dto.dart';
import '../../../models/entities/plasiyer/plasiyer_dto.dart';
import '../../../models/entities/proje/proje_dto.dart';
import '../../../models/entities/referans/referans_dto.dart';
import '../../../models/entities/stok/stok_dto.dart';
import '../../../models/entities/stok/stok_list_dto.dart';
import '../../../models/entities/yonetim/belge_seri_dto.dart';
import '../../auth/authorization_session.dart';
import '../../cache/list_cache_service.dart';
import '../../cache/document_lookup_service.dart';

export '../../cache/document_connection_error.dart'
    show isDocumentConnectionError;

class DatService {
  Map<String, String> _headers(String token) => {
        "Content-Type": "application/json",
        "Authorization": "Bearer $token",
      };

  Future<List<DatDto>> getList(String token) async {
    final res = await http
        .get(Uri.parse("${ApiConfig.baseUrl}/Dat"), headers: _headers(token))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    final List list = body["Data"] ?? [];
    final visibility = await OperationVisibility.load(token);
    return visibility.documents(list.whereType<Map<String, dynamic>>()).map((e) => DatDto.fromJson(e)).toList();
  }

  Future<DatDto> getById(String token, String id) async {
    final res = await http.get(
        Uri.parse("${ApiConfig.baseUrl}/Dat/DatFull/$id"),
        headers: _headers(token));
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    return DatDto.fromJson(body["Data"]);
  }

  Future<String> getNewDatNo(String token, String seri, int belgeYil) async {
    final res = await http
        .get(Uri.parse("${ApiConfig.baseUrl}/Dat/GetNewDatNo/$seri/$belgeYil"),
            headers: _headers(token))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    final no = body["Data"]?.toString();
    if (no == null || no.trim().isEmpty) {
      throw Exception("Sunucudan belge numarası alınamadı.");
    }
    return no;
  }

  Future<List<SubeDto>> getBranches(String token, {bool offline = false}) =>
      DocumentLookupService.get(token, 'Sube/AllWithoutAuth', SubeDto.fromJson,
          offline: offline);

  Future<List<BelgeSeriDto>> getSeries(String token,
          {bool offline = false, bool allowStale = true}) =>
      DocumentLookupService.get(
          token,
          'Belgeseri/AllWithoutAuthByBelgeTuru/${BelgeTuruCouples.depolarArasiTransfer}',
          BelgeSeriDto.fromJson,
          offline: offline,
          allowStale: allowStale);

  Future<List<DepoDto>> getDepoListBySubeId(String token, int subeId,
          {bool offline = false}) =>
      DocumentLookupService.get(
          token, 'Depo/AllBySubeidWithoutAuth/$subeId', DepoDto.fromJson,
          offline: offline);

  Future<List<ProjeDto>> getProjects(String token, {bool offline = false}) =>
      DocumentLookupService.get(
          token, 'Proje/AllWithoutAuth', ProjeDto.fromJson,
          offline: offline);

  Future<List<PlasiyerDto>> getSalespeople(String token,
          {bool offline = false}) =>
      DocumentLookupService.get(
          token, 'Plasiyer/AllWithoutAuth', PlasiyerDto.fromJson,
          offline: offline);

  Future<List<ReferansDto>> getReferences(String token,
          {bool offline = false}) =>
      DocumentLookupService.get(
          token, 'Referans/AllWithoutAuth', ReferansDto.fromJson,
          offline: offline);

  Future<List<StokListDto>> getStocks(String token,
      {bool offline = false}) async {
    final stocks = await DocumentLookupService.get(
      token,
      'Stok/AllWithoutAuth',
      StokListDto.fromJson,
      offline: offline,
    );
    if (stocks.isNotEmpty || !offline) return stocks;
    final shared = ListCacheService.instance.read('stok_list') ?? [];
    return shared
        .map((row) => StokListDto.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<StokDto?> getStock(String token, int stockId,
          {bool offline = false, bool allowStale = true}) async =>
      (await DocumentLookupService.get(
              token, 'Stok/WithoutAuth/$stockId', StokDto.fromJson,
              offline: offline, single: true, allowStale: allowStale))
          .firstOrNull;

  Future<int?> getVehicleDepot(String token, int salespersonId,
      {required bool offline}) async {
    final key = 'dat_vehicle_depot:$salespersonId';
    final cache = ListCacheService.instance;
    if (offline) return cache.read(key)?.firstOrNull as int?;
    final scope = AuthorizationSession.instance.cacheScope;
    final depot = await PlasiyerDepoHelper.getId(token, salespersonId);
    if (scope != AuthorizationSession.instance.cacheScope) return null;
    if (depot != null) {
      await cache.save(key, [depot]).catchError((Object _) {});
    }
    return depot;
  }

  Future<List<DepoadresDto>> getAddresses(String token, int depotId,
          {bool offline = false}) =>
      DocumentLookupService.get(token,
          'Depoadres/AllWithoutAuthByDepoid/$depotId', DepoadresDto.fromJson,
          offline: offline);

  Future<String?> saveWithItems(String token, Map<String, dynamic> dto) async {
    final res = await http.post(
        Uri.parse("${ApiConfig.baseUrl}/Dat/SaveWithItems"),
        headers: _headers(token),
        body: jsonEncode(dto));
    if (res.statusCode >= 500) {
      throw Exception(parseApiError(res));
    }
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw DatSaveRejected(parseApiError(res));
    }
    try {
      final id = jsonDecode(utf8.decode(res.bodyBytes))['Data'];
      return id is String && id.isNotEmpty ? id : null;
    } catch (_) {
      return null;
    }
  }

  Future<String> saveSingle(String token, Map<String, dynamic> dto) async {
    final res = await http.post(
        Uri.parse("${ApiConfig.baseUrl}/Dat/SaveSingle"),
        headers: _headers(token),
        body: jsonEncode(dto));
    if (res.statusCode != 200 && res.statusCode != 201)
      throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    return body["Data"].toString();
  }

  Future<void> updateSingle(String token, Map<String, dynamic> dto) async {
    final res = await http.put(
        Uri.parse("${ApiConfig.baseUrl}/Dat/UpdateSingle"),
        headers: _headers(token),
        body: jsonEncode(dto));
    if (res.statusCode != 200 && res.statusCode != 204)
      throw Exception(parseApiError(res));
  }

  Future<String?> saveHareket(String token, Map<String, dynamic> dto) async {
    final res = await http.post(
        Uri.parse("${ApiConfig.baseUrl}/Dathareket/SaveSingle"),
        headers: _headers(token),
        body: jsonEncode(dto));
    if (res.statusCode != 200 && res.statusCode != 201)
      throw Exception(parseApiError(res));
    try {
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      return body["Data"]?.toString();
    } catch (_) {
      return null;
    }
  }

  Future<void> updateHareket(String token, Map<String, dynamic> dto) async {
    final res = await http.put(
        Uri.parse("${ApiConfig.baseUrl}/Dathareket/UpdateSingle"),
        headers: _headers(token),
        body: jsonEncode(dto));
    if (res.statusCode != 200 && res.statusCode != 204)
      throw Exception(parseApiError(res));
  }

  Future<void> deleteHareket(String token, String id) async {
    final res = await http.delete(
        Uri.parse("${ApiConfig.baseUrl}/Dathareket/RemoveSingle/$id"),
        headers: _headers(token));
    if (res.statusCode != 200 && res.statusCode != 204)
      throw Exception(parseApiError(res));
  }

  Future<void> deleteDat(String token, String id) async {
    final res = await http.delete(
        Uri.parse("${ApiConfig.baseUrl}/Dat/RemoveWithItems/$id"),
        headers: _headers(token));
    if (res.statusCode != 200 && res.statusCode != 204)
      throw Exception(parseApiError(res));
  }

  Future<void> belgeDurumGuncelle(
      String token, String datId, int yeniDurum) async {
    final endpoint = yeniDurum == 1 ? "Complete" : "BacktoDraft";
    final res = await http.put(
      Uri.parse("${ApiConfig.baseUrl}/Dat/$endpoint/$datId"),
      headers: _headers(token),
    );
    if (res.statusCode != 200 && res.statusCode != 204)
      throw Exception(parseApiError(res));
  }
}

class DatSaveRejected implements Exception {
  final String message;
  const DatSaveRejected(this.message);
  @override
  String toString() => message;
}
