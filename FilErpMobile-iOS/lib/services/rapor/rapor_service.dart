import 'rapor_api.dart';
import 'dart:convert';
import 'package:FilERP/services/auth/authorized_http.dart' as http;
import '../../config/api_config.dart';
import '../../helpers/response.dart';
import '../../models/entities/rapor/stok/view_stokhareket.dart';
import '../../models/entities/rapor/stok/stokbakiye_dto.dart';
import '../../models/entities/rapor/cari/view_carihareket.dart';
import '../auth/operation_visibility.dart';

class RaporService {
  Map<String, String> _headers(String token) => {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $token',
  };

  // Hareket filtrelerinde API bitiş anını da dahil eder.
  String _dayEnd(DateTime date) =>
      DateTime(date.year, date.month, date.day, 23, 59, 59, 999, 999)
          .toIso8601String();

  Future<List<ViewStokhareket>> getStokHareket(String token, {
    DateTime? tarih1, DateTime? tarih2,
    int? stokid, int? cariid, int? projeid, int? depoid,
  }) async {
    final filter = {
      if (tarih1  != null) "Tarih1":  tarih1.toIso8601String(),
      if (tarih2  != null) "Tarih2":  _dayEnd(tarih2),
      if (stokid  != null) "Stokid":  stokid,
      if (cariid  != null) "Cariid":  cariid,
      if (projeid != null) "Projeid": projeid,
      if (depoid  != null) "Depoid":  depoid,
    };
    final res = await http.post(
      Uri.parse("${ApiConfig.baseUrl}/VW_Stokhareket/Filter"),
      headers: _headers(token), body: jsonEncode(filter));
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    final rows = ((body["Data"] ?? body) as List)
        .whereType<Map<String, dynamic>>().toList();
    final visibility = await OperationVisibility.load(token);
    final visibleRows = await visibility.reportRows(token, rows, ['Belgeid']);
    return visibleRows.map(ViewStokhareket.fromJson).toList();
  }

  /// Depo bakiyesi görünümü, DAT yetkisiyle ve yerel ERP ile de çalışır.
  Future<List<StokbakiyeDto>> getDepoBakiye(int depoId) async {
    final satirlar = await RaporApi.get('VW_Stokbakiyesubedepo/ByDepoid/$depoId');
    return [
      for (final satir in satirlar)
        if (satir.ham('bakiye') != null)
          StokbakiyeDto.fromJson({
            'Stokid': satir.i('stokid'),
            'Kod': satir.s('kod'),
            'Ad': satir.s('ad'),
            'Olcubrid': satir.i('olcubrid'),
            'Olcubr': satir.s('olcubr'),
            'ToplamBakiyemiktar': satir.d('bakiye'),
          }),
    ];
  }

  /// Malzeme bazında toplam giriş/çıkış/kalan — VW_Stokhareket/FilterStokbakiye
  Future<List<StokbakiyeDto>> getStokBakiye(String token, {
    DateTime? tarih1, DateTime? tarih2, int? depoid, int? stokid,
  }) async {
    final filter = {
      if (tarih1 != null) "Tarih1": tarih1.toIso8601String(),
      if (tarih2 != null) "Tarih2": tarih2.toIso8601String(),
      if (depoid != null) "Depoid": depoid,
      if (stokid != null) "Stokid": stokid,
    };
    final res = await http.post(
      Uri.parse("${ApiConfig.baseUrl}/VW_Stokhareket/FilterStokbakiye"),
      headers: _headers(token), body: jsonEncode(filter));
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    final List list = body["Data"] ?? body;
    return list.where((e) => e != null)
        .map((e) => StokbakiyeDto.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<ViewCarihareket>> getCariHareket(
    String token, {
    DateTime? tarih1,
    DateTime? tarih2,
    int? cariid,
    int? projeid,
    int? dovizid,
  }) async {
    final filter = RaporApi.filtre(
      tarih1: tarih1,
      tarih2: tarih2,
      cariid: cariid,
      projeid: projeid,
      dovizid: dovizid,
    );
    if (tarih2 != null) filter['Tarih2'] = _dayEnd(tarih2);
    final res = await RaporApi.postResponse(
        'VW_Carihareket/Filter', filter, token: token);
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    return ((body["Data"] ?? body) as List)
        .whereType<Map<String, dynamic>>()
        .map(ViewCarihareket.fromJson)
        .toList();
  }
}
