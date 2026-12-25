import 'package:flutter/material.dart';

import '../helpers/ui_feedback.dart';
import '../models/entities/stok/stok_dto.dart';
import '../models/entities/stok/stokolcubr_dto.dart';
import '../models/yazici/yazici_sablon.dart';
import '../services/stok/barcode_print_service.dart';
import '../services/yazici/bluetooth_print_service.dart';
import '../services/yazici/yazici_sablon_service.dart';
import '../theme/erp_motion.dart';

/// Stok kartı ve belge kalemlerinden açılan ortak barkod yazdırma sayfası.
Future<void> showBarkodYazdirSheet(BuildContext context, StokDto stok,
        {int adet = 1, int? olcubrId, ValueChanged<bool>? onPrinting}) =>
    _BarkodYazdir(context, stok, adet, olcubrId, onPrinting).show();

enum _PrintMethod { pdf, bluetooth }

class _BarkodYazdir {
  _BarkodYazdir(
      this.context, this.stok, this.adet, this.olcubrId, this.onPrinting);

  final BuildContext context;
  final StokDto? stok;
  final int adet;
  final int? olcubrId;
  final ValueChanged<bool>? onPrinting;

  bool get mounted => context.mounted;
  ColorScheme get _scheme => Theme.of(context).colorScheme;
  Color get _accent => _scheme.primary;

