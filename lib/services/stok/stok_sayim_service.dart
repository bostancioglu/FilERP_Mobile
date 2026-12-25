import 'dart:convert';

import '../../config/api_config.dart';
import '../../helpers/belge_turu_couples.dart';
import '../../helpers/response.dart';
import '../../models/entities/yonetim/belge_seri_dto.dart';
import '../auth/authorization_session.dart';
import '../auth/operation_visibility.dart';
import '../depo/dat/dat_service.dart';
import '../../models/entities/stok/stok_dto.dart';
import '../auth/authorized_http.dart' as http;
import '../cache/document_lookup_service.dart';
import '../rapor/rapor_api.dart';

class _RejectedCount implements Exception {
  const _RejectedCount(this.message);
  final String message;
  @override
  String toString() => message;
}

// The API itself answered 404/500, so its transaction is over. Unlike a
// timeout or a gateway error, the document can be looked up reliably.
class _FailedCount implements Exception {
  const _FailedCount(this.message);
  final String message;
  @override
  String toString() => message;
}

enum CountAction {
  undo('Aktarımı Geri Al', Access.create, 4, 1, 'DELETE', 'Stoksayimiptal',
      'Bu sayımın oluşturduğu stok hareketleri silinecek. Sayım tekrar aktif olacak.'),
  draft('Taslağa Çek', Access.update, 1, 1, 'PUT', 'BacktoDraft',
      'Sayım yeniden düzenlemeye açılacak.'),
  deactivate(
      'Pasif Yap',
      Access.update,
      1,
      1,
      'PUT',
      'SetSayimdurumAktiforPasif',
      'Sayım yeniden etkinleştirilene kadar birleştirilemez veya aktarılamaz.'),
  activate('Aktif Yap', Access.update, 2, 1, 'PUT', 'SetSayimdurumAktiforPasif',
      'Sayım tekrar aktif olacak.'),
  delete('Belgeyi Sil', Access.delete, 1, 0, 'DELETE', 'RemoveWithItems',
      'Belge ve tüm kalemleri silinecek. Birleştirilmiş bir taslaksa bağlı sayımlar tekrar aktif olacak. Bu işlem geri alınamaz.');

  const CountAction(this.label, this.access, this.status, this.done,
      this.method, this.endpoint, this.message);
  final String label, method, endpoint, message;
  final Access access;
  final int status, done;

  bool allows(RaporKayit doc) =>
      doc.i('Sayimdurum') == status &&
      doc.i('Belgedurum') == done &&
      AuthorizationSession.instance.can(115, access);

  String path(String id) {
    final target = this == activate
        ? '/1'
        : this == deactivate
            ? '/2'
            : '';
    return 'Stoksayim/$endpoint/${Uri.encodeComponent(id)}$target';
  }
}

/// Sayım sorumlusu seçimi için kullanıcı.
class SayimSorumlusu {
  const SayimSorumlusu(this.id, this.ad);
  final int id;
  final String ad;

  static String adi(Object? kullanici) {
    if (kullanici is! Map) return '';
    final kayit = RaporKayit(kullanici.cast<String, dynamic>());
    final ad = '${kayit.s('Ad')} ${kayit.s('Soyad')}'.trim();
    return ad.isEmpty ? kayit.s('Kullaniciadi') : ad;
  }
}

class StokSayimService {
  static const queueType = 'stok_sayim';

  /// Sunucu en fazla 10 belgeyi birleştirir ve açıklamayı 100 karakterle sınırlar.
  static const mergeLimit = 10;
  static const noteLimit = 100;
  final scope = AuthorizationSession.instance.cacheScope;

  final String token;
  final int _revision = AuthorizationSession.instance.revision;

  StokSayimService(this.token);

  void _checkSession() {
    if (_revision != AuthorizationSession.instance.revision) {
      throw const YetkiHatasi('Oturum değişti. Sayım ekranını yeniden açın.');
    }
  }

