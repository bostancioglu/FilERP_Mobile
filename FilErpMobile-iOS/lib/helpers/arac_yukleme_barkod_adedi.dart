import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/auth/authorization_session.dart';
import '../models/entities/depo/dathareket_dto.dart';

/// Belgeye eklenen barkod okumaları aynı cihazda yeniden basılabilsin.
class AracYuklemeBarkodAdedi {
  const AracYuklemeBarkodAdedi._();

  static String? _key(String belgeId) {
    final scope = AuthorizationSession.instance.cacheScope;
    return scope == null ? null : 'arac_yukleme_barkod_adedi:$scope:$belgeId';
  }

  static Map<int, int> _decode(String? raw) {
    final data = jsonDecode(raw ?? '{}') as Map<String, dynamic>;
    return {
      for (final MapEntry(:key, :value) in data.entries)
        if (int.tryParse(key) case final int id)
          if (value is int && value > 0) id: value,
    };
  }

  static Future<Map<int, int>> oku(String? belgeId) async {
    if (belgeId == null) return {};
    final key = _key(belgeId);
    if (key == null) return {};
    try {
      final prefs = await SharedPreferences.getInstance();
      return key == _key(belgeId) ? _decode(prefs.getString(key)) : {};
    } catch (_) {
      return {};
    }
  }

  static Future<void> kalemDegisikliginiKaydet(
    String? belgeId, {
    DathareketDto? onceki,
    DathareketDto? yeni,
  }) async {
    if (belgeId == null) return;
    final degisim = <int, int>{};
    final eskiId = onceki?.stokid;
    final yeniId = yeni?.stokid;
    if (eskiId != null && onceki!.barkodAdedi > 0) {
      degisim[eskiId] = -onceki.barkodAdedi;
    }
    if (yeniId != null && yeni!.barkodAdedi > 0) {
      degisim[yeniId] = (degisim[yeniId] ?? 0) + yeni.barkodAdedi;
    }
    degisim.removeWhere((id, adet) => adet == 0);
    await ekle(belgeId, degisim);
  }

  static Future<void> ekle(String belgeId, Map<int, int> yeniAdetler) async {
    final key = _key(belgeId);
    if (key == null || yeniAdetler.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (key != _key(belgeId)) return;
      final adetler = _decode(prefs.getString(key));
      for (final MapEntry(key: stokId, value: adet) in yeniAdetler.entries) {
        final toplam = (adetler[stokId] ?? 0) + adet;
        if (toplam > 0) {
          adetler[stokId] = toplam;
        } else {
          adetler.remove(stokId);
        }
      }
      await prefs.setString(
          key, jsonEncode(adetler.map((id, adet) => MapEntry('$id', adet))));
    } catch (_) {
      // Fişe ait yerel bilgi, ERP kaydının sonucunu değiştirmez.
    }
  }
}
