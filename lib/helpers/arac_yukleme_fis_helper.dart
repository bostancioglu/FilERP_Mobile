import 'package:flutter/material.dart';

import '../models/entities/depo/dathareket_dto.dart';
import '../models/entities/stok/stok_dto.dart';
import '../models/entities/rapor/stok/stokbakiye_dto.dart';
import '../services/depo/dat/dat_service.dart';
import '../services/yazici/bluetooth_print_service.dart';
import '../services/yazici/thermal_receipt_raster.dart';
import '../services/yazici/yazici_sablon_service.dart';
import '../widgets/fis_onizleme_page.dart';
import 'fis_yazdir_helper.dart';

/// Araç yükleme teslim fişi: önce ekranda gösterilir, "Yazdır" denince yazıcıya gönderilir.
/// Yazıcı uzakta / bağlı değilse fiş ekranda kalır; hata mesajı gösterilir ve tekrar denenebilir.
class AracYuklemeFisHelper {
  const AracYuklemeFisHelper._();

  static String _urunBasligi(String? kod, String? ad) {
    final parcalar = [kod?.trim(), ad?.trim()]
        .whereType<String>()
        .where((parca) => parca.isNotEmpty);
    return parcalar.isEmpty ? '-' : parcalar.join(' - ');
  }

  static String _birimAdi(String? ad, String? kod) {
    final adMetni = ad?.trim() ?? '';
    return adMetni.isNotEmpty ? adMetni : (kod?.trim() ?? '');
  }

  static AracYuklemeSatir fisSatiri(DathareketDto kalem,
      {StokDto? stok, int? barkodAdedi}) {
    stok ??= kalem.stok;
    final miktar = kalem.miktar ?? 0;
    final temelId = stok?.Temelolcubrid ?? stok?.Temelolcubr?.Id;
    final birimId = kalem.olcubrid ?? kalem.olcubr?.Id ?? temelId;
    final birimler = [...?stok?.Stokolcubr]
      ..sort((a, b) => (a.Sira ?? 999).compareTo(b.Sira ?? 999));
    final anaBirim = kalem.olcubr ??
        (birimId == temelId
            ? stok?.Temelolcubr
            : birimler.where((x) => x.Olcubrid == birimId).firstOrNull?.Olcubr);
    final ekBirim = birimler
        .where((x) =>
            x.Olcubrid != null &&
            x.Olcubrid != birimId &&
            (x.Carpim ?? 0) > 0 &&
            _birimAdi(x.Olcubr?.Ad, x.Olcubr?.Kod).isNotEmpty)
        .firstOrNull;
    final temelIkinci = temelId != null &&
        temelId != birimId &&
        _birimAdi(stok?.Temelolcubr?.Ad, stok?.Temelolcubr?.Kod).isNotEmpty;
    final ikinciBirim = temelIkinci ? stok?.Temelolcubr : ekBirim?.Olcubr;
    final ikinciCarpan = temelIkinci ? 1.0 : ekBirim?.Carpim;
    final islemCarpani = kalem.olcubrcarpim;
    final anaCarpan = islemCarpani != null && islemCarpani > 0
        ? islemCarpani
        : birimId == temelId && temelId != null
            ? 1.0
            : stok?.multiplierFor(birimId);
    final kayitliIkinci = kalem.miktar2;
    double? ikinciMiktar;
    if (kayitliIkinci != null && kayitliIkinci.isFinite && kayitliIkinci != 0) {
      ikinciMiktar = kayitliIkinci;
    } else if (anaCarpan != null &&
        anaCarpan > 0 &&
        ikinciCarpan != null &&
        ikinciCarpan > 0) {
      final hesaplanan = miktar * anaCarpan / ikinciCarpan;
      if (hesaplanan.isFinite) {
        ikinciMiktar = double.parse(hesaplanan.toStringAsPrecision(15));
      }
    }
    return AracYuklemeSatir(
      ad: _urunBasligi(
          kalem.stok?.Kod ?? stok?.Kod, kalem.stok?.Ad ?? stok?.Ad),
      miktar: miktar,
      olcubr: _birimAdi(anaBirim?.Ad, anaBirim?.Kod),
      ikinciMiktar: ikinciMiktar,
      ikinciOlcubr: _birimAdi(ikinciBirim?.Ad, ikinciBirim?.Kod),
      barkodAdedi: kalem.barkodAdedi > 0 ? kalem.barkodAdedi : barkodAdedi,
    );
  }

