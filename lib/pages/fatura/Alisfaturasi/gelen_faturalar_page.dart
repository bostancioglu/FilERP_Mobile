import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/response.dart';
import '../../../services/auth/authorization_session.dart';
import '../../../services/ebelge/incoming_invoice_service.dart';

class GelenFaturalarPage extends StatefulWidget {
  const GelenFaturalarPage({super.key});

  @override
  State<GelenFaturalarPage> createState() => _GelenFaturalarPageState();
}

class _GelenFaturalarPageState extends State<GelenFaturalarPage> {
  final _service = IncomingInvoiceService();
  final _form = GlobalKey<FormState>();
  final _taxNumber = TextEditingController();
  final _dateFormat = DateFormat('dd.MM.yyyy');
  final _moneyFormat = NumberFormat.decimalPatternDigits(
    locale: 'tr_TR',
    decimalDigits: 2,
  );
  final _invoices = <IncomingInvoice>[];
  final _usedCursors = <int>{};
  late DateTimeRange _dates;
  int _matchStatus = 0;
  int _nextCursor = 0;
  bool _loading = false;
  bool _loaded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final today = DateUtils.dateOnly(DateTime.now());
    _dates = DateTimeRange(
      start: DateTime(today.year, today.month, 1),
      end: today,
    );
    _load();
  }

  @override
  void dispose() {
    _taxNumber.dispose();
    super.dispose();
  }

  void _clearResults() {
    _invoices.clear();
    _usedCursors.clear();
    _nextCursor = 0;
    _loaded = false;
    _error = null;
  }

  Future<void> _pickDates() async {
    final dates = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateUtils.dateOnly(DateTime.now()),
      initialDateRange: _dates,
      helpText: 'Fatura tarih aralığı',
      cancelText: 'Vazgeç',
      saveText: 'Uygula',
    );
    if (dates == null || !mounted) return;
    setState(() {
      _dates = dates;
      _clearResults();
    });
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
        start: _dates.start,
        end: _dates.end,
        taxNumber: _taxNumber.text,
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
        _loaded = true;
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
        appBar: AppBar(title: const Text('Gelen Faturalar')),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Form(
                  key: _form,
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _taxNumber,
                        enabled: !_loading,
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
                          if (length == 0 || length == 10 || length == 11) {
                            return null;
                          }
                          return 'VKN 10, TCKN 11 haneli olmalı.';
                        },
                        onChanged: (_) => setState(_clearResults),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _loading ? null : _pickDates,
                            icon: const Icon(Icons.date_range_outlined),
                            label: Text(
                              '${_dateFormat.format(_dates.start)} – '
                              '${_dateFormat.format(_dates.end)}',
                            ),
                          ),
                          DropdownButton<int>(
                            value: _matchStatus,
                            items: const [
                              DropdownMenuItem(value: 0, child: Text('Tümü')),
                              DropdownMenuItem(
                                  value: 1, child: Text('Eşleşen')),
                              DropdownMenuItem(
                                  value: 2, child: Text('Eşleşmeyen')),
                            ],
                            onChanged: _loading
                                ? null
                                : (value) => setState(() {
                                      _matchStatus = value ?? 0;
                                      _clearResults();
                                    }),
                          ),
                          FilledButton(
                            onPressed: _loading
                                ? null
                                : () {
                                    if (_form.currentState!.validate()) _load();
                                  },
                            child: const Text('Listele'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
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
                        child: Text(_loaded
                            ? 'Bu filtrelere uygun fatura bulunamadı.'
                            : _loading || _error != null
                                ? ''
                                : 'Sonuçları görmek için Listele’ye dokunun.'),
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
