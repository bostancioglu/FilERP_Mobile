import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/response.dart';
import '../../../models/entities/fatura/fatura_tarih_araligi.dart';
import '../../../widgets/fatura_tarih_filtresi.dart';
import '../../../services/auth/authorization_session.dart';
import '../../../services/ebelge/incoming_invoice_service.dart';

class GelenFaturalarPage extends StatefulWidget {
  const GelenFaturalarPage({super.key});

  @override
  State<GelenFaturalarPage> createState() => _GelenFaturalarPageState();
}

class _GelenFaturalarPageState extends State<GelenFaturalarPage> {
  final _service = IncomingInvoiceService();
  // Portal iki tarihi de zorunlu tutuyor. Boş sınırlar seçim aralığının uçlarıdır.
  static final _firstDate = DateTime(2000);
  String _taxNumber = '';
  final _dateFormat = DateFormat('dd.MM.yyyy');
  final _moneyFormat = NumberFormat.decimalPatternDigits(
    locale: 'tr_TR',
    decimalDigits: 2,
  );
  final _invoices = <IncomingInvoice>[];
  final _usedCursors = <int>{};
  var _dates = FaturaTarihAraligi.sonUcAy();
  int _matchStatus = 0;
  int _nextCursor = 0;
  bool _loading = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _clearResults() {
    _invoices.clear();
    _usedCursors.clear();
    _nextCursor = 0;
    _error = null;
  }