  Future<dynamic> _request(String path,
      {String method = 'GET', Map<String, Object?>? body}) async {
    _checkSession();
    final uri = Uri.parse('${ApiConfig.baseUrl}/$path');
    final headers = {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
    final response = await (switch (method) {
      'POST' => http.post(uri, headers: headers, body: jsonEncode(body)),
      'DELETE' => http.delete(uri, headers: headers),
      'PUT' => http.put(uri,
          headers: headers, body: body == null ? null : jsonEncode(body)),
      'GET' => http.get(uri, headers: headers),
      _ => throw ArgumentError(method),
    })
        .timeout(const Duration(seconds: 20));
    _checkSession();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (method != 'GET' &&
          [400, 401, 403, 422].contains(response.statusCode)) {
        throw _RejectedCount(parseApiError(response));
      }
      if (method != 'GET' && [404, 500].contains(response.statusCode)) {
        throw _FailedCount(parseApiError(response));
      }
      throw Exception(parseApiError(response));
    }
    if (response.bodyBytes.isEmpty) return null;
    final result = jsonDecode(utf8.decode(response.bodyBytes));
    return (result as Map<String, dynamic>)['Data'];
  }

  List<RaporKayit> _rows(dynamic data) =>
      (data as List).cast<Map<String, dynamic>>().map(RaporKayit.new).toList();

  Future<List<RaporKayit>> documents() async =>
      _rows(await _request('Stoksayim'));

  Future<List<RaporKayit>> visibleDocuments() async {
    final visibility = await OperationVisibility.load(token);
    final auth = AuthorizationSession.instance;
    return (await documents())
        .where((row) =>
            (row.i('Subeid') == null || row.i('Subeid') == auth.branchId) &&
            (row.i('Sirketid') == null ||
                row.i('Sirketid') == auth.companyId) &&
            visibility.allowsOwner(
                row.i('Kayityapankulid') ?? row.i('Sorumlukullaniciid')))
        .toList();
  }

  Future<List<RaporKayit>> mergeCandidates() async {
    _checkSession();
    AuthorizationSession.instance.require(115, Access.create);
    final rows = (await visibleDocuments())
        .where((r) =>
            r.s('Id').isNotEmpty &&
            (r.i('Depoid') ?? 0) > 0 &&
            r.i('Sayimdurum') == 1 &&
            [0, 1].contains(r.i('Belgedurum')))
        .toList();
    return rows..sort((a, b) => b.s('Tarih').compareTo(a.s('Tarih')));
  }

  Future<void> completeCount(String id, int depot) async {
    final current = await mergeCandidates();
    if (!current.any((r) =>
        r.s('Id') == id && r.i('Depoid') == depot && r.i('Belgedurum') == 0)) {
      throw const _RejectedCount('Taslak değişti. Listeyi yenileyin.');
    }
    await _request('Stoksayim/Complete/${Uri.encodeComponent(id)}',
        method: 'PUT');
  }

  Future<String> mergeCounts(int depot, Set<String> ids, String series,
      {DateTime? date,
      int? year,
      String? manualNumber,
      int? responsibleId,
      String? note}) async {
    final selected = ids.toSet();
    if (selected.length < 2 || series.length != 3) {
      throw const _RejectedCount('Seriyi ve en az iki sayımı seçin.');
    }
    if (selected.length > mergeLimit) {
      throw const _RejectedCount(
          'En fazla $mergeLimit sayım birleştirilebilir.');
    }
    final user = (await OperationVisibility.load(token)).userId;
    if (user == null) throw const YetkiHatasi();
    final day = date ?? DateTime.now();
    final documentYear = year ?? day.year;
    final number = manualNumber ?? await nextNumber(series, documentYear);
    // The server inherits the first document's depot. Recheck every source.
    final valid = (await mergeCandidates())
        .where((r) => r.i('Depoid') == depot && r.i('Belgedurum') == 1)
        .map((r) => r.s('Id'))
        .toSet();
    if (!valid.containsAll(selected)) {
      throw const _RejectedCount(
          'Seçilen sayımlar değişti. Listeyi yenileyin.');
    }
    final id =
        await _request('Stoksayim/Stoksayimbirlestir', method: 'POST', body: {
      'stoksayimIdList': selected.toList(),
      'Sorumlukullaniciid': responsibleId ?? user,
      'Belgeseri': series,
      'Belgeno': number,
      'Belgeyil': documentYear,
      'Belgeserino': '$series$documentYear$number',
      'Tarih': day.toIso8601String(),
      'Aciklama': note ?? '${selected.length} sayım birleştirildi',
    });
    if (id is! String ||
        id.isEmpty ||
        id == '00000000-0000-0000-0000-000000000000') {
      throw StateError('Birleştirme sonucu doğrulanamadı.');
    }
    return id;
  }

