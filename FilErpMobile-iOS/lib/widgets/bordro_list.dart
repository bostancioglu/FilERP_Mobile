import 'package:flutter/material.dart';
import '../models/entities/fatura/fatura_tarih_araligi.dart';
import 'document_filter_button.dart';
import 'erp_ui.dart';

/// Filtre ve arama durumu sayfada tutulur, yenileme sırasında kaybolmaz.
class BordroList<T> extends StatelessWidget {
  final List<T> records;
  final TextEditingController search;
  final String hint, emptyMessage;
  final FaturaTarihAraligi range;
  final ValueChanged<FaturaTarihAraligi> onRangeChanged;
  final DateTime? Function(T) dateOf;
  final List<String?> Function(T) searchFields;
  final Widget Function(T) buildCard;

  const BordroList({
    super.key,
    required this.records,
    required this.search,
    required this.hint,
    required this.emptyMessage,
    required this.range,
    required this.onRangeChanged,
    required this.dateOf,
    required this.searchFields,
    required this.buildCard,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dated = records.where((row) => range.kapsar(dateOf(row))).toList();
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: search,
      builder: (context, value, _) {
        final query = value.text.trim().toLowerCase();
        final rows = query.isEmpty
            ? dated
            : dated
                .where((row) => searchFields(row).any(
                    (field) => field?.toLowerCase().contains(query) ?? false))
                .toList();
        return Column(children: [
          Container(
            color: colors.surface,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: TextField(
              controller: search,
              style: TextStyle(
                  fontFamily: 'Roboto', fontSize: 14, color: colors.onSurface),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 13,
                    color: colors.onSurfaceVariant),
                prefixIcon: Icon(Icons.search_rounded,
                    color: colors.onSurfaceVariant, size: 20),
                suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (value.text.isNotEmpty)
                    IconButton(
                        tooltip: 'Aramayı temizle',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: search.clear),
                  DocumentFilterButton(
                      status: null,
                      showStatus: false,
                      dateRange: range,
                      onApply: (selection) =>
                          onRangeChanged(selection.dateRange!)),
                ]),
                filled: true,
                fillColor: theme.scaffoldBackgroundColor,
                contentPadding:
                    const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
          ErpListOverview(
              count: query.isEmpty
                  ? '${rows.length} bordro'
                  : '${rows.length} sonuç bulundu'),
          Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.receipt_long_outlined,
                          size: 64, color: colors.outlineVariant),
                      const SizedBox(height: 12),
                      Text(
                          records.isEmpty
                              ? emptyMessage
                              : 'Filtreye uygun bordro bulunamadı',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontFamily: 'Roboto',
                              fontSize: 15,
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w500)),
                    ]))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                      itemCount: rows.length,
                      itemBuilder: (_, i) => buildCard(rows[i]))),
        ]);
      },
    );
  }
}