  Future<void> _filters() async {
    var range = _dates;
    var status = _matchStatus;
    var tax = _taxNumber;
    var form = GlobalKey<FormState>();
    final apply = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (_) => StatefulBuilder(
          builder: (ctx, update) => Padding(
                padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(ctx).bottom),
                child: SafeArea(
                    top: false,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(
                          child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                        child: Form(
                            key: form,
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    Expanded(
                                        child: Text('Filtreler',
                                            style: Theme.of(ctx)
                                                .textTheme
                                                .titleLarge)),
                                    TextButton.icon(
                                        onPressed: () => update(() {
                                              range =
                                                  FaturaTarihAraligi.sonUcAy();
                                              tax = '';
                                              status = 0;
                                              form = GlobalKey<FormState>();
                                            }),
                                        icon: const Icon(
                                            Icons.filter_alt_off_outlined),
                                        label: const Text('Sıfırla')),
                                  ]),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    initialValue: tax,
                                    onChanged: (value) => tax = value,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(11),
                                    ],
                                    decoration: const InputDecoration(
                                      labelText: 'Cari VKN / TCKN',
                                      hintText: 'Boş bırakılırsa tüm cariler',
                                      prefixIcon: Icon(Icons.business_outlined),
                                    ),
                                    validator: (value) {
                                      final length = value?.length ?? 0;
                                      if (length == 0 ||
                                          length == 10 ||
                                          length == 11) {
                                        return null;
                                      }
                                      return 'VKN 10, TCKN 11 haneli olmalı.';
                                    },
                                  ),
                                  const SizedBox(height: 16),
                                  const Text('Eşleşme durumu',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 8),
                                  Wrap(spacing: 8, children: [
                                    for (final option in const {
                                      0: 'Tümü',
                                      1: 'Eşleşen',
                                      2: 'Eşleşmeyen'
                                    }.entries)
                                      ChoiceChip(
                                          label: Text(option.value),
                                          selected: status == option.key,
                                          onSelected: (_) => update(
                                              () => status = option.key)),
                                  ]),
                                  const SizedBox(height: 16),
                                  FaturaTarihFiltresi(
                                      range: range,
                                      firstDate: _firstDate,
                                      lastDate:
                                          DateUtils.dateOnly(DateTime.now()),
                                      onChanged: (value) =>
                                          update(() => range = value)),
                                ])),
                      )),
                      Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                          child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48)),
                              onPressed: !range.gecerli
                                  ? null
                                  : () {
                                      if (form.currentState!.validate()) {
                                        Navigator.pop(ctx, true);
                                      }
                                    },
                              icon: const Icon(Icons.check_rounded),
                              label: const Text('Uygula'))),
                    ])),
              )),
    );
    if (apply != true || !mounted) return;
    _dates = range;
    _matchStatus = status;
    _taxNumber = tax;
    await _load();
  }

  Future<void> _load({bool more = false}) async {
    if (_loading || (more && _nextCursor == 0)) return;
    final cursor = more ? _nextCursor : 0;
    final session = AuthorizationSession.instance;
    final revision = session.revision;
    setState(() {
      if (!more) _clearResults();
      _loading = true;
      _error = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || revision != session.revision) return;
      final result = await _service.list(
        token: prefs.getString('token_final') ?? '',
        start: _dates.baslangic ?? _firstDate,
        end: _dates.bitis ?? DateTime.now(),
        taxNumber: _taxNumber,
        matchStatus: _matchStatus,
        afterValue: cursor,
      );
      if (!mounted || revision != session.revision) return;
      setState(() {
        final seen = _invoices.map((invoice) => invoice.ettn).toSet();
        _invoices.addAll(result.invoices.where((row) => seen.add(row.ettn)));
        _usedCursors.add(cursor);
        final next = result.afterValue;
        _nextCursor = result.invoices.isNotEmpty &&
                next > 0 &&
                !_usedCursors.contains(next)
            ? next
            : 0;
      });
    } catch (error) {
      if (!mounted || revision != session.revision) return;
      setState(() => _error = error is YetkiHatasi
          ? error.mesaj
          : 'Gelen fatura listesi alınamadı. Tekrar deneyin.');
    } finally {
      if (mounted && revision == session.revision) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Gelen Faturalar'), actions: [
          IconButton(
              tooltip: 'Yenile',
              onPressed: _loading ? null : () => _load(),
              icon: const Icon(Icons.refresh)),
          IconButton(
              tooltip: 'Filtreler',
              onPressed: _loading ? null : _filters,
              icon: Badge(
                  isLabelVisible: _dates.baslangic != null ||
                      _dates.bitis != null ||
                      _matchStatus != 0 ||
                      _taxNumber.isNotEmpty,
                  child: const Icon(Icons.tune_rounded))),
        ]),
        body: SafeArea(
          child: Column(
            children: [
              if (_loading) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ),
              Expanded(
                child: _invoices.isEmpty
                    ? Center(
                        child: Text(_loading || _error != null
                            ? ''
                            : 'Bu filtrelere uygun fatura bulunamadı.'),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        itemCount: _invoices.length + (_nextCursor > 0 ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == _invoices.length) {
                            return Center(
                              child: TextButton(
                                onPressed:
                                    _loading ? null : () => _load(more: true),
                                child: const Text('Daha fazla göster'),
                              ),
                            );
                          }
                          return _invoiceCard(_invoices[index]);
                        },
                      ),
              ),
            ],
          ),
        ),
      );

  Widget _invoiceCard(IncomingInvoice invoice) {
    final amount = invoice.amount;
    final date = invoice.date;
    final customer = [
      invoice.accountName,
      invoice.accountCode,
      invoice.taxNumber,
    ].where((value) => value.isNotEmpty).join(' · ');
    return Card(
      child: ListTile(
        title: Text(invoice.number.isEmpty ? 'Gelen fatura' : invoice.number),
        subtitle: Text([
          if (customer.isNotEmpty) customer,
          [
            if (date != null) _dateFormat.format(date),
            if (amount != null)
              '${_moneyFormat.format(amount)} ${invoice.currency}'.trim(),
          ].join(' · '),
          if (invoice.matched)
            invoice.erpNumber.isEmpty
                ? 'Eşleşti'
                : 'Eşleşti · ${invoice.erpNumber}'
          else
            'Eşleşmedi',
        ].where((line) => line.isNotEmpty).join('\n')),
      ),
    );
  }
}