  static String countActionError(Object error) =>
      error is _RejectedCount || error is YetkiHatasi
          ? error.toString()
          : 'İşlem doğrulanamadı. Tekrar denemeden önce listeyi yenileyin.';

  Future<List<StokSayimKalemi>> lines(String id) async => _rows(await _request(
          'Stoksayimhareket/GetAllByStoksayimId/${Uri.encodeComponent(id)}'))
      .map(StokSayimKalemi.fromApi)
      .toList();

  Future<List<RaporKayit>> differences(String id,
      {bool resetUncounted = false}) async {
    final endpoint =
        resetUncounted ? 'Stoksayimozetwithsifirlama' : 'Stoksayimozet';
    return _rows(
        await _request('Stoksayim/$endpoint/${Uri.encodeComponent(id)}'));
  }

  // Order within a project can vary between reads. Preserve duplicate rows.
  String _snapshot(List<RaporKayit> rows) {
    const fields = [
      'Sayimid',
      'Sayimtarihi',
      'Belgeserino',
      'Stokid',
      'Stokkodu',
      'Stokozelliksabitid',
      'Depoid',
      'Depoadresid',
      'Projeid',
      'Temelolcubrid',
      'Bakiyemiktar',
      'Sayimmiktar',
      'Farkmiktar',
      'Sayimdurum'
    ];
    return (rows.map((row) => jsonEncode(fields.map(row.ham).toList())).toList()
          ..sort())
        .join('\n');
  }

  Future<void> transferDifferences(
    String id, {
    required bool resetUncounted,
    required List<RaporKayit> preview,
    required bool Function() online,
  }) async {
    _checkSession();
    AuthorizationSession.instance.require(115, Access.create);
    if (!online() || preview.isEmpty) {
      throw const _RejectedCount('İnternete bağlanıp farkları yenileyin.');
    }
    final current = await mergeCandidates();
    if (!current.any((r) => r.s('Id') == id && r.i('Belgedurum') == 1)) {
      throw const _RejectedCount(
          'Sayım artık aktarıma uygun değil. Listeyi yenileyin.');
    }
    final fresh = await differences(id, resetUncounted: resetUncounted);
    if (_snapshot(preview) != _snapshot(fresh)) {
      throw const _RejectedCount(
          'Sayım farkları değişti. Güncel farkları kontrol edip yeniden onaylayın.');
    }
    if (!online()) {
      throw const _RejectedCount('Aktarım için internete bağlanın.');
    }
    await _request(
        'Stoksayim/Stokhareketlereaktar/${Uri.encodeComponent(id)}/$resetUncounted',
        method: 'POST',
        body: const {});
  }

  Future<List<BelgeSeriDto>> series(
          {bool offline = false, bool allowStale = true}) =>
      DocumentLookupService.get(
        token,
        'Belgeseri/AllWithoutAuthByBelgeTuru/${BelgeTuruCouples.stokSayim}',
        BelgeSeriDto.fromJson,
        offline: offline,
        allowStale: allowStale,
      );

