import 'package:FilERP/widgets/erp_save_progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/belge_turu_couples.dart';
import '../../../helpers/number_format_helper.dart';
import '../../../helpers/response.dart';
import '../../../helpers/tahsilat_couples.dart';
import '../../../helpers/ui_feedback.dart';
import '../../../services/auth/authorization_session.dart';
import '../../../services/cari/cari_service.dart';
import '../../../services/finans/bankahesap_service.dart';
import '../../../services/finans/kasa_tanim_service.dart';
import '../../../services/finans/odeme_service.dart';
import '../../../services/helper/doviz_service.dart';
import '../../../services/plasiyer/plasiyer_service.dart';
import '../../../services/proje/proje_service.dart';
import '../../../services/yonetim/belgeseri_service.dart';
import '../../../widgets/erp_selector.dart';

class OdemeEklePage extends StatefulWidget {
  final OdemeKaynakFatura? fatura;
  final String? editOdemeId;

  const OdemeEklePage({super.key, this.fatura, this.editOdemeId});

  @override
  State<OdemeEklePage> createState() => _OdemeEklePageState();
}

class _OdemeEklePageState extends State<OdemeEklePage> {
  final _service = OdemeService();
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _rate = TextEditingController();
  final _note = TextEditingController();
  final _dateFormat = DateFormat('dd.MM.yyyy');
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  DateTime? _rateDate;
  Odeme? _existing;

  List<OdemeSecenek> _customers = [],
      _currencies = [],
      _projects = [],
      _salespeople = [],
      _cashboxes = [],
      _accounts = [],
      _cards = [];
  List<String> _series = [];
  OdemeSecenek? _customer,
      _currency,
      _project,
      _salesperson,
      _cashbox,
      _account,
      _card;
  String? _selectedSeries;
  int _type = 1;
  int _installments = 1;
  bool _loading = true, _saving = false, _loadingCards = false;
  bool _uncertain = false;
  String? _loadError, _saveError, _cardError;

  bool get _foreign => (_currency?.id ?? 1) > 1;
  bool get _editing => widget.editOdemeId != null;
  bool get _linked => widget.fatura != null || _existing?.sourceId != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _rate.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<String> _token() async =>
      (await SharedPreferences.getInstance()).getString('token_final') ?? '';

