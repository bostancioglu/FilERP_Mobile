import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../helpers/ui_feedback.dart';
import '../../services/auth/authorization_session.dart';
import '../../services/bildirim/bildirim_alici.dart';
import '../../services/bildirim/bildirim_gonder_service.dart';
import '../../services/bildirim/bildirim_yetki.dart';
import '../../widgets/erp_page_style.dart';

const _emojiler = [
  '📢', '🔔', '📣', '📌', '⚠️', '❗', 'ℹ️', '✅', //
  '❌', '🛠️', '🔧', '⚙️', '⏰', '📅', '🚀', '🎉', //
  '🎁', '🔥', '⭐', '💡', '📦', '🚚', '🏭', '🏪', //
  '🧾', '💰', '💳', '💵', '📈', '📉', '📊', '🔒', //
  '📱', '💻', '☎️', '📧', '📍', '🇹🇷', '❤️', '🌙', //
  '👍', '👏', '🙏', '🤝', '👋', '💪', '😊', '😀', //
  '😉', '😍', '🤔', '😢', '☀️', '❄️', '🌹', '☕', //
];

class BildirimGonderPage extends StatefulWidget {
  const BildirimGonderPage({super.key, this.service, this.dosyaSec});
  final BildirimGonderService? service;

  /// Testlerde dosya seçicinin yerine geçer.
  final Future<String?> Function()? dosyaSec;

  @override
  State<BildirimGonderPage> createState() => _BildirimGonderPageState();
}

class _BildirimGonderPageState extends State<BildirimGonderPage> {
  late final _service = widget.service ?? BildirimGonderService();
  final _baslik = TextEditingController(text: 'FilERP');
  final _mesaj = TextEditingController();
  final _baslikOdak = FocusNode(), _mesajOdak = FocusNode();

  /// Emoji, en son yazılan alana eklenir.
  bool _baslikYaziliyor = false, _emojiAcik = false;
  var _hedef = BildirimHedefi.test;
  static const _baslikSiniri = 60, _mesajSiniri = 400;
  bool _yukleniyor = true, _anahtar = false, _testCihazi = false;
  bool _izin = true, _gonderiliyor = false, _testDegisiyor = false;
  List<GonderilenBildirim> _gecmis = const [];

  @override
  void initState() {
    super.initState();
    _baslikOdak.addListener(() {
      if (_baslikOdak.hasFocus) _baslikYaziliyor = true;
    });
    _mesajOdak.addListener(() {
      if (_mesajOdak.hasFocus) _baslikYaziliyor = false;
    });
    _yukle();
  }

  @override
  void dispose() {
    _baslik.dispose();
    _mesaj.dispose();
    _baslikOdak.dispose();
    _mesajOdak.dispose();
    super.dispose();
  }

  void _emojiEkle(String emoji) {
    final alan = _baslikYaziliyor ? _baslik : _mesaj;
    final sinir = _baslikYaziliyor ? _baslikSiniri : _mesajSiniri;
    final metin = alan.text;
    final secim = alan.selection.isValid
        ? alan.selection
        : TextSelection.collapsed(offset: metin.length);
    final yeni = secim.textBefore(metin) + emoji + secim.textAfter(metin);
    if (yeni.characters.length > sinir) return;
    alan.value = TextEditingValue(
        text: yeni,
        selection:
            TextSelection.collapsed(offset: secim.start + emoji.length));
  }

  Future<void> _yukle() async {
    var anahtar = false;
    try {
      anahtar = await _service.anahtarVar();
    } catch (_) {}
    final alici = BildirimAlici.instance;
    final test = alici.destekli && await alici.testCihazi();
    final izin = !alici.destekli || await alici.izinVar();
    final gecmis = await _service.gecmis();
    if (!mounted) return;
    setState(() {
      _anahtar = anahtar;
      _testCihazi = test;
      _izin = izin;
      _gecmis = gecmis;
      _yukleniyor = false;
    });
  }

