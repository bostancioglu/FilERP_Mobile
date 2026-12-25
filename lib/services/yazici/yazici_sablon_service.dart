import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/yazici/yazici_sablon.dart';
import 'bluetooth_printer_preferences.dart';

class YaziciSablonService {
  YaziciSablonService._();
  static final YaziciSablonService instance = YaziciSablonService._();

  static const _kSablonlar  = 'yazici_sablonlar_v1';
  static const _kKagitEni   = 'yazici_kagit_eni';
  static const _kSatirGen   = 'yazici_satir_genisligi';
  static const _kLogoPath   = 'yazici_logo_path';

  // ── Yazıcı Logosu ─────────────────────────────────────────────────────────

  Future<String?> getCustomLogoPath() async {
    final p = await SharedPreferences.getInstance();
    final path = p.getString(_kLogoPath);
    if (path == null) return null;
    if (!await File(path).exists()) {
      await p.remove(_kLogoPath); // dosya silinmişse temizle
      return null;
    }
    return path;
  }

  /// Seçilen dosyayı app dokümanlar klasörüne kopyalar ve path'i kaydeder.
  Future<String> saveCustomLogo(String sourcePath) async {
    final dir = await getApplicationDocumentsDirectory();
    final dest = File('${dir.path}/yazici_logo_custom.png');
    await File(sourcePath).copy(dest.path);
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLogoPath, dest.path);
    return dest.path;
  }

  Future<void> clearCustomLogo() async {
    final p = await SharedPreferences.getInstance();
    final path = p.getString(_kLogoPath);
    await p.remove(_kLogoPath);
    if (path != null) {
      final f = File(path);
      if (await f.exists()) await f.delete();
    }
  }

  // ── Kağıt eni ─────────────────────────────────────────────────────────────

  String _profileKey(SharedPreferences prefs, String key) {
    if (readPrinterLanguage(prefs) == BluetoothPrinterLanguage.escPos) {
      return key;
    }
    final mac = prefs.getString(bluetoothPrinterMacKey);
    return '$key.tspl.$mac';
  }

  static int maxSatirGenisligi(int mm, BluetoothPrinterLanguage language) {
    if (language == BluetoothPrinterLanguage.escPos) return 64;
    return mm >= 80 ? 44 : 53;
  }

  int _varsayilanSatirGenisligi(int mm, BluetoothPrinterLanguage language) =>
      mm < 80 ? 32 : (language == BluetoothPrinterLanguage.tspl ? 44 : 48);

  Future<int> getKagitEni() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_profileKey(prefs, _kKagitEni)) ?? 80;
  }

  Future<void> setKagitEni(int mm) async {
    final prefs = await SharedPreferences.getInstance();
    final language = readPrinterLanguage(prefs);
    final paperKey = _profileKey(prefs, _kKagitEni);
    final widthKey = _profileKey(prefs, _kSatirGen);
    await prefs.setInt(paperKey, mm);
    await prefs.setInt(widthKey, _varsayilanSatirGenisligi(mm, language));
  }

  Future<int> getSatirGenisligi() async {
    final prefs = await SharedPreferences.getInstance();
    final mm = prefs.getInt(_profileKey(prefs, _kKagitEni)) ?? 80;
    final language = readPrinterLanguage(prefs);
    final width = prefs.getInt(_profileKey(prefs, _kSatirGen));
    return width ?? _varsayilanSatirGenisligi(mm, language);
  }

  Future<void> setSatirGenisligi(int genislik) async {
    final prefs = await SharedPreferences.getInstance();
    final mm = prefs.getInt(_profileKey(prefs, _kKagitEni)) ?? 80;
    final maxWidth = maxSatirGenisligi(mm, readPrinterLanguage(prefs));
    await prefs.setInt(_profileKey(prefs, _kSatirGen), genislik.clamp(20, maxWidth));
  }

  static const maxFisBoslukSatiri = 8;
  static const _faturaUstBosluk = 'yazici_fatura_ust_bosluk';
  static const _faturaAltBosluk = 'yazici_fatura_alt_bosluk';

  Future<({int ust, int alt})> getFaturaFisBosluklari() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      ust: (prefs.getInt(_profileKey(prefs, _faturaUstBosluk)) ?? 1)
          .clamp(0, maxFisBoslukSatiri),
      alt: (prefs.getInt(_profileKey(prefs, _faturaAltBosluk)) ?? 1)
          .clamp(0, maxFisBoslukSatiri),
    );
  }

  Future<void> setFaturaFisBoslugu({required bool ust, required int satir}) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _profileKey(prefs, ust ? _faturaUstBosluk : _faturaAltBosluk);
    if (!await prefs.setInt(key, satir.clamp(0, maxFisBoslukSatiri))) {
      throw StateError('Fiş boşluğu kaydedilemedi.');
    }
  }

  // ── Şablonlar ─────────────────────────────────────────────────────────────

  Future<List<YaziciSablon>> getSablonlar() async {
    final p = await SharedPreferences.getInstance();
    final json = p.getString(_kSablonlar);
    if (json == null || json.isEmpty) return YaziciSablon.fabrika();
    try {
      final list = jsonDecode(json) as List<dynamic>;
      return list
          .map((e) => YaziciSablon.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return YaziciSablon.fabrika();
    }
  }

  Future<void> saveSablonlar(List<YaziciSablon> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _kSablonlar, jsonEncode(list.map((e) => e.toJson()).toList()));
  }

  Future<YaziciSablon?> getSablon(String id) async {
    final list = await getSablonlar();
    try {
      return list.firstWhere((s) => s.id == id);
    } catch (_) {
      return null;
    }
  }

  Future<void> addOrUpdate(YaziciSablon sablon) async {
    final list = await getSablonlar();
    final idx = list.indexWhere((s) => s.id == sablon.id);
    if (idx >= 0) {
      list[idx] = sablon;
    } else {
      list.add(sablon);
    }
    await saveSablonlar(list);
  }

  Future<void> delete(String id) async {
    final list = await getSablonlar();
    list.removeWhere((s) => s.id == id && !s.varsayilanMi);
    await saveSablonlar(list);
  }

  /// Fabrika şablonlarını sıfırla (tüm kullanıcı şablonları silinir)
  Future<void> sifirla() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_kSablonlar);
  }
}
