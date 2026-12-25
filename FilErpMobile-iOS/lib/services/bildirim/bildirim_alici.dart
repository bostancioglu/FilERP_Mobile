import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../helpers/ui_feedback.dart';

/// Telefonun duyuru almasını yönetir. Bildirimi uygulama kapalıyken
/// Android tarafındaki BildirimServisi gösterir.
class BildirimAlici {
  BildirimAlici._();
  static final instance = BildirimAlici._();
  static const kanal = MethodChannel('filerp/bildirim');
  static const herkes = 'filerp_herkes', test = 'filerp_test';
  static const _testKey = 'bildirim_test_cihazi';

  /// Açık olan sayfanın üstünde kart gösterebilmek için.
  final navigatorKey = GlobalKey<NavigatorState>();

  /// iPhone'da ücretli Apple Developer hesabı olmadan bildirim alınamaz.
  bool get destekli =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> baslat() async {
    if (!destekli) return;
    kanal.setMethodCallHandler((call) async {
      if (call.method == 'mesaj') _goster(Map.from(call.arguments as Map));
    });
    try {
      await Permission.notification.request();
    } catch (_) {
      // Başka bir izin penceresi açıksa sonraki açılışta yeniden sorulur.
    }
    // Abonelik her açılışta yenilenir: ilk açılışta internet olmayabilir.
    unawaited(_konu(herkes, true));
    if (await testCihazi()) unawaited(_konu(test, true));
  }

  Future<bool> testCihazi() async =>
      (await SharedPreferences.getInstance()).getBool(_testKey) ?? false;

  /// Sunucu onaylamazsa seçim değişmez ve false döner.
  Future<bool> testCihaziYap(bool acik) async {
    if (!await _konu(test, acik)) return false;
    await (await SharedPreferences.getInstance()).setBool(_testKey, acik);
    return true;
  }

  Future<bool> izinVar() async {
    try {
      return await Permission.notification.isGranted;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _konu(String ad, bool acik) async {
    try {
      return await kanal.invokeMethod<bool>('konu', {
            'ad': ad,
            'acik': acik
          }).timeout(const Duration(seconds: 20)) ??
          false;
    } catch (_) {
      return false; // Google servisleri olmayan cihaz ya da bağlantı yok.
    }
  }

  void _goster(Map mesaj) {
    final overlay = navigatorKey.currentState?.overlay;
    if (overlay == null) return;
    final metin = [mesaj['baslik'], mesaj['mesaj']]
        .map((e) => '${e ?? ''}'.trim())
        .where((e) => e.isNotEmpty)
        .join('\n');
    if (metin.isNotEmpty) unawaited(UiFeedback.showAnnouncement(overlay, metin));
  }
}
