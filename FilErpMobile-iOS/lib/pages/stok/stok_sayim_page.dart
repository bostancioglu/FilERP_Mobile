import 'package:FilERP/models/entities/fatura/fatura_tarih_araligi.dart';
import 'package:FilERP/widgets/document_filter_button.dart';
import 'package:FilERP/theme/erp_motion.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/ui_feedback.dart';
import '../../helpers/varsayilan_proje_helper.dart';
import '../../models/entities/depo/depo_dto.dart';
import '../../models/entities/depo/depoadres_dto.dart';
import '../../models/entities/proje/proje_dto.dart';
import '../../models/entities/stok/stok_dto.dart';
import '../../models/entities/stok/stok_list_dto.dart';
import '../../services/auth/authorization_session.dart';
import '../../services/auth/operation_visibility.dart';
import '../../services/depo/dat/dat_service.dart';
import '../../services/offline/offline_service.dart';
import '../../services/rapor/rapor_api.dart';
import '../../services/rapor/rapor_tablo_aktar.dart';
import '../../services/stok/stok_sayim_service.dart';
import '../../widgets/barkod_yazdir_sheet.dart';
import '../../widgets/erp_selector.dart';
import '../../widgets/quick_barcode_scan_sheet.dart';
import '../rapor/ortak/rapor_modelleri.dart';
import 'stok_sayim_alanlari.dart';

const int stokSayimModulu = 115;

String _belgeDurumu(RaporKayit row) =>
    row.i('Belgedurum') == 0 ? 'Taslak' : 'Tamamlandı';

String _sayimDurumu(RaporKayit row) => switch (row.i('Sayimdurum')) {
      4 => 'İşlendi',
      3 => 'Birleştirildi',
      2 => 'Pasif',
      _ => 'Aktif',
    };

String _name(Object? related, [String field = 'Ad']) =>
    related is Map ? '${related[field] ?? ''}' : '';

String _codeAndName(Object? related) => [_name(related, 'Kod'), _name(related)]
    .where((text) => text.isNotEmpty)
    .join(' · ');

// "I", "İ", "ı" and "i" all match while searching.
String _fold(String text) =>
    text.replaceAll('İ', 'i').toLowerCase().replaceAll('ı', 'i');

bool _matches(String query, Iterable<Object?> values) {
  final wanted = _fold(query.trim());
  return wanted.isEmpty ||
      values.any((value) => value != null && _fold('$value').contains(wanted));
}

class StokSayimPage extends StatefulWidget {
  const StokSayimPage({super.key});

  @override
  State<StokSayimPage> createState() => _StokSayimPageState();
}

class _StokSayimPageState extends State<StokSayimPage> {
  late final _service = SharedPreferences.getInstance()
      .then((prefs) => StokSayimService(prefs.getString('token_final') ?? ''));
  late Future<List<RaporKayit>> _documents = _load();

  final _offline = OfflineService.instance;
  bool _preparing = false;
  bool _onlyMine = true;
  FaturaTarihAraligi _tarih = FaturaTarihAraligi.sonUcAy();
  final _search = TextEditingController();
  bool get _localOnly => _offline.useOfflineData;

  @override
  void initState() {
    super.initState();
    _offline.isSyncing.addListener(_afterSync);
    _offline.isOnline.addListener(_reload);
    _offline.offlineMode.addListener(_reload);
    _offline.schedulePendingDocuments();
  }

  void _afterSync() {
    if (!_offline.isSyncing.value) _reload();
  }

  @override
  void dispose() {
    _offline.isSyncing.removeListener(_afterSync);
    _offline.isOnline.removeListener(_reload);
    _offline.offlineMode.removeListener(_reload);
    _search.dispose();
    super.dispose();
  }

  Future<List<RaporKayit>> _load() async {
    if (_localOnly) return [];
    _onlyMine = await OperationVisibility.enabled();
    final rows = (await (await _service).visibleDocuments())
        .where((r) => r.s('Id').isNotEmpty)
        .toList();
    return rows..sort((a, b) => b.s('Tarih').compareTo(a.s('Tarih')));
  }

  DateTime _localDate(OfflineQueueItem item) =>
      DateTime.tryParse(item.payload['date']?.toString() ?? '') ?? item.createdAt;

  bool _shownLocal(OfflineQueueItem item) =>
      _tarih.kapsar(_localDate(item)) &&
      _matches(_search.text, [
        for (final key in ['depotName', 'projectName', 'responsibleName', 'note', 'number'])
          item.payload[key],
        rapTarih(_localDate(item)),
      ]);

  bool _shown(RaporKayit row) =>
      _tarih.kapsar(row.t('Tarih')) && _matches(_search.text, [
        row.ham('Belgeserino'),
        SayimSorumlusu.adi(row.ham('Sorumlukullanici')),
        _codeAndName(row.ham('Depo')),
        _codeAndName(row.ham('Proje')),
        rapTarih(row.t('Tarih')),
        row.ham('Aciklama'),
        _belgeDurumu(row),
        _sayimDurumu(row),
      ]);

  Future<RaporSonuc> _exportRows() async => RaporSonuc(const [
        RaporKolon('Belge No', baslikKolonu: true),
        RaporKolon('Sayım Sorumlusu'),
        RaporKolon('Depo Adı'),
        RaporKolon('Depo Kodu'),
        RaporKolon('Proje Adı'),
        RaporKolon('Proje Kodu'),
        RaporKolon('Tarih', tip: RaporKolonTipi.tarih),
        RaporKolon('Açıklama'),
        RaporKolon('Belge Durumu'),
        RaporKolon('Sayım Durumu'),
      ], [
        for (final row in (await _documents).where(_shown))
          RaporSatir([
            row.s('Belgeserino'),
            SayimSorumlusu.adi(row.ham('Sorumlukullanici')),
            _name(row.ham('Depo')),
            _name(row.ham('Depo'), 'Kod'),
            _name(row.ham('Proje')),
            _name(row.ham('Proje'), 'Kod'),
            row.t('Tarih'),
            row.s('Aciklama'),
            _belgeDurumu(row),
            _sayimDurumu(row),
          ])
      ]);

  void _reload() => setState(() {
        _documents = _load();
      });

