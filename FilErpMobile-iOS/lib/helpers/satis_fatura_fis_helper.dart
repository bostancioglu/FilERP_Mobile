import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/entities/fatura/faturahareket_dto.dart';
import '../models/entities/olcubirimi/olcubr_dto.dart';
import '../services/auth/authorization_session.dart';
import '../services/fatura/satis_fatura_offline_service.dart';
import '../services/rapor/rapor_service.dart';
import '../services/yazici/bluetooth_print_service.dart';
import '../services/yazici/yazici_sablon_service.dart';
import 'fis_yazdir_helper.dart';

class SatisFaturaFisHelper {
  const SatisFaturaFisHelper._();

  static Future<double?> eskiBakiye(
    String token,
    int? cariId, {
    required bool offline,
    String? tamamlananBelgeId,
  }) async {
    final session = AuthorizationSession.instance;
    final scope = session.cacheScope;
    if (cariId == null || scope == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final key = 'satis_fatura_cari_bakiye:$scope:$cariId';
    if (session.cacheScope != scope) return null;
    if (!offline && token.isNotEmpty) {
      try {
        final rows = await RaporService()
            .getCariHareket(token, cariid: cariId)
            .timeout(const Duration(seconds: 5));
        if (session.cacheScope != scope) return null;
        final last = rows.lastOrNull;
        final bakiye = (last?.borcbakiye ?? 0) - (last?.alacakbakiye ?? 0);
        await prefs.setDouble(key, bakiye);
        if (tamamlananBelgeId == null) return bakiye;
        final hareket = rows
            .where((row) =>
                row.belgeid?.toLowerCase() == tamamlananBelgeId.toLowerCase() &&
                (row.borctutar ?? 0) > 0)
            .firstOrNull;
        if (hareket == null) return null;
        return (hareket.borcbakiye ?? 0) -
            (hareket.alacakbakiye ?? 0) -
            (hareket.borctutar ?? 0) +
            (hareket.alacaktutar ?? 0);
      } catch (_) {
        // Bağlantı kesilirse cihazdaki son bilinen bakiye kullanılabilir.
      }
    }
    return tamamlananBelgeId == null && session.cacheScope == scope
        ? prefs.getDouble(key)
        : null;
  }

  static String? _koliKey(String? id) {
    final scope = AuthorizationSession.instance.cacheScope;
    if (scope == null || id == null) return null;
    return 'satis_fatura_koli:$scope:$id';
  }

  static Future<Map<int, int>> koliAdetleri(String? id) async {
    final key = _koliKey(id);
    if (key == null) return {};
    try {
      final prefs = await SharedPreferences.getInstance();
      if (key != _koliKey(id)) return {};
      final data = jsonDecode(prefs.getString(key) ?? '{}') as Map;
      return data
          .map((id, adet) => MapEntry(int.parse(id as String), adet as int));
    } catch (_) {
      return {};
    }
  }

  static Future<void> koliAdetleriniKaydet(
      String id, Map<int, int> adetler) async {
    final key = _koliKey(id);
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (key != _koliKey(id)) return;
      if (adetler.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(
            key, jsonEncode(adetler.map((id, adet) => MapEntry('$id', adet))));
      }
    } catch (_) {
      // Fiş ayrıntısı, ERP kaydının sonucunu değiştirmez.
    }
  }

  static List<int?> _fisKoliAdetleri(
      List<FaturahareketDto> kalemler, Map<int, int> kayitliKoli) {
    final kalan = Map<int, int>.of(kayitliKoli);
    for (final kalem in kalemler) {
      final id = kalem.stokid;
      final adet = kalem.paketadedi ?? 0;
      if (id != null && adet > 0 && kalan.containsKey(id)) {
        kalan[id] = kalan[id]! - adet;
      }
    }
    return [
      for (final kalem in kalemler)
        if ((kalem.paketadedi ?? 0) > 0)
          kalem.paketadedi
        else
          switch (kalan.remove(kalem.stokid)) {
            final int adet when adet > 0 => adet,
            _ => kalem.paketadedi,
          },
    ];
  }

