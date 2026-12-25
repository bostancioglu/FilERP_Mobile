import '../helper/doviz_dto.dart';
import '../../../helpers/number_format_helper.dart';

class StokfiyatDto {
  int? Id;
  int? Stokid;
  double? Alisfiyat;
  double? Satisfiyat;
  double? Minimumsatisfiyati;
  double? Maksimumsatisfiyati;
  double? Karyuzde;
  double? Maliyet;
  int? Dovizid;
  String? Aciklama;
  int? Sira;

  DovizDto? Doviz;

  StokfiyatDto({
    this.Id,
    this.Stokid,
    this.Alisfiyat,
    this.Satisfiyat,
    this.Minimumsatisfiyati,
    this.Maksimumsatisfiyati,
    this.Karyuzde,
    this.Maliyet,
    this.Dovizid,
    this.Aciklama,
    this.Sira,
    this.Doviz,
  });

  factory StokfiyatDto.fromJson(Map<String, dynamic> json) {
    return StokfiyatDto(
      Id: json['Id'],
      Stokid: json['Stokid'],
      Alisfiyat: (json['Alisfiyat'] as num?)?.toDouble(),
      Satisfiyat: (json['Satisfiyat'] as num?)?.toDouble(),
      Minimumsatisfiyati: (json['Minimumsatisfiyati'] as num?)?.toDouble(),
      Maksimumsatisfiyati: (json['Maksimumsatisfiyati'] as num?)?.toDouble(),
      Karyuzde: (json['Karyuzde'] as num?)?.toDouble(),
      Maliyet: (json['Maliyet'] as num?)?.toDouble(),
      Dovizid: json['Dovizid'],
      Aciklama: json['Aciklama'],
      Sira: json['Sira'],
      Doviz: json['Doviz'] != null ? DovizDto.fromJson(json['Doviz']) : null,
    );
  }

  String? fiyatSiniriHatasi(double fiyat, String paraBirimi) {
    final min = Minimumsatisfiyati;
    final max = Maksimumsatisfiyati;
    if (min != null && min > 0 && fiyat < min) {
      return 'Birim fiyat ${NumberFormatHelper.format(min)} $paraBirimi altında olamaz.';
    }
    if (max != null && max > 0 && fiyat > max) {
      return 'Birim fiyat ${NumberFormatHelper.format(max)} $paraBirimi üzerinde olamaz.';
    }
    return null;
  }

  String fiyatSiniriMetni(String paraBirimi) => [
        if ((Minimumsatisfiyati ?? 0) > 0)
          'Min ${NumberFormatHelper.format(Minimumsatisfiyati)} $paraBirimi',
        if ((Maksimumsatisfiyati ?? 0) > 0)
          'Maks ${NumberFormatHelper.format(Maksimumsatisfiyati)} $paraBirimi',
      ].join('  •  ');

  Map<String, dynamic> toJson() {
    return {
      'Id': Id,
      'Stokid': Stokid,
      'Alisfiyat': Alisfiyat,
      'Satisfiyat': Satisfiyat,
      if (Minimumsatisfiyati != null) 'Minimumsatisfiyati': Minimumsatisfiyati,
      if (Maksimumsatisfiyati != null) 'Maksimumsatisfiyati': Maksimumsatisfiyati,
      'Karyuzde': Karyuzde,
      'Maliyet': Maliyet,
      'Dovizid': Dovizid,
      'Aciklama': Aciklama,
      'Sira': Sira,
      // DovizDto’da toJson yoksa sorun çıkarmasın diye sadece id ile gidiyoruz:
      'Doviz': Doviz == null
          ? null
          : {'Id': Doviz!.Id, 'Ad': Doviz!.Ad, 'Birim': Doviz!.Birim},
    };
  }
}
