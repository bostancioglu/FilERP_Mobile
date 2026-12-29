import 'package:FilERP/models/entities/fatura/fatura_tarih_araligi.dart';
import 'package:FilERP/widgets/bordro_list.dart';
import 'package:FilERP/services/auth/authorization_session.dart';
import 'package:FilERP/widgets/permission_page.dart';
import '../../../widgets/erp_page_style.dart';
import '../../../widgets/erp_ui.dart';
import 'package:flutter/material.dart';
import '../../../helpers/bordro_durum_islem.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../services/finans/senetverilenodeme_service.dart';
import '../../../models/entities/finans/senet/senetverilenodeme_dto.dart';
import '../../../helpers/response.dart';
import '../../../helpers/ui_feedback.dart';
import '../../../helpers/cek_couples.dart';
import '../../../widgets/yetki_hatasi_widget.dart';
import 'senetverilenodeme_ekle_page.dart';

class SenetverilenodemeListePage extends StatefulWidget {
  const SenetverilenodemeListePage({super.key});

  @override
  State<SenetverilenodemeListePage> createState() =>
      _SenetverilenodemeListePageState();
}

class _SenetverilenodemeListePageState
    extends State<SenetverilenodemeListePage> {
  ColorScheme get _scheme => Theme.of(context).colorScheme;
  Color get _kDark => _scheme.onSurface;
  Color get _kBg => Theme.of(context).scaffoldBackgroundColor;
  Color get _kBlue => _scheme.primary;
  Color get _kGreen => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF6EE7B7)
      : const Color(0xFF0E7C5A);
  Color get _kGold => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFFCD34D)
      : const Color(0xFF9A6700);

  List<SenetverilenodemeDto> _all = [];
  FaturaTarihAraligi _tarih = FaturaTarihAraligi.sonUcAy();
  bool _loading = true;
  bool _yetkiHatasi = false;

  final _searchCtrl = TextEditingController();
  final _moneyFmt = NumberFormat('#,##0.00', 'tr_TR');
  final _dateFmt = DateFormat('dd.MM.yyyy');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _yetkiHatasi = false;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token_final') ?? '';
      final data = await SenetverilenodemeService().getAll(token);
      if (!mounted) return;
      setState(() {
        _all = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (e is YetkiHatasi) {
        setState(() {
          _yetkiHatasi = true;
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
        UiFeedback.showException(context, e);
      }
    }
  }

  Future<void> _delete(SenetverilenodemeDto c) async {
    final onay = await UiFeedback.confirm(context,
        title: 'Ödeme Bordrosu Sil',
        message:
            'Bu ödeme bordrosu silinecek, senetler tekrar beklemede duruma dönecek. Emin misiniz?',
        confirmLabel: 'Sil',
        cancelLabel: 'Vazgeç',
        destructive: true);
    if (!onay || !mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token_final') ?? '';
      await SenetverilenodemeService().removeWithItems(token, c.Id!);
      if (!mounted) return;
      UiFeedback.showDeleted(context, 'Ödeme bordrosu silindi.');
      _load();
    } catch (e) {
      if (mounted) UiFeedback.showException(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: _buildAppBar(),
      body: _yetkiHatasi
          ? const YetkiHatasiWidget()
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : BordroList<SenetverilenodemeDto>(
                  records: _all,
                  search: _searchCtrl,
                  hint: 'Banka hesabı veya belge no...',
                  emptyMessage: 'Henüz ödeme kaydı yok',
                  range: _tarih,
                  onRangeChanged: (value) => setState(() => _tarih = value),
                  dateOf: (c) => c.Tarih,
                  searchFields: (c) => [c.BankahesapAd, c.Belgeserino],
                  buildCard: _buildCard,
                ),
      floatingActionButton: PermissionAction(
          modules: [1022],
          access: Access.create,
          child: FloatingActionButton.extended(
            backgroundColor: _kBlue,
            foregroundColor: _scheme.onPrimary,
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Yeni Ödeme',
                style: TextStyle(
                    fontFamily: 'Roboto', fontWeight: FontWeight.w600)),
            onPressed: () async {
              await Navigator.push(
                  context,
                  PermissionMaterialPageRoute(
                      builder: (_) => const SenetverilenodemeEklePage()));
              _load();
            },
          )),
    );
  }

  PreferredSizeWidget _buildAppBar() => ErpPageAppBar(
        context: context,
        backgroundColor: _scheme.surface,
        foregroundColor: _kDark,
        elevation: 0,
        centerTitle: false,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Borç Senedi Ödeme',
              style: TextStyle(
                  fontFamily: 'Roboto',
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  color: _kDark)),
        ]),
        actions: [
          IconButton(
              tooltip: 'Yenile',
              icon: Icon(Icons.refresh_rounded, color: _kDark),
              onPressed: _load),
        ],
        bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: _scheme.surfaceContainerLow)),
      );

  Widget _buildCard(SenetverilenodemeDto c) {
    final taslak = c.Belgedurum == 0;
    final durumRenk = taslak ? _kGold : _kGreen;

    void islemler() => BordroDurumIslem.goster(context,
        prefix: 'Senetverilenodeme',
        id: c.Id!,
        taslak: taslak,
        baslik: c.Belgeserino ?? '',
        yenile: _load);
    return ErpSwipeDelete(
      key: ValueKey(c.Id),
      onDelete: !AuthorizationSession.instance.any([1022], Access.delete)
          ? null
          : () => _delete(c),
      child: ErpDocumentCard(
        number: c.Belgeserino?.isNotEmpty == true ? c.Belgeserino! : 'Bordro',
        date: c.Tarih != null ? _dateFmt.format(c.Tarih!) : '-',
        customer: c.BankahesapAd ?? 'Banka Hesabı',
        customerCode: '',
        amount: '${_moneyFmt.format(c.toplamTutar)} ₺',
        status:
            '${BelgeDurumCouples.adByValue(c.Belgedurum)} · ${c.senetSayisi} senet',
        statusColor: durumRenk,
        icon: Icons.receipt_long_rounded,
        onTap: AuthorizationSession.instance.can(1022, Access.create)
            ? islemler
            : null,
        action: !(AuthorizationSession.instance.can(1022, Access.create) ||
                AuthorizationSession.instance.can(1022, Access.delete))
            ? null
            : PopupMenuButton<String>(
                tooltip: 'İşlemler',
                icon: Icon(Icons.more_horiz_rounded,
                    color: _scheme.onSurfaceVariant),
                onSelected: (v) {
                  if (v == 'delete') {
                    _delete(c);
                  } else {
                    islemler();
                  }
                },
                itemBuilder: (_) => [
                  if (AuthorizationSession.instance.can(1022, Access.create))
                    const PopupMenuItem(
                        value: 'status', child: Text('Bordro İşlemleri')),
                  if (AuthorizationSession.instance.any([1022], Access.delete))
                    PopupMenuItem(
                        value: 'delete',
                        child: Text('Sil',
                            style: TextStyle(
                                fontFamily: 'Roboto', color: _scheme.error))),
                ],
              ),
      ),
    );
  }
}
