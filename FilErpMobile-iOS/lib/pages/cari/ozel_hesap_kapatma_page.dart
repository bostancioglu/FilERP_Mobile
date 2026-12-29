import 'package:FilERP/theme/erp_motion.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/belge_turu_couples.dart';
import '../../helpers/number_format_helper.dart';
import '../../helpers/response.dart';
import '../../services/auth/authorization_session.dart';
import '../../services/cari/ozel_hesap_kapatma_service.dart';
import '../../models/entities/fatura/fatura_tarih_araligi.dart';
import '../../widgets/document_filter_button.dart';
import '../../widgets/erp_selector.dart';
import '../../widgets/yetki_hatasi_widget.dart';

typedef _KapatmaVerisi = ({
  List<KapatmaHareketi> hareketler,
  List<HesapKapatma> gecmis,
});

class OzelHesapKapatmaPage extends StatefulWidget {
  final int cariId;
  final String cariAdi;

  const OzelHesapKapatmaPage({
    super.key,
    required this.cariId,
    required this.cariAdi,
  });

  @override
  State<OzelHesapKapatmaPage> createState() => _OzelHesapKapatmaPageState();
}

class _OzelHesapKapatmaPageState extends State<OzelHesapKapatmaPage> {
  final _service = OzelHesapKapatmaService();
  final _tutar = TextEditingController();
  final _aciklama = TextEditingController();
  late Future<_KapatmaVerisi> _veri;
  var _gecmisAraligi = FaturaTarihAraligi.sonUcAy();
  KapatmaHareketi? _borc, _alacak;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _veri = _load();
  }

  @override
  void dispose() {
    _tutar.dispose();
    _aciklama.dispose();
    super.dispose();
  }

  Future<String> _token() async =>
      (await SharedPreferences.getInstance()).getString('token_final') ?? '';

  Future<_KapatmaVerisi> _load() async {
    final token = await _token();
    final results = await Future.wait([
      _service.hareketler(token, widget.cariId),
      _service.gecmis(token, widget.cariId),
    ]);
    return (
      hareketler: results[0] as List<KapatmaHareketi>,
      gecmis: results[1] as List<HesapKapatma>,
    );
  }

  void _refresh() {
    final request = _load();
    setState(() {
      _borc = _alacak = null;
      _tutar.clear();
      _veri = request;
    });
  }

  String _money(int kurus) => NumberFormatHelper.format(kurus / 100);
  String _belge(KapatmaHareketi row) => row.belgeNo.isEmpty
      ? BelgeTuruCouples.adById(row.belgeTuru)
      : row.belgeNo;

  String _secenek(KapatmaHareketi row) => [
        _belge(row),
        if (row.tarih != null) DateFormat('dd.MM.yyyy').format(row.tarih!),
        if (row.doviz.isNotEmpty) row.doviz,
        'Kalan ${_money(row.kalanKurus)} TL',
      ].join(' · ');

  int? get _limit {
    final borc = _borc;
    final alacak = _alacak;
    return borc == null || alacak == null
        ? null
        : math.min(borc.kalanKurus, alacak.kalanKurus);
  }

  Future<void> _sec(List<KapatmaHareketi> all, {required bool borc}) async {
    final other = borc ? _alacak : _borc;
    final items = all
        .where((row) =>
            row.acik &&
            (borc ? row.borc : row.alacak) &&
            (other == null || row.eslesebilir(other)))
        .toList();
    final selected = await showErpSelector<KapatmaHareketi>(
      context: context,
      title: borc ? 'Borç hareketi seç' : 'Alacak hareketi seç',
      hintText: 'Belge numarası ara',
      items: items,
      itemText: _secenek,
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (borc) {
        _borc = selected;
      } else {
        _alacak = selected;
      }
      _message = null;
      final limit = _limit;
      _tutar.text = limit == null ? '' : _money(limit).replaceAll('.', '');
    });
  }

  Future<void> _save(TabController tabs) async {
    final borc = _borc;
    final alacak = _alacak;
    final limit = _limit;
    if (_busy || borc == null || alacak == null || limit == null) return;
    final kurus = (NumberFormatHelper.parse(_tutar.text) * 100).round();
    if (kurus <= 0 || kurus > limit) {
      setState(
          () => _message = 'Tutar 0 ile ${_money(limit)} TL arasında olmalı.');
      return;
    }
    final session = AuthorizationSession.instance;
    final revision = session.revision;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kapatmayı onayla'),
        content: Text('Borç: ${_belge(borc)}\nAlacak: ${_belge(alacak)}\n'
            'Kapatılacak tutar: ${_money(kurus)} TL'),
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
      await _service.kaydet(
          token: token,
          cariId: widget.cariId,
          borcId: borc.id,
          alacakId: alacak.id,
          tutarKurus: kurus,
          aciklama: _aciklama.text.trim());
      if (!mounted || revision != session.revision) return;
      _aciklama.clear();
      _refresh();
      setState(() => _message = 'Kapatma kaydedildi.');
      tabs.animateTo(0);
    } catch (error) {
      if (!mounted || revision != session.revision) return;
      _refresh();
      setState(
          () => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo(HesapKapatma record, String documents) async {
    final id = record.id;
    final session = AuthorizationSession.instance;
    if (_busy || id == null || id.isEmpty || !session.can(208, Access.delete))
      return;
    final revision = session.revision;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kapatma geri alınsın mı?'),
        content: Text('$documents\n'
            'Tutar: ${_money(record.tutarKurus)} TL\n\n'
            'Bu tutar borç ve alacak hareketlerinin açık tutarına eklenecek.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Geri Al'),
          ),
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
      await _service.geriAl(token, id);
      if (!mounted || revision != session.revision) return;
      _refresh();
      setState(() => _message = 'Kapatma geri alındı.');
    } catch (error) {
      if (!mounted || revision != session.revision) return;
      _refresh();
      setState(
          () => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = AuthorizationSession.instance.can(208, Access.create);
    return DefaultTabController(
      animationDuration:
          ErpMotion.reduced(context) ? Duration.zero : kTabScrollDuration,
      length: canCreate ? 2 : 1,
      child: Builder(builder: (tabContext) {
        final tabs = DefaultTabController.of(tabContext);
        return PopScope(
          canPop: !_busy,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Özel Hesap Kapatma'),
              actions: [
                IconButton(
                    tooltip: 'Yenile',
                    icon: const Icon(Icons.refresh),
                    onPressed: _busy ? null : _refresh),
              ],
              bottom: canCreate
                  ? const TabBar(
                      tabs: [Tab(text: 'Geçmiş'), Tab(text: 'Yeni Kapatma')])
                  : null,
            ),
            body: SafeArea(
              child: Column(children: [
                if (_busy) const LinearProgressIndicator(),
                ListTile(
                  leading: const Icon(Icons.business_outlined),
                  title: Text(widget.cariAdi),
                  trailing: ListenableBuilder(
                    listenable: tabs,
                    builder: (context, _) => tabs.index != 0 || _busy
                        ? const SizedBox.shrink()
                        : DocumentFilterButton(
                            status: null,
                            showStatus: false,
                            dateRange: _gecmisAraligi,
                            onApply: (selection) => setState(() {
                              _gecmisAraligi = selection.dateRange!;
                            }),
                          ),
                  ),
                ),
                if (_message != null)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text(_message!),
                  ),
                Expanded(
                  child: FutureBuilder<_KapatmaVerisi>(
                    future: _veri,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        if (snapshot.error is YetkiHatasi) {
                          return const YetkiHatasiWidget();
                        }
                        return Center(
                            child: TextButton(
                                onPressed: _refresh,
                                child: const Text(
                                    'Bilgiler alınamadı. Tekrar dene')));
                      }
                      final data = snapshot.requireData;
                      return canCreate
                          ? TabBarView(
                              physics: _busy
                                  ? const NeverScrollableScrollPhysics()
                                  : null,
                              children: [
                                _history(data),
                                _newClosure(data.hareketler, tabs)
                              ],
                            )
                          : _history(data);
                    },
                  ),
                ),
              ]),
            ),
          ),
        );
      }),
    );
  }

  Widget _history(_KapatmaVerisi data) {
    if (data.gecmis.isEmpty) {
      return const Center(child: Text('Kapatma kaydı bulunamadı.'));
    }
    final records = data.gecmis
        .where((record) => _gecmisAraligi.kapsar(record.tarih))
        .toList();
    if (records.isEmpty) {
      return const Center(
          child: Text('Bu tarih aralığında kapatma kaydı yok.'));
    }
    final dateFormat = DateFormat('dd.MM.yyyy');
    final rows = {for (final row in data.hareketler) row.id: row};
    final canUndo = AuthorizationSession.instance.can(208, Access.delete);
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: records.length,
      itemBuilder: (context, index) {
        final record = records[index];
        final borc = rows[record.borcId];
        final alacak = rows[record.alacakId];
        final documents =
            'Borç: ${borc == null ? record.borcId : _belge(borc)}\n'
            'Alacak: ${alacak == null ? record.alacakId : _belge(alacak)}';
        return Card(
          child: ListTile(
            title: Text('${_money(record.tutarKurus)} TL'),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(record.tarih == null
                    ? 'Tarih belirtilmemiş'
                    : dateFormat.format(record.tarih!)),
                Text(record.aciklama.isEmpty
                    ? documents
                    : '$documents\n${record.aciklama}'),
              ],
            ),
            trailing: canUndo && record.id?.isNotEmpty == true
                ? IconButton(
                    tooltip: 'Geri Al',
                    icon: const Icon(Icons.undo_rounded),
                    onPressed: _busy ? null : () => _undo(record, documents),
                  )
                : null,
          ),
        );
      },
    );
  }

  Widget _newClosure(List<KapatmaHareketi> rows, TabController tabs) {
    final open = rows.where((row) => row.acik).toList();
    final debtCurrencies =
        open.where((row) => row.borc).map((row) => row.dovizId).toSet();
    final receivableCurrencies =
        open.where((row) => row.alacak).map((row) => row.dovizId).toSet();
    final currencies = debtCurrencies.intersection(receivableCurrencies);
    if (currencies.isEmpty) {
      return const Center(
        child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('Aynı dövizde açık borç ve alacak bulunamadı.',
                textAlign: TextAlign.center)),
      );
    }
    final candidates =
        open.where((row) => currencies.contains(row.dovizId)).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _hareketSecimi(
            'Borç hareketi', _borc, () => _sec(candidates, borc: true)),
        _hareketSecimi(
            'Alacak hareketi', _alacak, () => _sec(candidates, borc: false)),
        if (_borc != null || _alacak != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                          _borc = _alacak = null;
                          _tutar.clear();
                          _message = null;
                        }),
                child: const Text('Seçimleri temizle')),
          ),
        TextField(
          controller: _tutar,
          enabled: _limit != null && !_busy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            TextInputFormatter.withFunction((prev, next) =>
                RegExp(r'^\d{0,12}([,.]\d{0,2})?$').hasMatch(next.text)
                    ? next.copyWith(text: next.text.replaceAll('.', ','))
                    : prev),
          ],
          decoration: InputDecoration(
            labelText: 'Kapatılacak tutar (TL)',
            helperText:
                _limit == null ? null : 'En fazla ${_money(_limit!)} TL',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
            controller: _aciklama,
            enabled: !_busy,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'Açıklama')),
        FilledButton(
          onPressed: _limit == null || _busy ? null : () => _save(tabs),
          child: Text(_busy ? 'Kaydediliyor…' : 'Kapatmayı Kaydet'),
        ),
      ],
    );
  }

  Widget _hareketSecimi(
          String label, KapatmaHareketi? row, VoidCallback onTap) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: Text(row == null
            ? 'Seçin'
            : [
                _secenek(row),
                'Tutar ${_money(row.toplamKurus)} TL · Kapatılan ${_money(row.kapatilanKurus)} TL',
              ].join('\n')),
        trailing: const Icon(Icons.chevron_right),
        onTap: _busy ? null : onTap,
      );
}
