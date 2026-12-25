import '../auth/authorization_session.dart';
import 'dart:async';
import 'dart:convert';
import 'package:FilERP/services/auth/authorized_http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/api_config.dart';
import '../../helpers/response.dart';
import 'portal_service.dart';

class EBelgeUncertain implements Exception {
  @override
  String toString() =>
      'Gönderim sonucu doğrulanamadı. Tekrar göndermeden önce belgeyi e-belge portalından kontrol edin.';
}

class EBelgeService {
  static final Set<String> _inFlight = {};

  Future<void> send({
    required String token,
    required String id,
    required int companyId,
    required PortalDocument document,
  }) async {
    final session = AuthorizationSession.instance;
    if (token.isEmpty) throw const YetkiHatasi();
    if (id.isEmpty || companyId <= 0) {
      throw Exception('Belge veya şirket bilgisi eksik.');
    }

    final revision = session.revision;
    final erpUrl = ApiConfig.baseUrl;
    final invoice = document == PortalDocument.invoice;
    final action = invoice ? 'send-invoice' : 'send-waybill';
    final controller = invoice ? 'Fatura' : 'Irsaliye';
    // Eski gönderimlerden kalan belirsiz sonuç kayıtlarını da koru.
    final key =
        'ebelge_send:${ApiConfig.eBelgeBaseUrl}:$companyId:$controller:$id';
    final url = Uri.parse('$erpUrl/EBelge/$action/${Uri.encodeComponent(id)}');
    final headers = {'Authorization': 'Bearer $token'};
    http.checkRequest('POST', url, headers: headers);

    if (!_inFlight.add(key)) throw Exception('Belge gönderimi devam ediyor.');
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(key)) throw EBelgeUncertain();
      if (!await prefs.setString(key, 'pending')) {
        throw Exception('Gönderim durumu kaydedilemedi.');
      }
      if (revision != session.revision || ApiConfig.baseUrl != erpUrl) {
        await prefs.remove(key);
        throw Exception('Oturum veya ortam değişti. Belgeyi yeniden açın.');
      }

      final http.Response response;
      try {
        response = await http
            .post(url, headers: headers)
            .timeout(const Duration(seconds: 90));
      } on YetkiHatasi {
        await prefs.remove(key);
        rethrow;
      } catch (_) {
        throw EBelgeUncertain();
      }

      if (response.statusCode == 401 || response.statusCode == 403) {
        await prefs.remove(key);
        throw const YetkiHatasi();
      }

      final Object? result;
      try {
        result = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        throw EBelgeUncertain();
      }
      if (result is! Map) throw EBelgeUncertain();
      final data = result['Data'];
      final errors = result['Errors'];
      final hasErrors = errors is List && errors.isNotEmpty;
      if (data is Map && data['OutcomeUnknown'] == true) {
        throw EBelgeUncertain();
      }
      if ((response.statusCode == 400 || response.statusCode == 404) &&
          hasErrors) {
        await prefs.remove(key);
        throw Exception(parseApiError(response));
      }
      if (response.statusCode != 200 ||
          data is! Map ||
          data['Succeed'] != true ||
          data['OutcomeUnknown'] != false ||
          hasErrors) {
        throw EBelgeUncertain();
      }
      await prefs.setString(key, 'sent');
    } finally {
      _inFlight.remove(key);
    }
  }
}
