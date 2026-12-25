import 'package:shared_preferences/shared_preferences.dart';

import '../models/entities/depo/depo_dto.dart';
import '../services/depo/depo_service.dart';
import '../services/auth/authorization_session.dart';

/// Kalemlere atanacak varsayılan depo.
///
/// Öncelik: 1) Ayarlar > "Plasiyer Depo" ile seçilen depo,
///          2) depo listesindeki ilk kayıt.
/// Hızlı/direkt barkod akışları kalem formunu atladığı için depoyu buradan alır.
class VarsayilanDepoHelper {
  const VarsayilanDepoHelper._();

  static const _kSecilen = 'varsayilan_depo_id';
  static const _kIlkCache = 'ilk_depo_id_cache';

  static String? _key(String name) {
    final scope = AuthorizationSession.instance.cacheScope;
    return scope == null ? null : '$name:$scope';
  }

  static Future<int?> _read(String name) async {
    final key = _key(name);
    if (key == null) return null;
    final prefs = await SharedPreferences.getInstance();
    return key == _key(name) ? prefs.getInt(key) : null;
  }

  static Future<void> _write(String name, int? id,
      {bool onlyIfUnset = false}) async {
    final key = _key(name);
    if (key == null) return;
    final prefs = await SharedPreferences.getInstance();
    if (key != _key(name) || (onlyIfUnset && prefs.containsKey(key))) return;
    if (id == null) {
      await prefs.remove(key);
    } else {
      await prefs.setInt(key, id);
    }
  }

  static Future<int?> getSecilenId() => _read(_kSecilen);

  static Future<void> setSecilenId(int? id) => _write(_kSecilen, id);

  static Future<void> setSecilenIdIfUnset(int id) =>
      _write(_kSecilen, id, onlyIfUnset: true);

  static const _kCikis = 'varsayilan_cikis_depo_id';

  static Future<int?> getCikisId(List<DepoDto> depolar) async {
    final id = await _read(_kCikis);
    return id != null && depolar.any((depo) => depo.id == id) ? id : null;
  }

  static Future<void> setCikisId(int? id) => _write(_kCikis, id);

  static ({int? cikis, int? sevk}) aracDepolariniSec({
    required List<DepoDto> cikisDepolari,
    required List<DepoDto> sevkDepolari,
    required int? plasiyerDeposu,
    required int? varsayilanDepo,
    required int? varsayilanCikis,
  }) {
    bool contains(List<DepoDto> depolar, int? id) =>
        id != null && depolar.any((depo) => depo.id == id);

    final sevk = contains(sevkDepolari, varsayilanDepo)
        ? varsayilanDepo
        : contains(sevkDepolari, plasiyerDeposu)
            ? plasiyerDeposu
            : null;
    return (
      cikis: varsayilanCikis != sevk && contains(cikisDepolari, varsayilanCikis)
          ? varsayilanCikis
          : null,
      sevk: sevk,
    );
  }

  /// Zaten yüklenmiş bir depo listesi varsa (kalem formları) bunu kullan.
  static Future<int?> pickFrom(List<DepoDto> depolar) async {
    final secilen = await getSecilenId();
    if (secilen != null && depolar.any((d) => d.id == secilen)) return secilen;
    for (final d in depolar) {
      if (d.id != null) return d.id;
    }
    return null;
  }

  /// Liste elde yoksa (hızlı barkod akışları) sunucudan çeker.
  /// Çevrimdışıysa son bilinen ilk depo id'sine düşer.
  static Future<int?> getId(String token) async {
    final secilen = await getSecilenId();
    if (secilen != null) return secilen;

    final key = _key(_kIlkCache);
    if (key == null) return null;
    final prefs = await SharedPreferences.getInstance();
    try {
      final liste = await DepoService().getDepoList(token);
      if (key != _key(_kIlkCache)) return null;
      for (final d in liste) {
        if (d.id != null) {
          await prefs.setInt(key, d.id!);
          return d.id;
        }
      }
    } catch (_) {}
    return key == _key(_kIlkCache) ? prefs.getInt(key) : null;
  }
}
