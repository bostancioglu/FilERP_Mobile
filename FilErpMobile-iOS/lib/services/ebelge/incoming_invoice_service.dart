import 'dart:convert';

import '../../config/api_config.dart';
import '../../helpers/response.dart';
import '../auth/authorized_http.dart' as http;

class IncomingInvoice {
  final String ettn, number, accountName, accountCode, taxNumber, currency;
  final String erpNumber;
  final DateTime? date;
  final num? amount;
  final bool matched;

  IncomingInvoice.fromJson(Map<String, dynamic> json)
      : ettn = json['Ettn'] as String,
        number = json['Belgeno'] as String? ?? '',
        accountName = json['Cariadi'] as String? ?? '',
        accountCode = json['Carikodu'] as String? ?? '',
        taxNumber = json['VknTckn'] as String? ?? '',
        currency = json['Doviz'] as String? ?? '',
        erpNumber = json['Erpbelgenumarasi'] as String? ?? '',
        date = DateTime.tryParse(json['Tarih'] as String? ?? ''),
        amount = json['Tutar'] as num?,
        matched = json['Eslestirildi'] == true;
}

class IncomingInvoicePageResult {
  final List<IncomingInvoice> invoices;
  final int afterValue;

  const IncomingInvoicePageResult(this.invoices, this.afterValue);
}

class IncomingInvoiceService {
  Future<IncomingInvoicePageResult> list({
    required String token,
    required DateTime start,
    required DateTime end,
    required String taxNumber,
    required int matchStatus,
    required int afterValue,
  }) async {
    if (token.isEmpty) throw const YetkiHatasi();

    final response = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/EBelge/alis-fatura/cari-liste'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'Belgeturu': 1,
            'Baslangic':
                DateTime(start.year, start.month, start.day).toIso8601String(),
            'Bitis':
                DateTime(end.year, end.month, end.day, 23, 59, 59, 999, 999)
                    .toIso8601String(),
            'VknTckn': taxNumber.trim(),
            'Eslestirmedurum': matchStatus,
            'AfterValue': afterValue,
            'Limit': 50,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw Exception(parseApiError(response));
    }

    final result = jsonDecode(utf8.decode(response.bodyBytes));
    final data = result is Map ? result['Data'] : null;
    if (data is! Map ||
        data['Belgeler'] is! List ||
        (result['Errors'] is List && (result['Errors'] as List).isNotEmpty)) {
      throw const FormatException('Gelen fatura listesi alınamadı.');
    }
    final rows = (data['Belgeler'] as List)
        .map((row) => IncomingInvoice.fromJson(row as Map<String, dynamic>))
        .toList();
    return IncomingInvoicePageResult(rows, data['AfterValue'] as int? ?? 0);
  }
}
