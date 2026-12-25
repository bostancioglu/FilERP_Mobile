import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/varsayilan_depo_helper.dart';
import '../../models/entities/cari/cari_dto_lite.dart';
import '../auth/authorization_session.dart';
import '../cache/document_connection_error.dart';
import '../cache/document_lookup_service.dart';
import '../cache/list_cache_service.dart';
import '../offline/offline_service.dart';
import 'rapor_api.dart';

typedef ListeBakiyesi<T> = ({T values, bool cached});

class ListeBakiyeService {
  const ListeBakiyeService();

  Future<int?> _branchId() async =>
      AuthorizationSession.instance.branchId ??
      (await SharedPreferences.getInstance()).getInt('sube_id');

  Future<ListeBakiyesi<Map<int, double>>?> customers(
      String token, Iterable<CariDtoLite> customers) async {
    final ids = <int>{};
    final byCode = <String, int>{};
    final ambiguousCodes = <String>{};
    for (final customer in customers) {
      final id = customer.Id;
      if (id == null) continue;
      ids.add(id);
      final code = (customer.Kod ?? '').trim().toUpperCase();
      if (code.isEmpty) continue;
      if (byCode.putIfAbsent(code, () => id) != id) ambiguousCodes.add(code);
    }
    if (ids.isEmpty) return null;

    final movements = await _read(
      token,
      'VW_Carihareket/Filter',
      'cari_movement_balances',
      filter: const {},
      timeout: const Duration(seconds: 30),
    );
    if (movements == null) return null;

    final result = <int, double>{};
    for (final row in movements.values) {
      final code = row.s('Carikod').trim().toUpperCase();
      final rowId = row.i('Cariid');
      final codeId = ambiguousCodes.contains(code) ? null : byCode[code];
      final id = codeId ?? (ids.contains(rowId) ? rowId : null);
      if (id == null) continue;
      final balance = row.d('Borctutar') - row.d('Alacaktutar');
      result.update(id, (total) => total + balance, ifAbsent: () => balance);
    }
    return (values: result, cached: movements.cached);
  }

  Future<ListeBakiyesi<Map<int, Map<String, double>>>?> stocks(
      String token) async {
    final branch = await _branchId();
    if (branch == null || branch <= 0) return null;
    final depot = await VarsayilanDepoHelper.getSecilenId();
    final data = await _read(token, 'VW_Stokbakiyesubedepo/BySubeid/$branch',
        'stock_branch_balance:$branch');
    if (data == null) return null;
    final result = <int, Map<String, double>>{};
    for (final row in data.values) {
      final id = row.i('Stokid');
      if (id == null ||
          (row.i('Subeid') ?? branch) != branch ||
          (depot != null && row.i('Depoid') != depot)) continue;
      final unit = row.s('Olcubr').trim();
      final amount = row.ham('Bakiye') == null
          ? row.d('Girismiktar') - row.d('Cikismiktar')
          : row.d('Bakiye');
      final amounts = result.putIfAbsent(id, () => <String, double>{});
      amounts.update(unit, (total) => total + amount, ifAbsent: () => amount);
    }
    return (values: result, cached: data.cached);
  }

  Future<ListeBakiyesi<List<RaporKayit>>?> _read(
    String token,
    String path,
    String cacheKey, {
    Map<String, dynamic>? filter,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final cache = ListCacheService.instance;
    var useCache = OfflineService.instance.useOfflineData;
    Future<List<RaporKayit>> load(bool offline) =>
        DocumentLookupService.get(token, path, RaporKayit.new,
            filter: filter,
            cacheKey: cacheKey,
            offline: offline,
            timeout: timeout,
            request: filter == null
                ? null
                : () => RaporApi.postResponse(path, filter, token: token),
            allowStale: false);
    List<RaporKayit> rows;
    try {
      rows = await load(useCache);
    } catch (error) {
      if (useCache || !isDocumentConnectionError(error)) rethrow;
      useCache = true;
      rows = await load(true);
    }
    if (useCache && cache.read(cacheKey) == null) return null;
    return (values: rows, cached: useCache);
  }
}
