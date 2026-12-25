import 'dart:convert';
import '../auth/operation_visibility.dart';

import '../../config/api_config.dart';
import '../../helpers/response.dart';
import '../auth/authorized_http.dart' as http;

typedef OdemeSecenek = ({int id, String ad});

class OdemeKaynakFatura {
  final String id, number;
  final String? customerName;
  final int? customerId, currencyId, projectId, salespersonId;
  final double total;
  final double? foreignTotal;
  final bool completed;

  const OdemeKaynakFatura({
    required this.id,
    required this.number,
    required this.total,
    required this.completed,
    this.customerName,
    this.customerId,
    this.currencyId,
    this.projectId,
    this.salespersonId,
    this.foreignTotal,
  });
}

class Odeme {
  final String? id, sourceId;
  final String numara, cari, doviz, note;
  final int? customerId,
      currencyId,
      projectId,
      salespersonId,
      cashboxId,
      accountId,
      cardId,
      installments;
  final DateTime? rateDate;
  final double rate;
  final DateTime? tarih;
  final int? tip;
  final double tutar, dovizTutar;

  Odeme.fromJson(Map<String, dynamic> json)
      : id = json['Id'] as String?,
        sourceId = json['Islembelgeid'] as String?,
        customerId = json['Cariid'] as int?,
        currencyId = json['Dovizid'] as int?,
        projectId = json['Projeid'] as int?,
        salespersonId = json['Plasiyerid'] as int?,
        cashboxId = json['Kasaid'] as int?,
        accountId = json['Bankahesapid'] as int?,
        cardId = json['Firmakredikartiid'] as int?,
        installments = json['Taksitsayisi'] as int?,
        rateDate = DateTime.tryParse(json['Doviztarih']?.toString() ?? ''),
        rate = (json['Kur'] as num?)?.toDouble() ?? 0,
        note = (json['Aciklama'] ?? '').toString(),
        numara = (json['Belgeserino'] ?? json['Belgeno'] ?? '').toString(),
        cari = (json['Cari']?['Ad'] ?? '').toString(),
        doviz = (json['Doviz']?['Birim'] ?? '').toString(),
        tarih = DateTime.tryParse(json['Tarih']?.toString() ?? ''),
        tip = json['Tip'] as int?,
        tutar = (json['Odemetutari'] as num?)?.toDouble() ?? 0,
        dovizTutar = (json['Doviztutar'] as num?)?.toDouble() ?? 0;
}

class OdemeService {
  Map<String, String> _headers(String token) {
    if (token.isEmpty) throw const YetkiHatasi();
    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
  }

  Future<dynamic> _get(String token, String path) async {
    final response = await http
        .get(Uri.parse('${ApiConfig.baseUrl}/$path'), headers: _headers(token))
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) throw Exception(parseApiError(response));
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is! Map ||
        !body.containsKey('Data') ||
        (body['Errors'] is List && (body['Errors'] as List).isNotEmpty)) {
      throw Exception('Ödeme bilgileri alınamadı.');
    }
    return body['Data'];
  }

  Future<List<Odeme>> list(String token,
      {String? belgeId, bool filterOwner = false}) async {
    final path = belgeId == null
        ? 'Odeme'
        : 'Odeme/AllByBelgeid/${Uri.encodeComponent(belgeId)}';
    var rows = (await _get(token, path) as List)
        .whereType<Map<String, dynamic>>();
    if (filterOwner) {
      final visibility = await OperationVisibility.load(token);
      rows = visibility.documents(rows);
    }
    return rows
        .map(Odeme.fromJson)
        .toList()
      ..sort(
          (a, b) => (b.tarih ?? DateTime(0)).compareTo(a.tarih ?? DateTime(0)));
  }

  Future<Odeme> getById(String token, String id) async {
    final data = await _get(token, 'Odeme/Odeme/${Uri.encodeComponent(id)}');
    return Odeme.fromJson(data as Map<String, dynamic>);
  }

  Future<void> update(String token, String id, Map<String, dynamic> fields) {
    final url = Uri.parse('${ApiConfig.baseUrl}/Odeme');
    final headers = _headers(token);
    http.checkRequest('PUT', url, headers: headers);
    return _change(() => http.put(url,
        headers: headers, body: jsonEncode({'Id': id, ...fields})));
  }

  Future<void> delete(String token, String id) {
    final url =
        Uri.parse('${ApiConfig.baseUrl}/Odeme/${Uri.encodeComponent(id)}');
    final headers = _headers(token);
    http.checkRequest('DELETE', url, headers: headers);
    return _change(() => http.delete(url, headers: headers));
  }

  Future<void> _change(Future<http.Response> Function() request) async {
    final http.Response response;
    try {
      response = await request().timeout(const Duration(seconds: 30));
    } on YetkiHatasi {
      rethrow;
    } catch (_) {
      throw const OdemeSonucuBelirsiz();
    }
    if (response.statusCode == 204) return;
    if (response.statusCode >= 400 && response.statusCode < 500) {
      throw Exception(parseApiError(response));
    }
    throw const OdemeSonucuBelirsiz();
  }

  Future<String> nextNumber(String token, String series, int year) async {
    final data = await _get(
        token, 'Odeme/GetNewOdemeNo/${Uri.encodeComponent(series)}/$year');
    final number = data?.toString() ?? '';
    if (number.length != 9) throw Exception('Ödeme belge numarası alınamadı.');
    return number;
  }

  Future<List<OdemeSecenek>> cards(String token, int accountId) async {
    final rows = await _get(
            token, 'Firmakredikarti/AllByBankahesapidWithoutAuth/$accountId')
        as List;
    return [
      for (final row in rows)
        if (row['Id'] is int)
          (
            id: row['Id'] as int,
            ad: (row['Aciklama']?.toString().trim().isNotEmpty == true)
                ? row['Aciklama'].toString()
                : 'Şirket kartı',
          ),
    ];
  }

  Future<void> create(String token, Map<String, dynamic> data) async {
    final headers = _headers(token);
    final url = Uri.parse('${ApiConfig.baseUrl}/Odeme');
    http.checkRequest('POST', url, headers: headers);
    final http.Response response;
    try {
      response = await http
          .post(url, headers: headers, body: jsonEncode(data))
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw const OdemeSonucuBelirsiz();
    }
    if (const [400, 401, 403, 422].contains(response.statusCode)) {
      throw Exception(parseApiError(response));
    }
    if (response.statusCode != 200) throw const OdemeSonucuBelirsiz();

    final Object? result;
    try {
      result = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const OdemeSonucuBelirsiz();
    }
    if (result is! Map ||
        result['Data'] is! String ||
        (result['Data'] as String).isEmpty ||
        (result['Errors'] is List && (result['Errors'] as List).isNotEmpty)) {
      throw const OdemeSonucuBelirsiz();
    }
  }
}

class OdemeSonucuBelirsiz implements Exception {
  const OdemeSonucuBelirsiz();

  @override
  String toString() =>
      'Ödeme işleminin sonucu doğrulanamadı. Tekrar denemeden önce ödeme listesini kontrol edin.';
}
