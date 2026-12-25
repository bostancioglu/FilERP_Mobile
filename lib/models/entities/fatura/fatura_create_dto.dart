import 'fatura_hareket_create_dto.dart';

class FaturaCreateDto {
  int? cariid;
  int? cariadresid;
  int? plasiyerid;
  int? dovizid;
  int? projeid;
  int? subeid;
  int? referansid;

  String? belgeserino;
  int? belgeyil;
  String? belgeseri;
  String? belgeno;
  String? gibbelgeno;

  DateTime? tarih;
  DateTime? fiilitarih;
  DateTime? teslimtarihi;
  DateTime? tahsilattarihi;
  DateTime? vadetarihi;
  int? vadegunu;

  int? belgetipi;
  int? ithalatihracattipi;
  bool? bformu;
  int? odemesekli;
  bool? kdvdahil;
  DateTime? doviztarih;
  double? kur;
  int? belgeturu;
  int? kayityeri;

  double? geneliskontooran;
  double? geneliskontotutar;
  double? dovizgeneliskontotutar;

  double? bruttutar;
  double? iskontotutar;
  double? malfazlasitutar;
  double? aratoplam;
  double? aratoplam2;

  double? kdv1matrah;
  double? kdv2matrah;
  double? kdv3matrah;
  double? kdv4matrah;

  double? kdv1tutar;
  double? kdv2tutar;
  double? kdv3tutar;
  double? kdv4tutar;

  double? kdvaratoplam;
  double? tevkifatmatrah;
  double? tevkifattutar;
  double? kdvtoplam;
  double? geneltoplam;
  double? doviztoplam;

  int? ebelgetip;
  String? aciklama;

  int? odemekodu;
  String? odemenotu;

  String? aciklama1;
  String? aciklama2;
  String? aciklama3;
  String? aciklama4;
  String? aciklama5;
  String? aciklama6;
  String? aciklama7;
  String? aciklama8;
  String? aciklama9;
  String? aciklama10;
  String? aciklama11;
  String? aciklama12;
  String? aciklama13;
  String? aciklama14;
  String? aciklama15;
  String? aciklama16;
  String? aciklama17;
  String? aciklama18;
  String? aciklama19;
  String? aciklama20;

  List<FaturaHareketCreateDto> faturahareket;

  FaturaCreateDto({List<FaturaHareketCreateDto>? faturahareket})
      : faturahareket = faturahareket ?? [];