  Future<void> _merge() async {
    final service = await _service;
    if (!mounted || _localOnly) return;
    final id = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => _MergeCounts(service: service)));
    if (!mounted) return;
    _reload();
    if (id == null) return;
    UiFeedback.showSuccess(context, 'Sayımlar tek belgede birleştirildi.');
    await _viewDifference(id);
  }

  Future<void> _viewDifference(String id) async {
    final service = await _service;
    if (!mounted || _localOnly) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => _SayimFarkPage(service: service, id: id)));
    if (mounted) _reload();
  }

  Future<void> _prepare() async {
    if (_preparing || _localOnly) return;
    setState(() => _preparing = true);
    try {
      final service = await _service;
      final lookup = DatService();
      final token = service.token;
      final branch = AuthorizationSession.instance.branchId!;
      final (depots, projects, _, stocks, _) = await (
        lookup.getDepoListBySubeId(token, branch),
        lookup.getProjects(token),
        service.series(),
        lookup.getStocks(token),
        service.responsibles(),
      ).wait;
      if (depots.isEmpty || projects.isEmpty || stocks.isEmpty) {
        throw StateError('Depo, proje ve stok bilgilerini kontrol edin.');
      }
      for (final depot
          in depots.where((d) => d.dinamikdepo == true && d.id != null)) {
        await lookup.getAddresses(token, depot.id!);
      }
      final cached = await lookup.getStocks(token, offline: true);
      if (cached.isEmpty || cached.length != stocks.length) {
        throw StateError('Stoklar cihaza kaydedilemedi.');
      }
      if (mounted) {
        UiFeedback.showSuccess(
            context, '${stocks.length} stok çevrim dışı sayıma hazır.');
      }
    } catch (e) {
      if (mounted) UiFeedback.showException(context, e);
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  Future<void> _open({RaporKayit? document, OfflineQueueItem? local}) async {
    final service = await _service;
    if (!mounted) return;
    if (local != null &&
        !_offline.startDocumentEdit(local.type, local.localId)) {
      UiFeedback.showWarning(
          context, 'Sayım aktarılıyor veya başka bir ekranda açık.');
      return;
    }
    try {
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) =>
            _SayimEditor(service: service, document: document, local: local),
      ));
    } finally {
      if (local != null) _offline.endDocumentEdit(local.localId);
      if (mounted) _reload();
    }
  }

  Widget _localCard(OfflineQueueItem item) {
    final data = item.payload;
    final sending = _offline.isSending(item);
    final editable = !sending &&
        item.status != 'pending' &&
        data['sendAttempted'] != true &&
        AuthorizationSession.instance.can(stokSayimModulu, Access.create);
    final count = (data['lines'] as List).length;
    final raw = (data['raw'] as List).length;
    final status = sending
        ? 'Aktarılıyor'
        : switch (item.status) {
            'draft' => 'Taslak',
            'error' => 'Aktarılamadı',
            _ => 'Aktarım bekliyor'
          };
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: ListTile(
        leading: Icon(
            editable ? Icons.edit_note_rounded : Icons.cloud_upload_outlined),
        title: Text('${data['depotName']} · $status'),
        subtitle: Text([
          '${rapTarih(_localDate(item))} · $count kalem',
          if (raw > 0) '$raw bekleyen barkod',
          if (data['number'] != null)
            "${data['series']}${data['year'] ?? _localDate(item).year}${data['number']}",
          if (data['responsibleName'] != null) data['responsibleName'],
          if (data['note'] != null) data['note'],
          if (item.errorMessage != null) item.errorMessage!,
          if (editable) 'Devam et',
        ].join('\n')),
        onTap: editable ? () => _open(local: item) : null,
        trailing: sending
            ? null
            : PopupMenuButton<String>(
                tooltip: 'Sayım işlemleri',
                itemBuilder: (_) => [
                  if (item.status == 'error' && !_localOnly) ...[
                    const PopupMenuItem(
                        value: 'retry', child: Text('Tekrar Dene')),
                    if (data['numberConflict'] == true)
                      const PopupMenuItem(
                          value: 'renumber',
                          child: Text('Yeni Numarayla Gönder')),
                  ],
                  const PopupMenuItem(
                      value: 'delete', child: Text('Cihazdan Sil')),
                ],
                onSelected: (action) async {
                  if (action == 'retry') {
                    await _offline.retryItem(item.localId);
                  } else if (action == 'renumber') {
                    if (await UiFeedback.confirm(context,
                        title: 'Yeni numarayla gönderilsin mi?',
                        message:
                            'Bu numarayla size ait bir sayım sunucuda var. Önce onu kontrol edin. Aynı sayımsa göndermeyin; stoklar iki kez sayılabilir.',
                        confirmLabel: 'Yeni Numarayla Gönder',
                        destructive: true)) {
                      await _offline.retryItem(item.localId, newNumber: true);
                    }
                  } else if (await UiFeedback.confirm(context,
                      title: 'Cihazdan sil',
                      message: 'Yerel sayım silinecek. Bu işlem geri alınamaz.',
                      confirmLabel: 'Sil',
                      destructive: true)) {
                    await _offline.deleteItem(item.localId);
                  }
                },
              ),
      ),
    );
  }

  Widget _documentCard(RaporKayit row) => Card(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          title: Text(row.s('Belgeserino', 'Stok Sayımı')),
          subtitle:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final line in [
              [
                rapTarih(row.t('Tarih')),
                SayimSorumlusu.adi(row.ham('Sorumlukullanici')),
              ],
              [_codeAndName(row.ham('Depo'))],
              [_codeAndName(row.ham('Proje'))],
              [row.s('Aciklama')],
            ].map((parts) => parts.where((t) => t.isNotEmpty).join(' · ')))
              if (line.isNotEmpty)
                Text(line, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              _Badge(_belgeDurumu(row), strong: row.i('Belgedurum') == 0),
              _Badge(_sayimDurumu(row)),
            ]),
          ]),
          trailing: IconButton(
              tooltip: 'Sayım Farkını Gör',
              icon: const Icon(Icons.compare_arrows_rounded),
              onPressed: () => _viewDifference(row.s('Id'))),
          onTap: () => _open(document: row),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Stok Sayımı'), actions: [
          if (AuthorizationSession.instance.can(stokSayimModulu, Access.create))
            IconButton(
                tooltip: 'Çevrim dışına hazırla',
                onPressed: _preparing || _localOnly ? null : _prepare,
                icon: _preparing
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.download_for_offline_outlined)),
          if (!_localOnly)
            _ExportButton(title: 'Stok Sayım Listesi', rows: _exportRows),
          IconButton(
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
              tooltip: 'Yenile'),
        ]),
        floatingActionButton:
            AuthorizationSession.instance.can(stokSayimModulu, Access.create)
                ? FloatingActionButton.extended(
                    onPressed: _open,
                    icon: const Icon(Icons.add),
                    label: const Text('Yeni Sayım'))
                : null,
        body: ValueListenableBuilder<int>(
            valueListenable: _offline.datQueueChanges,
            builder: (context, _, __) => FutureBuilder<List<RaporKayit>>(
                future: _documents,
                builder: (context, snapshot) {
                  final local =
                      _offline.getLocalDocuments(StokSayimService.queueType);
                  final offline = _localOnly ||
                      (snapshot.hasError &&
                          isDocumentConnectionError(snapshot.error!));
                  final loaded =
                      !offline && !snapshot.hasError ? snapshot.data : null;
                  final all = loaded ?? const <RaporKayit>[];
                  final rows = all.where(_shown).toList();
                  final localRows = local.where(_shownLocal).toList();
                  final head = <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
                      child: Row(children: [
                        Expanded(
                          child: _SearchField(
                            controller: _search,
                            hint: 'Belge, depo, proje veya sorumlu ara',
                            onChanged: () => setState(() {}),
                          ),
                        ),
                        DocumentFilterButton(
                          status: null,
                          showStatus: false,
                          dateRange: _tarih,
                          onApply: (selection) =>
                              setState(() => _tarih = selection.dateRange!),
                        ),
                      ]),
                    ),
                    for (final item in localRows) _localCard(item),
                    if (rows.isEmpty && localRows.isEmpty &&
                        (all.isNotEmpty || local.isNotEmpty))
                      const ListTile(title: Text('Aramaya uyan sayım yok.')),
                    if (offline)
                      const ListTile(
                          leading: Icon(Icons.cloud_off),
                          title: Text(
                              'Çevrim dışısınız. Yalnızca cihazdaki sayımlar gösteriliyor.'))
                    else if (snapshot.connectionState != ConnectionState.done)
                      const LinearProgressIndicator()
                    else if (snapshot.hasError)
                      _SayimRetry(
                          message: 'Sayım listesi alınamadı.', onRetry: _reload)
                    else if (all.isEmpty && local.isEmpty)
                      ListTile(
                          title: Text(_onlyMine
                              ? 'Size ait sayım yok. Sadece kendi işlemlerimi göster ayarı açık.'
                              : 'Henüz sayım kaydı yok.'))
                    else if (rows.isNotEmpty &&
                        AuthorizationSession.instance
                            .can(stokSayimModulu, Access.create))
                      Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: FilledButton.tonalIcon(
                              onPressed: _merge,
                              icon: const Icon(Icons.merge_rounded),
                              label: const Text('Sayımları Birleştir'))),
                  ];
                  return ListView.builder(
                      padding: const EdgeInsets.only(bottom: 88),
                      itemCount: head.length + rows.length,
                      itemBuilder: (context, index) => index < head.length
                          ? head[index]
                          : _documentCard(rows[index - head.length]));
                })),
      );
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {this.strong = false});
  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
          color: strong
              ? colors.primary.withValues(alpha: .14)
              : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8)),
      child: Text(text,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: strong ? colors.primary : colors.onSurfaceVariant)),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField(
      {required this.controller, required this.hint, required this.onChanged});
  final TextEditingController controller;
  final String hint;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: hint,
          isDense: true,
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Aramayı temizle',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    controller.clear();
                    onChanged();
                  }),
        ),
        onChanged: (_) => onChanged(),
      );
}

class _ExportButton extends StatelessWidget {
  const _ExportButton({required this.title, required this.rows});
  final String title;
  final Future<RaporSonuc> Function() rows;