  static Future<List<AracYuklemeSatir>> satirlariHazirla(
    List<DathareketDto> kalemler, {
    required String token,
    required bool offline,
    Map<int, int> barkodAdetleri = const {},
  }) async {
    final svc = DatService();
    final stoklar = <int, StokDto>{
      for (final kalem in kalemler)
        if (kalem.stokid case final int id)
          if (kalem.stok case final StokDto stok)
            if (stok.Stokolcubr.isNotEmpty) id: stok,
    };
    final eksikStoklar = kalemler
        .map((kalem) => kalem.stokid)
        .whereType<int>()
        .where((id) => !stoklar.containsKey(id))
        .toSet()
        .toList();
    if (token.isNotEmpty) {
      const topluAdet = 6;
      for (var i = 0; i < eksikStoklar.length; i += topluAdet) {
        await Future.wait(eksikStoklar.skip(i).take(topluAdet).map((id) async {
          try {
            final stok = await svc.getStock(token, id, offline: offline);
            if (stok != null) stoklar[id] = stok;
          } catch (_) {
            // Yazdırma için eldeki belge satırı yeterlidir.
          }
        }));
      }
    }
    final kalanAdetler = Map<int, int>.of(barkodAdetleri);
    for (final kalem in kalemler) {
      final id = kalem.stokid;
      if (id != null && kalem.id != null && kalem.barkodAdedi > 0 &&
          kalanAdetler.containsKey(id)) {
        kalanAdetler[id] = kalanAdetler[id]! - kalem.barkodAdedi;
      }
    }
    return [
      for (final kalem in kalemler)
        fisSatiri(kalem,
            stok: stoklar[kalem.stokid],
            barkodAdedi: kalem.barkodAdedi > 0
                ? kalem.barkodAdedi
                : kalanAdetler.remove(kalem.stokid)),
    ];
  }

