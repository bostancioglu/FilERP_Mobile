import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/api_config.dart';
import '../../helpers/response.dart';
import 'authorization_session.dart';
import 'authorized_http.dart' as http;

/// Mobile display preference. API permissions still apply independently.
class OperationVisibility {
  static const _preference = 'show_own_operations_protected';
  static const _passwordKey = 'operation_visibility_password_v1';
  static const _userClaim = 'G127-134H-4323';
  static final changes = ValueNotifier(0);

  final bool onlyMine;
  final int? userId;

  const OperationVisibility._(this.onlyMine, this.userId);

  static Future<bool> enabled() async {
    final scope = AuthorizationSession.instance.cacheScope;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('$_preference:$scope') ?? true;
  }

  static Future<bool> hasPassword() async =>
      (await SharedPreferences.getInstance()).containsKey(_passwordKey);

  static Future<void> setPassword(String password) async {
    final session = AuthorizationSession.instance;
    if (!session.isAdmin) throw const YetkiHatasi();
    final revision = session.revision;
    if (password.length < 8) {
      throw ArgumentError('Şifre en az 8 karakter olmalı.');
    }
    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final hash = await compute(_derivePassword, (password, salt));
    final prefs = await SharedPreferences.getInstance();
    if (revision != session.revision) throw const YetkiHatasi();
    if (!await prefs.setString(
        _passwordKey, '${base64Encode(salt)}.${base64Encode(hash)}')) {
      throw StateError('Şifre kaydedilemedi.');
    }
  }

  static Future<void> setEnabled(bool enabled, {String? password}) async {
    final session = AuthorizationSession.instance;
    final scope = session.cacheScope;
    final revision = session.revision;
    if (scope == null) throw const YetkiHatasi();
    final prefs = await SharedPreferences.getInstance();
    if (!enabled) {
      final saved = prefs.getString(_passwordKey);
      if (saved == null) {
        throw const YetkiHatasi('Önce yönetici bir ayar şifresi belirlemeli.');
      }
      if (password == null || !await _matches(password, saved)) {
        throw const YetkiHatasi('Ayar şifresi hatalı.');
      }
      if (prefs.getString(_passwordKey) != saved) {
        throw const YetkiHatasi('Ayar şifresi değişti. Tekrar deneyin.');
      }
    }
    if (revision != session.revision) throw const YetkiHatasi();
    if (!await prefs.setBool('$_preference:$scope', enabled)) {
      throw StateError('İşlem görünürlüğü ayarı kaydedilemedi.');
    }
    changes.value++;
  }

  static Future<bool> _matches(String password, String saved) async {
    try {
      final parts = saved.split('.');
      if (parts.length != 2) return false;
      final salt = base64Decode(parts[0]);
      final expected = base64Decode(parts[1]);
      if (salt.length != 16 || expected.length != 32) return false;
      final actual = await compute(_derivePassword, (password, salt));
      var difference = 0;
      for (var i = 0; i < expected.length; i++) {
        difference |= expected[i] ^ actual[i];
      }
      return difference == 0;
    } on FormatException {
      return false;
    }
  }

  static Future<OperationVisibility> load(String token) async {
    final onlyMine = await enabled();
    int? userId;
    try {
      final parts = token.split('.');
      if (parts.length == 3) {
        final claims = jsonDecode(
                utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))))
            as Map;
        final id = int.tryParse('${claims[_userClaim]}');
        if (id != null && id > 0) userId = id;
      }
    } on FormatException {
      // Records cannot be attributed when the session has no user ID.
    } on TypeError {
      // An invalid token payload cannot supply a user ID.
    }
    return OperationVisibility._(onlyMine, userId);
  }

  static int? ownerId(Map row) =>
      int.tryParse('${row['Kayityapankulid'] ?? row['kayityapankulid']}');

  bool allowsOwner(int? owner) =>
      !onlyMine || (userId != null && owner == userId);

  Iterable<T> documents<T extends Map>(Iterable<T> rows) =>
      rows.where((row) => allowsOwner(ownerId(row)));

  // Views such as cari and kasa movements omit the creator on each row. Use
  // the existing creator-filtered view to match their original document IDs.
  static final _inFlight = <String, Future<Set<String>>>{};

  Future<Set<String>> reportDocumentIds(String token) async {
    if (userId == null) return {};
    final auth = AuthorizationSession.instance;
    final revision = auth.revision;
    final scope = auth.cacheScope;
    final key = '$scope:$revision:$userId';
    final future = _inFlight.putIfAbsent(key, () async {
      final response = await http.get(
        Uri.parse(
            '${ApiConfig.baseUrl}/VW_Kullaniciislemleri/ByKayityapankulid/$userId'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) throw Exception(parseApiError(response));
      if (revision != auth.revision || scope != auth.cacheScope) {
        throw const YetkiHatasi('Oturum değişti. Ekranı yeniden açın.');
      }
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final rows = (body['Data'] as List?) ?? const [];
      return {
        for (final row in rows.whereType<Map>())
          if (allowsOwner(ownerId(row)))
            if (row['Belgeid'] ?? row['belgeid'] case final String id)
              id.trim().toLowerCase(),
      }..remove('');
    });
    try {
      return await future;
    } finally {
      if (identical(_inFlight[key], future)) _inFlight.remove(key);
    }
  }

  Future<List<T>> reportRows<T extends Map>(
      String token, List<T> rows, List<String> documentFields) async {
    if (!onlyMine) return rows;
    if (userId == null) return [];
    final ids =
        documentFields.isNotEmpty && rows.any((row) => ownerId(row) == null)
            ? await reportDocumentIds(token)
            : const <String>{};
    return rows.where((row) {
      final owner = ownerId(row);
      if (owner != null) return allowsOwner(owner);
      return documentFields.any((field) => ids.contains(
          '${row[field] ?? row[field.toLowerCase()] ?? ''}'
              .trim()
              .toLowerCase()));
    }).toList();
  }
}

// PBKDF2-HMAC-SHA256, one 32-byte block. Run outside the UI isolate.
List<int> _derivePassword((String, List<int>) input) {
  final hmac = Hmac(sha256, utf8.encode(input.$1));
  var block = hmac.convert([...input.$2, 0, 0, 0, 1]).bytes;
  final result = List<int>.of(block);
  for (var iteration = 1; iteration < 600000; iteration++) {
    block = hmac.convert(block).bytes;
    for (var i = 0; i < result.length; i++) {
      result[i] ^= block[i];
    }
  }
  return result;
}