  Future<void> _export(BuildContext context, bool excel) async {
    try {
      final result = await rows();
      if (!context.mounted) return;
      if (result.satirlar.isEmpty) {
        UiFeedback.showWarning(context, 'Aktarılacak kayıt yok.');
        return;
      }
      await (excel ? RaporTabloAktar.excel : RaporTabloAktar.pdf)(
          title, '', result);
    } catch (error) {
      if (context.mounted) UiFeedback.showException(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<bool>(
        tooltip: 'Dışa Aktar',
        icon: const Icon(Icons.ios_share_rounded),
        onSelected: (excel) => _export(context, excel),
        itemBuilder: (_) => const [
          PopupMenuItem(value: true, child: Text("Excel'e Aktar")),
          PopupMenuItem(value: false, child: Text("PDF'e Aktar")),
        ],
      );
}

class _SayimEditor extends StatefulWidget {
  const _SayimEditor({required this.service, this.document, this.local});

  final StokSayimService service;
  final RaporKayit? document;
  final OfflineQueueItem? local;

  @override
  State<_SayimEditor> createState() => _SayimEditorState();
}

class _SayimEditorState extends State<_SayimEditor> {
  final _offline = OfflineService.instance;
  late final String _localId =
      widget.local?.localId ?? 'count-${DateTime.now().microsecondsSinceEpoch}';
  List<String> _raw = [];
  int? _userId;
  bool _storageError = false;
  bool get _localOnly => _offline.useOfflineData;
  bool get _unfinished => _lines.isNotEmpty || _raw.isNotEmpty;

  final _lookups = DatService();
  final _lines = <StokSayimKalemi>[];
  final _stockDetails = <int, StokDto>{};
  List<DepoDto> _depots = [];
  List<ProjeDto> _projects = [];
  List<String> _series = [];
  List<StokListDto>? _stocks;
  DepoDto? _depot;
  DepoadresDto? _address;
  int? _projectId;
  List<SayimSorumlusu> _people = [];
  int? _responsibleId;
  String? _responsibleName;
  late DateTime _date;
  late final SayimNumarasi _no;
  final _note = TextEditingController();
  final _lineSearch = TextEditingController();
  late bool _headerOpen;
  bool _headerDirty = false;
  String? _id;
  bool _busy = false;
  bool _saving = false;
  bool _loading = true;
  bool _loadFailed = false;

  StokSayimService get _service => widget.service;
  bool get _existing => _id != null;
  RaporKayit? _serverDoc;
  bool get _editableDraft =>
      !_localOnly &&
      _serverDoc?.i('Belgedurum') == 0 &&
      _serverDoc?.i('Sayimdurum') == 1;
  bool get _canAdd =>
      _editableDraft &&
      AuthorizationSession.instance.can(stokSayimModulu, Access.create);
  bool get _canDeleteLine =>
      _editableDraft &&
      AuthorizationSession.instance.can(stokSayimModulu, Access.delete);
  bool get _canEdit => _existing
      ? _editableDraft &&
          AuthorizationSession.instance.can(stokSayimModulu, Access.update)
      : AuthorizationSession.instance.can(stokSayimModulu, Access.create);
  bool get _lineReady => _depot != null && _projectId != null;
  bool get _configurationReady =>
      _lineReady && (_existing ? _responsibleId != null : _userId != null);
  bool get _scanReady =>
      _configurationReady && (_depot!.dinamikdepo != true || _address != null);
  String? get _projectName =>
      _projects.where((p) => p.id == _projectId).firstOrNull?.ad;

  @override
  void initState() {
    super.initState();
    _id = widget.document?.s('Id');
    _offline.isOnline.addListener(_updateConnection);
    _offline.offlineMode.addListener(_updateConnection);
    final data = widget.local?.payload;
    final now = DateTime.now();
    _date = data == null
        ? DateTime(now.year, now.month, now.day)
        : DateTime.parse(data['date'] as String);
    // Older drafts took the document year from the date.
    _no = SayimNumarasi(_service,
        series: data?['series'] as String?,
        year: data?['year'] as int? ?? _date.year);
    _headerOpen = data == null && !_existing;
    if (data != null) {
      _lines.addAll(StokSayimKalemi.restore(data));
      _no.text.text = data['manualNumber'] as String? ?? '';
      _note.text = data['note'] as String? ?? '';
      _responsibleId = data['responsibleId'] as int?;
      _responsibleName = data['responsibleName'] as String?;
      _raw = List<String>.from(data['raw'] as List);
      if (data['address'] != null) {
        _address =
            DepoadresDto.fromJson(data['address'] as Map<String, dynamic>);
      }
    }
    _load();
  }

  void _updateConnection() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _offline.isOnline.removeListener(_updateConnection);
    _offline.offlineMode.removeListener(_updateConnection);
    _no.dispose();
    _note.dispose();
    _lineSearch.dispose();
    super.dispose();
  }

  Future<void> _store({bool draft = true}) async {
    final note = _note.text.trim();
    await _offline.storeCount(
        _localId,
        _service.scope,
        {
          'date': _date.toIso8601String(),
          'year': _no.year,
          'manualNumber': _no.manual,
          'responsibleId': _responsibleId,
          'responsibleName': _responsibleName,
          'note': note.isEmpty ? null : note,
          'depotId': _depot!.id,
          'depotName': _depot!.ad ?? _depot!.kod ?? 'Depo',
          'dynamic': _depot!.dinamikdepo,
          'address': _address == null
              ? null
              : {'Id': _address!.id, 'Kod': _address!.kod, 'Ad': _address!.ad},
          'projectId': _projectId,
          'projectName': _projectName,
          'userId': _userId,
          'series': _no.series,
          'raw': _raw,
          'lines': [for (final line in _lines) line.toLocal()],
        },
        draft: draft);
  }

  Future<void> _autosave() async {
    if (_existing || !_configurationReady) return;
    try {
      await _store();
      if (mounted && _storageError) setState(() => _storageError = false);
    } catch (error) {
      if (mounted && !_storageError) {
        setState(() => _storageError = true);
        UiFeedback.showError(
            context, 'Taslak cihaza yazılamadı. Boş alanı kontrol edin.');
      }
    }
  }

  void _setDepot(int id, Map<String, dynamic> fallback) {
    _depot = _depots.where((d) => d.id == id).firstOrNull;
    if (_depot == null) {
      _depot = DepoDto.fromJson({...fallback, 'Id': id});
      _depots.add(_depot!);
    }
  }

  void _setProject(int id, String? name) {
    _projectId = id;
    if (!_projects.any((p) => p.id == id)) {
      _projects.add(ProjeDto.fromJson({'Id': id, 'Ad': name}));
    }
  }

  Future<void> _loadChoices() async {
    final branch = AuthorizationSession.instance.branchId;
    if (branch == null || branch <= 0) {
      throw StateError('Aktif şube bulunamadı.');
    }
    final offline = _localOnly;
    final (depots, projects, people) = await (
      _lookups.getDepoListBySubeId(_service.token, branch, offline: offline),
      _lookups.getProjects(_service.token, offline: offline),
      // The signed-in user stays responsible when the list is unavailable.
      _service
          .responsibles(offline: offline)
          .catchError((Object _) => <SayimSorumlusu>[]),
    ).wait;
    _depots = depots.where((depot) => depot.id != null).toList();
    // Like the web, headings (1) and groups (2) cannot be selected.
    _projects = projects
        .where((project) =>
            project.id != null && (project.tur == null || project.tur == 3))
        .toList();
    _people = people;
  }

  void _applyHeader(RaporKayit doc) {
    _date = doc.t('Tarih') ?? _date;
    _note.text = doc.s('Aciklama');
    _responsibleId = doc.i('Sorumlukullaniciid');
    final name = SayimSorumlusu.adi(doc.ham('Sorumlukullanici'));
    _responsibleName = name.isEmpty ? null : name;
    if (doc.i('Depoid') case final int id) {
      final depot = doc.ham('Depo');
      _setDepot(id, depot is Map<String, dynamic> ? depot : const {});
    }
    if (doc.i('Projeid') case final int id) {
      _setProject(id, _name(doc.ham('Proje')));
    }
    _headerDirty = false;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      if (_existing) {
        final doc = await _service.document(_id!);
        final lines = await _service.lines(_id!);
        _serverDoc = doc;
        if (_people.isEmpty && (_canEdit || _canAdd)) {
          try {
            await _loadChoices();
          } catch (_) {
            // The document stays readable; its own values remain selectable.
          }
        }
        if (!mounted) return;
        _applyHeader(doc);
        _lines
          ..clear()
          ..addAll(lines);
      } else {
        final data = widget.local?.payload;
        _userId = (await OperationVisibility.load(_service.token)).userId;
        if (_userId == null || (data != null && data['userId'] != _userId)) {
          throw StateError('Sorumlu kullanıcı bulunamadı.');
        }
        final (_, series) = await (
          _loadChoices(),
          _service.series(offline: _localOnly),
        ).wait;
        final projectId = await VarsayilanProjeHelper.pickFrom(_projects);
        if (!mounted) return;
        _projectId = projectId;
        _responsibleId ??= _userId;
        _responsibleName ??=
            _people.where((p) => p.id == _responsibleId).firstOrNull?.ad;
        _series = series
            .map((item) => item.seri?.trim())
            .whereType<String>()
            .where((item) => item.length == 3)
            .toSet()
            .toList();
        final saved = _no.series;
        if (saved != null && !_series.contains(saved)) _series.add(saved);
        _no.series ??= _series.firstOrNull;
        if (data != null) {
          _setDepot(data['depotId'] as int,
              {'Ad': data['depotName'], 'Dinamikdepo': data['dynamic']});
          _setProject(data['projectId'] as int, data['projectName'] as String?);
        }
        if (!_localOnly && _no.manual == null) _no.suggest();
      }
    } catch (_) {
      _loadFailed = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // New counts keep the change on the device; server drafts wait for a save.
  void _headerChanged([VoidCallback? change]) {
    setState(() {
      change?.call();
      if (_existing) _headerDirty = true;
    });
    if (!_existing && _unfinished) _autosave();
  }

  Future<void> _pickDate() async {
    final picked = await sayimTarihiSec(context, _date);
    if (picked != null && mounted) _headerChanged(() => _date = picked);
  }

  Future<void> _pickResponsible() async {
    if (_people.isEmpty) {
      UiFeedback.showWarning(
          context, 'Kullanıcı listesi yok. İnternet varken yeniden deneyin.');
      return;
    }
    final person = await sayimSorumlusuSec(context, _people);
    if (person == null || !mounted) return;
    _headerChanged(() {
      _responsibleId = person.id;
      _responsibleName = person.ad;
    });
  }

  Future<void> _saveHeader() async {
    if (!_configurationReady) {
      UiFeedback.showWarning(context, 'Depo, proje ve sorumlu seçin.');
      return;
    }
    await _writeServer(() => _service.updateHeader(_id!,
        depotId: _depot!.id!,
        projectId: _projectId!,
        responsibleId: _responsibleId!,
        date: _date,
        note: _note.text.trim()));
  }

  Future<void> _showAudit({int? lineId}) async {
    if (_busy || _localOnly) return;
    setState(() => _busy = true);
    RaporKayit? record;
    try {
      record = await _service.auditRecord(documentId: _id, lineId: lineId);
    } catch (_) {
      if (mounted) UiFeedback.showError(context, 'Kayıt bilgileri alınamadı.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (record == null || !mounted) return;
    Widget entry(IconData icon, String title, Object? user, DateTime? at) {
      final name = SayimSorumlusu.adi(user);
      return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text([
            name.isEmpty ? '-' : name,
            if (at != null) DateFormat('dd.MM.yyyy HH:mm').format(at),
          ].join('\n')));
    }

    await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
                scrollable: true,
                title: const Text('Kayıt Bilgileri'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  entry(Icons.person_add_alt_outlined, 'Kayıt',
                      record!.ham('Kayityapankul'), record.t('Kayittarihi')),
                  entry(Icons.manage_accounts_outlined, 'Son güncelleme',
                      record.ham('Islemyapankul'), record.t('Islemtarihi')),
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('Kapat'))
                ]));
  }

  Future<void> _printBarcode(StokSayimKalemi line) async {
    if (_busy) return;
    setState(() => _busy = true);
    StokDto? product;
    try {
      product = await _lookups.getStock(_service.token, line.stockId,
          offline: _localOnly);
      if (product == null && mounted) {
        UiFeedback.showError(context, 'Stok bilgileri alınamadı.');
      }
    } catch (error) {
      if (mounted) UiFeedback.showException(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (product == null || !mounted) return;
    await showBarkodYazdirSheet(context, product,
        adet: line.quantity.ceil(), olcubrId: line.unitId);
  }

  Future<void> _selectAddress() async {
    final id = _depot?.id;
    if (id == null || _busy) return;
    setState(() => _busy = true);
    try {
      final addresses =
          await _lookups.getAddresses(_service.token, id, offline: _localOnly);
      if (!mounted) return;
      if (addresses.isEmpty) {
        UiFeedback.showWarning(context,
            'Depo adresleri yok. Bağlantı varken sayımı çevrim dışına hazırlayın.');
        return;
      }
      final address = await showErpSelector<DepoadresDto>(
        context: context,
        title: 'Depo Adresi Seç',
        hintText: 'Adres kodu veya adı',
        items: addresses.where((address) => address.id != null).toList(),
        itemText: (address) => '${address.kod ?? ''} · ${address.ad ?? ''}',
      );
      if (mounted && address != null) {
        setState(() => _address = address);
        if (_unfinished) await _autosave();
      }
    } catch (error) {
      if (mounted) UiFeedback.showException(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    if (!_canEdit || _existing || _busy || !_scanReady) return;
    setState(() => _busy = true);
    try {
      if (_stocks == null || _stocks!.isEmpty) {
        _stocks = await _lookups.getStocks(_service.token, offline: _localOnly);
      }
      if (!mounted) return;
      if (_stocks!.isEmpty) {
        UiFeedback.showError(context,
            'Stok listesi yok. İnternet varken sayımı çevrim dışına hazırlayın.');
        return;
      }
      final result = await showQuickBarcodeScanSheet(
        context,
        title: 'Sayım Barkodu Okut',
        stoklar: _stocks!,
        initialBarcodes: _raw,
        onBarcodesChanged: (values) {
          _raw = values;
          _autosave();
        },
        hataSesi: true,
      );
      if (!mounted || result == null) return;
      // If the user cancels a variant choice, retain the complete raw batch.
      // Reconstructing it from grouped codes would lose weights and repeats.
      final before = List.of(_lines);
      final skipped = <String>[];
      for (final scanned in result.lines) {
        if (!mounted) return;
        try {
          if (!await _addScanned(scanned)) skipped.add(scanned.barcode);
        } catch (_) {
          skipped.add(scanned.barcode);
        }
      }
      if (!mounted) return;
      setState(() {
        if (skipped.isEmpty) {
          _raw = [];
          if (_lines.isNotEmpty) _headerOpen = false;
        } else {
          _lines
            ..clear()
            ..addAll(before);
        }
      });
      await _autosave();
      if (mounted && skipped.isNotEmpty) {
        UiFeedback.showError(context,
            'Okumalar saklandı. Tekrar kontrol edin: ${skipped.join(', ')}');
      }
    } catch (error) {
      if (mounted) UiFeedback.showException(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _sameLocation(StokSayimKalemi line) =>
      line.addressId == _address?.id &&
      line.depotId == _depot!.id &&
      line.projectId == _projectId;

  Future<bool> _addScanned(QuickBarcodeLine scanned) async {
    final stockId = scanned.stok?.Id;
    if (stockId == null ||
        !scanned.quantity.isFinite ||
        scanned.quantity <= 0) {
      return false;
    }
    final product = _stockDetails[stockId] ??
        await _lookups.getStock(_service.token, stockId, offline: _localOnly);
    if (!mounted) return false;
    if (product == null) {
      final stock = scanned.stok!;
      final index = _lines.indexWhere((l) =>
          l.stockId == stockId &&
          l.unitId == 0 &&
          l.barcode == scanned.barcode &&
          _sameLocation(l));
      final line = StokSayimKalemi(
          stockId: stockId,
          unitId: 0,
          depotId: _depot!.id!,
          projectId: _projectId!,
          addressId: _address?.id,
          barcode: scanned.barcode,
          depotName: _depot!.ad,
          projectName: _projectName,
          description: index < 0 ? null : _lines[index].description,
          label: [stock.Kod, stock.Ad, scanned.barcode, _address?.kod]
              .whereType<String>()
              .join(' · '),
          unit: '(birim aktarımda doğrulanacak)',
          quantity:
              scanned.quantity + (index < 0 ? 0 : _lines[index].quantity));
      setState(() {
        if (index < 0) {
          _lines.add(line);
        } else {
          _lines[index] = line;
        }
      });
      return true;
    }
    _stockDetails[stockId] = product;
    final barcode = product.Stokbarkod.where(
        (item) => item.Barkod?.trim() == scanned.barcode.trim()).firstOrNull;
    final unitId = barcode?.Olcubrid ?? product.Temelolcubrid;
    if (!mounted || unitId == null || unitId <= 0) return false;
    int? variantId;
    String? variantLabel;
    if (product.Stokozelligesahip == true) {
      final variants = {
        for (final variant in product.Stokozellik)
          if (variant.stokozelliksabitid != null)
            variant.stokozelliksabitid!: variant.displayAd,
      };
      if (variants.isEmpty) return false;
      variantId = variants.length == 1
          ? variants.keys.single
          : await showErpSelector<int>(
              context: context,
              title: '${product.Kod ?? ''} · Stok Özelliği',
              hintText: 'Özellik ara',
              items: variants.keys.toList(),
              itemText: (id) => variants[id]!,
            );
      if (!mounted || variantId == null) return false;
      variantLabel = variants[variantId];
    }
    final index = _lines.indexWhere((line) =>
        line.stockId == stockId &&
        line.unitId == unitId &&
        line.variantId == variantId &&
        _sameLocation(line));
    final label = [
      product.Kod,
      product.Ad,
      variantLabel,
      _address?.kod,
    ].whereType<String>().where((text) => text.isNotEmpty).join(' · ');
    final line = StokSayimKalemi(
      stockId: stockId,
      unitId: unitId,
      depotId: _depot!.id!,
      projectId: _projectId!,
      variantId: variantId,
      addressId: _address?.id,
      depotName: _depot!.ad,
      projectName: _projectName,
      description: index < 0 ? null : _lines[index].description,
      label: label,
      unit: barcode?.Olcubr?.Kod ??
          product.Stokolcubr.where((item) => item.Olcubrid == unitId)
              .firstOrNull
              ?.Olcubr
              ?.Kod ??
          product.Temelolcubr?.Kod ??
          scanned.stok?.TemelolcubrKod ??
          '',
      quantity: scanned.quantity + (index < 0 ? 0 : _lines[index].quantity),
    );
    setState(() {
      if (index < 0) {
        _lines.add(line);
      } else {
        _lines[index] = line;
      }
    });
    return true;
  }

  Future<void> _writeServer(Future<void> Function() write,
      {bool deleted = false}) async {
    if (_busy || !mounted) return;
    if (_localOnly) {
      UiFeedback.showWarning(context, 'Çevrim dışısınız. İşlem yapılmadı.');
      return;
    }
    setState(() => _busy = true);
    try {
      await write();
      if (!mounted) return;
      if (deleted) {
        UiFeedback.showSuccess(context, 'Sayım silindi.');
        Navigator.pop(context);
        return;
      }
      await _load();
    } catch (error) {
      if (!mounted) return;
      UiFeedback.showError(context, StokSayimService.countActionError(error));
      if (!_localOnly) await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _manage(CountAction action) async {
    final doc = _serverDoc;
    if (doc == null || _busy || _localOnly || !action.allows(doc)) return;
    final confirmed = await UiFeedback.confirm(context,
        title: action.label,
        message: "${doc.s('Belgeserino')}\n\n${action.message}",
        confirmLabel: action.label,
        destructive:
            action == CountAction.undo || action == CountAction.delete);
    if (!confirmed || !mounted) return;
    await _writeServer(() => _service.manage(_id!, action),
        deleted: action == CountAction.delete);
  }

  Future<void> _removeLine(StokSayimKalemi line) async {
    if (!_canDeleteLine || _busy) return;
    final yes = await UiFeedback.confirm(context,
        title: 'Kalem silinsin mi?',
        message: '${line.label}\n${rapMiktar(line.quantity)} ${line.unit}',
        confirmLabel: 'Sil',
        destructive: true);
    if (yes && mounted) {
      await _writeServer(() => _service.deleteLine(_id!, line));
    }
  }

  // One form for new and existing lines, on the device and on the server.
  Future<void> _editLine([int? index]) async {
    final original = index == null ? null : _lines[index];
    if (_busy || (original == null && !_lineReady)) return;
    if (original == null && _existing ? !_canAdd : !_canEdit) return;
    setState(() => _busy = true);
    StokSayimKalemi? result;
    try {
      result = await _lineForm(original);
    } catch (_) {
      if (mounted) {
        UiFeedback.showError(
            context, 'Kalem bilgileri alınamadı. Bağlantınızı kontrol edin.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (result == null || !mounted) return;
    if (_existing) {
      if (_localOnly) {
        UiFeedback.showWarning(context, 'Bağlantı yok. Kalem kaydedilmedi.');
        return;
      }
      await _writeServer(
          () => _service.saveLine(_id!, result!, original: original));
      return;
    }
    setState(() {
      if (index == null) {
        _lines.add(result!);
        _headerOpen = false;
      } else {
        _lines[index] = result!;
      }
    });
    await _autosave();
  }

  Future<StokSayimKalemi?> _lineForm(StokSayimKalemi? original) async {
    int? stock = original?.stockId;
    StokListDto? selected;
    if (stock == null) {
      if (_stocks == null || _stocks!.isEmpty) {
        _stocks = await _lookups.getStocks(_service.token, offline: _localOnly);
      }
      if (!mounted) return null;
      if (_stocks!.isEmpty) {
        UiFeedback.showError(context,
            'Stok listesi yok. İnternet varken sayımı çevrim dışına hazırlayın.');
        return null;
      }
      selected = await showErpSelector<StokListDto>(
          context: context,
          title: 'Stok Seç',
          hintText: 'Kod, ad veya barkod',
          items: _stocks!.where((r) => r.Id != null).toList(),
          itemText: (r) => "${r.Kod ?? ''} · ${r.Ad ?? ''}",
          getBarcodes: (r) => r.getBarkodListesi());
      if (!mounted || selected?.Id == null) return null;
      stock = selected!.Id!;
      if (_lines.any((line) => line.stockId == stock) &&
          !await UiFeedback.confirm(context,
              title: 'Stok listede var',
              message:
                  '${selected.Ad ?? 'Seçilen stok'} için listede zaten kayıt var. Yine de eklensin mi?',
              confirmLabel: 'Yine de Ekle')) {
        return null;
      }
    }
    // Server lines are checked against the current card; a local count may use
    // the copy prepared for offline work.
    final product = _existing
        ? await _lookups.getStock(_service.token, stock, allowStale: false)
        : _stockDetails[stock] ??
            await _lookups.getStock(_service.token, stock, offline: _localOnly);
    if (!mounted) return null;
    if (product == null) {
      if (_existing) {
        UiFeedback.showError(context, 'Stok bilgileri alınamadı.');
        return null;
      }
      // Without the card, only the quantity is known; sending resolves the unit.
      final line = original ??
          StokSayimKalemi(
              stockId: stock,
              unitId: 0,
              depotId: _depot!.id!,
              projectId: _projectId!,
              addressId: _address?.id,
              depotName: _depot!.ad,
              projectName: _projectName,
              label: [selected?.Kod, selected?.Ad, _address?.kod]
                  .whereType<String>()
                  .join(' · '),
              unit: '(birim aktarımda doğrulanacak)',
              quantity: 1);
      final quantity = await showDialog<double>(
          context: context, builder: (_) => _SayimQuantityDialog(line: line));
      return quantity == null ? null : line.copy(quantity: quantity);
    }
    if (!_existing) _stockDetails[stock] = product;
    return showDialog<StokSayimKalemi>(
        context: context,
        builder: (_) => _LineDialog(
            original: original,
            stock: stock!,
            product: product,
            depots: _depots,
            projects: _projects,
            depot: original?.depotId ?? _depot!.id!,
            project: original?.projectId ?? _projectId!,
            address: _existing ? null : _address?.id,
            loadAddresses: (depot) => _lookups
                .getAddresses(_service.token, depot, offline: _localOnly)));
  }

  Future<void> _save() async {
    if (_busy ||
        !_canEdit ||
        _existing ||
        !_configurationReady ||
        _lines.isEmpty) {
      return;
    }
    if (_raw.isNotEmpty) {
      UiFeedback.showWarning(context, 'Önce bekleyen barkodları tamamlayın.');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _saving = true;
    });
    try {
      await _store(draft: false);
      _offline.endDocumentEdit(_localId);
      if (!_localOnly) {
        await _offline.syncAll(localDocumentsOnly: true, onlyId: _localId);
      }
      if (!mounted) return;
      final item = _offline.countById(_localId);
      if (item?.status != 'sent') {
        if (item == null) {
          UiFeedback.showWarning(
              context, 'Kayıt durumunu sayım listesinden kontrol edin.');
        } else if (item.status == 'error') {
          UiFeedback.showError(
              context, item.errorMessage ?? 'Sayım aktarılamadı.');
        } else {
          UiFeedback.showSuccess(context,
              'Sayım cihaza kaydedildi. Bağlantı geldiğinde aktarılacak.');
        }
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _no.series = item!.payload['series'] as String;
        _no.text.text = item.payload['number'] as String;
        _id = item.payload['serverId'] as String;
        _saving = false;
      });
      await _load();
      if (mounted) await _showDifferences();
    } catch (error) {
      if (mounted) UiFeedback.showException(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _saving = false;
        });
      }
    }
  }

  Future<void> _showDifferences() async {
    final id = _id;
    if (id == null) return;
    if (_headerDirty) {
      UiFeedback.showWarning(context, 'Önce belge bilgilerini kaydedin.');
      return;
    }
    bool changed = false;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => _SayimFarkPage(
          service: _service, id: id, onChanged: () => changed = true),
    ));
    if (mounted && changed) Navigator.of(context).pop();
  }

  Future<void> _leaveDraft() async {
    if (_busy) return;
    if (_existing && _headerDirty) {
      final leave = await UiFeedback.confirm(context,
          title: 'Değişiklikler kaydedilmedi',
          message: 'Belge bilgilerindeki değişiklikler silinecek.',
          confirmLabel: 'Kaydetmeden Çık',
          destructive: true);
      if (!leave || !mounted) return;
    }
    if (_existing || !_configurationReady || _loadFailed || _loading) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _busy = true);
    try {
      await _store();
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) UiFeedback.showException(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = _serverDoc == null || _localOnly || _loading || _loadFailed
        ? <CountAction>[]
        : CountAction.values
            .where((action) => action.allows(_serverDoc!))
            .toList();
    final title = widget.document?.s('Belgeserino') ??
        (_existing
            ? '${_no.series}${_no.year}${_no.text.text}'
            : 'Yeni Stok Sayımı');
    return PopScope(
      canPop: !_busy && (_existing ? !_headerDirty : !_unfinished),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leaveDraft();
      },
      child: Scaffold(
        appBar: AppBar(
            title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              if (actions.isNotEmpty)
                PopupMenuButton<CountAction>(
                    enabled: !_busy,
                    tooltip: 'Belge işlemleri',
                    onSelected: _manage,
                    itemBuilder: (_) => [
                          for (final action in actions)
                            PopupMenuItem(
                                value: action, child: Text(action.label))
                        ]),
              if (!_existing && _unfinished)
                IconButton(
                    tooltip: 'Taslak Kaydet',
                    onPressed: _busy ? null : _leaveDraft,
                    icon: const Icon(Icons.save_as_outlined))
            ]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadFailed
                ? _SayimRetry(
                    message: 'Sayım bilgileri alınamadı.', onRetry: _load)
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _header(),
                      const SizedBox(height: 16),
                      if (!_existing && _storageError)
                        Text('Taslak kaydedilemedi',
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      Text(
                          _lines.isEmpty
                              ? 'Sayım Kalemleri'
                              : 'Sayım Kalemleri (${_lines.length})',
                          style: Theme.of(context).textTheme.titleMedium),
                      if (_lines.length > 4) ...[
                        const SizedBox(height: 10),
                        _SearchField(
                            controller: _lineSearch,
                            hint: 'Kalemlerde ara',
                            onChanged: () => setState(() {})),
                      ],
                      if (_lines.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text('Henüz sayım kalemi yok.'),
                        ),
                      ..._lineCards(),
                    ],
                  ),
        bottomNavigationBar: _loading || _loadFailed
            ? null
            : SafeArea(
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_existing ? _canAdd : _canEdit) ...[
                        _addButtons(),
                        const SizedBox(height: 8),
                      ],
                      FilledButton.icon(
                        onPressed: _busy
                            ? null
                            : _existing
                                ? _showDifferences
                                : _canEdit &&
                                        _configurationReady &&
                                        _lines.isNotEmpty
                                    ? _save
                                    : null,
                        icon: ErpStatusSwitch(
                            child: _saving
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : Icon(_existing
                                    ? Icons.compare_arrows
                                    : Icons.save_outlined)),
                        label: Text(_existing
                            ? 'Sayım Farkını Gör'
                            : _localOnly
                                ? 'Bitir ve Aktarıma Al'
                                : 'Kaydet ve Farkı Gör'),
                      ),
                    ]),
              ),
      ),
    );
  }

  Widget _addButtons() {
    final style = OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 8));
    final ready = !_busy && _lineReady;
    return Row(children: [
      if (!_existing) ...[
        Expanded(
          child: OutlinedButton.icon(
            style: style,
            onPressed: ready && _scanReady ? _scan : null,
            icon: const Icon(Icons.qr_code_scanner),
            label: Text(
                _raw.isEmpty
                    ? 'Barkod Okut'
                    : 'Devam Et (${_raw.length} barkod)',
                textAlign: TextAlign.center),
          ),
        ),
        const SizedBox(width: 8),
      ],
      Expanded(
        child: OutlinedButton.icon(
          style: style,
          onPressed: ready ? () => _editLine() : null,
          icon: const Icon(Icons.add),
          label: const Text('Kalem Ekle'),
        ),
      ),
    ]);
  }

