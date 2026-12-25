import 'dart:convert';
import 'package:FilERP/services/auth/authorized_http.dart' as http;
import '../../config/api_config.dart';
import '../../helpers/response.dart';
import '../auth/authorization_session.dart';
import 'list_cache_service.dart';
import 'document_connection_error.dart';

class DocumentLookupService {
  const DocumentLookupService._();

  static Future<List<T>> get<T>(
      String token, String path, T Function(Map<String, dynamic>) parse,
      {required bool offline,
      bool single = false,
      bool allowStale = true,
      Duration timeout = const Duration(seconds: 6),
      Future<http.Response> Function()? request,
      String? cacheKey,
      Map<String, dynamic>? filter}) async {
    final auth = AuthorizationSession.instance;
    final scope = auth.cacheScope;
    final revision = auth.revision;
    final cache = ListCacheService.instance;
    final key = cacheKey ??
        'dat_lookup:$path${filter == null ? '' : ':${jsonEncode(filter)}'}';
    final uri = Uri.parse("${ApiConfig.baseUrl}/$path");
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
    http.checkRequest(filter == null ? 'GET' : 'POST', uri, headers: headers);

    List<dynamic> readCache() => cache.read(key) ?? [];
    List<dynamic> rows;
    if (offline) {
      rows = readCache();
    } else {
      try {
        final res = await (request?.call() ?? (filter == null
                ? http.get(uri, headers: headers)
                : http.post(uri, headers: headers, body: jsonEncode(filter))))
            .timeout(timeout);
        if (res.statusCode != 200) throw Exception(parseApiError(res));
        final data = jsonDecode(utf8.decode(res.bodyBytes))['Data'];
        rows = single ? [if (data != null) data] : (data as List? ?? []);
        if (scope != auth.cacheScope || revision != auth.revision) {
          throw const YetkiHatasi();
        }
        await cache.save(key, rows).catchError((Object _) {});
      } catch (error) {
        if (!allowStale ||
            !isDocumentConnectionError(error) ||
            scope != auth.cacheScope ||
            revision != auth.revision) rethrow;
        rows = readCache();
      }
    }
    return rows.map((row) => parse(row as Map<String, dynamic>)).toList();
  }
}
