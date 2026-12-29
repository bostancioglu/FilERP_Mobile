import 'dart:convert';
import 'dart:math' as math;

import '../../config/api_config.dart';
import '../../helpers/response.dart';
import '../auth/authorization_session.dart';
import '../auth/authorized_http.dart' as http;

class KapatmaHareketi {
  final String id, belgeNo, doviz;
  final int? dovizId, belgeTuru;
  final String? yon;
  final DateTime? tarih;
  final int toplamKurus, kapatilanKurus;

  KapatmaHareketi.fromJson(Map<String, dynamic> json)
      : id = json['Id'] as String,
        belgeNo = (json['Belgeserino'] ?? json['Belgeno'] ?? '').toString(),
        doviz = (json['Doviz']?['Birim'] ?? '').toString(),
        dovizId = json['Dovizid'] as int?,
        belgeTuru = json['Belgeturu'] as int?,
        yon = json['Borcalacak'] as String?,
        tarih = DateTime.tryParse(json['Belgetarihi']?.toString() ?? ''),
        toplamKurus = _kurus(json['Tutar']),
        kapatilanKurus = _kurus(json['Kapatilantutar']);

  int get kalanKurus => toplamKurus - kapatilanKurus;
  bool get acik => kalanKurus > 0 && (dovizId ?? 0) > 0;
  bool get borc => yon == 'B';
  bool get alacak => yon == 'A';

  bool eslesebilir(KapatmaHareketi other) =>
      id != other.id && acik && other.acik && dovizId == other.dovizId;
}

class HesapKapatma {
  final String? id;
  final String borcId, alacakId, aciklama;
  final int tutarKurus;
  final DateTime? tarih;

  HesapKapatma.fromJson(Map<String, dynamic> json)
      : id = json['Id'] as String?,
        tarih = DateTime.tryParse(json['Kayittarihi']?.toString() ?? '')
                ?.toLocal() ??
            DateTime.tryParse(json['Islemtarihi']?.toString() ?? '')?.toLocal(),
        borcId = json['Borccarihareketid'] as String,
        alacakId = json['Alacakcarihareketid'] as String,
        aciklama = (json['Aciklama'] ?? '').toString(),
        tutarKurus = _kurus(json['Tutar']);
}

int _kurus(Object? value) => value is num ? (value * 100).round() : 0;

class OzelHesapKapatmaService {
  Future<List<KapatmaHareketi>> hareketler(String token, int cariId) async {
    final rows = await _list(token, 'Carihareket/AllByCariidAsync/$cariId');
    return rows.map(KapatmaHareketi.fromJson).toList()
      ..sort(
          (a, b) => (b.tarih ?? DateTime(0)).compareTo(a.tarih ?? DateTime(0)));
  }

  Future<List<HesapKapatma>> gecmis(String token, int cariId) async {
    final rows = await _list(token, 'Ozelhesapkapatma/GetAllByCariid/$cariId');
    return rows.map(HesapKapatma.fromJson).toList();
  }

  Future<List<Map<String, dynamic>>> _list(String token, String path) async {
    AuthorizationSession.instance.require(208, Access.read);
    final res = await http
        .get(Uri.parse('${ApiConfig.baseUrl}/$path'), headers: _headers(token))
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is! Map ||
        body['Data'] is! List ||
        (body['Errors'] is List && (body['Errors'] as List).isNotEmpty)) {
      throw const FormatException('Kapatma bilgileri alınamadı.');
    }
    return (body['Data'] as List).cast<Map<String, dynamic>>();
  }

  Future<void> kaydet({
    required String token,
    required int cariId,
    required String borcId,
    required String alacakId,
    required int tutarKurus,
    required String aciklama,
  }) async {
    final session = AuthorizationSession.instance;
    session.require(208, Access.create);
    final revision = session.revision;
    final base = ApiConfig.baseUrl;
    final current = await hareketler(token, cariId);
    if (revision != session.revision || base != ApiConfig.baseUrl) {
      throw const YetkiHatasi('Oturum değişti. Cari kartını yeniden açın.');
    }
    final borc =
        current.where((row) => row.id == borcId && row.borc).firstOrNull;
    final alacak =
        current.where((row) => row.id == alacakId && row.alacak).firstOrNull;
    if (borc == null ||
        alacak == null ||
        !borc.eslesebilir(alacak) ||
        tutarKurus <= 0 ||
        tutarKurus > math.min(borc.kalanKurus, alacak.kalanKurus)) {
      throw Exception(
          'Açık tutarlar değişti. Hareketleri yenileyip tekrar seçin.');
    }

    final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$base/Ozelhesapkapatma'),
            headers: _headers(token),
            body: jsonEncode({
              'Borccarihareketid': borcId,
              'Alacakcarihareketid': alacakId,
              'Tutar': tutarKurus / 100,
              'Aciklama': aciklama,
            }),
          )
          .timeout(const Duration(seconds: 30));
    } on YetkiHatasi {
      rethrow;
    } catch (_) {
      throw const KapatmaSonucuBelirsiz();
    }
    if (const [400, 401, 403, 404, 422].contains(res.statusCode)) {
      throw Exception(parseApiError(res));
    }
    if (res.statusCode == 200) {
      try {
        final body = jsonDecode(utf8.decode(res.bodyBytes));
        if (body is Map &&
            body['Data'] is Map &&
            body['Data']['Id'] is String &&
            (body['Data']['Id'] as String).isNotEmpty &&
            (body['Errors'] == null ||
                (body['Errors'] is List && (body['Errors'] as List).isEmpty))) {
          return;
        }
      } on FormatException {
        // Başarı doğrulanamıyorsa kaydı otomatik olarak tekrar gönderme.
      }
    }
    throw const KapatmaSonucuBelirsiz();
  }

  Future<void> geriAl(String token, String id) async {
    AuthorizationSession.instance.require(208, Access.delete);
    final url = Uri.parse(
        '${ApiConfig.baseUrl}/Ozelhesapkapatma/${Uri.encodeComponent(id)}');
    final headers = _headers(token);
    final http.Response res;
    try {
      res = await http
          .delete(url, headers: headers)
          .timeout(const Duration(seconds: 30));
    } on YetkiHatasi {
      rethrow;
    } catch (_) {
      throw const KapatmaSonucuBelirsiz();
    }
    if (res.statusCode == 204) return;
    if (const [400, 401, 403, 404, 422].contains(res.statusCode)) {
      throw Exception(parseApiError(res));
    }
    throw const KapatmaSonucuBelirsiz();
  }

  Map<String, String> _headers(String token) {
    if (token.isEmpty) throw const YetkiHatasi();
    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json'
    };
  }
}

class KapatmaSonucuBelirsiz implements Exception {
  const KapatmaSonucuBelirsiz();

  @override
  String toString() =>
      'İşlem sonucu doğrulanamadı. Tekrar denemeden önce geçmişi kontrol edin.';
}