  Future<void> show() async {
    final currentStok = stok;
    if (currentStok == null) return;

    final barcodeOptions = _barcodeOptions(currentStok);
    if (barcodeOptions.isEmpty) {
      await UiFeedback.showWarning(
          context, 'Bu stok için yazdırılabilir barkod bulunamadı.');
      return;
    }

    final adetController = TextEditingController(text: '$adet');
    var selected = barcodeOptions
            .where((o) => olcubrId != null && o.olcubrId == olcubrId)
            .firstOrNull ??
        barcodeOptions.first;
    var printMethod = _PrintMethod.pdf;
    bool btConnected = await BluetoothPrintService.instance.isConnected;
    final btName = await BluetoothPrintService.instance.getSavedName();
    final sablonlar = await YaziciSablonService.instance.getSablonlar();
    final kagitEni = await YaziciSablonService.instance.getKagitEni();
    final satirGen = await YaziciSablonService.instance.getSatirGenisligi();
    YaziciSablon? secilenSablon = sablonlar.isNotEmpty ? sablonlar.first : null;

    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (ctx, setModal) {
            final mq = MediaQuery.of(ctx);
            return Padding(
              padding:
                  EdgeInsets.fromLTRB(20, 0, 20, mq.viewInsets.bottom + 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Başlık ──
                  const Text('Barkod Yazdır',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('${currentStok.Kod ?? '-'} — ${currentStok.Ad ?? '-'}',
                      style: TextStyle(
                          fontSize: 13, color: _scheme.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),

                  const SizedBox(height: 16),

                  // ── Yazıcı seçimi ──
                  Row(children: [
                    Expanded(
                      child: _methodBtn(
                        icon: Icons.picture_as_pdf_outlined,
                        label: 'PDF / Sistem',
                        selected: printMethod == _PrintMethod.pdf,
                        onTap: () =>
                            setModal(() => printMethod = _PrintMethod.pdf),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _methodBtn(
                        icon: Icons.bluetooth_rounded,
                        label: btName != null
                            ? btName.length > 14
                                ? '${btName.substring(0, 14)}…'
                                : btName
                            : 'Bluetooth',
                        selected: printMethod == _PrintMethod.bluetooth,
                        connected: btConnected,
                        onTap: () => setModal(
                            () => printMethod = _PrintMethod.bluetooth),
                      ),
                    ),
                  ]),

                  // BT bağlı değilse uyarı
                  if (printMethod == _PrintMethod.bluetooth && !btConnected)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(children: [
                        Icon(Icons.warning_amber_rounded,
                            size: 14, color: Colors.orange.shade700),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            btName == null
                                ? 'Yazıcı Ayarları\'ndan önce bir yazıcı kaydedin.'
                                : 'Yazıcı bağlı değil. "Bağlan" tuşuna basın.',
                            style: TextStyle(
                                fontSize: 11, color: Colors.orange.shade800),
                          ),
                        ),
                      ]),
                    ),

                  const SizedBox(height: 14),

                  // ── Şablon seçimi (sadece Bluetooth modunda) ──
                  if (printMethod == _PrintMethod.bluetooth &&
                      sablonlar.isNotEmpty) ...[
                    DropdownButtonFormField<YaziciSablon>(
                      value: secilenSablon,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Şablon',
                        prefixIcon: Icon(Icons.receipt_long_outlined,
                            size: 18, color: _scheme.onSurfaceVariant),
                        border: const OutlineInputBorder(),
                      ),
                      items: sablonlar
                          .map((s) => DropdownMenuItem(
                              value: s,
                              child:
                                  Text(s.ad, overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setModal(() => secilenSablon = v);
                      },
                    ),
                    const SizedBox(height: 12),
                  ],

                  // ── Barkod seçimi ──
                  DropdownButtonFormField<_BarcodeOption>(
                    initialValue: selected,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Ölçü Birimi / Barkod',
                        border: OutlineInputBorder()),
                    items: barcodeOptions
                        .map((o) => DropdownMenuItem(
                              value: o,
                              child: Text('${o.olcuBirimi} • ${o.barkod}',
                                  overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModal(() => selected = v);
                    },
                  ),

                  const SizedBox(height: 12),

                  // ── Adet ──
                  TextField(
                    controller: adetController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Adet', border: OutlineInputBorder()),
                  ),

                  const SizedBox(height: 16),

                  // ── Yazdır butonu ──
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: printMethod == _PrintMethod.bluetooth
                            ? Colors.blue.shade700
                            : _accent,
                      ),
                      onPressed: () async {
                        final adet =
                            int.tryParse(adetController.text.trim()) ?? 0;
                        if (adet <= 0) {
                          await UiFeedback.showWarning(
                              ctx, 'Lütfen geçerli bir adet girin.');
                          return;
                        }
                        if (printMethod == _PrintMethod.bluetooth &&
                            !btConnected) {
                          await UiFeedback.showWarning(
                              ctx, 'Bluetooth yazıcı bağlı değil.');
                          return;
                        }
                        Navigator.pop(sheetContext);
                        if (printMethod == _PrintMethod.bluetooth) {
                          await _printBarcodeViaBluetooth(
                            barkod: selected.barkod,
                            olcuBirimi: selected.olcuBirimi,
                            adet: adet,
                            sablon: secilenSablon,
                            kagitEni: kagitEni,
                            satirGen: satirGen,
                          );
                        } else {
                          await _printBarcode(
                            barkod: selected.barkod,
                            olcuBirimi: selected.olcuBirimi,
                            adet: adet,
                          );
                        }
                      },
                      icon: Icon(printMethod == _PrintMethod.bluetooth
                          ? Icons.bluetooth_rounded
                          : Icons.print_rounded),
                      label: Text(printMethod == _PrintMethod.bluetooth
                          ? 'Bluetooth\'a Yazdır'
                          : 'Yazdır / Paylaş'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _methodBtn({
    required IconData icon,
    required String label,
    required bool selected,
    bool connected = true,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: ErpMotion.reduced(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: selected
              ? _accent.withValues(alpha: 0.08)
              : _scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? _accent : _scheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                size: 16, color: selected ? _accent : _scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.normal,
                    color: selected ? _accent : _scheme.onSurfaceVariant,
                  )),
            ),
            if (!connected && icon == Icons.bluetooth_rounded) ...[
              const SizedBox(width: 4),
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                    color: Colors.orange, shape: BoxShape.circle),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _printBarcodeViaBluetooth({
    required String barkod,
    required String olcuBirimi,
    required int adet,
    YaziciSablon? sablon,
    int kagitEni = 80,
    int? satirGen,
  }) async {
    final currentStok = stok;
    if (currentStok == null) return;
    onPrinting?.call(true);
    try {
      bool ok;
      if (sablon != null) {
        ok = await BluetoothPrintService.instance.printWithTemplate(
          sablon: sablon,
          stokAd: currentStok.Ad ?? '',
          stokKod: currentStok.Kod ?? '',
          barkod: barkod,
          olcuBirimi: olcuBirimi,
          adet: adet,
          kagitEniMm: kagitEni,
          satirGenisligi: satirGen,
        );
      } else {
        ok = await BluetoothPrintService.instance.printBarkodLabel(
          stokAd: currentStok.Ad ?? '',
          stokKod: currentStok.Kod ?? '',
          barkod: barkod,
          olcuBirimi: olcuBirimi,
          adet: adet,
        );
      }
      if (!mounted) return;
      if (ok) {
        await UiFeedback.showSuccess(context, 'Barkod yazıcıya gönderildi');
      } else {
        await UiFeedback.showError(context, 'Bluetooth yazıcıya gönderilemedi');
      }
    } catch (e) {
      if (!mounted) return;
      await UiFeedback.showError(
          context, e.toString().replaceFirst('Exception:', '').trim());
    } finally {
      if (mounted) onPrinting?.call(false);
    }
  }

  Future<void> _printBarcode({
    required String barkod,
    required String olcuBirimi,
    required int adet,
  }) async {
    final currentStok = stok;
    if (currentStok == null) return;

    onPrinting?.call(true);
    try {
      await BarcodePrintService.printLabels(
        stok: currentStok,
        barkod: barkod,
        olcuBirimi: olcuBirimi,
        adet: adet,
      );

      if (!mounted) return;
      await UiFeedback.showSuccess(context, 'Barkodlar yazdırıldı');
    } catch (_) {
      try {
        await BarcodePrintService.shareLabels(
          stok: currentStok,
          barkod: barkod,
          olcuBirimi: olcuBirimi,
          adet: adet,
        );

        if (!mounted) return;
        await UiFeedback.showInfo(
          context,
          'Yazdırma başarısız, PDF paylaşılacak.',
        );
      } catch (e) {
        if (!mounted) return;
        await UiFeedback.showError(
          context,
          e.toString().replaceFirst('Exception:', '').trim(),
        );
      }
    } finally {
      if (mounted) onPrinting?.call(false);
    }
  }

  List<_BarcodeOption> _barcodeOptions(StokDto currentStok) {
    final options = <_BarcodeOption>[];
    final seen = <String>{};

    for (final barkod in currentStok.Stokbarkod) {
      final value = barkod.Barkod?.trim();
      if (value == null || value.isEmpty) continue;

      final label = barkod.Olcubr?.Ad?.trim() ??
          _olcuAdiById(currentStok, barkod.Olcubrid) ??
          'Varsayılan';
      final key = '$label|$value';

      if (seen.add(key)) {
        options.add(
          _BarcodeOption(
            barkod: value,
            olcuBirimi: label,
            olcubrId: barkod.Olcubrid,
          ),
        );
      }
    }

    if (options.isEmpty) {
      final kod = currentStok.Kod?.trim();
      if (kod != null && kod.isNotEmpty) {
        options.add(
          _BarcodeOption(
            barkod: kod,
            olcuBirimi: currentStok.Stokolcubr.isNotEmpty
                ? (_defaultOlcu(currentStok.Stokolcubr).Olcubr?.Ad ??
                    'Varsayılan')
                : 'Varsayılan',
          ),
        );
      }
    }

    return options;
  }

  String? _olcuAdiById(StokDto currentStok, int? olcuBrId) {
    if (olcuBrId == null) return null;
    for (final olcu in currentStok.Stokolcubr) {
      if (olcu.Olcubrid == olcuBrId) {
        return olcu.Olcubr?.Ad;
      }
    }
    return null;
  }

  StokolcubrDto _defaultOlcu(List<StokolcubrDto> list) {
    return list.firstWhere(
      (x) => x.Sira == 1,
      orElse: () => list.first,
    );
  }
}

class _BarcodeOption {
  final String barkod;
  final String olcuBirimi;
  final int? olcubrId;

  const _BarcodeOption({
    required this.barkod,
    required this.olcuBirimi,
    this.olcubrId,
  });
}