  List<Widget> _lineCards() {
    // The same stock can be listed twice on purpose, so number the repeats.
    final seen = <Object, int>{};
    final cards = <Widget>[];
    for (var index = 0; index < _lines.length; index++) {
      final line = _lines[index];
      final identity = (
        line.id,
        line.stockId,
        line.unitId,
        line.variantId,
        line.addressId,
        line.depotId,
        line.projectId
      );
      final repeat =
          seen.update(identity, (count) => count + 1, ifAbsent: () => 0);
      if (_lines.length > 4 &&
          !_matches(_lineSearch.text, [
            line.label,
            line.description,
            line.depotName,
            line.projectName,
            line.barcode
          ])) {
        continue;
      }
      cards.add(ErpReveal(
        key: ValueKey((identity, repeat)),
        order: index,
        child: _lineCard(index),
      ));
    }
    if (cards.isEmpty && _lines.isNotEmpty) {
      cards.add(const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('Aramaya uyan kalem yok.')));
    }
    return cards;
  }

  Widget _lineCard(int index) {
    final line = _lines[index];
    final theme = Theme.of(context);
    final edit = _canEdit && !_busy ? () => _editLine(index) : null;
    // Lines normally share the header's depot and project.
    final elsewhere = [
      if (line.depotId != _depot?.id) line.depotName,
      if (line.projectId != _projectId) line.projectName,
    ].whereType<String>().join(' · ');
    return Card(
      margin: const EdgeInsets.only(top: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: edit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(line.label, style: theme.textTheme.titleSmall),
              if (elsewhere.isNotEmpty)
                Text(elsewhere, style: theme.textTheme.bodySmall),
              if (line.description?.isNotEmpty == true) Text(line.description!),
              const SizedBox(height: 4),
              Row(children: [
                Expanded(
                    child: Text(
                  '${rapMiktar(line.quantity)} ${line.unit}'.trim(),
                  style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.bold),
                )),
                if (_canEdit) ...[
                  IconButton(
                    tooltip: 'Miktarı düzenle',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: edit,
                  ),
                ],
                if (_existing ? _canDeleteLine : _canEdit)
                  IconButton(
                    tooltip: _existing ? 'Kalemi sil' : 'Kalemi kaldır',
                    icon: const Icon(Icons.delete_outline),
                    color: theme.colorScheme.error,
                    onPressed: _busy
                        ? null
                        : _existing
                            ? () => _removeLine(line)
                            : () {
                                setState(() => _lines.removeAt(index));
                                _autosave();
                              },
                  ),
                if (_existing)
                  PopupMenuButton<VoidCallback>(
                    enabled: !_busy,
                    tooltip: 'Kalem işlemleri',
                    onSelected: (run) => run(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                          value: () => _printBarcode(line),
                          child: const Text('Barkod Yazdır')),
                      if (!_localOnly && line.id != null)
                        PopupMenuItem(
                            value: () => _showAudit(lineId: line.id),
                            child: const Text('Kayıt Bilgileri')),
                    ],
                  ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final theme = Theme.of(context);
    final editable = _canEdit;
    final open = editable && _headerOpen;
    final doc = _serverDoc;
    final summary = [
      if (!_existing && _no.series != null)
        '${_no.series}${_no.year}${_no.text.text}',
      [rapTarih(_date), _responsibleName].whereType<String>().join(' · '),
      if (_depot != null) _depot!.ad ?? _depot!.kod ?? '',
      _projectName ?? '',
      _note.text.trim(),
    ].where((text) => text.isNotEmpty).join('\n');
    return Card(
      margin: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
          title: const Text('Belge Bilgileri'),
          subtitle: open ? null : Text(summary),
          trailing: editable
              ? Icon(
                  open ? Icons.expand_less_rounded : Icons.expand_more_rounded)
              : null,
          onTap: editable
              ? () => setState(() => _headerOpen = !_headerOpen)
              : null,
        ),
        if (doc != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
            child: Row(children: [
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  _Badge(_belgeDurumu(doc), strong: doc.i('Belgedurum') == 0),
                  _Badge(_sayimDurumu(doc)),
                ]),
              ),
              if (!_localOnly)
                TextButton(
                    onPressed: _busy ? null : _showAudit,
                    child: Text('Kayıt Bilgileri',
                        style: theme.textTheme.labelLarge
                            ?.copyWith(color: theme.colorScheme.primary))),
            ]),
          ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            // Text typed into the number and note is kept once focus leaves.
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onFocusChange: (focused) {
                if (!focused && mounted && !_existing) _headerChanged();
              },
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _headerFields()),
            ),
          ),
      ]),
    );
  }

  List<Widget> _headerFields() {
    final enabled = !_busy;
    final theme = Theme.of(context);
    final selectedStyle =
        theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurface);
    const gap = SizedBox(height: 16);
    return [
      if (_depots.isEmpty || _projects.isEmpty)
        const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
                'Depo veya proje bilgisi yok. İnternete bağlanıp listeden “Çevrim dışına hazırla” seçeneğini kullanın.')),
      DropdownButtonFormField<DepoDto>(
        initialValue: _depot,
        isExpanded: true,
        decoration: sayimAlani(context, 'Sayım Deposu'),
        hint: const Text('Depo seçin'),
        style: selectedStyle,
        items: [
          for (final depot in _depots)
            DropdownMenuItem(
                value: depot,
                child: Text(depot.ad ?? depot.kod ?? '',
                    overflow: TextOverflow.ellipsis)),
        ],
        // Scanned but unsaved barcodes belong to the depot they were read in.
        onChanged: enabled && _raw.isEmpty
            ? (depot) {
                if (depot == _depot) return;
                _headerChanged(() {
                  _depot = depot;
                  _address = null;
                });
                if (_lines.isNotEmpty) {
                  UiFeedback.showInfo(context,
                      'Listedeki kalemlerin deposu değişmedi. Yeni kalemler seçtiğiniz depoya eklenecek.');
                }
              }
            : null,
      ),
      gap,
      if (!_existing && _depot?.dinamikdepo == true) ...[
        SayimSecimAlani(
          label: 'Okutulan Ürünlerin Adresi',
          value: _address?.ad ?? _address?.kod ?? 'Depo Adresi Seç',
          icon: Icons.chevron_right,
          onTap: enabled && _raw.isEmpty ? _selectAddress : null,
        ),
        gap,
      ],
      DropdownButtonFormField<int>(
        initialValue: _projectId,
        isExpanded: true,
        decoration: sayimAlani(context, 'Proje'),
        hint: const Text('Proje seçin'),
        style: selectedStyle,
        items: [
          for (final project in _projects)
            DropdownMenuItem(
                value: project.id,
                child: Text(project.ad ?? project.kod ?? '',
                    overflow: TextOverflow.ellipsis)),
        ],
        onChanged: enabled && _raw.isEmpty
            ? (id) => _headerChanged(() => _projectId = id)
            : null,
      ),
      gap,
      SayimSecimAlani(
        label: 'Sayım Sorumlusu',
        value: _responsibleName ??
            (_responsibleId == null ? 'Sorumlu seçin' : 'Siz'),
        icon: Icons.person_search_outlined,
        onTap: enabled ? _pickResponsible : null,
      ),
      gap,
      SayimSecimAlani(
        label: 'Sayım Tarihi',
        value: rapTarih(_date),
        icon: Icons.calendar_today_outlined,
        onTap: enabled ? _pickDate : null,
      ),
      gap,
      if (!_existing) ...[
        SayimNumaraAlanlari(
          number: _no,
          series: _series,
          enabled: enabled,
          online: !_localOnly,
          onChanged: _headerChanged,
        ),
        gap,
      ],
      TextField(
        controller: _note,
        enabled: enabled,
        maxLength: StokSayimService.noteLimit,
        decoration: sayimAlani(context, 'Açıklama'),
        onChanged: _existing ? (_) => _headerChanged() : null,
      ),
      if (_existing)
        FilledButton.tonalIcon(
            onPressed: enabled && _headerDirty ? _saveHeader : null,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Bilgileri Kaydet')),
    ];
  }
}

