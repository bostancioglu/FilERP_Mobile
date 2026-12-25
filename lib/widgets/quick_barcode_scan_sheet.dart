import 'package:FilERP/theme/erp_motion.dart';
import 'package:FilERP/widgets/permission_page.dart';
import 'package:flutter/material.dart';

import '../helpers/barcode_read_feedback.dart';
import '../helpers/barcode_reader_preferences.dart';
import '../helpers/weighted_barcode_helper.dart';
import '../helpers/ui_feedback.dart';
import '../helpers/hata_sesi.dart';
import '../models/entities/stok/stok_list_dto.dart';
import '../models/entities/stok/stok_fiyat_dto.dart';
import 'barcode_keyboard_field.dart';
import 'barcode_scanner_sheet.dart';

class QuickBarcodeLine {
  final String barcode;
  final StokListDto? stok;
  double quantity;
  int scanCount;
  double? unitPrice;
  StokfiyatDto? priceLimits;

  QuickBarcodeLine({
    required this.barcode,
    required this.stok,
    required this.quantity,
    this.scanCount = 1,
  });
}

class QuickBarcodeSaleOptions {
  final String currency;
  final Future<double?> Function(StokListDto) loadPrice;
  final StokfiyatDto? Function(StokListDto)? priceLimits;
  final bool enforcePriceLimits;
  final Future<Map<QuickBarcodeLine, String>> Function(List<QuickBarcodeLine>)
      saveLines;

  const QuickBarcodeSaleOptions({
    required this.currency,
    required this.loadPrice,
    this.priceLimits,
    this.enforcePriceLimits = false,
    required this.saveLines,
  });
}

class QuickBarcodeScanResult {
  final List<String> rawBarcodes;
  final List<QuickBarcodeLine> lines;

  QuickBarcodeScanResult({
    required this.rawBarcodes,
    required this.lines,
  });
}

Future<QuickBarcodeScanResult?> showQuickBarcodeScanSheet(
  BuildContext context, {
  required List<StokListDto> stoklar,
  String title = 'H\u0131zl\u0131 Barkod Okut',
  QuickBarcodeSaleOptions? sale,
  bool showScanCount = false,
  List<String> initialBarcodes = const [],
  ValueChanged<List<String>>? onBarcodesChanged,
  bool hataSesi = false, // eşleşmeyen barkod / hata olunca yüksek sesli uyarı
}) async {
  final preferences = await BarcodeReaderPreferences.load();
  if (!context.mounted) return null;
  return showModalBottomSheet<QuickBarcodeScanResult>(
    context: context,
    isScrollControlled: true,
    enableDrag: sale == null,
    isDismissible: sale == null,
    backgroundColor: Colors.transparent,
    builder: (_) => _QuickBarcodeScanSheet(
        stoklar: stoklar,
        initialBarcodes:initialBarcodes,
        onBarcodesChanged:onBarcodesChanged,
        title: title,
        hataSesi: hataSesi,
        sale: sale,
        showScanCount: showScanCount || sale != null,
        preferences: preferences),
  );
}

class _QuickBarcodeScanSheet extends StatefulWidget {
  final List<StokListDto> stoklar;
  final String title;
  final bool hataSesi;
  final QuickBarcodeSaleOptions? sale;
  final bool showScanCount;
  final List<String> initialBarcodes;
  final ValueChanged<List<String>>? onBarcodesChanged;
  final BarcodeReaderPreferences preferences;

  const _QuickBarcodeScanSheet({
    required this.stoklar,
    required this.title,
    this.hataSesi = false,
    this.sale,
    required this.showScanCount,
    required this.initialBarcodes,
    this.onBarcodesChanged,
    required this.preferences,
  });

  @override
  State<_QuickBarcodeScanSheet> createState() => _QuickBarcodeScanSheetState();
}

class _QuickBarcodeScanSheetState extends State<_QuickBarcodeScanSheet> {
  ColorScheme get _scheme => Theme.of(context).colorScheme;
  Color get _primary => _scheme.onSurface;
  Color get _accent => _scheme.primary;

