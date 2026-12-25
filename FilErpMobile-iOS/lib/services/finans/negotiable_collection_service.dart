import 'dart:convert';

import '../../config/api_config.dart';
import '../../helpers/belge_turu_couples.dart';
import '../../helpers/response.dart';
import '../../models/entities/finans/tahsilat/tahsilat_dto.dart';
import '../../models/entities/yonetim/belge_seri_dto.dart';
import '../auth/authorization_session.dart';
import '../auth/authorized_http.dart' as http;
import '../auth/operation_visibility.dart';
import '../cache/document_lookup_service.dart';
import '../offline/offline_service.dart';
import 'tahsilat_service.dart';

enum NegotiableCollection {
  cheque('Cekalinantahsil', 1007, BelgeTuruCouples.cekBordroMusteriTahsil,
      'Çek Tahsilatı',
      isCheque: true),
  portfolioCheque('Cekalinanportfoydentahsil', 1011,
      BelgeTuruCouples.cekBordroMusteriPortfoy, 'Portföyden Çek Tahsilatı',
      isCheque: true, portfolio: true),
  note('Senetalinantahsil', 1017, BelgeTuruCouples.senetBordroMusteriTahsil,
      'Senet Tahsilatı'),
  portfolioNote('Senetalinanportfoydentahsil', 1020,
      BelgeTuruCouples.senetBordroMusteriPortfoy, 'Portföyden Senet Tahsilatı',
      portfolio: true);

  const NegotiableCollection(
      this.endpoint, this.module, this.documentType, this.label,
      {this.isCheque = false, this.portfolio = false});

  final String endpoint;
  final int module;
  final int documentType;
  final String label;
  final bool isCheque;
  final bool portfolio;

  String get lineField => '${endpoint}hareket';
  String get headerIdField => '${endpoint}id';
  String get instrumentField =>
      isCheque ? 'Cekalinanhareket' : 'Senetalinanhareket';
  String get instrumentIdField => '${instrumentField}id';
}

class NegotiableCollectionService {
  const NegotiableCollectionService(this.kind);

  static const queueType = 'negotiable_collection';
  final NegotiableCollection kind;
  OfflineService get _offline => OfflineService.instance;