  /// Taslakta boşaltma miktarını depo bakiye birimine çevirip düşer.
  /// Eşleştirilemeyen bir kalem diğer stokların bakiyesini gizlemez.
  static ({List<AracYuklemeSatir> satirlar, bool eksik}) kalanUrunler(
    List<StokbakiyeDto> bakiyeler,
    List<DathareketDto> kalemler,
    List<AracYuklemeSatir> fisSatirlari, {
    required bool tamamlandi,
  }) {
    String arama(String? metin) => (metin ?? '').trim().toLowerCase();
    final gruplar = <(int?, String, String), StokbakiyeDto>{};
    final miktarlar = <(int?, String, String), double>{};
    for (final bakiye in bakiyeler) {
      final id = (bakiye.stokid ?? 0) > 0 ? bakiye.stokid : null;
      final olcu = bakiye.olcubrid == null
          ? arama(bakiye.olcubr)
          : 'id:${bakiye.olcubrid}';
      final anahtar = (id, id == null ? arama(bakiye.kod) : '', olcu);
      gruplar.putIfAbsent(anahtar, () => bakiye);
      miktarlar.update(anahtar, (miktar) => miktar + (bakiye.toplamBakiyemiktar ?? 0),
          ifAbsent: () => bakiye.toplamBakiyemiktar ?? 0);
    }

    final belirsiz = <(int?, String, String)>{};
    var eksik = false;
    if (!tamamlandi) {
      for (final (i, kalem) in kalemler.indexed) {
        final satir = fisSatirlari[i];
        final kod = arama(kalem.stok?.Kod);
        final idEslesmeleri = kalem.stokid == null
            ? <(int?, String, String)>[]
            : gruplar.keys.where((key) => key.$1 == kalem.stokid).toList();
        final stoklar = idEslesmeleri.isNotEmpty || kod.isEmpty
            ? idEslesmeleri
            : gruplar.keys.where((key) => arama(gruplar[key]!.kod) == kod).toList();
        final birimler = {
          arama(satir.olcubr),
          arama(kalem.olcubr?.Ad),
          arama(kalem.olcubr?.Kod),
        }..remove('');
        final olcuId = kalem.olcubrid ?? kalem.olcubr?.Id;
        var eslesen = stoklar.where((key) {
          final bakiye = gruplar[key]!;
          if (olcuId != null && bakiye.olcubrid != null) {
            return olcuId == bakiye.olcubrid;
          }
          return birimler.contains(arama(bakiye.olcubr));
        }).toList();
        var miktar = satir.miktar;
        final ikinciBirim = arama(satir.ikinciOlcubr);
        if (eslesen.isEmpty && ikinciBirim.isNotEmpty && satir.ikinciMiktar != null) {
          eslesen = stoklar
              .where((key) => arama(gruplar[key]!.olcubr) == ikinciBirim)
              .toList();
          miktar = satir.ikinciMiktar!;
        }
        if (eslesen.length != 1) {
          eksik = true;
          belirsiz.addAll(stoklar);
          continue;
        }
        final key = eslesen.single;
        final kalan = miktarlar[key]! - miktar;
        if (kalan < -0.000000001) {
          eksik = true;
          belirsiz.add(key);
          continue;
        }
        miktarlar[key] = kalan;
      }
    }

    return (
      satirlar: [
        for (final MapEntry(key: key, value: miktar) in miktarlar.entries)
          if (miktar > 0.000000001 && !belirsiz.contains(key))
            AracYuklemeSatir(
              ad: _urunBasligi(gruplar[key]!.kod, gruplar[key]!.ad),
              miktar: double.parse(miktar.toStringAsPrecision(15)),
              olcubr: gruplar[key]!.olcubr ?? '',
            ),
      ],
      eksik: eksik,
    );
  }

  static Future<void> onizleVeYazdir(
    BuildContext context, {
    required String belgeNo,
    required DateTime tarih,
    required String depoAd,
    required String plasiyerAd,
    required List<AracYuklemeSatir> satirlar,
    bool bosaltma = false,
    String? cikisDepoAd,
    List<AracYuklemeSatir>? kalanUrunler,
    String? kalanUyarisi,
    bool tamamlandi = false,
  }) async {
    final svc = BluetoothPrintService.instance;
    final language = await svc.getPrinterLanguage();
    final paperWidth = await YaziciSablonService.instance.getKagitEni();
    final configuredWidth = await FisYazdirHelper.satirGenisligi();
    final maxWidth = language == BluetoothPrinterLanguage.tspl
        ? YaziciSablonService.maxSatirGenisligi(paperWidth, language)
        : paperWidth < 80
            ? 32
            : 48;
    final satirGen = configuredWidth.clamp(20, maxWidth);
    final kullaniciAdi = await FisYazdirHelper.kullaniciAdi();
    final firmaAdi = await svc.getFisFirmaAdi();

    final metin = wrapThermalReceiptLines(
        svc.buildAracYuklemeFisiMetin(
          belgeNo: belgeNo,
          tarih: tarih,
          depoAd: depoAd,
          plasiyerAd: plasiyerAd,
          satirlar: satirlar,
          satirGenisligi: satirGen,
          kullaniciAdi: kullaniciAdi,
          firmaAdi: firmaAdi,
          bosaltma: bosaltma,
          cikisDepoAd: cikisDepoAd,
          kalanUrunler: kalanUrunler,
          kalanUyarisi: kalanUyarisi,
          tamamlandi: tamamlandi,
        ),
        satirGen);
    if (!context.mounted) return;

    await showFisOnizleme(
      context,
      baslik: bosaltma ? 'Araç Boşaltma Fişi' : 'Teslim Fişi',
      satirlar: metin,
      yazdir: () => FisYazdirHelper.baglanVeGonder(
        (printer) => printer.printReceiptPreview(
          metin,
          language: language,
          paperWidthMm: paperWidth,
          columns: satirGen,
        ),
      ),
    );
  }
}