class _SayimQuantityDialog extends StatefulWidget {
  const _SayimQuantityDialog({required this.line});
  final StokSayimKalemi line;

  @override
  State<_SayimQuantityDialog> createState() => _SayimQuantityDialogState();
}

class _SayimQuantityDialogState extends State<_SayimQuantityDialog> {
  late final _controller =
      TextEditingController(text: widget.line.quantity.toString());
  final _form = GlobalKey<FormState>();

  double? get _amount =>
      double.tryParse(_controller.text.trim().replaceAll(',', '.'));

  void _submit() {
    if (_form.currentState!.validate()) Navigator.pop(context, _amount);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('Miktarı Düzenle'),
        content: Form(
          key: _form,
          child: TextFormField(
            autofocus: true,
            controller: _controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                errorMaxLines: 3,
                labelText: 'Sayılan miktar',
                suffixText: widget.line.unit),
            validator: (_) {
              final amount = _amount;
              return amount != null && amount.isFinite && amount > 0
                  ? null
                  : 'Sıfırdan büyük bir miktar girin.';
            },
            onFieldSubmitted: (_) => _submit(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Vazgeç')),
          FilledButton(onPressed: _submit, child: const Text('Kaydet')),
        ],
      );
}

class _SayimFarkPage extends StatefulWidget {
  const _SayimFarkPage(
      {required this.service, required this.id, this.onChanged});
  final VoidCallback? onChanged;
  final StokSayimService service;
  final String id;

