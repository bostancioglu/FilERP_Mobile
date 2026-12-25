import 'dart:async';
import 'dart:convert';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'bildirim_alici.dart';
import 'bildirim_yetki.dart';

enum BildirimHedefi {
  test('Test cihazları', BildirimAlici.test),
  herkes('Herkes', BildirimAlici.herkes);

  const BildirimHedefi(this.ad, this.konu);
  final String ad, konu;
}

class BildirimHatasi implements Exception {
  const BildirimHatasi(this.mesaj);
  final String mesaj;
  @override
  String toString() => mesaj;
}

class GonderilenBildirim {
  const GonderilenBildirim(this.baslik, this.mesaj, this.hedef, this.tarih);
  final String baslik, mesaj, hedef;
  final DateTime tarih;

  Map<String, dynamic> toJson() => {
        'baslik': baslik,
        'mesaj': mesaj,
        'hedef': hedef,
        'tarih': tarih.toIso8601String()
      };
  factory GonderilenBildirim.fromJson(Map json) => GonderilenBildirim(
      '${json['baslik']}',
      '${json['mesaj']}',
      '${json['hedef']}',
      DateTime.parse('${json['tarih']}'));
}

/// Mesajı doğrudan Firebase'e gönderir. Gönderim anahtarı uygulamayla
/// dağıtılmaz; yetkili kişi kendi telefonuna yükler ve orada şifreli kalır.
class BildirimGonderService {
  BildirimGonderService({http.Client Function()? client, this.yetkilendir})
      : _client = client ?? http.Client.new;

  static const proje = 'filerp';
  static const _gecmisKey = 'bildirim_gecmisi_v1';
  static const _scope = 'https://www.googleapis.com/auth/firebase.messaging';
  static const _sure = Duration(seconds: 30);
  final http.Client Function() _client;

  /// Testlerde Google girişinin yerine geçer.
  final Future<http.Client> Function(String anahtar, http.Client client)?
      yetkilendir;

  Future<bool> anahtarVar() async => await _anahtar() != null;

  Future<String?> _anahtar() =>
      BildirimAlici.kanal.invokeMethod<String>('anahtarOku');

  Future<void> anahtarKaydet(String metin) async {
    _yetkiKontrol();
    anahtarKontrol(metin);
    await BildirimAlici.kanal.invokeMethod('anahtarYaz', metin);
  }

  Future<void> anahtarSil() =>
      BildirimAlici.kanal.invokeMethod('anahtarSil');

  static void anahtarKontrol(String metin) {
    Object? json;
    try {
      json = jsonDecode(metin);
    } catch (_) {}
    if (json is! Map ||
        json['type'] != 'service_account' ||
        json['private_key'] is! String ||
        json['client_email'] is! String) {
      throw const BildirimHatasi(
          'Bu dosya gönderim anahtarı değil. Firebase\'de Hizmet hesapları '
          'bölümünden indirdiğiniz dosyayı seçin.');
    }
    if (json['project_id'] != proje) {
      throw const BildirimHatasi('Bu anahtar başka bir Firebase projesine ait.');
    }
  }

  static void _yetkiKontrol() {
    if (!bildirimGonderebilir) {
      throw const BildirimHatasi('Bildirim göndermek için yetkiniz yok.');
    }
  }

  Future<void> gonder(
      {required String baslik,
      required String mesaj,
      required BildirimHedefi hedef}) async {
    _yetkiKontrol();
    baslik = baslik.trim();
    mesaj = mesaj.trim();
    if (baslik.isEmpty || mesaj.isEmpty) {
      throw const BildirimHatasi('Başlık ve mesaj yazın.');
    }
    final anahtar = await _anahtar();
    if (anahtar == null) {
      throw const BildirimHatasi('Önce gönderim anahtarını yükleyin.');
    }
    final base = _client();
    http.Client? client;
    try {
      client = await (yetkilendir ?? _googleGiris)(anahtar, base).timeout(_sure,
          onTimeout: () => throw const BildirimHatasi(
              'Firebase\'e bağlanılamadı. İnternetinizi kontrol edin.'));
      final yanit = await client
          .post(
              Uri.parse(
                  'https://fcm.googleapis.com/v1/projects/$proje/messages:send'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'message': {
                  'topic': hedef.konu,
                  // Yalnızca veri: logolu bildirimi uygulamanın kendisi çizer.
                  'data': {'baslik': baslik, 'mesaj': mesaj},
                  'android': {'priority': 'HIGH', 'ttl': '86400s'},
                }
              }))
          .timeout(_sure);
      if (yanit.statusCode != 200) {
        throw BildirimHatasi(switch (yanit.statusCode) {
          401 || 403 => 'Firebase anahtarı kabul etmedi. Anahtar iptal '
              'edilmiş olabilir, yenisini yükleyin.',
          429 => 'Çok sık gönderildi. Biraz bekleyip tekrar deneyin.',
          _ => 'Bildirim gönderilemedi (hata ${yanit.statusCode}).',
        });
      }
    } on BildirimHatasi {
      rethrow;
    } on TimeoutException {
      // İstek ulaşmış olabilir; tekrar göndermek aynı mesajı iki kez düşürür.
      throw const BildirimHatasi('Firebase\'den yanıt gelmedi. Mesaj gitmiş '
          'olabilir, tekrar göndermeden önce telefonları kontrol edin.');
    } on http.ClientException {
      throw const BildirimHatasi(
          'Firebase\'e bağlanılamadı. İnternetinizi kontrol edin.');
    } catch (_) {
      throw const BildirimHatasi('Firebase\'e giriş yapılamadı. İnterneti, '
          'telefonun saatini ve anahtarı kontrol edin.');
    } finally {
      client?.close();
      base.close();
    }
    await _gecmiseEkle(
        GonderilenBildirim(baslik, mesaj, hedef.ad, DateTime.now()));
  }

  static Future<http.Client> _googleGiris(
          String anahtar, http.Client client) =>
      clientViaServiceAccount(
          ServiceAccountCredentials.fromJson(anahtar), [_scope],
          baseClient: client);

  Future<List<GonderilenBildirim>> gecmis() async {
    final raw = (await SharedPreferences.getInstance())
            .getStringList(_gecmisKey) ??
        const [];
    return [
      for (final r in raw) GonderilenBildirim.fromJson(jsonDecode(r) as Map)
    ];
  }

  Future<void> _gecmiseEkle(GonderilenBildirim yeni) async {
    final prefs = await SharedPreferences.getInstance();
    final eski = prefs.getStringList(_gecmisKey) ?? const <String>[];
    await prefs.setStringList(
        _gecmisKey, [jsonEncode(yeni.toJson()), ...eski.take(19)]);
  }
}
