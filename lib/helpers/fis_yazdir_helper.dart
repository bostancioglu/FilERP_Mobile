import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/yazici/bluetooth_print_service.dart';
import '../services/yazici/yazici_sablon_service.dart';
import '../services/yazici/thermal_receipt_raster.dart';
import '../widgets/fis_onizleme_page.dart';

/// Fişleri önce ekranda gösterip, "Yazdır" denince termal yazıcıya gönderen ortak yardımcı.
class FisYazdirHelper {
  const FisYazdirHelper._();

  /// Yazıcı satır genişliği (Ayarlar > Yazıcı Ayarları > Kağıt Eni).
  static Future<int> satirGenisligi() => YaziciSablonService.instance.getSatirGenisligi();

  /// Oturumdaki kullanıcı adı (fiş altında "Kullanıcı:" satırı için).
  static Future<String?> kullaniciAdi() async =>
      (await SharedPreferences.getInstance()).getString('kullanici_adi');

  static Future<String?> baglanVeGonder(
      Future<bool> Function(BluetoothPrintService) gonder) async {
    try {
      final svc = BluetoothPrintService.instance;
      var bagli = await svc.isConnected;
      if (!bagli) {
        final mac = await svc.getSavedMac();
        if (mac == null) {
          return "Kayıtlı yazıcı yok. Ayarlar > Yazıcı Ayarları'ndan bir yazıcı seçin.";
        }
        bagli = await svc.connect(mac);
        if (!bagli) return 'Yazıcıya bağlanılamadı.';
      }
      final ok = await gonder(svc);
      return ok ? null : 'Yazdırma başarısız.';
    } catch (e) {
      return 'Yazdırma hatası: $e';
    }
  }

  static Future<bool> metinOnizleVeYazdir(
    BuildContext context, {
    required String baslik,
    required List<String> Function(int columns) satirlariOlustur,
    bool kaydetSecenegi = false,
  }) async {
    final svc = BluetoothPrintService.instance;
    final language = await svc.getPrinterLanguage();
    final paperWidth = await YaziciSablonService.instance.getKagitEni();
    final configuredWidth = await satirGenisligi();
    final maxWidth = language == BluetoothPrinterLanguage.tspl
        ? YaziciSablonService.maxSatirGenisligi(paperWidth, language)
        : paperWidth < 80 ? 32 : 48;
    final columns = configuredWidth.clamp(20, maxWidth);
    final lines = wrapThermalReceiptLines(satirlariOlustur(columns), columns);
    if (!context.mounted) return false;
    return await showFisOnizleme(
          context,
          baslik: baslik,
          satirlar: lines,
          kaydetSecenegi: kaydetSecenegi,
          yazdir: () => baglanVeGonder((printer) => printer.printReceiptPreview(
                lines,
                language: language,
                paperWidthMm: paperWidth,
                columns: columns,
              )),
        ) ??
        false;
  }
}