  static Future<void> prepare(String token) async {
    final auth = AuthorizationSession.instance;
    final kinds = NegotiableCollection.values
        .where((kind) => auth.can(kind.module, Access.create))
        .toList();
    if (kinds.isEmpty || OfflineService.instance.useOfflineData) return;
    final scope = auth.cacheScope;
    Future<T?> load<T>(Future<T> Function() action) async {
      try {
        return await action();
      } catch (_) {
        return null;
      }
    }

    final payment = TahsilatService();
    final banks = await load(() => payment.bankAccounts(token));
    if (kinds.any((kind) => kind.portfolio)) {
      await load(() => payment.cashRegisters(token));
    }
    for (final kind in kinds) {
      if (auth.cacheScope != scope || auth.activeToken != token) return;
      final service = NegotiableCollectionService(kind);
      await load(() => service.series(token));
      final bankIds = <int?>{
        if (kind.portfolio) null
        else if (banks != null)
          for (final bank in banks)
            if (bank.Bankaid != null) bank.Bankaid,
      };
      for (final bankId in bankIds) {
        if (auth.cacheScope != scope ||
            auth.activeToken != token ||
            OfflineService.instance.useOfflineData) return;
        await load(() => service.available(token, bankId));
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
    }
  }

  Future<List<BelgeSeriDto>> series(String token, {bool online = false}) =>
      DocumentLookupService.get(
        token,
        'Belgeseri/AllWithoutAuthByBelgeTuru/${kind.documentType}',
        BelgeSeriDto.fromJson,
        offline: !online && _offline.useOfflineData,
        allowStale: !online,
      );

  Future<List<Map<String, dynamic>>> available(
      String token, int? bankId) async {
    final rows = await DocumentLookupService.get(
      token,
      '${kind.instrumentField}/Filter',
      (row) => row,
      offline: _offline.useOfflineData,
      filter: {
        'Evrakdurum': kind.portfolio ? [1, 6] : [1],
        'Evrakyeri': kind.portfolio ? [1] : [2, 3],
        if (!kind.portfolio && bankId != null) 'Cirobankaid': bankId,
      },
    );
    final visibility = await OperationVisibility.load(token);
    final reserved = {
      for (final item in _offline.getLocalDocuments(queueType))
        if (_reserved(item))
          for (final line in item.payload['lines'] as List)
            if (line[kind.instrumentIdField] case final String id) id,
    };
    return visibility
        .documents(rows)
        .where((row) => row['Id'] is String && !reserved.contains(row['Id']))
        .toList();
  }

  bool _reserved(OfflineQueueItem item) =>
      item.status == 'pending' ||
      item.payload['sendAttempted'] == true ||
      item.payload['serverId'] != null;

  List<OfflineQueueItem> get pendingItems => _offline
      .getLocalDocuments(queueType)
      .where((item) => item.payload['kind'] == kind.name)
      .toList();

  Future<void> save(
      Map<String, dynamic> header, List<Map<String, dynamic>> lines) async {
    AuthorizationSession.instance.require(kind.module, Access.create);
    final ids = lines.map((line) => line[kind.instrumentIdField]).toSet();
    if (lines.isEmpty || ids.length != lines.length || ids.contains(null)) {
      throw StateError('Bordroya geçerli çek veya senet kalemi ekleyiniz.');
    }
    for (final item in _offline.getLocalDocuments(queueType).where(_reserved)) {
      if ((item.payload['lines'] as List)
          .any((line) => ids.contains(line[kind.instrumentIdField]))) {
        throw StateError('Seçilen evraklardan biri zaten gönderim bekliyor.');
      }
    }
    await _offline.enqueue(queueType, {
      'kind': kind.name,
      'header': header,
      'lines': lines,
    });
  }

  Future<List<Map<String, dynamic>>> remoteRows(String token) async {
    final rows = await DocumentLookupService.get(
        token, kind.endpoint, (row) => row,
        offline: _offline.useOfflineData);
    final visibility = await OperationVisibility.load(token);
    return visibility.documents(rows).toList();
  }

  Map<String, dynamic> localRow(OfflineQueueItem item) => {
        ...Map<String, dynamic>.from(item.payload['header'] as Map),
        'Id': 'local:${item.localId}',
        kind.lineField: item.payload['lines'],
      };

  Future<List<Map<String, dynamic>>> list(String token) async {
    final remote = await remoteRows(token);
    final local = pendingItems;
    final pendingServerIds =
        local.map((item) => item.payload['serverId']).whereType<String>();
    return [
      ...local.map(localRow),
      ...remote.where((row) => !pendingServerIds.contains(row['Id'])),
    ];
  }

  Future<List<TahsilatDto>> report(String token, DateTime start, DateTime end,
      {int? salespersonId, bool allowUnassigned = false}) async {
    final first = DateTime(start.year, start.month, start.day);
    final last = DateTime(end.year, end.month, end.day + 1);
    final auth = AuthorizationSession.instance;
    var remote = const <Map<String, dynamic>>[];
    if (auth.can(kind.module, Access.read)) {
      try {
        remote = await remoteRows(token);
      } catch (_) {
        if (pendingItems.isEmpty) rethrow;
      }
    }
    final result = <TahsilatDto>[];
    final postedIds = remote
        .where((row) => row['Belgedurum'] == 1)
        .map((row) => row['Id'])
        .whereType<String>()
        .toSet();
    for (final summary in [
      ...remote.where((row) => row['Belgedurum'] == 1),
      ...pendingItems
          .where((item) =>
              item.status == 'pending' &&
              !postedIds.contains(item.payload['serverId']))
          .map(localRow),
    ]) {
      final date = DateTime.tryParse('${summary['Tarih']}');
      if (date == null || date.isBefore(first) || !date.isBefore(last))
        continue;
      var row = summary;
      final id = summary['Id'];
      if (kind.portfolio &&
          salespersonId != null &&
          summary['Belgedurum'] == 1 &&
          id is String) {
        try {
          final details = await DocumentLookupService.get(
              token, '${kind.endpoint}/${kind.endpoint}Full/$id', (row) => row,
              offline: _offline.useOfflineData, single: true);
          row = details.firstOrNull ?? summary;
        } catch (_) {
          continue;
        }
      }
      final lines = (row[kind.lineField] as List? ?? const []).whereType<Map>();
      double total = 0;
      for (final line in lines) {
        final instrument = line[kind.instrumentField] as Map?;
        if (instrument == null && salespersonId != null) continue;
        final owner = instrument?['Plasiyerid'];
        if (salespersonId != null &&
            owner != salespersonId &&
            !(owner == null && allowUnassigned)) continue;
        final amount = (line['Tutar'] as num?)?.toDouble();
        final fee = line['Masraficindenmi'] == true
            ? (line['Masraf'] as num?)?.toDouble() ?? 0
            : 0.0;
        final currency = (instrument?['Dovizid'] as num?)?.toInt() ?? 1;
        final fx = (instrument?['Doviztutar'] as num?)?.toDouble();
        final rate = (line['Kur'] as num?)?.toDouble();
        final faceValue = (instrument?['Tutar'] as num?)?.toDouble() ?? 0;
        total += (amount ??
                (currency > 1 && fx != null && rate != null
                    ? fx * rate
                    : faceValue)) -
            fee;
      }
      if (total != 0) {
        result.add(TahsilatDto(
          Id: row['Id']?.toString(),
          Tarih: date,
          Belgeserino: row['Belgeserino']?.toString(),
          Tahsilattutari: total,
          Tip: kind.isCheque ? 4 : 5,
        ));
      }
    }
    return result;
  }

  Future<void> send(String token, OfflineQueueItem item,
      Future<void> Function() checkpoint) async {
    final payload = item.payload;
    if (payload['sendAttempted'] == true) {
      throw StateError(TahsilatService.confirmationRequired);
    }
    final auth = AuthorizationSession.instance;
    final rawHeader = Map<String, dynamic>.from(payload['header'] as Map);
    final lines = (payload['lines'] as List).cast<Map>();
    if (lines.isEmpty) throw StateError('Bordroya en az bir kalem ekleyiniz.');
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token'
    };

    Uri endpoint(String path) => Uri.parse('${ApiConfig.baseUrl}/$path');
    Future<dynamic> request(String method, String path,
        {Map<String, dynamic>? body}) async {
      if (auth.cacheScope != item.ownerScope) throw const YetkiHatasi();
      final uri = endpoint(path);
      http.checkRequest(method, uri, headers: headers);
      if (method != 'GET') {
        payload['sendAttempted'] = true;
        await checkpoint();
      }
      try {
        final response = await (switch (method) {
          'GET' => http.get(uri, headers: headers),
          'PUT' => http.put(uri, headers: headers),
          _ => http.post(uri, headers: headers, body: jsonEncode(body)),
        })
            .timeout(const Duration(seconds: 15));
        if (![200, 201, 204].contains(response.statusCode)) {
          final error = TahsilatRequestError(
              response.statusCode, parseApiError(response));
          if (error.rejected || method == 'GET')
            payload.remove('sendAttempted');
          throw error;
        }
        if (response.bodyBytes.isEmpty) return null;
        return jsonDecode(utf8.decode(response.bodyBytes))['Data'];
      } on YetkiHatasi {
        payload.remove('sendAttempted');
        rethrow;
      } catch (error) {
        if (payload['sendAttempted'] == true) {
          throw StateError(TahsilatService.confirmationRequired);
        }
        rethrow;
      }
    }

    var serverId = payload['serverId'] as String?;
    if (serverId == null) {
      var seriesCode = (rawHeader['Belgeseri'] as String?)?.trim() ?? '';
      if (seriesCode.isEmpty) {
        final options = await series(token, online: true);
        seriesCode = options
            .map((row) => row.seri?.trim() ?? '')
            .firstWhere((row) => row.isNotEmpty, orElse: () => '');
      }
      if (seriesCode.isEmpty)
        throw StateError('Bordro belge serisi bulunamadı.');
      final year = rawHeader['Belgeyil'] as int? ?? item.createdAt.year;
      final number = await request('GET',
          '${kind.endpoint}/GetNew${kind.endpoint}No/${Uri.encodeComponent(seriesCode)}/$year');
      if (number is! String || number.trim().isEmpty) {
        throw StateError('Bordro belge numarası alınamadı.');
      }
      final body = {
        ...rawHeader,
        'Belgeseri': seriesCode,
        'Belgeyil': year,
        'Belgeno': number,
        'Belgeserino': '$seriesCode$year$number',
        if (!kind.portfolio)
          kind.lineField: [
            for (final line in lines) _apiLine(line),
          ],
      };
      final saved = await request('POST',
          '${kind.endpoint}/${kind.portfolio ? 'SaveSingle' : 'SaveWithItems'}',
          body: body);
      final id = saved is Map ? saved['Id'] : saved;
      if (id is! String || id.isEmpty) {
        throw StateError(TahsilatService.confirmationRequired);
      }
      serverId = id;
      payload['serverId'] = id;
      payload.remove('sendAttempted');
      await checkpoint();
    }
    if (kind.portfolio) {
      for (var i = payload['nextLine'] as int? ?? 0; i < lines.length; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
        await request('POST', '${kind.lineField}/SaveSingle', body: {
          ..._apiLine(lines[i]),
          kind.headerIdField: serverId,
        });
        payload['nextLine'] = i + 1;
        payload.remove('sendAttempted');
        await checkpoint();
      }
    }
    await request('PUT', '${kind.endpoint}/Complete/$serverId');
    payload.remove('sendAttempted');
  }

  Map<String, dynamic> _apiLine(Map line) => Map<String, dynamic>.from(line)
    ..remove(kind.instrumentField)
    ..remove(kind.headerIdField);
}