  factory FaturaCreateDto.fromDraftJson(Map<String, dynamic> json) {
    final f = FaturaCreateDto();
    f.cariid = (json['cariid'] as num?)?.toInt();
    f.cariadresid = (json['cariadresid'] as num?)?.toInt();
    f.plasiyerid = (json['plasiyerid'] as num?)?.toInt();
    f.dovizid = (json['dovizid'] as num?)?.toInt();
    f.projeid = (json['projeid'] as num?)?.toInt();
    f.subeid = (json['subeid'] as num?)?.toInt();
    f.referansid = (json['referansid'] as num?)?.toInt();
    f.belgeserino = json['belgeserino'] as String?;
    f.belgeyil = (json['belgeyil'] as num?)?.toInt();
    f.belgeseri = json['belgeseri'] as String?;
    f.belgeno = json['belgeno'] as String?;
    f.gibbelgeno = json['gibbelgeno'] as String?;
    f.tarih = DateTime.tryParse(json['tarih'] as String? ?? '');
    f.fiilitarih = DateTime.tryParse(json['fiilitarih'] as String? ?? '');
    f.teslimtarihi = DateTime.tryParse(json['teslimtarihi'] as String? ?? '');
    f.tahsilattarihi =
        DateTime.tryParse(json['tahsilattarihi'] as String? ?? '');
    f.vadetarihi = DateTime.tryParse(json['vadetarihi'] as String? ?? '');
    f.vadegunu = (json['vadegunu'] as num?)?.toInt();
    f.belgetipi = (json['belgetipi'] as num?)?.toInt();
    f.ithalatihracattipi = (json['ithalatihracattipi'] as num?)?.toInt();
    f.bformu = json['bformu'] as bool?;
    f.odemesekli = (json['odemesekli'] as num?)?.toInt();
    f.kdvdahil = json['kdvdahil'] as bool?;
    f.doviztarih = DateTime.tryParse(json['doviztarih'] as String? ?? '');
    f.kur = (json['kur'] as num?)?.toDouble();
    f.belgeturu = (json['belgeturu'] as num?)?.toInt();
    f.kayityeri = (json['kayityeri'] as num?)?.toInt();
    f.geneliskontooran = (json['geneliskontooran'] as num?)?.toDouble();
    f.geneliskontotutar = (json['geneliskontotutar'] as num?)?.toDouble();
    f.dovizgeneliskontotutar =
        (json['dovizgeneliskontotutar'] as num?)?.toDouble();
    f.bruttutar = (json['bruttutar'] as num?)?.toDouble();
    f.iskontotutar = (json['iskontotutar'] as num?)?.toDouble();
    f.malfazlasitutar = (json['malfazlasitutar'] as num?)?.toDouble();
    f.aratoplam = (json['aratoplam'] as num?)?.toDouble();
    f.aratoplam2 = (json['aratoplam2'] as num?)?.toDouble();
    f.kdv1matrah = (json['kdv1matrah'] as num?)?.toDouble();
    f.kdv2matrah = (json['kdv2matrah'] as num?)?.toDouble();
    f.kdv3matrah = (json['kdv3matrah'] as num?)?.toDouble();
    f.kdv4matrah = (json['kdv4matrah'] as num?)?.toDouble();
    f.kdv1tutar = (json['kdv1tutar'] as num?)?.toDouble();
    f.kdv2tutar = (json['kdv2tutar'] as num?)?.toDouble();
    f.kdv3tutar = (json['kdv3tutar'] as num?)?.toDouble();
    f.kdv4tutar = (json['kdv4tutar'] as num?)?.toDouble();
    f.kdvaratoplam = (json['kdvaratoplam'] as num?)?.toDouble();
    f.tevkifatmatrah = (json['tevkifatmatrah'] as num?)?.toDouble();
    f.tevkifattutar = (json['tevkifattutar'] as num?)?.toDouble();
    f.kdvtoplam = (json['kdvtoplam'] as num?)?.toDouble();
    f.geneltoplam = (json['geneltoplam'] as num?)?.toDouble();
    f.doviztoplam = (json['doviztoplam'] as num?)?.toDouble();
    f.ebelgetip = (json['ebelgetip'] as num?)?.toInt();
    f.aciklama = json['aciklama'] as String?;
    f.odemekodu = (json['odemekodu'] as num?)?.toInt();
    f.odemenotu = json['odemenotu'] as String?;
    f.aciklama1 = json['aciklama1'] as String?;
    f.aciklama2 = json['aciklama2'] as String?;
    f.aciklama3 = json['aciklama3'] as String?;
    f.aciklama4 = json['aciklama4'] as String?;
    f.aciklama5 = json['aciklama5'] as String?;
    f.aciklama6 = json['aciklama6'] as String?;
    f.aciklama7 = json['aciklama7'] as String?;
    f.aciklama8 = json['aciklama8'] as String?;
    f.aciklama9 = json['aciklama9'] as String?;
    f.aciklama10 = json['aciklama10'] as String?;
    f.aciklama11 = json['aciklama11'] as String?;
    f.aciklama12 = json['aciklama12'] as String?;
    f.aciklama13 = json['aciklama13'] as String?;
    f.aciklama14 = json['aciklama14'] as String?;
    f.aciklama15 = json['aciklama15'] as String?;
    f.aciklama16 = json['aciklama16'] as String?;
    f.aciklama17 = json['aciklama17'] as String?;
    f.aciklama18 = json['aciklama18'] as String?;
    f.aciklama19 = json['aciklama19'] as String?;
    f.aciklama20 = json['aciklama20'] as String?;
    return f;
  }

