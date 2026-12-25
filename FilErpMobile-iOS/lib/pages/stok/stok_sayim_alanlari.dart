import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/stok/stok_sayim_service.dart';
import '../../widgets/belge_no_alani.dart';
import '../../widgets/erp_selector.dart';

/// Sayım belge numarası: sunucunun önerdiği veya kullanıcının yazdığı.
/// Öneri kesin değildir; kullanıcı değiştirmediyse numara kayıtta alınır.
class SayimNumarasi {
  SayimNumarasi(this.service, {this.series, required this.year});

  final StokSayimService service;
  final text = TextEditingController();
  String? series;
  int year;
  String? _suggested;
  int _request = 0;
  bool _disposed = false;

  String? get manual {
    final value = belgeNoTamamla(text.text);
    return value.isEmpty || value == _suggested ? null : value;
  }

  Future<void> suggest() async {
    final request = ++_request;
    final code = series;
    _suggested = null;
    text.clear();
    if (code == null) return;
    String? number;
    try {
      number = await service.nextNumber(code, year);
    } catch (_) {
      // The number is requested again while saving.
    }
    if (_disposed ||
        number == null ||
        request != _request ||
        text.text.isNotEmpty) {
      return;
    }
    _suggested = number;
    text.text = number;
  }

  void dispose() {
    _disposed = true;
    text.dispose();
  }
}

InputDecoration sayimAlani(BuildContext context, String label,
    {String? helper, Widget? suffix}) {
  final colors = Theme.of(context).colorScheme;
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: colors.outlineVariant),
  );
  return InputDecoration(
    labelText: label,
    helperText: helper,
    helperMaxLines: 3,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    fillColor: colors.surface,
    filled: true,
    enabledBorder: border,
    disabledBorder: border,
    suffixIcon: suffix,
  );
}

/// Dokununca seçim açan alan (tarih, sorumlu, depo adresi).
class SayimSecimAlani extends StatelessWidget {
  const SayimSecimAlani(
      {super.key,
      required this.label,
      required this.value,
      required this.icon,
      required this.onTap});

  final String label, value;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: InputDecorator(
          decoration: sayimAlani(context, label, suffix: Icon(icon)),
          child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      );
}

class SayimNumaraAlanlari extends StatelessWidget {
  const SayimNumaraAlanlari(
      {super.key,
      required this.number,
      required this.series,
      required this.enabled,
      required this.online,
      required this.onChanged});

  final SayimNumarasi number;
  final List<String> series;
  final bool enabled, online;
  final VoidCallback onChanged;

  void _change(VoidCallback update) {
    update();
    onChanged();
    if (online) {
      number.suggest();
    } else {
      number.text.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final thisYear = DateTime.now().year;
    final style = Theme.of(context)
        .textTheme
        .bodyLarge
        ?.copyWith(color: Theme.of(context).colorScheme.onSurface);
    return Column(children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: number.series,
            isExpanded: true,
            style: style,
            decoration: sayimAlani(context, 'Belge Serisi',
                helper: series.isEmpty ? 'Aktarımda alınacak' : null),
            items: [
              for (final code in series)
                DropdownMenuItem(value: code, child: Text(code)),
            ],
            onChanged:
                enabled ? (code) => _change(() => number.series = code) : null,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: DropdownButtonFormField<int>(
            initialValue: number.year,
            isExpanded: true,
            style: style,
            decoration: sayimAlani(context, 'Yıl'),
            items: [
              for (final year in {
                for (var i = 0; i <= 10; i++) thisYear - i,
                number.year
              })
                DropdownMenuItem(value: year, child: Text('$year')),
            ],
            onChanged:
                enabled ? (year) => _change(() => number.year = year!) : null,
          ),
        ),
      ]),
      const SizedBox(height: 16),
      BelgeNoAlani(
        controller: number.text,
        child: TextField(
          controller: number.text,
          enabled: enabled,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(9),
          ],
          decoration: sayimAlani(context, 'Belge No',
              helper: online
                  ? null
                  : 'Boş bırakırsanız numara aktarım sırasında verilir.'),
        ),
      ),
    ]);
  }
}

/// Sunucu ileri tarihli sayımı kabul etmez.
Future<DateTime?> sayimTarihiSec(BuildContext context, DateTime current) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return showDatePicker(
    context: context,
    initialDate: current.isAfter(today) ? today : current,
    firstDate: DateTime(2000),
    lastDate: today,
  );
}

Future<SayimSorumlusu?> sayimSorumlusuSec(
        BuildContext context, List<SayimSorumlusu> people) =>
    showErpSelector<SayimSorumlusu>(
      context: context,
      title: 'Sayım Sorumlusu Seç',
      hintText: 'Ad veya soyad',
      items: List.of(people),
      itemText: (person) => person.ad,
    );