  @override
  State<_SayimFarkPage> createState() => _SayimFarkPageState();
}

class _SayimFarkPageState extends State<_SayimFarkPage> {
  bool _reset = false;
  bool _busy = false;
  String? _error;
  bool get _online => !OfflineService.instance.useOfflineData;
  late Future<(RaporKayit, List<RaporKayit>)> _preview = _load();

  Future<(RaporKayit, List<RaporKayit>)> _load() async {
    if (!_online) throw StateError('Çevrim dışı');
    final service = widget.service;
    final docs = await service.visibleDocuments();
    final doc = docs.where((r) => r.s('Id') == widget.id).firstOrNull;
    if (doc == null) throw StateError('Sayım bulunamadı.');
    if (doc.i('Sayimdurum') != 1 || doc.i('Belgedurum') != 1) {
      _reset = false;
    }
    return (doc, await service.differences(widget.id, resetUncounted: _reset));
  }

  void _reload() => setState(() {
        _error = null;
        _preview = _load();
      });

  bool _uncounted(RaporKayit row) =>
      row.s('Sayimdurum').toLowerCase() == 'sayilmamis';

  Future<void> _submit(RaporKayit doc, List<RaporKayit> rows) async {
    if (_busy) return;
    final draft = doc.i('Belgedurum') == 0;
    final incoming = rows.where((r) => r.d('Farkmiktar') > 0).length;
    final outgoing = rows.where((r) => r.d('Farkmiktar') < 0).length;
    final resetCount = rows.where(_uncounted).length;
    final message = [
      doc.s('Belgeserino'),
      if (draft)
        'Sayım düzenlemeye kapanacak. Stok hareketleri için ayrıca onayınız istenecek.'
      else ...[
        if (incoming + outgoing == 0)
          'Fark yok. Hareket oluşturulmadan sayım işlendi olarak işaretlenecek.'
        else
          '$incoming giriş ve $outgoing çıkış kalemi oluşturulacak.',
        if (_reset)
          'Sayım kapsamındaki sayılmamış $resetCount kalemin bakiyesi sıfırlanacak.'
        else
          'Sayılmayan stoklar değişmeyecek.',
      ]
    ].join('\n\n');
    final ok = await UiFeedback.confirm(context,
        title: draft
            ? 'Sayım tamamlansın mı?'
            : 'Stok hareketlerine aktarılsın mı?',
        message: message,
        confirmLabel: draft ? 'Tamamla' : 'Aktar',
        destructive: _reset);
    if (!mounted || !ok || _busy) return;
    if (!_online) {
      UiFeedback.showWarning(context, 'İşlem için internete bağlanın.');
      return;
    }
    setState(() => _busy = true);
    try {
      if (draft) {
        await widget.service.completeCount(widget.id, doc.i('Depoid')!);
        if (!mounted) return;
        widget.onChanged?.call();
        _reload();
      } else {
        await widget.service.transferDifferences(widget.id,
            resetUncounted: _reset,
            preview: rows,
            online: () => mounted && _online);
        if (!mounted) return;
        widget.onChanged?.call();
        UiFeedback.showSuccess(
            context, 'Sayım işlendi. Stok hareketlerine aktarım tamamlandı.');
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        widget.onChanged?.call();
        setState(() => _error = StokSayimService.countActionError(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Sayım Farkı'), actions: [
          if (_online)
            _ExportButton(title: 'Stok Sayım Farkı', rows: _exportRows),
          IconButton(
              onPressed: _busy ? null : _reload,
              icon: const Icon(Icons.refresh),
              tooltip: 'Yenile'),
        ]),
        body: FutureBuilder<(RaporKayit, List<RaporKayit>)>(
            future: _preview,
            builder: (context, snapshot) {
              if (_busy || snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (_error != null || snapshot.hasError) {
                return Padding(
                    padding: const EdgeInsets.all(16),
                    child: _SayimRetry(
                        message: _error ??
                            (_online
                                ? 'Sayım farkı alınamadı.'
                                : 'Farkları görmek için internete bağlanın.'),
                        onRetry: _reload));
              }
              final (doc, rows) = snapshot.data!;
              final canAct = doc.i('Sayimdurum') == 1 &&
                  (doc.i('Depoid') ?? 0) > 0 &&
                  [0, 1].contains(doc.i('Belgedurum')) &&
                  AuthorizationSession.instance
                      .can(stokSayimModulu, Access.create);
              final draft = doc.i('Belgedurum') == 0;
              return Column(children: [
                if (canAct && !draft)
                  SwitchListTile(
                      title: const Text('Sayılmayanları sıfırla'),
                      subtitle: _reset
                          ? Text(
                              '${rows.where(_uncounted).length} kalem sıfırlanacak',
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error))
                          : null,
                      value: _reset,
                      onChanged: (v) {
                        _reset = v;
                        _reload();
                      }),
                Expanded(
                    child: rows.isEmpty
                        ? const Center(child: Text('Sayım farkı kaydı yok.'))
                        : ListView.separated(
                            itemCount: rows.length,
                            separatorBuilder: (_, __) => const Divider(),
                            itemBuilder: (context, index) =>
                                _line(rows[index], index))),
                if (canAct && rows.isNotEmpty)
                  SafeArea(
                      top: false,
                      child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                  onPressed: () => _submit(doc, rows),
                                  child: Text(
                                      draft
                                          ? 'Sayımı Tamamla'
                                          : 'Stok Hareketlerine Aktar',
                                      textAlign: TextAlign.center))))),
              ]);
            }),
      ));

  Future<RaporSonuc> _exportRows() async {
    final (doc, rows) = await _preview;
    return RaporSonuc(const [
      RaporKolon('Belge No'),
      RaporKolon('Stok Kodu', baslikKolonu: true),
      RaporKolon('Stok Adı', baslikKolonu: true),
      RaporKolon('Stok Özellik'),
      RaporKolon('Proje'),
      RaporKolon('Ölçü Birimi'),
      RaporKolon('Depo'),
      RaporKolon('Depo Adresi'),
      RaporKolon('Giriş', tip: RaporKolonTipi.miktar),
      RaporKolon('Çıkış', tip: RaporKolonTipi.miktar),
      RaporKolon('Bakiye', tip: RaporKolonTipi.miktar),
      RaporKolon('Sayım', tip: RaporKolonTipi.miktar),
      RaporKolon('Fark', tip: RaporKolonTipi.miktar),
    ], [
      for (final row in rows)
        RaporSatir([
          doc.s('Belgeserino'),
          row.s('Stokkodu'),
          row.s('Stokadi'),
          row.s('Stokozellikad'),
          rapKodAd(row.s('Projekodu'), row.s('Projeadi')),
          row.s('Temelolcubrad', row.s('Temelolcubrkod')),
          rapKodAd(row.s('Depokodu'), row.s('Depoadi')),
          rapKodAd(row.s('Depoadreskod'), row.s('Depoadresad')),
          row.d('Girismiktar'),
          row.d('Cikismiktar'),
          row.d('Bakiyemiktar'),
          row.d('Sayimmiktar'),
          row.d('Farkmiktar'),
        ])
    ]);
  }

  Widget _line(RaporKayit row, int index) {
    final difference = row.d('Farkmiktar');
    final unit = row.s('Temelolcubrkod', row.s('Temelolcubrad'));
    return ErpReveal(
        order: index,
        child: ListTile(
          title: Text("${row.s('Stokkodu')} · ${row.s('Stokadi')}"),
          subtitle: Text([
            [
              row.s('Depoadi'),
              row.s('Depoadreskod'),
              row.s('Depoadresad'),
              row.s('Projeadi'),
              row.s('Stokozellikad')
            ].where((text) => text.isNotEmpty).join(' · '),
            if (_uncounted(row)) 'Sayılmadı · Sıfırlanacak',
            if (row.ham('Girismiktar') != null ||
                row.ham('Cikismiktar') != null)
              'Giriş: ${rapMiktar(row.d('Girismiktar'))} · Çıkış: ${rapMiktar(row.d('Cikismiktar'))} $unit',
            'Sistem: ${rapMiktar(row.d('Bakiyemiktar'))} $unit',
            'Sayılan: ${rapMiktar(row.d('Sayimmiktar'))} $unit',
            'Fark: ${difference > 0 ? '+' : ''}${rapMiktar(difference)} $unit',
          ].where((text) => text.isNotEmpty).join('\n')),
        ));
  }
}

