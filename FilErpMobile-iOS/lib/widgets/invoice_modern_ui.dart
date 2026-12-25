import '../theme/erp_motion.dart';
import 'document_filter_button.dart';
import 'package:flutter/material.dart';
import 'erp_ui.dart';

class InvoiceDocumentCard extends ErpDocumentCard {
  const InvoiceDocumentCard(
      {super.key,
      required super.number,
      required super.date,
      required super.customer,
      required super.customerCode,
      required super.amount,
      required super.status,
      required super.statusColor,
      required super.icon,
      required super.onTap,
      super.note,
      super.electronicStatus,
      super.onMenu,
      super.action});
}

class InvoiceFilters extends StatelessWidget {
  final int? status, electronic;
  final String electronicLabel;
  final ValueChanged<int?> onStatus, onElectronic;
  const InvoiceFilters(
      {super.key,
      required this.status,
      required this.electronic,
      this.electronicLabel = 'E-Fatura',
      required this.onStatus,
      required this.onElectronic});
  @override
  Widget build(BuildContext context) => DocumentFilterButton(
      status: status,
      electronic: electronic,
      showElectronic: true,
      onApply: (selection) {
        onStatus(selection.status);
        onElectronic(selection.electronic);
      });
}

class InvoiceEntryHeader extends StatelessWidget {
  final TabController controller;
  final int lines;
  const InvoiceEntryHeader(
      {super.key, required this.controller, required this.lines});
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    const labels = ['Üst Bilgiler', 'Kalemler', 'Özet'];
    const icons = [
      Icons.description_outlined,
      Icons.inventory_2_outlined,
      Icons.receipt_long_outlined
    ];
    return Container(
        padding: const EdgeInsets.all(4),
        margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        decoration: BoxDecoration(
            color:
                Color.alphaBlend(s.primary.withValues(alpha: .05), s.surface),
            borderRadius: BorderRadius.circular(19),
            border: Border.all(color: s.outlineVariant)),
        child: TabBar(
          controller: controller,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          indicatorSize: TabBarIndicatorSize.tab,
          dividerColor: Colors.transparent,
          labelColor: s.onPrimary,
          unselectedLabelColor: s.onSurfaceVariant,
          labelStyle:
              const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          unselectedLabelStyle:
              const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
          splashBorderRadius: BorderRadius.circular(15),
          indicator: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              color: s.primary,
              boxShadow: [
                BoxShadow(
                    color: s.primary.withValues(alpha: .12),
                    blurRadius: 8,
                    offset: const Offset(0, 3))
              ]),
          tabs: [
            for (var i = 0; i < labels.length; i++)
              Tab(
                  height: 54,
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Badge(
                            isLabelVisible: i == 1 && lines > 0,
                            label: ErpStatusSwitch(child: Text('$lines', key: ValueKey(lines))),
                            child: Icon(icons[i], size: 19)),
                        const SizedBox(height: 3),
                        FittedBox(
                            fit: BoxFit.scaleDown, child: Text(labels[i])),
                      ])),
          ],
        ));
  }
}

class InvoiceCustomerSelector extends StatelessWidget {
  final String? name, code;
  final VoidCallback onTap;
  const InvoiceCustomerSelector(
      {super.key, this.name, this.code, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ErpPress(
        child: Material(
      color: s.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: s.primary.withValues(alpha: .3))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
          onTap: onTap,
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                        color: s.primary.withValues(alpha: .09),
                        borderRadius: BorderRadius.circular(12)),
                    child: Icon(Icons.business_outlined,
                        color: s.primary, size: 23)),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      if (code?.isNotEmpty == true) ...[
                        Text(code!,
                            style: TextStyle(
                                fontSize: 11, color: s.onSurfaceVariant)),
                        const SizedBox(height: 3)
                      ],
                      Text(name?.isNotEmpty == true ? name! : 'Cari Seç',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: s.onSurface)),
                    ])),
                const SizedBox(width: 8),
                ErpStatusSwitch(
                    child: Icon(
                        name?.isNotEmpty == true
                            ? Icons.check_circle_rounded
                            : Icons.chevron_right_rounded,
                        key: ValueKey(name),
                        color: s.primary,
                        size: 22)),
              ]))),
    ));
  }
}
