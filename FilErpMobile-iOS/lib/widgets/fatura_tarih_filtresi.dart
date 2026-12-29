import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/entities/fatura/fatura_tarih_araligi.dart';

String _date(DateTime? day) =>
    day == null ? 'Sınırsız' : DateFormat('dd.MM.yyyy').format(day);

class FaturaTarihFiltresi extends StatelessWidget {
  final FaturaTarihAraligi range;
  final DateTime? firstDate, lastDate;
  final ValueChanged<FaturaTarihAraligi> onChanged;
  const FaturaTarihFiltresi(
      {super.key,
      required this.range,
      required this.onChanged,
      this.firstDate,
      this.lastDate});

  void _set(bool start, DateTime? day) => onChanged(start
      ? FaturaTarihAraligi(day, range.bitis)
      : FaturaTarihAraligi(range.baslangic, day));

  Widget _field(BuildContext context, bool start) {
    final title = start ? 'Başlangıç tarihi' : 'Bitiş tarihi';
    final value = start ? range.baslangic : range.bitis;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.calendar_today_outlined),
      title: Text(title),
      subtitle: Text(_date(value ?? (start ? firstDate : lastDate))),
      trailing: value == null
          ? null
          : IconButton(
              tooltip: '$title temizle',
              onPressed: () => _set(start, null),
              icon: const Icon(Icons.close)),
      onTap: () async {
        final selected = await showDatePicker(
            context: context,
            initialDate:
                value ?? (start ? firstDate : lastDate) ?? DateTime.now(),
            firstDate: firstDate ?? DateTime(1),
            lastDate: lastDate ?? DateTime(9999, 12, 31),
            helpText: title,
            cancelText: 'Vazgeç',
            confirmText: 'Seç');
        if (context.mounted && selected != null) _set(start, selected);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = FaturaTarihAraligi.gun(DateTime.now());
    final options = {
      'Bugün': FaturaTarihAraligi(today, today),
      'Bu hafta': FaturaTarihAraligi(
          DateTime(today.year, today.month, today.day - today.weekday + 1),
          today),
      'Bu ay': FaturaTarihAraligi(DateTime(today.year, today.month), today),
      'Son 3 ay': FaturaTarihAraligi.sonUcAy(today),
      'Tüm tarihler': const FaturaTarihAraligi(),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Tarih aralığı',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final option in options.entries)
          ChoiceChip(
              label: Text(option.key),
              selected: range.baslangic == option.value.baslangic &&
                  range.bitis == option.value.bitis,
              onSelected: (_) => onChanged(option.value)),
      ]),
      _field(context, true),
      _field(context, false),
      if (!range.gecerli)
        Text('Bitiş tarihi başlangıç tarihinden önce olamaz.',
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ]);
  }
}
