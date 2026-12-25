import 'dart:convert';

import '../../config/api_config.dart';
import '../../helpers/response.dart';
import '../auth/authorization_session.dart';
import '../auth/authorized_http.dart' as http;

enum SiparisOnayTuru {
  satis(403, 'Satış Siparişi Onayları', 'Siparissatishareketonay'),
  alis(404, 'Alış Siparişi Onayları', 'Siparisalishareketonay');

  final int modul;
  final String baslik, controller;

  const SiparisOnayTuru(this.modul, this.baslik, this.controller);
}

class OnayBekleyenSiparis {
  final String id, belgeNo, cari, aciklama;
  final DateTime? tarih;
  final num? toplam;
  final int sira;
  final bool sirasiGelmis;

  OnayBekleyenSiparis.fromJson(Map<String, dynamic> json)
      : id = json['Id'] as String,
        belgeNo = (json['Belgeserino'] ?? json['Belgeno'] ?? '').toString(),
        cari = (json['Cari']?['Ad'] ?? '').toString(),
        aciklama = (json['Aciklama'] ?? '').toString(),
        tarih = DateTime.tryParse(json['Tarih']?.toString() ?? ''),
        toplam = json['Geneltoplam'] as num?,
        sira = json['Onaysira'] as int? ?? 0,
        sirasiGelmis = json['Onaylanabilirlik'] == 1 && json['Onaydurum'] == 0;
}

class SiparisOnayKalemi {
  final int id, hareketId;
  final int? durum, oncekiDurum, hareketDurumu;
  final String siparisId, stok, birim, aciklama;
  final num? oncekiMiktar, onayMiktari, fiyat, toplam;

  SiparisOnayKalemi.fromJson(Map<String, dynamic> json)
      : id = json['Id'] as int? ?? 0,
        hareketId = json['Siparishareketid'] as int? ?? 0,
        durum = json['Onaydurum'] as int?,
        oncekiDurum = json['Oncekionaydurum'] as int?,
        hareketDurumu = json['Siparishareket']?['Onaydurum'] as int?,
        siparisId = json['Siparisid'] as String? ?? '',
        stok = (json['Siparishareket']?['Stok']?['Ad'] ??
                json['Siparishareket']?['Stokadiaciklama'] ??
                '')
            .toString(),
        birim = (json['Siparishareket']?['Olcubr']?['Kod'] ?? '').toString(),
        aciklama = (json['Aciklama'] ?? '').toString(),
        oncekiMiktar = json['Oncekimiktar'] as num?,
        onayMiktari = json['Onaymiktar'] as num?,
        fiyat = json['Siparishareket']?['Fiyat'] as num?,
        toplam = json['Siparishareket']?['Geneltoplam'] as num?;

  bool get onceReddedildi => oncekiDurum == 3;
  bool get kararVerildi => id > 0 && const [1, 2, 3].contains(durum);
  bool get onaylanabilir =>
      !onceReddedildi &&
      !kararVerildi &&
      hareketId > 0 &&
      (oncekiMiktar ?? 0) > 0;
}

class SiparisOnayService {
  final SiparisOnayTuru tur;
  const SiparisOnayService(this.tur);

  Future<List<OnayBekleyenSiparis>> bekleyenler(String token) async {
    final data = await _get(token, 'GetAllSiparisForOnay') as List;
    return data
        .cast<Map<String, dynamic>>()
        .map(OnayBekleyenSiparis.fromJson)
        .where((row) => row.sirasiGelmis && row.sira > 0)
        .toList();
  }

  Future<List<SiparisOnayKalemi>> kalemler(String token, String id) async {
    final data =
        await _get(token, 'GetSiparishareketForOnay/${Uri.encodeComponent(id)}')
            as List;
    final rows = data
        .cast<Map<String, dynamic>>()
        .map(SiparisOnayKalemi.fromJson)
        .toList();
    if (rows.any((row) => row.siparisId != id || row.hareketId <= 0)) {
      throw const FormatException('Sipariş kalemleri doğrulanamadı.');
    }
    return rows;
  }

  Future<int> sonSira(String token, String id) async {
    final data =
        await _get(token, 'GetLastOnaySira/${Uri.encodeComponent(id)}');
    if (data is! int || data <= 0) {
      throw const FormatException('Onay sırası doğrulanamadı.');
    }
    return data;
  }

