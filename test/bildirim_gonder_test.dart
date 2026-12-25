import 'dart:convert';
import 'package:FilERP/pages/ayarlar/bildirim_gonder_page.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/services/bildirim/bildirim_alici.dart';
import 'package:FilERP/services/bildirim/bildirim_gonder_service.dart';
import 'package:FilERP/services/bildirim/bildirim_yetki.dart';
import 'package:FilERP/config/api_config.dart';
import 'package:FilERP/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

String anahtar({String proje = 'filerp'}) => jsonEncode({
      'type': 'service_account',
      'project_id': proje,
      'private_key': 'sahte',
      'client_email': 'test@example.com'
    });

void giris(String ad, {bool admin = false}) =>
    AuthorizationSession.instance.activate(const [],
        branch: 1,
        company: 1,
        environment: ApiConfig.serverType.name,
        isAdmin: admin,
        userName: ad);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  String? saklanan;
  var konuSonucu = true;
  final konular = <Map>[];
  final istekler = <http.Request>[];
  var durum = 200;

  BildirimGonderService servis() {
    final mock = MockClient((r) async {
      istekler.add(r);
      return http.Response('{}', durum);
    });
    return BildirimGonderService(
        client: () => mock, yetkilendir: (_, client) async => client);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    saklanan = null;
    konuSonucu = true;
    durum = 200;
    konular.clear();
    istekler.clear();
    messenger.setMockMethodCallHandler(BildirimAlici.kanal, (call) async {
      switch (call.method) {
        case 'anahtarOku':
          return saklanan;
        case 'anahtarYaz':
          saklanan = call.arguments as String;
        case 'anahtarSil':
          saklanan = null;
        case 'konu':
          konular.add(call.arguments as Map);
          return konuSonucu;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (call) async => call.method == 'checkPermissionStatus' ? 1 : null);
    giris('Demo');
  });

  test('yalnızca listedeki kullanıcı görür, yönetici olmak yetmez', () {
    expect(bildirimGonderebilir, isTrue);
    giris('DEMO');
    expect(bildirimGonderebilir, isTrue);
    giris('Ahmet', admin: true);
    expect(bildirimGonderebilir, isFalse);
    giris('Demo2');
    expect(bildirimGonderebilir, isFalse);
    giris('Demo');
    AuthorizationSession.instance.reset();
    expect(bildirimGonderebilir, isFalse);
  });

  test('kullanıcı adı girişten ve yeniden açılıştan sonra korunur', () async {
    SharedPreferences.setMockInitialValues(
        {'firma_id': 1, 'sirket_id': 2, 'sube_id': 3});
    final session = AuthorizationSession.instance;
    await session.login({
      'Id': 5,
      'Kullaniciadi': 'Demo',
      'Firmaid': 1,
      'Yetki': [
        {'Subeid': 3, 'Modulaltid': 1}
      ]
    });
    await session.selectBranch(2, 3);
    expect(session.userName, 'Demo');
    (await SharedPreferences.getInstance()).setString('token_final', 'x');
    await session.restore();
    expect(session.userName, 'Demo');
    await session.clear();
    expect(session.userName, '');
  });

  test('yanlış dosya ya da başka projenin anahtarı kaydedilmez', () async {
    for (final metin in ['boş', '{}', '[]', anahtar(proje: 'baska')]) {
      await expectLater(
          servis().anahtarKaydet(metin), throwsA(isA<BildirimHatasi>()));
    }
    expect(saklanan, isNull);
    await servis().anahtarKaydet(anahtar());
    expect(saklanan, isNotNull);
  });

  test('mesaj seçilen konuya, yalnızca veri olarak gider', () async {
    saklanan = anahtar();
    for (final hedef in BildirimHedefi.values) {
      await servis().gonder(baslik: ' FilERP ', mesaj: ' Bakım ', hedef: hedef);
    }
    expect(istekler.first.url.toString(),
        'https://fcm.googleapis.com/v1/projects/filerp/messages:send');
    final mesajlar = [
      for (final i in istekler) jsonDecode(i.body)['message'] as Map
    ];
    expect(mesajlar.map((m) => m['topic']), ['filerp_test', 'filerp_herkes']);
    expect(mesajlar.first['data'], {'baslik': 'FilERP', 'mesaj': 'Bakım'});
    expect(mesajlar.first.containsKey('notification'), isFalse);
    expect((await servis().gecmis()).map((g) => g.hedef),
        ['Herkes', 'Test cihazları']);
  });

  test('yetkisiz, anahtarsız ve reddedilen gönderim geçmişe yazılmaz',
      () async {
    Future<void> gonder() => servis()
        .gonder(baslik: 'a', mesaj: 'b', hedef: BildirimHedefi.test);
    await expectLater(gonder(), throwsA(isA<BildirimHatasi>()));
    saklanan = anahtar();
    giris('Ahmet', admin: true);
    await expectLater(gonder(), throwsA(isA<BildirimHatasi>()));
    expect(istekler, isEmpty);
    giris('Demo');
    durum = 403;
    await expectLater(
        gonder(),
        throwsA(isA<BildirimHatasi>()
            .having((e) => e.mesaj, 'mesaj', contains('iptal'))));
    expect(await servis().gecmis(), isEmpty);
  });

  Future<void> ac(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(Brightness.light),
        home: BildirimGonderPage(
            service: servis(), dosyaSec: () async => anahtar())));
    await tester.pumpAndSettle();
  }

  testWidgets('anahtar yüklenir, onaydan sonra gönderilir', (tester) async {
    await ac(tester);
    final buton = find.byKey(const ValueKey('bildirim-gonder'));
    expect(tester.widget<FilledButton>(buton).onPressed, isNull);
    await tester.tap(find.text('Dosya seç'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Bu telefonda yüklü'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('bildirim-mesaj')), 'Yarın bakım var');
    await tester.tap(find.text('Herkes'));
    await tester.pumpAndSettle();
    await tester.tap(buton);
    await tester.pumpAndSettle();
    expect(find.text('Herkese gönderilsin mi?'), findsOneWidget);
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(istekler, isEmpty);

    await tester.tap(buton);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Gönder').last);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(istekler, hasLength(1));
    expect(find.text('Bu telefondan gönderilenler'), findsOneWidget);
  });

  testWidgets('emoji imlecin yerine ve son yazılan alana eklenir',
      (tester) async {
    saklanan = anahtar();
    await ac(tester);
    final mesaj = find.byKey(const ValueKey('bildirim-mesaj'));
    final baslik = find.byKey(const ValueKey('bildirim-baslik'));
    String metin(Finder f) => tester.widget<TextField>(f).controller!.text;
    await tester.tap(find.byKey(const ValueKey('bildirim-emoji')));
    await tester.pumpAndSettle();
    await tester.enterText(mesaj, 'Bakım şğüöçıİ');
    tester.widget<TextField>(mesaj).controller!.selection =
        const TextSelection.collapsed(offset: 5);
    await tester.tap(find.text('🛠️'));
    await tester.tap(find.text('🇹🇷'));
    await tester.pump();
    expect(metin(mesaj), 'Bakım🛠️🇹🇷 şğüöçıİ');

    await tester.enterText(baslik, 'a' * 59);
    await tester.tap(find.text('📢').first);
    await tester.tap(find.text('📢').first);
    await tester.pump();
    expect(metin(baslik), '${'a' * 59}📢');

    await tester.tap(find.text('Emojileri kapat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bildirim-gonder')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Gönder').last);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final giden = jsonDecode(utf8.decode(istekler.single.bodyBytes));
    expect(giden['message']['data']['mesaj'], 'Bakım🛠️🇹🇷 şğüöçıİ');
  });

  testWidgets('test cihazı seçimi yalnızca abonelik olursa değişir',
      (tester) async {
    await ac(tester);
    final secim = find.byKey(const ValueKey('bildirim-test-cihazi'));
    konuSonucu = false;
    await tester.tap(secim);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(secim).value, isFalse);
    konuSonucu = true;
    await tester.tap(secim);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(secim).value, isTrue);
    expect(konular.last, {'ad': 'filerp_test', 'acik': true});
  });

  testWidgets('oturum başkasına geçince sayfa kapanır', (tester) async {
    await ac(tester);
    giris('Ahmet', admin: true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bildirim-gonder')), findsNothing);
  });

  testWidgets('uygulama açıkken gelen duyuru kart olarak görünür',
      (tester) async {
    final alici = BildirimAlici.instance;
    await alici.baslat();
    expect(konular.single, {'ad': 'filerp_herkes', 'acik': true});
    await tester.pumpWidget(MaterialApp(
        navigatorKey: alici.navigatorKey,
        home: const Scaffold(body: SizedBox())));
    await messenger.handlePlatformMessage(
        BildirimAlici.kanal.name,
        const StandardMethodCodec().encodeMethodCall(const MethodCall(
            'mesaj', {'baslik': 'FilERP', 'mesaj': 'Bakım var'})),
        (_) {});
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('FilERP\nBakım var'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('FilERP\nBakım var'), findsNothing);
  });
}