  Future<List<SayimSorumlusu>> responsibles({bool offline = false}) async {
    final rows = await DocumentLookupService.get(
        token, 'Kullanici/AllWithoutAuth', RaporKayit.new,
        offline: offline);
    return [
      for (final row in rows)
        if (row.i('Id') case final int id)
          SayimSorumlusu(
              id,
              [row.s('Ad'), row.s('Soyad')]
                  .where((text) => text.isNotEmpty)
                  .join(' '))
    ];
  }

  /// Kaydı oluşturan ve son güncelleyen kullanıcı bilgileriyle belge/kalem.
  Future<RaporKayit> auditRecord({String? documentId, int? lineId}) async =>
      RaporKayit(await _request(lineId == null
          ? 'Stoksayim/StoksayimFull/${Uri.encodeComponent(documentId!)}'
          : 'Stoksayimhareket/GetById/$lineId') as Map<String, dynamic>);

  Future<void> updateHeader(
    String id, {
    required int depotId,
    required int projectId,
    required int responsibleId,
    required DateTime date,
    String? note,
  }) async {
    _checkSession();
    AuthorizationSession.instance.require(115, Access.update);
    final doc = await document(id);
    if (doc.i('Belgedurum') != 0 || doc.i('Sayimdurum') != 1) {
      throw const _RejectedCount(
          'Yalnızca aktif taslakların bilgileri değiştirilebilir.');
    }
    await _request('Stoksayim/UpdateSingle', method: 'PUT', body: {
      'Id': id,
      'Projeid': projectId,
      'Depoid': depotId,
      'Sorumlukullaniciid': responsibleId,
      'Tarih': date.toIso8601String(),
      'Aciklama': note,
    });
  }

  Future<String> nextNumber(String series, int year) async {
    final number = (await _request(
            'Stoksayim/GetNewStoksayimNo/${Uri.encodeComponent(series)}/$year'))
        ?.toString();
    if (number == null || !RegExp(r'^\d{9}$').hasMatch(number)) {
      throw StateError('Stok sayımı belge numarası alınamadı.');
    }
    return number;
  }

  Future<String> create({
    required int depotId,
    required int projectId,
    required int userId,
    required String series,
    required String number,
    required int year,
    required DateTime date,
    String? note,
    required List<StokSayimKalemi> lines,
  }) async {
    final id = await _request('Stoksayim/SaveWithItems', method: 'POST', body: {
      'Depoid': depotId,
      'Projeid': projectId,
      'Sorumlukullaniciid': userId,
      'Belgeseri': series,
      'Belgeno': number,
      'Belgeyil': year,
      'Belgeserino': '$series$year$number',
      'Tarih': date.toIso8601String(),
      'Aciklama': note,
      'Stoksayimhareket': [for (final line in lines) line.toApi(line.quantity)],
    });
    if (id is! String || id.isEmpty) {
      throw StateError('Sayım kaydının sonucu doğrulanamadı.');
    }
    return id;
  }