  List<OdemeSecenek> _options<T>(
          List<T> items, int? Function(T) id, String? Function(T) name) =>
      [
        for (final item in items)
          if ((id(item) ?? 0) > 0)
            (id: id(item)!, ad: name(item) ?? id(item).toString()),
      ];

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final token = await _token();
      final editId = widget.editOdemeId;
      if (editId != null) {
        _existing = await _service.getById(token, editId);
        if (_existing!.id != editId ||
            (widget.fatura != null &&
                _existing!.sourceId != widget.fatura!.id)) {
          throw Exception('Ödeme bu faturaya ait değil.');
        }
      }
      if (!mounted) return;
      await Future.wait<void>([
        if (!_linked)
          CariService().getCariler(token).then((items) {
            _customers = _options(items, (x) => x.Id,
                (x) => [x.Kod, x.Ad].whereType<String>().join(' · '));
          }),
        DovizService().getDovizler(token).then((items) {
          _currencies = _options(items, (x) => x.Id, (x) => x.Birim);
        }),
        ProjeService().getProjeList(token).then((items) {
          _projects = _options(items, (x) => x.id, (x) => x.ad);
        }),
        PlasiyerService().getPlasiyerler(token).then((items) {
          _salespeople = _options(items, (x) => x.Id, (x) => x.Adsoyad);
        }),
        KasaTanimService().getAllWithoutAuth(token).then((items) {
          _cashboxes = _options(items, (x) => x.Id, (x) => x.Ad);
        }),
        BankahesapService().getAllWithoutAuth(token).then((items) {
          _accounts = _options(items, (x) => x.Id,
              (x) => [x.Kod, x.Ad].whereType<String>().join(' · '));
        }),
        if (!_editing)
          BelgeSeriService()
              .getAll(token, BelgeTuruCouples.odeme)
              .then((items) {
            _series = items
                .map((x) => x.seri?.trim())
                .whereType<String>()
                .where((x) => x.isNotEmpty)
                .toSet()
                .toList();
          }),
      ]);
      if (!mounted) return;
      final existing = _existing;
      if (existing != null) {
        await _fillExisting(existing);
        return;
      }
      final invoice = widget.fatura;
      final id = invoice?.customerId;
      if (id != null && id > 0) {
        _customer = (id: id, ad: invoice?.customerName ?? id.toString());
      }
      _currency = _currencies
          .where((x) => x.id == (invoice?.currencyId ?? 1))
          .firstOrNull;
      _project =
          _projects.where((x) => x.id == invoice?.projectId).firstOrNull ??
              _projects.firstOrNull;
      _salesperson = _salespeople
              .where((x) => x.id == invoice?.salespersonId)
              .firstOrNull ??
          _salespeople.firstOrNull;
      _selectedSeries = _series.firstOrNull;
    } catch (_) {
      _loadError = 'Ödeme seçenekleri alınamadı. Tekrar deneyin.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  OdemeSecenek? _selected(List<OdemeSecenek> options, int? id,
      [String? label]) {
    if (id == null || id <= 0) return null;
    return options.where((option) => option.id == id).firstOrNull ??
        (id: id, ad: label?.isNotEmpty == true ? label! : '#$id');
  }

  Future<void> _fillExisting(Odeme payment) async {
    _customer = _selected(_customers, payment.customerId, payment.cari);
    _currency = _selected(_currencies, payment.currencyId, payment.doviz);
    _project = _selected(_projects, payment.projectId);
    _salesperson = _selected(_salespeople, payment.salespersonId);
    _cashbox = _selected(_cashboxes, payment.cashboxId);
    _account = _selected(_accounts, payment.accountId);
    _type = TahsilattipiCouples.list.any((item) => item.value == payment.tip)
        ? payment.tip!
        : 1;
    _installments = payment.installments ?? 1;
    _date = DateUtils.dateOnly(payment.tarih ?? _date);
    _rateDate = payment.rateDate;
    _amount.text =
        NumberFormatHelper.format(_foreign ? payment.dovizTutar : payment.tutar)
            .replaceAll('.', '');
    _rate.text = _foreign
        ? NumberFormatHelper.format(payment.rate, decimal: 6)
            .replaceAll('.', '')
        : '';
    _note.text = payment.note;
    if (_type == 3 && _account != null) {
      await _loadCards(_account!.id);
      if (mounted)
        _card = _selected(_cards, payment.cardId, 'Kayıtlı şirket kartı');
    }
  }

  Future<void> _loadCards(int accountId) async {
    setState(() {
      _loadingCards = true;
      _cardError = null;
    });
    try {
      _cards = await _service.cards(await _token(), accountId);
      if (_cards.isEmpty)
        _cardError = 'Bu hesaba bağlı şirket kartı bulunamadı.';
    } catch (_) {
      _cardError = 'Şirket kartları alınamadı.';
    } finally {
      if (mounted) setState(() => _loadingCards = false);
    }
  }

  Future<void> _pickDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final date = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(today) ? today : _date,
      firstDate: DateTime(_date.year < 2000 ? _date.year : 2000),
      lastDate: today,
    );
    if (date != null && mounted) setState(() => _date = date);
  }

  String? _positive(String? text) {
    final entered = text?.trim() ?? '';
    final number = NumberFormatHelper.parse(entered);
    return number.isFinite && number > 0 ? null : 'Pozitif bir değer girin.';
  }

  double _money(double value) => (value * 100).round() / 100;

  Future<void> _save() async {
    if (_saving ||
        _uncertain ||
        _loadingCards ||
        !_form.currentState!.validate()) return;
    final invoice = widget.fatura;
    if (invoice?.completed == false) return;
    final series = _selectedSeries;
    final customer = _customer;
    final currency = _currency;
    final project = _project;
    final salesperson = _salesperson;
    if ((!_editing && series == null) ||
        customer == null ||
        currency == null ||
        project == null ||
        salesperson == null ||
        (_type == 1 ? _cashbox == null : _account == null) ||
        (_type == 3 && _card == null)) {
      setState(() => _saveError =
          '${_editing ? '' : 'Seri, '}cari, döviz, proje, plasiyer ve ödeme hesabı zorunludur.');
      return;
    }

    final rate = _foreign ? NumberFormatHelper.parse(_rate.text) : 0;
    final amount = _money(NumberFormatHelper.parse(_amount.text));
    final total = _foreign ? _money(amount * rate) : amount;
    if (total <= 0 || amount <= 0) {
      setState(() => _saveError = 'Ödeme tutarı sıfırdan büyük olmalı.');
      return;
    }
    final session = AuthorizationSession.instance;
    final revision = session.revision;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final token = await _token();
      if (invoice != null) {
        final existing = await _service.list(token, belgeId: invoice.id);
        final otherPayments = existing
            .where((item) => !_editing || item.id != widget.editOdemeId);
        final paid = otherPayments.fold(0.0, (sum, item) => sum + item.tutar);
        final foreignPaid =
            otherPayments.fold(0.0, (sum, item) => sum + item.dovizTutar);
        if (total > _money(invoice.total - paid) ||
            (_foreign &&
                invoice.foreignTotal != null &&
                amount > _money(invoice.foreignTotal! - foreignPaid))) {
          throw Exception('Ödeme tutarı faturanın kalan bakiyesini aşamaz.');
        }
      }
      if (!mounted || session.revision != revision) return;
      final fields = <String, dynamic>{
        'Cariid': customer.id,
        'Dovizid': currency.id,
        'Projeid': project.id,
        'Plasiyerid': salesperson.id,
        'Tarih': _date.toIso8601String(),
        'Tip': _type,
        if (_type == 1) 'Kasaid': _cashbox!.id,
        if (_type != 1) 'Bankahesapid': _account!.id,
        if (_type == 3) ...{
          'Firmakredikartiid': _card!.id,
          'Taksitsayisi': _installments,
        },
        'Odemetutari': total,
        'Kur': rate,
        'Doviztutar': _foreign ? amount : 0,
        if (_foreign) 'Doviztarih': (_rateDate ?? _date).toIso8601String(),
        'Aciklama': _note.text.trim(),
      };
      final editId = widget.editOdemeId;
      if (editId != null) {
        await _service.update(token, editId, fields);
      } else {
        final number = await _service.nextNumber(token, series!, _date.year);
        if (!mounted || session.revision != revision) return;
        await _service.create(token, {
          ...fields,
          'Belgeseri': series,
          'Belgeyil': _date.year,
          'Belgeno': number,
          'Belgeserino': '$series${_date.year}$number',
          if (invoice != null) ...{
            'Islembelgeid': invoice.id,
            'Islembelgeturu': BelgeTuruCouples.alisFaturasi,
          },
        });
      }
      if (mounted) {
        UiFeedback.showSaved(context, _editing ? 'Ödeme güncellendi.' : 'Ödeme kaydedildi.');
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error is OdemeSonucuBelirsiz;
        _saveError = error is YetkiHatasi
            ? error.mesaj
            : error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _selector(String title, List<OdemeSecenek> items, OdemeSecenek? value,
      ValueChanged<OdemeSecenek> onSelected,
      {bool locked = false}) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(value?.ad ?? 'Seçilmedi'),
      trailing: locked ? null : const Icon(Icons.chevron_right),
      onTap: locked || _saving || _loadingCards
          ? null
          : () async {
              if (items.isEmpty) {
                UiFeedback.showWarning(context, '$title seçeneği bulunamadı.');
                return;
              }
              final selected = await showErpSelector<OdemeSecenek>(
                context: context,
                title: title,
                hintText: 'Ara',
                items: items,
                itemText: (item) => item.ad,
              );
              if (selected != null && mounted) onSelected(selected);
            },
    );
  }

  Widget _decimalField(String label, TextEditingController controller) =>
      TextFormField(
        enabled: !_saving,
        controller: controller,
        decoration: InputDecoration(labelText: label),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          TextInputFormatter.withFunction((previous, next) =>
              RegExp(r'^\d{0,12}([,.]\d{0,6})?$').hasMatch(next.text)
                  ? next.copyWith(text: next.text.replaceAll('.', ','))
                  : previous),
        ],
        validator: _positive,
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: Scaffold(
          appBar:
              AppBar(title: Text(_editing ? 'Ödemeyi Düzenle' : 'Yeni Ödeme')),
          body: SafeArea(child: _body()),
        ),
      );

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(
          child: TextButton(onPressed: _load, child: Text(_loadError!)));
    }
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.fatura != null)
            Text('Alış faturası · ${widget.fatura!.number}'),
          if (_existing != null) Text('Ödeme belgesi · ${_existing!.numara}'),
          _selector('Cari', _customers, _customer,
              (x) => setState(() => _customer = x),
              locked: _linked),
          _selector(
              'Döviz',
              _currencies,
              _currency,
              (x) => setState(() {
                    _currency = x;
                    _rateDate = null;
                    _rate.clear();
                  }),
              locked: _linked),
          _selector('Proje', _projects, _project,
              (x) => setState(() => _project = x)),
          _selector('Plasiyer', _salespeople, _salesperson,
              (x) => setState(() => _salesperson = x)),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Ödeme tarihi'),
            subtitle: Text(_dateFormat.format(_date)),
            trailing: const Icon(Icons.calendar_today_outlined),
            onTap: _saving ? null : _pickDate,
          ),
          if (!_editing)
            DropdownButtonFormField<String>(
              initialValue: _selectedSeries,
              decoration:
                  const InputDecoration(labelText: 'Ödeme belge serisi'),
              items: [
                for (final series in _series)
                  DropdownMenuItem(value: series, child: Text(series)),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _selectedSeries = value),
              validator: (value) =>
                  value == null ? 'Ödeme serisi seçin.' : null,
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Ödeme şekli'),
            items: [
              for (final type in TahsilattipiCouples.list)
                DropdownMenuItem(value: type.value, child: Text(type.text)),
            ],
            onChanged: _saving || _loadingCards
                ? null
                : (value) => setState(() {
                      _type = value ?? 1;
                      _account = null;
                      _cards = [];
                      _card = null;
                      _cardError = null;
                    }),
          ),
          if (_type == 1)
            _selector('Kasa', _cashboxes, _cashbox,
                (x) => setState(() => _cashbox = x))
          else
            _selector('Banka hesabı', _accounts, _account, (x) {
              setState(() {
                _account = x;
                _card = null;
                _cards = [];
              });
              if (_type == 3) _loadCards(x.id);
            }),
          if (_type == 3) ...[
            if (_loadingCards) const LinearProgressIndicator(),
            if (_cardError != null && _account != null)
              TextButton(
                onPressed: _loadingCards || _saving
                    ? null
                    : () => _loadCards(_account!.id),
                child: Text(_cardError!),
              ),
            _selector('Şirket kredi kartı', _cards, _card,
                (x) => setState(() => _card = x)),
            DropdownButtonFormField<int>(
              initialValue: _installments,
              decoration: const InputDecoration(labelText: 'Taksit sayısı'),
              items: [
                for (final i in {
                  for (var i = 1; i <= 12; i++) i,
                  _installments
                })
                  DropdownMenuItem(value: i, child: Text('$i')),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _installments = value ?? 1),
            ),
          ],
          _decimalField('Tutar (${_currency?.ad ?? 'TL'})', _amount),
          if (_foreign) _decimalField('Kur', _rate),
          TextFormField(
            enabled: !_saving,
            controller: _note,
            maxLength: 255,
            decoration: const InputDecoration(labelText: 'Açıklama'),
          ),
          if (_saveError != null)
            Text(_saveError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 12),
          if (_saving)
            const ErpSaveStatus(done: false, label: 'Kaydediliyor…')
          else
            FilledButton(
            onPressed: _loadingCards
                ? null
                : _uncertain
                    ? () => Navigator.of(context).pop(true)
                    : _save,
            child: Text(_uncertain
                    ? 'Ödemelere Dön'
                    : (_editing ? 'Değişiklikleri Kaydet' : 'Ödemeyi Kaydet')),
          ),
        ],
      ),
    );
  }
}
