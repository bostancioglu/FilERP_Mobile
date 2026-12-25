import '../../helpers/belge_turu_couples.dart';
import '../../models/entities/finans/tahsilat/tahsilat_dto.dart';
import '../finans/tahsilat_service.dart';
import '../finans/negotiable_collection_service.dart';
import '../auth/operation_visibility.dart';
import '../auth/authorization_session.dart';
import '../offline/offline_service.dart';
import 'rapor_api.dart';

class TahsilatRaporService {
  const TahsilatRaporService();

  Future<List<TahsilatDto>> documents(
    String token, {
    required DateTime start,
    required DateTime end,
    int? salespersonId,
    bool includeUnassigned = false,
  }) async {
    final firstDay = DateTime(start.year, start.month, start.day);
    final afterLastDay = DateTime(end.year, end.month, end.day + 1);
    final service = TahsilatService();
    final offline = OfflineService.instance.useOfflineData;
    final visibility = await OperationVisibility.load(token);
    var documents = <TahsilatDto>[];
    try {
      documents = (await service.cachedList(token))
          .where((row) => visibility.allowsOwner(row.Kayityapankulid))
          .toList();
    } catch (_) {
      if (!offline) {
        try {
          final rows = await RaporApi.post(
            'VW_Carihareket/Filter',
            RaporApi.filtre(
              tarih1: start,
              tarih2: end,
              plasiyerid: salespersonId,
            ),
          );
          documents = [
            for (final row in rows)
              if (row.i('belgeturu') == BelgeTuruCouples.tahsilat)
                TahsilatDto(
                  Id: row.s('belgeid'),
                  Cariid: row.i('cariid'),
                  CariAd: row.s('cariisim'),
                  Tarih: row.t('tarih'),
                  Tahsilattutari: row.d('alacaktutar'),
                  Plasiyerid: row.i('plasiyerid') ?? salespersonId,
                  Islembelgeid: row.ham('ekid')?.toString(),
                  Belgeno: row.s('belgeno'),
                ),
          ];
        } catch (_) {
          if (service.queuedItems().isEmpty &&
              !NegotiableCollection.values.any((kind) =>
                  AuthorizationSession.instance.can(kind.module, Access.read)))
            rethrow;
        }
      }
    }
    final queued = service.queuedItems();
    final pending = {
      for (final entry in queued.entries)
        if (entry.value.status == 'pending' &&
            (entry.value.payload['update'] != true ||
                visibility.allowsOwner(OperationVisibility.ownerId(
                    entry.value.payload['record'] as Map))))
          entry.key: service.queuedRecord(entry.key, entry.value)
    };
    final regular = [
      ...documents.where((row) => !pending.containsKey(row.Id)),
      ...pending.values,
    ].where((document) {
      final date = document.Tarih;
      final owner = document.Plasiyerid;
      return date != null &&
          !date.isBefore(firstDay) &&
          date.isBefore(afterLastDay) &&
          (salespersonId == null ||
              owner == salespersonId ||
              (owner == null && includeUnassigned));
    }).toList();
    final negotiable = await Future.wait([
      for (final kind in NegotiableCollection.values)
        NegotiableCollectionService(kind)
            .report(token, start, end,
                salespersonId: salespersonId,
                allowUnassigned: includeUnassigned)
            .catchError((Object _) => <TahsilatDto>[]),
    ]);
    return [...regular, ...negotiable.expand((rows) => rows)];
  }

  Future<List<RaporKayit>> cashMovements({
    required DateTime start,
    required DateTime end,
    int? salespersonId,
  }) =>
      OfflineService.instance.useOfflineData
          ? Future.value(const <RaporKayit>[])
          : RaporApi.post(
              'VW_Finanskasahareket/Query',
              RaporApi.filtre(
                  tarih1: start, tarih2: end, plasiyerid: salespersonId),
            );

  static bool isCashCollection(RaporKayit row,
      {bool includeDocuments = false}) {
    if (row.i('giriscikis') != 1) return false;
    if (row.i('belgeturu') == BelgeTuruCouples.tahsilat) {
      return includeDocuments;
    }
    return row.i('islemtipi') == 1;
  }

  static double cashAmount(RaporKayit row) {
    final amount = row.d('tutar');
    return amount != 0 ? amount : row.d('borctutar');
  }

  static double? total(List<TahsilatDto>? documents, List<RaporKayit>? cash) {
    if (documents == null && cash == null) return null;
    final documentTotal = (documents ?? const <TahsilatDto>[]).fold<double>(
        0, (sum, document) => sum + (document.Tahsilattutari ?? 0));
    return (cash ?? const <RaporKayit>[])
        .where(
            (row) => isCashCollection(row, includeDocuments: documents == null))
        .fold<double>(documentTotal, (sum, row) => sum + cashAmount(row));
  }
}