  // A count is saved atomically by SaveWithItems. Checkpoint the assigned
  // number before POST so a lost reply can never allocate a second number.
  Future<void> sendLocal(
      Map<String, dynamic> data, Future<void> Function() checkpoint) async {
    final auth = AuthorizationSession.instance;
    _checkSession();
    auth.require(115, Access.create);
    final user = (await OperationVisibility.load(token)).userId;
    if (user == null || user != data['userId']) throw const YetkiHatasi();
    final date = DateTime.parse(data['date'] as String);
    final depot = data['depotId'] as int;
    final project = data['projectId'] as int;
    // Older drafts have none of the keys below.
    final year = data['year'] as int? ?? date.year;
    final responsible = data['responsibleId'] as int? ?? user;
    final manual = data['manualNumber'] as String?;
    final lines = StokSayimKalemi.restore(data);
    if (lines.isEmpty || (data['raw'] as List).isNotEmpty) {
      throw StateError('Bekleyen barkodları kontrol edin.');
    }
    final products = <int, StokDto>{};
    final resolved = <StokSayimKalemi>[];
    for (final line in lines) {
      if (line.depotId <= 0 ||
          line.projectId <= 0 ||
          line.quantity <= 0 ||
          !line.quantity.isFinite) {
        throw StateError('Sayım kalemini kontrol edin.');
      }
      if (line.unitId > 0) {
        resolved.add(line);
        continue;
      }
      final product = products[line.stockId] ??=
          await DatService().getStock(token, line.stockId, allowStale: false) ??
              (throw StateError('${line.label} bulunamadı.'));
      final unit = product.Stokbarkod.where((b) =>
                  line.barcode != null && b.Barkod?.trim() == line.barcode)
              .firstOrNull
              ?.Olcubrid ??
          product.Temelolcubrid;
      final variants = product.Stokozellik.map((v) => v.stokozelliksabitid)
          .whereType<int>()
          .toSet();
      if (unit == null ||
          unit <= 0 ||
          (product.Stokozelligesahip == true && variants.length != 1)) {
        throw StateError(
            '${line.label} için birim veya özellik seçilmeli. Sayımı açıp kalemi yeniden okutun.');
      }
      resolved.add(line.copy(
          quantity: line.quantity,
          unitId: unit,
          variantId:
              product.Stokozelligesahip == true ? variants.single : null));
    }
    var code = data['series'] as String?;
    if (code == null || code.isEmpty) {
      code = (await series(allowStale: false))
          .map((e) => e.seri?.trim())
          .whereType<String>()
          .where((e) => e.length == 3)
          .firstOrNull;
      if (code == null) throw StateError('Sayım serisi tanımlanmamış.');
      data['series'] = code;
    }
    // Barcodes scanned without the stock card may refer to the same unit, so
    // those join a matching line. Repeats the user confirmed stay separate.
    final sending = <StokSayimKalemi>[];
    final joinable = <bool>[];
    for (var i = 0; i < resolved.length; i++) {
      final row = resolved[i];
      final scanned = lines[i].unitId <= 0;
      final match = Iterable<int>.generate(sending.length)
          .where((n) =>
              (scanned || joinable[n]) && _sameItem(sending[n], row))
          .firstOrNull;
      if (match == null) {
        sending.add(row);
        joinable.add(scanned);
      } else {
        sending[match] = sending[match]
            .copy(quantity: sending[match].quantity + row.quantity);
      }
    }
    var number =
        data['number'] as String? ?? manual ?? await nextNumber(code, year);
    Future<RaporKayit?> find(String ref) async =>
        (await documents()).where((d) => d.s('Belgeserino') == ref).firstOrNull;
    if (data['sendAttempted'] == true) {
      final ref = '$code$year$number';
      final existing = await find(ref);
      final owner =
          existing?.i('Kayityapankulid') ?? existing?.i('Sorumlukullaniciid');
      if (existing != null && owner != null && owner != user) {
        // Someone else took the number, so our lost request was never saved.
        if (manual != null) {
          data.remove('sendAttempted');
          data.remove('number');
          throw _RejectedCount(
              '$ref başka bir sayımda kullanılmış. Sayımı açıp belge numarasını değiştirin.');
        }
        number = await nextNumber(code, year);
      } else if (existing != null) {
        final id = existing.s('Id');
        if (id.isNotEmpty &&
            existing.i('Depoid') == depot &&
            existing.i('Sorumlukullaniciid') == responsible &&
            _sameLines(await this.lines(id), sending)) {
          data['serverId'] = id;
          return;
        }
        data['numberConflict'] = true;
        throw _RejectedCount(
            '$ref sunucuda farklı içerikle mevcut. İkinci kez gönderilmedi. Sunucudaki sayımı kontrol edin.');
      }
    }
    _checkSession();
    data['lines'] = [for (final line in sending) line.toLocal()];
    data['number'] = number;
    final retrying = data['sendAttempted'] == true;
    data['sendAttempted'] = true;
    data.remove('numberConflict');
    await checkpoint();
    try {
      data['serverId'] = await create(
          depotId: depot,
          projectId: project,
          userId: responsible,
          series: code,
          number: number,
          year: year,
          date: date,
          note: data['note'] as String?,
          lines: sending);
    } on _RejectedCount {
      await _releaseIfUnsaved(data, () => find('$code$year$number'),
          checkServer: retrying);
      rethrow;
    } on _FailedCount {
      await _releaseIfUnsaved(data, () => find('$code$year$number'));
      rethrow;
    }
  }