class _SayimRetry extends StatelessWidget {
  const _SayimRetry({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message),
            TextButton(onPressed: onRetry, child: const Text('Tekrar Dene')),
          ],
        ),
      );
}

class _MergeCounts extends StatefulWidget {
  const _MergeCounts({required this.service});
  final StokSayimService service;

  @override
  State<_MergeCounts> createState() => _MergeCountsState();
}

class _MergeCountsState extends State<_MergeCounts> {
  final _ids = <String>{};
  bool _onlyMine = true;
  List<RaporKayit> _rows = [];
  Map<int, String> _depots = {};
  List<String> _series = [];
  List<SayimSorumlusu> _people = [];
  int? _userId;
  int? _depot;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (OfflineService.instance.useOfflineData) {
        _error = 'Birleştirme için internete bağlanın.';
        return;
      }
      _onlyMine = await OperationVisibility.enabled();
      final rows = await widget.service.mergeCandidates();
      _userId = (await OperationVisibility.load(widget.service.token)).userId;
      _people = await widget.service
          .responsibles()
          .catchError((Object _) => <SayimSorumlusu>[]);
      final codes = (await widget.service.series(allowStale: false))
          .map((s) => s.seri?.trim())
          .whereType<String>()
          .where((s) => s.length == 3)
          .toSet()
          .toList();
      if (!mounted) return;
      if (codes.isEmpty) {
        _error = 'Stok sayımı için belge serisi tanımlanmamış.';
        return;
      }
      _series = codes;
      _rows = rows;
      _depots = {};
      for (final row in rows) {
        final id = row.i('Depoid')!;
        final depot = row.ham('Depo');
        _depots[id] =
            (depot is Map ? depot['Ad'] : null)?.toString() ?? 'Depo $id';
      }
      if (!_depots.containsKey(_depot)) _depot = _depots.keys.firstOrNull;
      _ids.retainAll(_inDepot
          .where((r) => r.i('Belgedurum') == 1)
          .map((r) => r.s('Id'))
          .toSet());
    } catch (_) {
      _error = 'Sayımlar yüklenemedi. Bağlantınızı kontrol edin.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Iterable<RaporKayit> get _inDepot =>
      _rows.where((r) => r.i('Depoid') == _depot);

  Future<void> _submit({RaporKayit? draft}) async {
    if (_busy) return;
    final depot = _depot!;
    final refs = _inDepot
        .where((r) => _ids.contains(r.s('Id')))
        .map((r) => r.s('Belgeserino'))
        .toList();
    _MergeDetails? details;
    final bool yes;
    if (draft == null) {
      details = await showDialog<_MergeDetails>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _MergeDialog(
              service: widget.service,
              depot: _depots[depot]!,
              references: refs,
              series: _series,
              people: _people,
              userId: _userId));
      yes = details != null;
    } else {
      yes = await UiFeedback.confirm(context,
          title: 'Sayım tamamlansın mı?',
          message:
              "${draft.s('Belgeserino')} düzenlemeye kapanacak ve birleştirme için seçilebilir olacak.",
          confirmLabel: 'Sayımı Tamamla');
    }
    if (!mounted || !yes || _busy) return;
    if (OfflineService.instance.useOfflineData) {
      UiFeedback.showWarning(context, 'İşlem için internete bağlanın.');
      return;
    }
    setState(() => _busy = true);
    try {
      if (draft != null) {
        await widget.service.completeCount(draft.s('Id'), depot);
        if (mounted) await _load();
      } else {
        final id = await widget.service.mergeCounts(
            depot, _ids, details!.series,
            date: details.date,
            year: details.year,
            manualNumber: details.manualNumber,
            responsibleId: details.responsibleId,
            note: details.note);
        if (mounted) Navigator.pop(context, id);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = StokSayimService.countActionError(e);
          _ids.clear();
        });
      }
    }
  }

  void _toggle(String id) {
    if (!_ids.contains(id) && _ids.length >= StokSayimService.mergeLimit) {
      UiFeedback.showWarning(context,
          'En fazla ${StokSayimService.mergeLimit} sayım birleştirilebilir.');
      return;
    }
    setState(() {
      if (!_ids.add(id)) _ids.remove(id);
    });
  }

  Widget _tile(RaporKayit row) {
    final id = row.s('Id');
    final name = SayimSorumlusu.adi(row.ham('Sorumlukullanici'));
    final draft = row.i('Belgedurum') == 0;
    final selected = _ids.contains(id);
    return Card(
        child: InkWell(
            onTap: draft ? () => _submit(draft: row) : () => _toggle(id),
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(children: [
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(row.s('Belgeserino'),
                            style: Theme.of(context).textTheme.titleSmall),
                        Text(
                            [
                              rapTarih(row.t('Tarih')),
                              name,
                              if (draft) 'Taslak',
                              row.s('Aciklama')
                            ].where((e) => e.toString().isNotEmpty).join(' · '),
                            style: Theme.of(context).textTheme.bodySmall),
                      ])),
                  if (draft)
                    TextButton(
                        onPressed: () => _submit(draft: row),
                        child: const Text('Tamamla'))
                  else
                    Checkbox(value: selected, onChanged: (_) => _toggle(id)),
                ]))));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _inDepot.toList();
    final ready = !_busy && _error == null && rows.isNotEmpty;
    return PopScope(
        canPop: !_busy,
        child: Scaffold(
          appBar: AppBar(title: const Text('Sayım Birleştir'), actions: [
            IconButton(
                tooltip: 'Yenile',
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh)),
          ]),
          body: _busy
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: _SayimRetry(message: _error!, onRetry: _load))
                  : rows.isEmpty
                      ? Center(
                          child: Text(_onlyMine
                              ? 'Size ait aktif sayım bulunamadı.'
                              : 'Aktif sayım bulunamadı.'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: rows.length + 1,
                          itemBuilder: (_, index) {
                            if (index > 0) return _tile(rows[index - 1]);
                            return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  DropdownButtonFormField<int>(
                                      initialValue: _depot,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                          labelText: 'Depo'),
                                      items: [
                                        for (final entry in _depots.entries)
                                          DropdownMenuItem(
                                              value: entry.key,
                                              child: Text(entry.value,
                                                  overflow:
                                                      TextOverflow.ellipsis))
                                      ],
                                      onChanged: (id) => setState(() {
                                            if (_depot != id) _ids.clear();
                                            _depot = id;
                                          })),
                                  Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 12),
                                      child: Text(_onlyMine
                                          ? 'Yalnızca kendi sayımlarınız görünüyor. En az iki tamamlanmış sayım seçin.'
                                          : 'Aynı depodan en az iki tamamlanmış sayım seçin.')),
                                ]);
                          }),
          bottomNavigationBar: !ready
              ? null
              : SafeArea(
                  child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: FilledButton.icon(
                          onPressed: _ids.length < 2 ? null : () => _submit(),
                          icon: const Icon(Icons.merge_rounded),
                          label: Text('Birleştir (${_ids.length})')))),
        ));
  }
}

class _MergeDetails {
  const _MergeDetails(
      {required this.series,
      required this.year,
      required this.manualNumber,
      required this.date,
      required this.responsibleId,
      required this.note});
  final String series;
  final int year;
  final String? manualNumber;
  final DateTime date;
  final int responsibleId;
  final String note;
}