  final _barcodeCtrl = TextEditingController();
  final _focusNode = FocusNode();
  late final List<String> _barcodes = List.of(widget.initialBarcodes);
  void _changeBarcodes(VoidCallback change) {
    setState(change);
    widget.onBarcodesChanged?.call(List.of(_barcodes));
  }
  BarcodeReaderPreferences get _preferences => widget.preferences;
  bool _checking = false;
  bool _summaryMode = false;
  List<QuickBarcodeLine> _summaryLines = [];
  Map<QuickBarcodeLine, String> _errors = {};
  bool _saving = false;
  int _scanSerial = 0;
  int _savedCount = 0;

  @override
  void dispose() {
    _barcodeCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String _normalize(String value) => value.trim().toLowerCase();

  String _formatQuantity(double value) {
    final text = value.toStringAsFixed(4);
    final trimmed =
        text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return trimmed.replaceAll('.', ',');
  }

  String _displayTitle(String title) {
    if (title.contains('HÄ±zlÄ±') || title.contains('G\u0131zl\u0131')) {
      return 'H\u0131zl\u0131 Barkod Okut';
    }
    return title;
  }

  void _uyari(String m) {
    if (widget.hataSesi) HataSesi.cal();
    UiFeedback.showWarning(context, m);
  }

  void _addBarcode(String value, {bool clearInput = true}) {
    final barcode = value.trim();
    if (barcode.isEmpty || _summaryMode || _checking) return;
    _changeBarcodes(() {
      _scanSerial++;
      _barcodes.insert(0, barcode);
    });
    if (clearInput) _barcodeCtrl.clear();
    if (!_preferences.usesNativeInput) _focusNode.requestFocus();
    BarcodeReadFeedback.play(enabled: _preferences.soundEnabled);
  }

  Future<void> _scanWithCamera() async {
    final barcode = await Navigator.push<String>(
      context,
      PermissionMaterialPageRoute(
          builder: (_) => const BarcodeScannerSheet(
              playFeedback: false, startWithCamera: true)),
    );
    if (barcode != null && mounted) {
      _addBarcode(barcode);
    }
  }

  Future<void> _openSummary() async {
    if (_checking || _summaryMode) return;
    _addBarcode(_barcodeCtrl.text);
    if (_barcodes.isEmpty) {
      _uyari('\u00d6nce barkod okutunuz!');
      return;
    }

    setState(() => _checking = true);
    FocusScope.of(context).unfocus();
    try {
      await WeightedBarcodeHelper.ensureLoaded();
    } catch (_) {
      if (mounted) {
        setState(() => _checking = false);
        _uyari('Barkod ayarları okunamadı. Tekrar deneyiniz.');
      }
      return;
    }
    if (!mounted) return;

    final barcodeIndex = StockBarcodeIndex(widget.stoklar);
    final grouped = <String, QuickBarcodeLine>{};
    for (final barcode in _barcodes) {
      final match = barcodeIndex.match(barcode, allowPlainStockCode: true);
      final key = _normalize(match.barcode);
      final quantity = match.quantity ?? 1;
      final existing = grouped[key];
      if (existing != null) {
        existing.quantity += quantity;
        existing.scanCount++;
      } else {
        grouped[key] = QuickBarcodeLine(
          barcode: match.barcode,
          stok: match.stock,
          quantity: quantity,
        );
      }
    }

    final lines = grouped.values.toList()
      ..sort((a, b) => a.barcode.compareTo(b.barcode));
    final sale = widget.sale;
    if (sale != null) {
      final prices = <int?, Future<double?>>{};
      for (var i = 0; i < lines.length; i += 6) {
        if (!mounted) return;
        await Future.wait(lines.skip(i).take(6).map((line) async {
          final stock = line.stok;
          if (stock != null) {
            line.unitPrice = await prices.putIfAbsent(stock.Id,
                () => sale.loadPrice(stock).catchError((Object _) => null));
            line.priceLimits = sale.priceLimits?.call(stock);
          }
        }));
      }
    }
    if (!mounted) return;
    setState(() {
      _summaryLines = lines;
      _errors = {};
      _summaryMode = true;
      _checking = false;
    });
  }

  int get _uniqueCount => _summaryMode
      ? _summaryLines.length
      : _barcodes.map(_normalize).where((e) => e.isNotEmpty).toSet().length;

  int get _totalCount => _barcodes.length;

  int get _unmatchedCount =>
      _summaryLines.where((line) => line.stok == null).length;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return PopScope(
        canPop: !_saving,
        child: Container(
          decoration: BoxDecoration(
            color: _scheme.surfaceContainerLow,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(16, 8, 16, bottom + 12),
          child: DraggableScrollableSheet(
            shouldCloseOnMinExtent: widget.sale == null,
            expand: false,
            initialChildSize: 0.9,
            minChildSize: 0.55,
            maxChildSize: 0.95,
            builder: (_, controller) => Column(
              children: [
                Container(
                  width: 42,
                  height: 4,
                  margin: EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: _scheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                _buildHeader(),
                SizedBox(height: 10),
                _buildInfoBar(),
                if (_savedCount > 0)
                  Text('$_savedCount kalem eklendi',
                      style: TextStyle(color: _scheme.onSurface)),
                SizedBox(height: 10),
                Expanded(
                  child: _summaryMode
                      ? _buildSummaryList(controller)
                      : _buildScanList(controller),
                ),
                SizedBox(height: 10),
                _buildBottomActions(),
              ],
            ),
          ),
        ));
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Expanded(
          child: Text(
            _summaryMode ? 'Barkod \u00d6zeti' : _displayTitle(widget.title),
            style: TextStyle(
              fontFamily: 'Roboto',
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: _primary,
            ),
          ),
        ),
        IconButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          icon: CircleAvatar(
            backgroundColor: _scheme.outlineVariant,
            radius: 15,
            child:
                Icon(Icons.close_rounded, size: 18, color: _scheme.onSurface),
          ),
        ),
      ],
    );
  }

  Widget _buildInfoBar() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _accent.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _accent.withOpacity(0.15)),
      ),
      child: Row(
        children: [
          Icon(Icons.fact_check_outlined, color: _accent, size: 20),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '$_uniqueCount farkl\u0131 barkod, toplam $_totalCount barkod okutuldu',
              style: TextStyle(
                fontFamily: 'Roboto',
                color: _primary,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (_summaryMode && _unmatchedCount > 0)
            Text(
              '$_unmatchedCount e\u015fle\u015fmedi',
              style: TextStyle(
                fontFamily: 'Roboto',
                color: _scheme.error,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildScanList(ScrollController controller) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: BarcodeKeyboardField(
                key: ValueKey(_preferences.transport),
                controller: _barcodeCtrl,
                focusNode: _focusNode,
                enabled: !_checking,
                transport: _preferences.transport,
                soundOnSubmit: false,
                decoration: InputDecoration(
                  labelText: _barcodes.isEmpty ? null : 'Son okunan',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  hintText: _barcodes.firstOrNull ?? 'Barkod',
                  prefixIcon: const Icon(Icons.barcode_reader),
                  suffixIcon: IconButton(
                    tooltip: 'Barkodu ekle',
                    onPressed:
                        _checking ? null : () => _addBarcode(_barcodeCtrl.text),
                    icon: const Icon(Icons.add_rounded),
                  ),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onSubmitted: (value) => _addBarcode(
                  value,
                  clearInput: !_preferences.usesNativeInput,
                ),
              ),
            ),
            SizedBox(width: 8),
            _iconAction(
              Icons.qr_code_scanner_rounded,
              _accent,
              _checking ? null : _scanWithCamera,
            ),
          ],
        ),
        SizedBox(height: 10),
        Expanded(
          child: _barcodes.isEmpty
              ? Center(
                  child: Text(
                    'Hen\u00fcz barkod okutulmad\u0131',
                    style: TextStyle(
                        fontFamily: 'Roboto',
                        color: _scheme.onSurfaceVariant,
                        fontSize: 13),
                  ),
                )
              : ListView.builder(
                  controller: controller,
                  itemCount: _barcodes.length,
                  itemBuilder: (_, index) {
                    final barcode = _barcodes[index];
                    final card = _plainCard(
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: _scheme.surfaceContainerHigh,
                            child: Text(
                              '${_barcodes.length - index}',
                              style: TextStyle(
                                fontFamily: 'Roboto',
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: _primary,
                              ),
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              barcode,
                              style: TextStyle(
                                fontFamily: 'Roboto',
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: _checking
                                ? null
                                : () =>
                                    _changeBarcodes(() => _barcodes.removeAt(index)),
                            icon: Icon(
                              Icons.delete_outline,
                              color: _scheme.error,
                            ),
                          ),
                        ],
                      ),
                    );
                    return index == 0
                        ? ErpScanPulse(key: ValueKey(_scanSerial), child: card)
                        : card;
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSummaryList(ScrollController controller) {
    if (_summaryLines.isEmpty) {
      return Center(
        child: Text(
          '\u00d6zetlenecek barkod kalmad\u0131',
          style:
              TextStyle(fontFamily: 'Roboto', color: _scheme.onSurfaceVariant),
        ),
      );
    }
    return ListView.builder(
      controller: controller,
      itemCount: _summaryLines.length,
      itemBuilder: (_, index) {
        final line = _summaryLines[index];
        final stok = line.stok;
        if (widget.sale != null && stok != null) return _saleCard(line, stok);
        return _plainCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: stok == null
                      ? _scheme.error.withValues(alpha: .08)
                      : _accent.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  stok == null
                      ? Icons.warning_amber_rounded
                      : Icons.inventory_2_outlined,
                  color: stok == null ? _scheme.error : _accent,
                  size: 20,
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stok == null
                          ? 'Stok bulunamad\u0131'
                          : '${stok.Kod ?? ''} - ${stok.Ad ?? ''}',
                      style: TextStyle(
                        fontFamily: 'Roboto',
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: stok == null ? _scheme.error : _primary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(height: 3),
                    Text(
                      _barcodeLabel(line),
                      style: TextStyle(
                        fontFamily: 'Roboto',
                        fontSize: 12,
                        color: _scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 8),
              _quantityStepper(index, line),
              IconButton(
                onPressed: () => setState(() => _summaryLines.removeAt(index)),
                icon: Icon(Icons.delete_outline, color: _scheme.error),
              ),
            ],
          ),
        );
      },
    );
  }

  String _barcodeLabel(QuickBarcodeLine line) => widget.showScanCount
      ? '${line.barcode} · Adet: ${line.scanCount}'
      : line.barcode;

  Widget _saleCard(QuickBarcodeLine line, StokListDto stok) {
    final error = _errors[line];
    final priceRange = line.priceLimits?.fiyatSiniriMetni(widget.sale!.currency);

    Widget field(String label, double? initial, ValueChanged<double?> change) =>
        TextFormField(
          key: ValueKey((line, label)),
          initialValue: initial?.toString().replaceAll('.', ','),
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: (text) {
            final value = double.tryParse(text.trim().replaceAll(',', '.'));
            change(value != null && value.isFinite && value > 0 ? value : null);
          },
        );

    return _plainCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text('${stok.Kod ?? ''} - ${stok.Ad ?? ''}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            IconButton(
              tooltip: 'Kalemi kaldır',
              onPressed: _saving
                  ? null
                  : () => setState(() {
                        _summaryLines.remove(line);
                        _errors.remove(line);
                      }),
              icon: Icon(Icons.delete_outline, color: _scheme.error),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _barcodeLabel(line),
              style: TextStyle(color: _scheme.onSurfaceVariant, fontSize: 12),
            ),
          ),
          Row(children: [
            Expanded(
                child: field('Miktar', line.quantity,
                    (value) => line.quantity = value ?? 0)),
            const SizedBox(width: 8),
            Expanded(
              child: field('Birim fiyat (${widget.sale!.currency})',
                  line.unitPrice, (value) => line.unitPrice = value),
            ),
          ]),
          if (priceRange?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(priceRange!, style: TextStyle(color: _scheme.onSurfaceVariant)),
            ),
          if (error != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _scheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(error,
                  style: TextStyle(color: _scheme.onErrorContainer)),
            ),
        ],
      ),
    );
  }

  Widget _quantityStepper(int index, QuickBarcodeLine line) {
    return Container(
      height: 36,
      decoration: BoxDecoration(
        border: Border.all(color: _scheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ErpPress(child: InkWell(
            onTap: () {
              if (line.quantity <= 1) {
                return;
              }
              setState(() => line.quantity -= 1);
            },
            child: SizedBox(width: 30, child: Icon(Icons.remove, size: 16)),
          )),
          SizedBox(
            width: 64,
            child: TextFormField(
              key: ValueKey('${line.barcode}-$index-${line.quantity}'),
              initialValue: _formatQuantity(line.quantity),
              keyboardType: TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 13,
                  fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              onChanged: (value) {
                final parsed = double.tryParse(value.replaceAll(',', '.'));
                if (parsed != null && parsed > 0) {
                  line.quantity = parsed;
                }
              },
            ),
          ),
          ErpPress(child: InkWell(
            onTap: () => setState(() => line.quantity += 1),
            child: SizedBox(width: 30, child: Icon(Icons.add, size: 16)),
          )),
        ],
      ),
    );
  }

  Widget _buildBottomActions() {
    if (_summaryMode) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: _saving || _savedCount > 0
                  ? null
                  : () => setState(() => _summaryMode = false),
              icon: Icon(Icons.arrow_back_rounded),
              label: Text('Geri'),
            ),
          ),
          SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: ElevatedButton.icon(
              onPressed: _saving ? null : _completeSummary,
              style: ElevatedButton.styleFrom(
                backgroundColor: _accent,
                foregroundColor: _scheme.onPrimary,
                padding:
                    const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: _saving
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(Icons.check_circle_outline_rounded),
              label: Text(
                _saving
                    ? 'Kaydediliyor'
                    : widget.sale == null
                        ? 'Tamam'
                        : 'Kalemleri Ekle',
                style: TextStyle(
                    fontFamily: 'Roboto', fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      );
    }

    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _checking || _barcodes.isEmpty
                ? null
                : () => _changeBarcodes(() => _barcodes.clear()),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.cleaning_services_outlined, size: 16),
                SizedBox(width: 5),
                Flexible(
                  child: Text('Temizle',
                      style: TextStyle(fontFamily: 'Roboto', fontSize: 13),
                      overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
        ),
        SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: ElevatedButton.icon(
            onPressed: _checking ? null : _openSummary,
            style: ElevatedButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: _scheme.onPrimary,
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: Icon(Icons.summarize_outlined),
            label: Text(
              _checking ? 'Kontrol ediliyor' : 'Kaydet',
              style:
                  TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _completeSummary() async {
    if (_summaryLines.isEmpty) {
      _uyari('Eklenecek barkod yok!');
      return;
    }
    if (_unmatchedCount > 0) {
      _uyari('Stok bulunamayan barkodlar\u0131 siliniz!');
      return;
    }
    final sale = widget.sale;
    if (sale != null) {
      final invalid = <QuickBarcodeLine, String>{
        for (final line in _summaryLines)
          if (line.quantity <= 0)
            line: 'Sıfırdan büyük bir miktar girin.'
          else if (line.unitPrice == null)
            line: 'Sıfırdan büyük bir birim fiyat girin.'
          else if (line.priceLimits?.fiyatSiniriHatasi(line.unitPrice!, sale.currency)
                  case final String error when sale.enforcePriceLimits)
            line: error,
      };
      if (invalid.isNotEmpty) {
        setState(() => _errors = invalid);
        return;
      }
      FocusScope.of(context).unfocus();
      setState(() {
        _saving = true;
        _errors = {};
      });
      final lines = List<QuickBarcodeLine>.of(_summaryLines);
      Map<QuickBarcodeLine, String> errors;
      try {
        errors = await sale.saveLines(lines);
      } catch (_) {
        errors = {for (final line in lines) line: 'Kalem kaydedilemedi.'};
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errors = errors;
        _savedCount += lines.length - errors.length;
        _summaryLines.removeWhere((line) => !errors.containsKey(line));
      });
      if (errors.isEmpty) Navigator.pop(context);
      return;
    }

    if (_summaryLines.any((line) => line.quantity <= 0)) {
      _uyari('Adetler s\u0131f\u0131rdan b\u00fcy\u00fck olmal\u0131!');
      return;
    }
    Navigator.pop(
      context,
      QuickBarcodeScanResult(
        rawBarcodes: List<String>.from(_barcodes),
        lines: List<QuickBarcodeLine>.from(_summaryLines),
      ),
    );
  }

  Widget _plainCard({required Widget child}) {
    return Container(
      margin: EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _scheme.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _iconAction(IconData icon, Color color, VoidCallback? onTap) {
    return Container(
      decoration: BoxDecoration(
        color: _scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _scheme.outlineVariant),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(13),
            child: Icon(icon, color: color, size: 22),
          ),
        ),
      ),
    );
  }
}
