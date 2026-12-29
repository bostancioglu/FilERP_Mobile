import 'package:FilERP/models/entities/fatura/fatura_tarih_araligi.dart';
import 'package:FilERP/widgets/document_filter_button.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/number_format_helper.dart';
import '../../../helpers/response.dart';
import '../../../helpers/tahsilat_couples.dart';
import '../../../helpers/ui_feedback.dart';
import '../../../services/auth/authorization_session.dart';
import '../../../services/finans/odeme_service.dart';
import '../../../widgets/permission_page.dart';
import '../../../widgets/yetki_hatasi_widget.dart';
import 'odeme_ekle_page.dart';

class OdemeListePage extends StatefulWidget {
  final OdemeKaynakFatura? fatura;

  const OdemeListePage({super.key, this.fatura});

  @override
  State<OdemeListePage> createState() => _OdemeListePageState();
}

class _OdemeListePageState extends State<OdemeListePage> {
  final _service = OdemeService();
  late Future<List<Odeme>> _payments;
  bool _deleting = false;
  FaturaTarihAraligi _tarih = FaturaTarihAraligi.sonUcAy();

  @override
  void initState() {
    super.initState();
    _payments = _load();
  }

  Future<List<Odeme>> _load() async {
    final prefs = await SharedPreferences.getInstance();
    return _service.list(prefs.getString('token_final') ?? '',
        belgeId: widget.fatura?.id, filterOwner: true);
  }

  Future<void> _refresh() async {
    final request = _load();
    setState(() {
      _payments = request;
    });
    try {
      await request;
    } catch (_) {
      // FutureBuilder displays the error.
    }
  }

  Future<void> _openPayment({String? editId}) async {
    final refresh = await Navigator.of(context).push<bool>(
      PermissionMaterialPageRoute<bool>(
        builder: (_) =>
            OdemeEklePage(fatura: widget.fatura, editOdemeId: editId),
      ),
    );
    if (mounted && refresh == true) await _refresh();
  }

  Future<void> _deletePayment(Odeme payment) async {
    final id = payment.id;
    final session = AuthorizationSession.instance;
    if (id == null || _deleting || !session.can(1027, Access.delete)) return;
    final revision = session.revision;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ödeme silinsin mi?'),
        content: Text('${payment.numara} numaralı ödeme ve ona bağlı '
            'muhasebe hareketleri silinecek.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        _deleting ||
        session.revision != revision) {
      return;
    }
    setState(() => _deleting = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || session.revision != revision) return;
      await _service.delete(prefs.getString('token_final') ?? '', id);
      if (!mounted || session.revision != revision) return;
      await _refresh();
      if (mounted) UiFeedback.showSuccess(context, 'Ödeme silindi.');
    } catch (error) {
      if (!mounted || session.revision != revision) return;
      if (error is OdemeSonucuBelirsiz) await _refresh();
      if (mounted) UiFeedback.showException(context, error);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final invoice = widget.fatura;
    final session = AuthorizationSession.instance;
    final canEdit =
        invoice?.completed != false && session.can(1027, Access.update);
    final canDelete =
        invoice?.completed != false && session.can(1027, Access.delete);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ödemeler'),
        actions: [
          DocumentFilterButton(
            status: null,
            showStatus: false,
            dateRange: _tarih,
            onApply: (selection) => setState(() => _tarih = selection.dateRange!),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Yenile',
            onPressed: _refresh,
          ),
        ],
      ),
      floatingActionButton: invoice?.completed == false
          ? null
          : PermissionAction(
              modules: const [1027],
              access: Access.create,
              child: FloatingActionButton.extended(
                onPressed: _deleting ? null : () => _openPayment(),
                icon: const Icon(Icons.add),
                label: const Text('Yeni Ödeme'),
              ),
            ),
      body: SafeArea(
        child: Column(
          children: [
            if (_deleting) const LinearProgressIndicator(),
            if (invoice != null)
              ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: Text(invoice.number),
                subtitle: Text(invoice.completed
                    ? (invoice.customerName ?? 'Alış faturası')
                    : 'Taslak fatura · yalnızca görüntüleme'),
              ),
            Expanded(
              child: FutureBuilder<List<Odeme>>(
                future: _payments,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.error is YetkiHatasi) {
                    return const YetkiHatasiWidget();
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: TextButton(
                        onPressed: _refresh,
                        child: const Text('Ödemeler alınamadı. Tekrar dene'),
                      ),
                    );
                  }
                  final items = (snapshot.data ?? const <Odeme>[])
                      .where((payment) => _tarih.kapsar(payment.tarih))
                      .toList();
                  if (items.isEmpty) {
                    return const Center(child: Text('Ödeme kaydı bulunamadı.'));
                  }
                  return RefreshIndicator(
                    onRefresh: _refresh,
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final payment = items[index];
                        final date = payment.tarih;
                        final id = payment.id;
                        final type = TahsilattipiCouples.adByValue(payment.tip);
                        return Card(
                          child: ListTile(
                            title: Text(payment.cari.isEmpty
                                ? payment.numara
                                : payment.cari),
                            subtitle: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text([
                                  if (payment.cari.isNotEmpty) payment.numara,
                                  if (date != null)
                                    DateFormat('dd.MM.yyyy').format(date),
                                  type,
                                ].where((part) => part.isNotEmpty).join(' · ')),
                                Text(payment.dovizTutar > 0
                                    ? '${NumberFormatHelper.format(payment.dovizTutar)} ${payment.doviz}'
                                    : '${NumberFormatHelper.format(payment.tutar)} TL'),
                              ],
                            ),
                            isThreeLine: true,
                            titleAlignment: ListTileTitleAlignment.top,
                            trailing: id != null &&
                                    id.isNotEmpty &&
                                    (canEdit || canDelete)
                                ? PopupMenuButton<String>(
                                    tooltip: 'Ödeme işlemleri',
                                    enabled: !_deleting,
                                    onSelected: (action) {
                                      if (action == 'edit') {
                                        _openPayment(editId: id);
                                      } else {
                                        _deletePayment(payment);
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      if (canEdit)
                                        const PopupMenuItem(
                                            value: 'edit',
                                            child: Text('Düzenle')),
                                      if (canDelete)
                                        const PopupMenuItem(
                                            value: 'delete',
                                            child: Text('Sil')),
                                    ],
                                  )
                                : null,
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
