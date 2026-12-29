import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/number_format_helper.dart';
import '../../../helpers/response.dart';
import '../../../models/entities/fatura/fatura_tarih_araligi.dart';
import '../../../services/auth/authorization_session.dart';
import '../../../services/siparis/siparis_onay_service.dart';
import '../../../widgets/document_filter_button.dart';
import '../../../widgets/permission_page.dart';
import '../../../widgets/yetki_hatasi_widget.dart';

Future<String> _token() async =>
    (await SharedPreferences.getInstance()).getString('token_final') ?? '';

String _money(num value) => '${NumberFormatHelper.format(value.toDouble())} TL';

class SiparisOnayPage extends StatefulWidget {
  final SiparisOnayTuru tur;
  int get onayModulu => tur.modul;

  const SiparisOnayPage({super.key, required this.tur});

  @override
  State<SiparisOnayPage> createState() => _SiparisOnayPageState();
}

class _SiparisOnayPageState extends State<SiparisOnayPage> {
  late final _service = SiparisOnayService(widget.tur);
  static const _allDates = FaturaTarihAraligi();
  var _dateRange = _allDates;
  late Future<List<OnayBekleyenSiparis>> _orders = _load();

  Future<List<OnayBekleyenSiparis>> _load() async =>
      _service.bekleyenler(await _token());

  Future<void> _refresh() async {
    final request = _load();
    setState(() {
      _orders = request;
    });
    try {
      await request;
    } catch (_) {
      // FutureBuilder displays the error.
    }
  }

  Future<void> _open(OnayBekleyenSiparis order) async {
    final message = await Navigator.of(context).push<String>(
      PermissionMaterialPageRoute<String>(
        builder: (_) => SiparisOnayDetayPage(tur: widget.tur, order: order),
      ),
    );
    if (!mounted) return;
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.tur.baslik), actions: [
          DocumentFilterButton(
            status: null,
            showStatus: false,
            dateRange: _dateRange,
            resetDateRange: _allDates,
            onApply: (selection) =>
                setState(() => _dateRange = selection.dateRange!),
          ),
          IconButton(
              onPressed: _refresh,
              tooltip: 'Yenile',
              icon: const Icon(Icons.refresh)),
        ]),
        body: FutureBuilder<List<OnayBekleyenSiparis>>(
          future: _orders,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _loadError(snapshot.error, _refresh);
            final pending = snapshot.requireData;
            final orders = pending
                .where((order) => _dateRange.kapsar(order.tarih))
                .toList();
            if (orders.isEmpty) {
              return Center(
                child: Text(pending.isEmpty
                    ? 'Onay sıranız gelen sipariş bulunamadı.'
                    : 'Seçilen tarih aralığında bekleyen sipariş yok.'),
              );
            }
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(12),
                itemCount: orders.length,
                itemBuilder: (context, index) {
                  final order = orders[index];
                  return Card(
                      child: ListTile(
                    title: Text(order.belgeNo),
                    subtitle: Text([
                      order.cari,
                      if (order.tarih != null)
                        DateFormat('dd.MM.yyyy').format(order.tarih!),
                      'Onay sırası ${order.sira}',
                      if (order.toplam != null) _money(order.toplam!),
                    ].where((part) => part.isNotEmpty).join(' · ')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(order),
                  ));
                },
              ),
            );
          },
        ),
      );
}

class SiparisOnayDetayPage extends StatefulWidget {
  final SiparisOnayTuru tur;
  final OnayBekleyenSiparis order;
  int get onayModulu => tur.modul;

  const SiparisOnayDetayPage(
      {super.key, required this.tur, required this.order});

  @override
  State<SiparisOnayDetayPage> createState() => _SiparisOnayDetayPageState();
}

class _SiparisOnayDetayPageState extends State<SiparisOnayDetayPage> {
  late final _service = SiparisOnayService(widget.tur);
  late var _details = _load();
  bool _busy = false;
  String? _message;

  Future<({List<SiparisOnayKalemi> rows, int last})> _load() async {
    final token = await _token();
    final pending = await _service.bekleyenler(token);
    if (!pending.any(
        (row) => row.id == widget.order.id && row.sira == widget.order.sira)) {
      throw Exception('Siparişin onay sırası değişti.');
    }
    final rows = await _service.kalemler(token, widget.order.id);
    final last = await _service.sonSira(token, widget.order.id);
    if (last < widget.order.sira) throw Exception('Onay sırası doğrulanamadı.');
    return (rows: rows, last: last);
  }

  void _refresh() {
    final request = _load();
    setState(() {
      _details = request;
    });
  }