  // Unlocks the local count once the server is known not to hold it. Otherwise
  // the reference stays, and the next attempt looks the document up again.
  Future<void> _releaseIfUnsaved(
      Map<String, dynamic> data, Future<RaporKayit?> Function() find,
      {bool checkServer = true}) async {
    if (checkServer) {
      try {
        if (await find() != null) return;
      } catch (_) {
        return;
      }
    }
    data.remove('sendAttempted');
    data.remove('number');
  }

  bool _sameItem(StokSayimKalemi a, StokSayimKalemi b) =>
      a.stockId == b.stockId &&
      a.unitId == b.unitId &&
      a.variantId == b.variantId &&
      a.addressId == b.addressId &&
      a.depotId == b.depotId &&
      a.projectId == b.projectId &&
      a.description == b.description;

  bool _sameLines(List<StokSayimKalemi> saved, List<StokSayimKalemi> expected) {
    List<String> keys(List<StokSayimKalemi> rows) => rows
        .map((row) => jsonEncode(row.toApi(row.quantity)..remove('Id')))
        .toList()
      ..sort();
    return jsonEncode(keys(saved)) == jsonEncode(keys(expected));
  }

  Future<RaporKayit> document(String id) async {
    final doc =
        (await visibleDocuments()).where((r) => r.s('Id') == id).firstOrNull;
    if (doc == null) {
      throw const _RejectedCount('Sayım bulunamadı veya erişim izniniz yok.');
    }
    return doc;
  }

  Future<void> manage(String id, CountAction action) async {
    _checkSession();
    AuthorizationSession.instance.require(115, action.access);
    final doc = await document(id);
    if (!action.allows(doc)) {
      throw const _RejectedCount(
          'Belge durumu değişti. Sayımı yeniden kontrol edin.');
    }
    await _request(action.path(id), method: action.method);
  }

  Future<void> _checkDraft(
      String id, Access access, StokSayimKalemi line) async {
    _checkSession();
    AuthorizationSession.instance.require(115, access);
    final doc = await document(id);
    if (doc.i('Belgedurum') != 0 || doc.i('Sayimdurum') != 1) {
      throw const _RejectedCount(
          'Yalnızca aktif taslakların kalemleri değiştirilebilir.');
    }
    if (access == Access.create) {
      if (line.id != null || line.depotId <= 0 || line.projectId <= 0) {
        throw const _RejectedCount('Kalemin depo ve projesini seçin.');
      }
    } else {
      final current =
          (await lines(id)).where((r) => r.id == line.id).firstOrNull;
      if (line.id == null ||
          current == null ||
          !_sameLines([current], [line])) {
        throw const _RejectedCount(
            'Kalem değişti veya silindi. Güncel sayımı kontrol edin.');
      }
    }
  }

  Future<void> saveLine(String id, StokSayimKalemi line,
      {StokSayimKalemi? original}) async {
    if (!line.quantity.isFinite ||
        line.quantity <= 0 ||
        line.unitId <= 0 ||
        line.id != original?.id) {
      throw const _RejectedCount('Kalem bilgilerini kontrol edin.');
    }
    await _checkDraft(
        id, original == null ? Access.create : Access.update, original ?? line);
    if (original == null) {
      await _request('Stoksayimhareket/SaveSingle',
          method: 'POST',
          body: {'Stoksayimid': id, ...line.toApi(line.quantity)});
    } else {
      await _request('Stoksayimhareket/UpdateSingle',
          method: 'PUT', body: line.toApi(line.quantity));
    }
  }