class _MergeDialog extends StatefulWidget {
  const _MergeDialog(
      {required this.service,
      required this.depot,
      required this.references,
      required this.series,
      required this.people,
      required this.userId});
  final StokSayimService service;
  final String depot;
  final List<String> references, series;
  final List<SayimSorumlusu> people;
  final int? userId;

  @override
  State<_MergeDialog> createState() => _MergeDialogState();
}

class _MergeDialogState extends State<_MergeDialog> {
  final _now = DateTime.now();
  late DateTime _date = DateTime(_now.year, _now.month, _now.day);
  late final _no = SayimNumarasi(widget.service,
      series: widget.series.first, year: _now.year);
  late final _note = TextEditingController(
      text: '${widget.references.length} sayım birleştirildi');
  late SayimSorumlusu? _person = widget.people
          .where((p) => p.id == widget.userId)
          .firstOrNull ??
      (widget.userId == null ? null : SayimSorumlusu(widget.userId!, 'Siz'));

  @override
  void initState() {
    super.initState();
    _no.suggest();
  }

  @override
  void dispose() {
    _no.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 16);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      title: const Text('Sayımlar birleştirilsin mi?'),
      content: SizedBox(
        width: 360,
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  '${widget.depot} · ${widget.references.length} sayım\n${widget.references.join('\n')}\n\nYeni bir sayım oluşturulacak. Bu belgeler tekrar seçilemeyecek.'),
              gap,
              SayimSecimAlani(
                  label: 'Sayım Sorumlusu',
                  value: _person?.ad ?? 'Sorumlu seçin',
                  icon: Icons.person_search_outlined,
                  onTap: widget.people.isEmpty
                      ? null
                      : () async {
                          final person =
                              await sayimSorumlusuSec(context, widget.people);
                          if (person != null && mounted) {
                            setState(() => _person = person);
                          }
                        }),
              gap,
              SayimSecimAlani(
                  label: 'Sayım Tarihi',
                  value: rapTarih(_date),
                  icon: Icons.calendar_today_outlined,
                  onTap: () async {
                    final date = await sayimTarihiSec(context, _date);
                    if (date != null && mounted) setState(() => _date = date);
                  }),
              gap,
              SayimNumaraAlanlari(
                  number: _no,
                  series: widget.series,
                  enabled: true,
                  online: true,
                  onChanged: () => setState(() {})),
              gap,
              TextField(
                  controller: _note,
                  maxLength: StokSayimService.noteLimit,
                  decoration: sayimAlani(context, 'Açıklama')),
            ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Vazgeç')),
        FilledButton(
            onPressed: _person == null
                ? null
                : () => Navigator.pop(
                    context,
                    _MergeDetails(
                        series: _no.series!,
                        year: _no.year,
                        manualNumber: _no.manual,
                        date: _date,
                        responsibleId: _person!.id,
                        note: _note.text.trim())),
            child: const Text('Birleştir')),
      ],
    );
  }
}

class _LineDialog extends StatefulWidget {
  const _LineDialog(
      {required this.original,
      required this.stock,
      required this.product,
      required this.depots,
      required this.projects,
      required this.depot,
      required this.project,
      required this.address,
      required this.loadAddresses});
  final StokSayimKalemi? original;
  final StokDto product;

  /// Yeni kalem için belge başlığından gelen varsayılanlar.
  final int stock, depot, project;
  final String? address;
  final List<DepoDto> depots;
  final List<ProjeDto> projects;
  final Future<List<DepoadresDto>> Function(int depot) loadAddresses;

  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
      text: widget.original == null ? '1' : _plain(widget.original!.quantity));
  late final _note = TextEditingController(text: widget.original?.description);
  late final product = widget.product;
  late final units = <int, String>{
    if (product.Temelolcubrid case final int id)
      id: product.Temelolcubr?.Kod ?? 'Temel birim',
    for (final item in product.Stokolcubr)
      if (item.Olcubrid case final int id) id: item.Olcubr?.Kod ?? 'Birim $id',
    for (final item in product.Stokbarkod)
      if (item.Olcubrid case final int id) id: item.Olcubr?.Kod ?? 'Birim $id',
    if (widget.original case final line? when line.unitId > 0)
      line.unitId: line.unit.isEmpty ? 'Birim ${line.unitId}' : line.unit,
  };
  late final variants = <int, String>{
    for (final item in product.Stokozellik)
      if (item.stokozelliksabitid case final int id) id: item.displayAd,
  };
  late final depots = <int, String>{
    if (widget.original case final line?)
      line.depotId: line.depotName ?? 'Depo ${line.depotId}',
    for (final item in widget.depots)
      if (item.id case final int id) id: item.ad ?? item.kod ?? 'Depo $id',
  };
  late final projects = <int, String>{
    if (widget.original case final line?)
      line.projectId: line.projectName ?? 'Proje ${line.projectId}',
    for (final item in widget.projects)
      if (item.id case final int id) id: item.ad ?? item.kod ?? 'Proje $id',
  };
  late int? unit = _firstUnit();
  late int? variant = widget.original?.variantId ??
      (variants.length == 1 ? variants.keys.single : null);
  late int? depot = widget.original?.depotId ?? widget.depot;
  late int? project = widget.original?.projectId ?? widget.project;
  late String? address =
      widget.original == null ? widget.address : widget.original!.addressId;
  Map<String, String> addresses = {};
  bool _loadingAddresses = false;
  bool _addressFailed = false;

  static String _plain(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toString().replaceAll('.', ',');

  // A line scanned offline has no unit yet; take it from its barcode.
  int? _firstUnit() {
    final line = widget.original;
    if (line != null && line.unitId > 0) return line.unitId;
    return product.Stokbarkod.where((item) =>
                line?.barcode != null && item.Barkod?.trim() == line!.barcode)
            .firstOrNull
            ?.Olcubrid ??
        product.Temelolcubrid;
  }

  double? get amount =>
      double.tryParse(_amount.text.trim().replaceAll(',', '.'));

  bool get _needsAddress =>
      address != null ||
      widget.depots.any((d) => d.id == depot && d.dinamikdepo == true);

  @override
  void initState() {
    super.initState();
    if (_needsAddress) _loadAddresses();
  }

  Future<void> _loadAddresses() async {
    final id = depot;
    if (id == null) return;
    setState(() {
      _loadingAddresses = true;
      _addressFailed = false;
      addresses = {};
    });
    var rows = <DepoadresDto>[];
    try {
      rows = await widget.loadAddresses(id);
    } catch (_) {
      // Shown below as a failed selection.
    }
    if (!mounted || id != depot) return;
    setState(() {
      _loadingAddresses = false;
      _addressFailed = rows.isEmpty;
      addresses = {
        for (final item in rows)
          if (item.id case final String key)
            key: "${item.kod ?? ''} ${item.ad ?? ''}".trim()
      };
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Widget _choice<T>(String title, Map<T, String> items, T? selected,
          ValueChanged<T?> change,
          {Key? key}) =>
      DropdownButtonFormField<T>(
          key: key,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          isExpanded: true,
          initialValue: items.containsKey(selected) ? selected : null,
          decoration: InputDecoration(labelText: title),
          items: [
            for (final item in items.entries)
              DropdownMenuItem(
                  value: item.key,
                  child: Text(item.value, overflow: TextOverflow.ellipsis))
          ],
          validator: (value) => value == null ? '$title seçin' : null,
          onChanged: change);

  void _save() {
    if (!_form.currentState!.validate()) return;
    if (_needsAddress && !addresses.containsKey(address)) return;
    final code = widget.depots
            .where((d) => d.id == depot && d.dinamikdepo == true)
            .isEmpty
        ? null
        : addresses[address];
    Navigator.pop(
        context,
        StokSayimKalemi(
            id: widget.original?.id,
            stockId: widget.stock,
            depotId: depot!,
            projectId: project!,
            depotName: depots[depot],
            projectName: projects[project],
            addressId: address,
            variantId: variant,
            unitId: unit!,
            unit: units[unit]!,
            quantity: amount!,
            label: [product.Kod, product.Ad, variants[variant], code]
                .whereType<String>()
                .where((text) => text.isNotEmpty)
                .join(' · '),
            description: _note.text.trim().isEmpty ? null : _note.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          scrollable: true,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
          title:
              Text(widget.original == null ? 'Kalem Ekle' : 'Kalemi Düzenle'),
          content: SizedBox(
              width: 360,
              child: Form(
                  key: _form,
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text("${product.Kod ?? ''} · ${product.Ad ?? ''}"),
                        const SizedBox(height: 12),
                        TextFormField(
                            controller: _amount,
                            autofocus: true,
                            decoration: const InputDecoration(
                                labelText: 'Sayılan miktar'),
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            validator: (_) =>
                                amount?.isFinite == true && amount! > 0
                                    ? null
                                    : 'Pozitif miktar girin'),
                        const SizedBox(height: 12),
                        _choice<int>('Birim', units, unit, (v) => unit = v),
                        if (product.Stokozelligesahip == true ||
                            variant != null) ...[
                          const SizedBox(height: 12),
                          _choice<int>('Stok özelliği', variants, variant,
                              (v) => variant = v),
                        ],
                        const SizedBox(height: 12),
                        _choice<int>('Depo', depots, depot, (v) {
                          if (v == depot) return;
                          setState(() {
                            depot = v;
                            address = null;
                          });
                          if (_needsAddress) _loadAddresses();
                        }),
                        if (_needsAddress) ...[
                          const SizedBox(height: 12),
                          if (_loadingAddresses)
                            const LinearProgressIndicator()
                          else if (_addressFailed)
                            _SayimRetry(
                                message: 'Depo adresleri alınamadı.',
                                onRetry: _loadAddresses)
                          else
                            _choice<String>('Depo adresi', addresses, address,
                                (v) => address = v,
                                key: ValueKey(depot)),
                        ],
                        const SizedBox(height: 12),
                        _choice<int>(
                            'Proje', projects, project, (v) => project = v),
                        const SizedBox(height: 12),
                        TextField(
                            controller: _note,
                            maxLength: StokSayimService.noteLimit,
                            decoration:
                                const InputDecoration(labelText: 'Açıklama')),
                      ]))),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Vazgeç')),
            FilledButton(onPressed: _save, child: const Text('Kaydet'))
          ]);
}