  Future<void> _act({SiparisOnayKalemi? line, bool last = false}) async {
    if (_busy) return;
    final session = AuthorizationSession.instance;
    final revision = session.revision;
    final access = line == null ? Access.update : Access.create;
    if (!session.can(widget.onayModulu, access)) return;
    final title = line != null
        ? 'Kalemi Onayla'
        : last
            ? 'Sipariş Onayını Tamamla'
            : 'Sonraki Onaycıya Gönder';
    final confirmation = line != null
        ? '${line.stok} · ${_quantity(line.oncekiMiktar)} ${line.birim}'
        : last
            ? '${widget.order.belgeNo} numaralı siparişin onay süreci tamamlanacak.'
            : '${widget.order.belgeNo} numaralı sipariş bir sonraki onaycıya aktarılacak.';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(confirmation),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Vazgeç')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Onayla')),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy || revision != session.revision)
      return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final token = await _token();
      if (!mounted || revision != session.revision) return;
      if (line == null) {
        await _service.sirayiTamamla(token, widget.order, tamamlanacak: last);
        if (!mounted || revision != session.revision) return;
        Navigator.pop(
            context,
            last
                ? 'Sipariş onayı tamamlandı.'
                : 'Sipariş sonraki onaycıya gönderildi.');
      } else {
        await _service.kalemiOnayla(token, widget.order, line);
        if (!mounted || revision != session.revision) return;
        _refresh();
        setState(() => _message = 'Kalem onaylandı.');
      }
    } catch (error) {
      if (!mounted || revision != session.revision) return;
      _refresh();
      setState(
          () => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _quantity(num? value) =>
      value == null ? '–' : NumberFormat('#,##0.######', 'tr_TR').format(value);

  String _status(SiparisOnayKalemi line) {
    if (line.onceReddedildi) return 'Önceki aşamada reddedildi';
    return switch (line.durum) {
      1 => 'Onaylandı',
      2 => 'Şartlı onaylandı',
      3 => 'Reddedildi',
      _ => 'Onay bekliyor',
    };
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_busy,
        child: Scaffold(
          appBar: AppBar(title: Text(widget.order.belgeNo), actions: [
            IconButton(
                onPressed: _busy ? null : _refresh,
                tooltip: 'Yenile',
                icon: const Icon(Icons.refresh)),
          ]),
          body: Column(children: [
            if (_busy) const LinearProgressIndicator(),
            if (_message != null)
              Padding(
                  padding: const EdgeInsets.all(12), child: Text(_message!)),
            Expanded(
              child: FutureBuilder<({List<SiparisOnayKalemi> rows, int last})>(
                future: _details,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError)
                    return _loadError(snapshot.error, _refresh);
                  final detail = snapshot.requireData;
                  return _content(detail.rows, detail.last);
                },
              ),
            ),
          ]),
        ),
      );

  Widget _content(List<SiparisOnayKalemi> rows, int last) {
    final session = AuthorizationSession.instance;
    final canApprove = session.can(widget.onayModulu, Access.create);
    final canAdvance = session.can(widget.onayModulu, Access.update);
    final ready = rows.isNotEmpty &&
        rows.every((row) => row.onceReddedildi || row.kararVerildi);
    final finalStep = widget.order.sira == last ||
        (rows.isNotEmpty && rows.every((row) => row.hareketDurumu == 3));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(widget.order.cari, style: Theme.of(context).textTheme.titleLarge),
        Text('Onay sırası ${widget.order.sira} / $last'),
        if (widget.order.aciklama.isNotEmpty) Text(widget.order.aciklama),
        if (widget.order.toplam != null) Text(_money(widget.order.toplam!)),
        const SizedBox(height: 12),
        if (rows.isEmpty) const Text('Sipariş kalemi bulunamadı.'),
        for (final line in rows)
          Card(
              child: ListTile(
            title:
                Text(line.stok.isEmpty ? 'Kalem ${line.hareketId}' : line.stok),
            subtitle: Text([
              '${_quantity(line.onayMiktari ?? line.oncekiMiktar)} ${line.birim}'
                  .trim(),
              if (line.fiyat != null) 'Fiyat ${_money(line.fiyat!)}',
              if (line.toplam != null) 'Toplam ${_money(line.toplam!)}',
              _status(line),
              if (line.aciklama.isNotEmpty) line.aciklama,
            ].join('\n')),
            trailing: canApprove && line.onaylanabilir
                ? IconButton(
                    tooltip: 'Kalemi Onayla',
                    onPressed: _busy ? null : () => _act(line: line),
                    icon: const Icon(Icons.check_circle_outline),
                  )
                : null,
          )),
        if (canAdvance && rows.isNotEmpty) ...[
          const SizedBox(height: 12),
          if (!ready)
            const Text('Devam etmek için bekleyen kalemleri onaylayın.'),
          FilledButton(
            onPressed: !_busy && ready ? () => _act(last: finalStep) : null,
            child: Text(finalStep
                ? 'Sipariş Onayını Tamamla'
                : 'Sonraki Onaycıya Gönder'),
          ),
        ]
      ],
    );
  }
}

Widget _loadError(Object? error, VoidCallback retry) {
  if (error is YetkiHatasi) return const YetkiHatasiWidget();
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(
            error is Exception
                ? error.toString().replaceFirst('Exception: ', '')
                : 'Sipariş onay bilgileri alınamadı.',
            textAlign: TextAlign.center),
        TextButton(onPressed: retry, child: const Text('Tekrar Dene')),
      ]),
    ),
  );
}
