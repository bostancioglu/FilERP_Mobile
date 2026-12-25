import '../auth/operation_visibility.dart';
import 'dart:convert';
import 'package:FilERP/services/auth/authorized_http.dart' as http;
import '../../helpers/response.dart';
import '../../config/api_config.dart';
import '../../models/entities/finans/senet/vw_finanssenetverilen_dto.dart';

/// Borç Senet — Genel Rapor (VW_Finanssenetverilen)
class VwFinanssenetverilenService {
  Map<String, String> _h(String token) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

  Future<List<VwFinanssenetverilenDto>> getAll(String token) async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/VW_Finanssenetverilen'),
      headers: _h(token),
    );
    if (res.statusCode != 200) throw Exception(parseApiError(res));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    final rows = ((body['Data'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>().toList();
    final visibility = await OperationVisibility.load(token);
    final visible = await visibility.reportRows(token, rows, ['Senetbordroid']);
    return visible.map(VwFinanssenetverilenDto.fromJson).toList();
  }
}