  static void eskiKoliAdetleriniTamamla(
      List<FaturahareketDto> kalemler, Map<int, int> kayitliKoli) {
    final adetler = _fisKoliAdetleri(kalemler, kayitliKoli);
    for (final (index, kalem) in kalemler.indexed) {
      kalem.paketadedi = adetler[index];
    }
  }

  static Future<bool> onizleVeYazdir(
    BuildContext context, {
    required String belgeNo,
    required DateTime tarih,
    required String cariAd,
    String? plasiyerAd,
    required List<FaturahareketDto> kalemler,
    required double araToplam,
    required double kdvToplam,
    required double genelToplam,
    required double? bakiye,
    required String token,
    required bool offline,
    Map<int, int> kayitliKoli = const {},
    bool kaydetSecenegi = false,
  }) async {
    final eksikBirim =
        kalemler.any((k) => k.olcubr == null && k.olcubrid != null);
    final birimler = eksikBirim
        ? await SatisFaturaOfflineService()
            .units(token, offline: offline)
            .timeout(const Duration(seconds: 4))
            .catchError((Object _) => <OlcubrDto>[])
        : <OlcubrDto>[];
    final adetler = _fisKoliAdetleri(kalemler, kayitliKoli);
    final satirlar = [
      for (final (index, k) in kalemler.indexed)
        FaturaFisKalem(
          ad: _urunBasligi(k),
          miktar: k.miktar ?? 0,
          birim: _birimAdi(k, birimler),
          koli: adetler[index],
          birimFiyat: k.fiyat ?? 0,
          tutar: k.tutar,
        ),
    ];
    final firma = await BluetoothPrintService.instance.getFisFirmaAdi();
    final kullanici = await FisYazdirHelper.kullaniciAdi();
    final bosluklar = await YaziciSablonService.instance.getFaturaFisBosluklari();
    if (!context.mounted) return false;
    return FisYazdirHelper.metinOnizleVeYazdir(
      context,
      baslik: 'Satış Faturası Önizleme',
      kaydetSecenegi: kaydetSecenegi,
      satirlariOlustur: (columns) =>
          BluetoothPrintService.instance.buildFaturaFisiMetin(
        belgeNo: belgeNo,
        tarih: tarih,
        cariAd: cariAd,
        plasiyerAd: plasiyerAd,
        kalemler: satirlar,
        araToplam: araToplam,
        kdvToplam: kdvToplam,
        genelToplam: genelToplam,
        eskiBakiye: bakiye,
        satirGenisligi: columns,
        ustBosluk: bosluklar.ust,
        altBosluk: bosluklar.alt,
        firmaAdi: firma,
        kullaniciAdi: kullanici,
      ),
    );
  }

  static String _urunBasligi(FaturahareketDto kalem) {
    final kod = kalem.stok?.Kod?.trim() ?? '';
    final ad = kalem.stok?.Ad?.trim() ?? '';
    final bilgiler = [if (kod.isNotEmpty) kod, if (ad.isNotEmpty) ad];
    return bilgiler.isEmpty ? '-' : bilgiler.join(' - ');
  }

  static String _birimAdi(FaturahareketDto k, List<OlcubrDto> birimler) {
    final temel = k.stok?.Temelolcubr;
    final birim = (k.olcubr?.Id == k.olcubrid ? k.olcubr : null) ??
        k.stok?.Stokolcubr
            .where((b) => b.Olcubrid == k.olcubrid)
            .firstOrNull
            ?.Olcubr ??
        (temel?.Id == k.olcubrid ? temel : null) ??
        birimler.where((b) => b.Id == k.olcubrid).firstOrNull;
    final ad = birim?.Ad?.trim() ?? '';
    return ad.isNotEmpty ? ad : (birim?.Kod?.trim() ?? '');
  }
}