  Future<void> kalemiOnayla(String token, OnayBekleyenSiparis order,
      SiparisOnayKalemi selected) async {
    final session = AuthorizationSession.instance;
    session.require(tur.modul, Access.create);
    final revision = session.revision;
    final rows = await _guncelKalemler(token, order);
    final current =
        rows.where((row) => row.hareketId == selected.hareketId).firstOrNull;
    if (current == null ||
        !current.onaylanabilir ||
        current.id != selected.id ||
        current.oncekiMiktar != selected.oncekiMiktar) {
      throw Exception('Kalem değişmiş. Güncel bilgileri inceleyin.');
    }
    _checkRevision(revision);
    final res = await _write(() => http.post(_url(),
        headers: _headers(token),
        body: jsonEncode({
          'Id': current.id,
          'Siparishareketid': current.hareketId,
          'Onaymiktar': current.oncekiMiktar,
          'Aciklama': current.aciklama,
          'Onaydurum': 1,
        })));
    if (res.statusCode == 200) {
      try {
        final id = _data(res);
        if (id is int && id > 0) return;
      } on FormatException {
        throw const SiparisOnaySonucuBelirsiz();
      }
    }
    throw const SiparisOnaySonucuBelirsiz();
  }

  Future<void> sirayiTamamla(String token, OnayBekleyenSiparis order,
      {required bool tamamlanacak}) async {
    final session = AuthorizationSession.instance;
    session.require(tur.modul, Access.update);
    final revision = session.revision;
    final rows = await _guncelKalemler(token, order);
    if (rows.isEmpty ||
        rows.any((row) => !row.onceReddedildi && !row.kararVerildi)) {
      throw Exception('Önce işlem bekleyen sipariş kalemlerini onaylayın.');
    }
    final last = await sonSira(token, order.id);
    if (last < order.sira ||
        tamamlanacak !=
            (last == order.sira ||
                rows.every((row) => row.hareketDurumu == 3))) {
      throw Exception('Onay aşaması değişti. Güncel bilgileri inceleyin.');
    }
    _checkRevision(revision);
    final res = await _write(() => http.put(
        _url('SonrakiOnayciyaAktar/${Uri.encodeComponent(order.id)}'),
        headers: _headers(token)));
    if (res.statusCode != 204) throw const SiparisOnaySonucuBelirsiz();
  }

  Future<List<SiparisOnayKalemi>> _guncelKalemler(
      String token, OnayBekleyenSiparis order) async {
    final revision = AuthorizationSession.instance.revision;
    final pending = await bekleyenler(token);
    _checkRevision(revision);
    if (!pending.any((row) => row.id == order.id && row.sira == order.sira)) {
      throw Exception(
          'Siparişin onay sırası değişti. Bekleyenler listesini yenileyin.');
    }
    return kalemler(token, order.id);
  }

  void _checkRevision(int revision) {
    if (AuthorizationSession.instance.revision != revision) {
      throw const YetkiHatasi('Oturum değişti. Ekranı yeniden açın.');
    }
  }

  Uri _url([String? path]) => Uri.parse(
      '${ApiConfig.baseUrl}/${tur.controller}${path == null ? '' : '/$path'}');

  Map<String, String> _headers(String token) {
    if (token.isEmpty) throw const YetkiHatasi();
    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json'
    };
  }

  Future<Object?> _get(String token, String path) async {
    AuthorizationSession.instance.require(tur.modul, Access.read);
    final res = await http
        .get(_url(path), headers: _headers(token))
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    return _data(res);
  }

  Object? _data(http.Response res) {
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is! Map ||
        !body.containsKey('Data') ||
        (body['Errors'] != null &&
            (body['Errors'] is! List || (body['Errors'] as List).isNotEmpty))) {
      throw const FormatException('Onay bilgisi doğrulanamadı.');
    }
    return body['Data'];
  }

  Future<http.Response> _write(Future<http.Response> Function() request) async {
    final http.Response res;
    try {
      res = await request().timeout(const Duration(seconds: 30));
    } on YetkiHatasi {
      rethrow;
    } catch (_) {
      throw const SiparisOnaySonucuBelirsiz();
    }
    if (const [400, 401, 403, 404, 422].contains(res.statusCode)) {
      throw Exception(parseApiError(res));
    }
    return res;
  }
}

class SiparisOnaySonucuBelirsiz implements Exception {
  const SiparisOnaySonucuBelirsiz();

  @override
  String toString() =>
      'Onay sonucu doğrulanamadı. Tekrar işlem yapmadan önce güncel durumu kontrol edin.';
}
