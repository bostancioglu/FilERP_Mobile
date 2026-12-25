import 'dart:convert';

import 'package:FilERP/services/auth/authorized_http.dart' as http;

import '../../config/api_config.dart';
import '../../helpers/belge_turu_couples.dart';
import '../../helpers/response.dart';
import '../../models/entities/cari/cari_dto_full.dart';
import '../../models/entities/cari/cari_dto_lite.dart';
import '../../models/entities/cari/cariadres_dto.dart';
import '../../models/entities/depo/depo_dto.dart';
import '../../models/entities/helper/doviz_dto.dart';
import '../../models/entities/olcubirimi/olcubr_dto.dart';
import '../../models/entities/yonetim/belge_seri_dto.dart';
import '../auth/authorization_session.dart';
import '../cache/document_lookup_service.dart';
import '../depo/dat/dat_service.dart';

class SatisFaturaOfflineService {
  static const queueType = 'satis_fatura_full';

  Future<List<BelgeSeriDto>> series(String token,
          {required bool offline, bool allowStale = true}) =>
      DocumentLookupService.get(
          token,
          'Belgeseri/AllWithoutAuthByBelgeTuru/${BelgeTuruCouples.satisFaturasi}',
          BelgeSeriDto.fromJson,
          offline: offline,
          allowStale: allowStale);

  Future<List<DovizDto>> currencies(String token, {required bool offline}) =>
      DocumentLookupService.get(token, 'Doviz', DovizDto.fromJson,
          offline: offline);

  Future<List<CariDtoLite>> customers(String token, {required bool offline}) {
    final auth = AuthorizationSession.instance;
    if (!auth.can(201, Access.read) && auth.can(301, Access.write)) {
      return DocumentLookupService.get(
          token, 'Cari/AllWithoutAuth', CariDtoLite.fromJson,
          offline: offline);
    }
    return DocumentLookupService.get(token, 'Cari', CariDtoLite.fromJson,
        offline: offline, cacheKey: 'cari_list');
  }

  Future<void> prepareLists(String token) async {
    Future<void> fetch(Future<Object?> Function() load) async {
      try {
        await load();
      } catch (_) {
        // A failed download must not interrupt sign-in or the other download.
      }
    }

    await Future.wait([
      fetch(() => customers(token, offline: false)),
      fetch(() => DatService().getStocks(token)),
    ]);
  }

  Future<CariDtoFull?> customer(String token, int id,
          {required bool offline}) async =>
      (await DocumentLookupService.get(
              token, 'Cari/CariFull/$id', CariDtoFull.fromJson,
              offline: offline,
              single: true,
              cacheKey: 'cari_satis_detail:$id'))
          .firstOrNull;

  Future<List<CariadresDto>> addresses(String token, int id,
          {required bool offline}) =>
      DocumentLookupService.get(
          token, 'Cari/Cariadres/$id', CariadresDto.fromJson,
          offline: offline, cacheKey: 'cari_satis_addresses:$id');

  Future<List<DepoDto>> depots(String token, {required bool offline}) =>
      DocumentLookupService.get(token, 'Depo/AllWithoutAuth', DepoDto.fromJson,
          offline: offline);

  Future<List<OlcubrDto>> units(String token, {required bool offline}) =>
      DocumentLookupService.get(
          token, 'Olcubr/AllWithoutAuth', OlcubrDto.fromJson,
          offline: offline);

  Future<String?> saveWithItems(String token, Map<String, dynamic> body) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/Fatura/SaveWithItems'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token'
      },
      body: jsonEncode(body),
    );
    if (res.statusCode >= 500) throw Exception(parseApiError(res));
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw FaturaSaveRejected(parseApiError(res));
    }
    try {
      final id = jsonDecode(utf8.decode(res.bodyBytes))['Data'];
      return id is String && id.isNotEmpty ? id : null;
    } catch (_) {
      return null;
    }
  }
}

class FaturaSaveRejected implements Exception {
  final String message;
  const FaturaSaveRejected(this.message);
  @override
  String toString() => message;
}