  Future<void> deleteLine(String id, StokSayimKalemi line) async {
    await _checkDraft(id, Access.delete, line);
    await _request('Stoksayimhareket/RemoveSingle/${line.id}',
        method: 'DELETE');
  }
}

class StokSayimKalemi {
  final int? id;
  final int stockId;
  final int unitId;
  final int depotId;
  final int projectId;
  final String? addressId;
  final int? variantId;
  final String label;
  final String unit;
  final String? description;
  final double quantity;
  final String? barcode;

  /// Yalnızca gösterim için; sunucuya kimlikler gönderilir.
  final String? depotName, projectName;

  StokSayimKalemi copy(
          {required double quantity, int? unitId, int? variantId}) =>
      StokSayimKalemi(
          id: id,
          stockId: stockId,
          unitId: unitId ?? this.unitId,
          depotId: depotId,
          projectId: projectId,
          addressId: addressId,
          variantId: variantId ?? this.variantId,
          label: label,
          unit: unit,
          description: description,
          barcode: barcode,
          depotName: depotName,
          projectName: projectName,
          quantity: quantity);

  Map<String, Object?> toLocal() => {
        ...toApi(quantity),
        'label': label,
        'unit': unit,
        'barcode': barcode,
        'depotName': depotName,
        'projectName': projectName,
      };

  static List<StokSayimKalemi> restore(Map<String, dynamic> data) => [
        for (final row in (data['lines'] as List).cast<Map<String, dynamic>>())
          StokSayimKalemi.fromApi(RaporKayit(row), local: true),
      ];

  const StokSayimKalemi({
    this.id,
    this.barcode,
    this.depotName,
    this.projectName,
    required this.stockId,
    required this.unitId,
    required this.depotId,
    required this.projectId,
    this.addressId,
    this.variantId,
    required this.label,
    required this.unit,
    this.description,
    required this.quantity,
  });

  factory StokSayimKalemi.fromApi(RaporKayit row, {bool local = false}) {
    final stock = RaporKayit((row.ham('Stok') as Map<String, dynamic>?) ?? {});
    final unit = RaporKayit((row.ham('Olcubr') as Map<String, dynamic>?) ?? {});
    final variant = RaporKayit(
        (row.ham('Stokozelliksabit') as Map<String, dynamic>?) ?? {});
    final address =
        RaporKayit((row.ham('Depoadres') as Map<String, dynamic>?) ?? {});
    final depot = row.ham('Depo');
    final project = row.ham('Proje');
    final label = [
      stock.s('Kod'),
      stock.s('Ad'),
      variant.s('Ad'),
      address.s('Kod')
    ].where((text) => text.isNotEmpty).join(' · ');
    return StokSayimKalemi(
      id: row.i('Id'),
      stockId: row.i('Stokid')!,
      unitId: row.i('Olcubrid')!,
      depotId: row.i('Depoid')!,
      projectId: row.i('Projeid')!,
      addressId: row.ham('Depoadresid') as String?,
      variantId: row.i('Stokozelliksabitid'),
      barcode: local ? row.ham('barcode') as String? : null,
      depotName: local
          ? row.ham('depotName') as String?
          : depot is Map
              ? depot['Ad'] as String?
              : null,
      projectName: local
          ? row.ham('projectName') as String?
          : project is Map
              ? project['Ad'] as String?
              : null,
      label: local
          ? row.s('label')
          : label.isEmpty
              ? 'Stok ${row.i('Stokid')}'
              : label,
      unit: local ? row.s('unit') : unit.s('Kod', unit.s('Ad')),
      description: row.ham('Aciklama') as String?,
      quantity: row.d('Miktar'),
    );
  }

  Map<String, Object?> toApi(double amount) => {
        if (id != null) 'Id': id,
        'Stokid': stockId,
        'Olcubrid': unitId,
        'Depoid': depotId,
        'Projeid': projectId,
        'Depoadresid': addressId,
        'Stokozelliksabitid': variantId,
        'Aciklama': description,
        'Miktar': amount,
      };
}