  /// Mevcut faturayı düzenleme için forma yükler
  static FaturaCreateDto fromFaturaDto(dynamic dto) {
    final f = FaturaCreateDto();
    f.cariid = dto.cariid;
    f.cariadresid = dto.cariadresid;
    f.plasiyerid = dto.plasiyerid;
    f.dovizid = dto.dovizid;
    f.projeid = dto.projeid;
    f.subeid = dto.subeid;
    f.referansid = dto.referansid;
    f.belgeyil = dto.belgeyil;
    f.belgeseri = dto.belgeseri;
    f.belgeno = dto.belgeno;
    f.gibbelgeno = dto.gibbelgeno;
    f.tarih = dto.tarih;
    f.fiilitarih = dto.fiilitarih;
    f.teslimtarihi = dto.teslimtarihi;
    f.tahsilattarihi = dto.tahsilattarihi;
    f.vadetarihi = dto.vadetarihi;
    f.vadegunu = dto.vadegunu;
    f.belgetipi = dto.belgetipi;
    f.ithalatihracattipi = dto.ithalatihracattipi;
    f.odemesekli = dto.odemesekli;
    f.kdvdahil = dto.kdvdahil;
    f.doviztarih = dto.doviztarih;
    f.kur = dto.kur;
    f.belgeturu = dto.belgeturu;
    f.geneliskontooran = dto.geneliskontooran;
    f.geneliskontotutar = dto.geneliskontotutar;
    f.dovizgeneliskontotutar = dto.dovizgeneliskontotutar;
    f.bruttutar = dto.bruttutar;
    f.iskontotutar = dto.iskontotutar;
    f.malfazlasitutar = dto.malfazlasitutar;
    f.aratoplam = dto.aratoplam;
    f.kdvtoplam = dto.kdvtoplam;
    f.geneltoplam = dto.geneltoplam;
    f.aciklama = dto.aciklama;
    f.kayityeri = dto.kayityeri;
    return f;
  }

  Map<String, dynamic> toJson() => {
        "cariid": cariid,
        "cariadresid": cariadresid,
        "plasiyerid": plasiyerid,
        "dovizid": dovizid,
        "projeid": projeid,
        "subeid": subeid,
        "referansid": referansid,
        "belgeserino": belgeserino,
        "belgeyil": belgeyil,
        "belgeseri": belgeseri,
        "belgeno": belgeno,
        "gibbelgeno": gibbelgeno,
        "tarih": tarih?.toIso8601String(),
        "fiilitarih": fiilitarih?.toIso8601String(),
        "teslimtarihi": teslimtarihi?.toIso8601String(),
        "tahsilattarihi": tahsilattarihi?.toIso8601String(),
        "vadetarihi": vadetarihi?.toIso8601String(),
        "vadegunu": vadegunu,
        "belgetipi": belgetipi,
        "ithalatihracattipi": ithalatihracattipi,
        "bformu": bformu,
        "odemesekli": odemesekli,
        "kdvdahil": kdvdahil,
        "doviztarih": doviztarih?.toIso8601String(),
        "kur": kur,
        "belgeturu": belgeturu,
        "geneliskontooran": geneliskontooran,
        "geneliskontotutar": geneliskontotutar,
        "dovizgeneliskontotutar": dovizgeneliskontotutar,
        "bruttutar": bruttutar,
        "iskontotutar": iskontotutar,
        "malfazlasitutar": malfazlasitutar,
        "aratoplam": aratoplam,
        "aratoplam2": aratoplam2,
        "kdv1matrah": kdv1matrah,
        "kdv2matrah": kdv2matrah,
        "kdv3matrah": kdv3matrah,
        "kdv4matrah": kdv4matrah,
        "kdv1tutar": kdv1tutar,
        "kdv2tutar": kdv2tutar,
        "kdv3tutar": kdv3tutar,
        "kdv4tutar": kdv4tutar,
        "kdvaratoplam": kdvaratoplam,
        "tevkifatmatrah": tevkifatmatrah,
        "tevkifattutar": tevkifattutar,
        "kdvtoplam": kdvtoplam,
        "geneltoplam": geneltoplam,
        "doviztoplam": doviztoplam,
        "ebelgetip": ebelgetip,
        "aciklama": aciklama,
        "odemekodu": odemekodu,
        "odemenotu": odemenotu,
        "aciklama1": aciklama1,
        "aciklama2": aciklama2,
        "aciklama3": aciklama3,
        "aciklama4": aciklama4,
        "aciklama5": aciklama5,
        "aciklama6": aciklama6,
        "aciklama7": aciklama7,
        "aciklama8": aciklama8,
        "aciklama9": aciklama9,
        "aciklama10": aciklama10,
        "aciklama11": aciklama11,
        "aciklama12": aciklama12,
        "aciklama13": aciklama13,
        "aciklama14": aciklama14,
        "aciklama15": aciklama15,
        "aciklama16": aciklama16,
        "aciklama17": aciklama17,
        "aciklama18": aciklama18,
        "aciklama19": aciklama19,
        "aciklama20": aciklama20,
        "kayityeri": 2,
        "faturahareket": faturahareket.map((e) => e.toJson()).toList(),
      };
}