  Future<String?> _dosyaOku() async {
    final dosya = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Anahtar', extensions: [
        'json'
      ], mimeTypes: [
        'application/json',
        'application/octet-stream',
        'text/plain'
      ], uniformTypeIdentifiers: [
        'public.json'
      ])
    ]);
    return dosya?.readAsString();
  }

  Future<void> _anahtarYukle() async {
    try {
      final metin = await (widget.dosyaSec ?? _dosyaOku)();
      if (metin == null) return;
      await _service.anahtarKaydet(metin);
      if (!mounted) return;
      setState(() => _anahtar = true);
      UiFeedback.showSuccess(context,
          'Anahtar bu telefona kaydedildi. İndirdiğiniz dosyayı artık silin.');
    } on BildirimHatasi catch (e) {
      if (mounted) UiFeedback.showError(context, e.mesaj);
    } catch (_) {
      if (mounted) UiFeedback.showError(context, 'Anahtar dosyası okunamadı.');
    }
  }

  Future<void> _anahtarKaldir() async {
    final onay = await UiFeedback.confirm(context,
        title: 'Anahtar kaldırılsın mı?',
        message: 'Bu telefondan bildirim göndermek için anahtarı yeniden '
            'yüklemeniz gerekir.',
        confirmLabel: 'Kaldır');
    if (!onay) return;
    await _service.anahtarSil();
    if (mounted) setState(() => _anahtar = false);
  }

  Future<void> _testDegistir(bool acik) async {
    setState(() => _testDegisiyor = true);
    final oldu = await BildirimAlici.instance.testCihaziYap(acik);
    if (!mounted) return;
    setState(() {
      _testDegisiyor = false;
      if (oldu) _testCihazi = acik;
    });
    if (!oldu) {
      UiFeedback.showError(context,
          'Değiştirilemedi. İnterneti ve telefonda Google servislerini kontrol edin.');
    }
  }

  Future<void> _gonder() async {
    FocusScope.of(context).unfocus();
    if (_baslik.text.trim().isEmpty || _mesaj.text.trim().isEmpty) {
      UiFeedback.showWarning(context, 'Başlık ve mesaj yazın.');
      return;
    }
    final herkes = _hedef == BildirimHedefi.herkes;
    final onay = await UiFeedback.confirm(context,
        title: herkes ? 'Herkese gönderilsin mi?' : 'Test bildirimi gönderilsin mi?',
        message: herkes
            ? 'Bu mesaj, bildirim özelliği olan sürümü kullanan bütün '
                'firmaların kullanıcılarına gider ve geri alınamaz.'
            : 'Bu mesaj yalnızca test cihazlarına gider.',
        confirmLabel: 'Gönder');
    if (!onay || !mounted) return;
    setState(() => _gonderiliyor = true);
    try {
      await _service.gonder(
          baslik: _baslik.text, mesaj: _mesaj.text, hedef: _hedef);
      final gecmis = await _service.gecmis();
      if (!mounted) return;
      setState(() {
        _gecmis = gecmis;
        _mesaj.clear();
      });
      UiFeedback.showSuccess(context, 'Bildirim gönderildi: ${_hedef.ad}');
    } on BildirimHatasi catch (e) {
      if (mounted) UiFeedback.showError(context, e.mesaj);
    } catch (_) {
      if (mounted) UiFeedback.showError(context, 'Bildirim gönderilemedi.');
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: AuthorizationSession.instance,
      builder: (context, _) => Scaffold(
          appBar: ErpPageAppBar(
              context: context, title: const Text('Bildirim Gönder')),
          body: !bildirimGonderebilir
              ? const Center(child: Text('Bu ekran için yetkiniz yok.'))
              : _yukleniyor
                  ? const Center(child: CircularProgressIndicator())
                  : _icerik(context)));

  Widget _icerik(BuildContext context) {
    final alici = BildirimAlici.instance;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(
          margin: EdgeInsets.zero,
          child: ListTile(
              leading: Icon(_anahtar ? Icons.key_rounded : Icons.key_off_rounded),
              title: const Text('Gönderim anahtarı'),
              subtitle: Text(_anahtar
                  ? 'Bu telefonda yüklü'
                  : 'Firebase\'den indirdiğiniz dosyayı seçin'),
              trailing: TextButton(
                  onPressed: _gonderiliyor
                      ? null
                      : _anahtar
                          ? _anahtarKaldir
                          : _anahtarYukle,
                  child: Text(_anahtar ? 'Kaldır' : 'Dosya seç')))),
      const SizedBox(height: 8),
      Card(
          margin: EdgeInsets.zero,
          child: alici.destekli
              ? SwitchListTile(
                  key: const ValueKey('bildirim-test-cihazi'),
                  title: const Text('Bu telefon test cihazı'),
                  subtitle: Text(_izin
                      ? 'Test mesajları bu telefona da düşer'
                      : 'Bildirim izni kapalı. Telefonun ayarlarından açın.'),
                  value: _testCihazi,
                  onChanged: _testDegisiyor ? null : _testDegistir)
              : const ListTile(
                  leading: Icon(Icons.info_outline_rounded),
                  title: Text('Bu telefona bildirim düşmez'),
                  subtitle: Text('Buradan Android telefonlara gönderebilirsiniz.'))),
      const SizedBox(height: 20),
      TextField(
          key: const ValueKey('bildirim-baslik'),
          controller: _baslik,
          focusNode: _baslikOdak,
          maxLength: _baslikSiniri,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Başlık')),
      const SizedBox(height: 8),
      TextField(
          key: const ValueKey('bildirim-mesaj'),
          controller: _mesaj,
          focusNode: _mesajOdak,
          maxLength: _mesajSiniri,
          minLines: 3,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
              labelText: 'Mesaj', alignLabelWithHint: true)),
      Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
              key: const ValueKey('bildirim-emoji'),
              onPressed: () => setState(() => _emojiAcik = !_emojiAcik),
              icon: Icon(_emojiAcik
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.emoji_emotions_outlined),
              label: Text(_emojiAcik ? 'Emojileri kapat' : 'Emoji ekle'))),
      if (_emojiAcik)
        // Dokunmak yazı alanının odağını ve imleci bozmaz.
        TextFieldTapRegion(
            child: Wrap(children: [
          for (final e in _emojiler)
            InkWell(
                canRequestFocus: false,
                borderRadius: BorderRadius.circular(10),
                onTap: () => _emojiEkle(e),
                child: SizedBox.square(
                    dimension: 44,
                    child: Center(
                        child: Text(e, style: const TextStyle(fontSize: 24)))))
        ])),
      const SizedBox(height: 8),
      SegmentedButton<BildirimHedefi>(
          segments: [
            for (final h in BildirimHedefi.values)
              ButtonSegment(value: h, label: Text(h.ad))
          ],
          selected: {_hedef},
          onSelectionChanged: _gonderiliyor
              ? null
              : (secim) => setState(() => _hedef = secim.first)),
      const SizedBox(height: 20),
      _baslikYazisi('Önizleme'),
      ListenableBuilder(
          listenable: Listenable.merge([_baslik, _mesaj]),
          builder: (_, __) => _onizleme(context)),
      const SizedBox(height: 20),
      FilledButton.icon(
          key: const ValueKey('bildirim-gonder'),
          onPressed: _gonderiliyor || !_anahtar ? null : _gonder,
          icon: _gonderiliyor
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.send_rounded),
          label: Text(_gonderiliyor ? 'Gönderiliyor' : 'Gönder')),
      if (!_anahtar)
        const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Göndermek için önce anahtarı yükleyin.',
                textAlign: TextAlign.center)),
      if (_gecmis.isNotEmpty) ...[
        const SizedBox(height: 28),
        _baslikYazisi('Bu telefondan gönderilenler'),
        for (final g in _gecmis)
          Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                  title: Text(g.baslik),
                  subtitle: Text('${g.mesaj}\n${g.hedef} · '
                      '${DateFormat('dd.MM.yyyy HH:mm').format(g.tarih)}'),
                  isThreeLine: true)),
      ],
    ]);
  }

  Widget _baslikYazisi(String metin) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(metin,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)));

  Widget _onizleme(BuildContext context) {
    final renk = Theme.of(context).colorScheme;
    final mesaj = _mesaj.text.trim();
    return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: renk.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: renk.outlineVariant)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('FilERP Mobile · şimdi',
                    style:
                        TextStyle(fontSize: 12, color: renk.onSurfaceVariant)),
                const SizedBox(height: 4),
                Text(_baslik.text.trim(),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(mesaj.isEmpty ? 'Mesajınız burada görünür' : mesaj,
                    style: TextStyle(
                        color: mesaj.isEmpty ? renk.onSurfaceVariant : null)),
              ])),
          const SizedBox(width: 12),
          Image.asset('assets/images/logo_filerp.png',
              width: 44, height: 44, semanticLabel: 'FilERP'),
        ]));
  }
}
