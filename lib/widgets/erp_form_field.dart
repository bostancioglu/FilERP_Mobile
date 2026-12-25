import 'package:flutter/material.dart';
import '../theme/erp_motion.dart';

/// A shared edge and label for the compact document editor controls.
class ErpFieldLabel extends StatelessWidget {
  const ErpFieldLabel(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Text(label,
          style: TextStyle(
              fontSize: 12,
              height: 1.15,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurfaceVariant)));
}

class ErpFieldSurface extends StatelessWidget {
  const ErpFieldSurface(
      {super.key, required this.label, required this.child, this.onTap});
  final String label;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(13);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ErpFieldLabel(label),
      ErpPress(
          child: Material(
        color: Color.alphaBlend(
            s.primary.withValues(
                alpha: s.brightness == Brightness.dark ? .055 : .025),
            s.surface),
        shape: RoundedRectangleBorder(
            borderRadius: radius, side: BorderSide(color: s.outlineVariant)),
        child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Container(
              alignment: Alignment.centerLeft,
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: child,
            )),
      )),
    ]);
  }
}

class ErpChoiceField<T> extends StatelessWidget {
  const ErpChoiceField(
      {super.key,
      required this.label,
      required this.value,
      required this.items,
      required this.onChanged});
  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ErpFieldSurface(
        label: label,
        child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
          value: value,
          items: items,
          onChanged: onChanged,
          borderRadius: BorderRadius.circular(18),
          dropdownColor: s.surface,
          icon: Icon(Icons.keyboard_arrow_down_rounded,
              color: s.onSurfaceVariant, size: 18),
          isExpanded: true,
          style: TextStyle(
              fontFamily: 'Roboto',
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: s.onSurface),
        )));
  }
}

class ErpLookupField extends StatelessWidget {
  const ErpLookupField(
      {super.key,
      required this.label,
      required this.value,
      required this.onTap});
  final String label, value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ErpFieldSurface(
        label: label,
        onTap: onTap,
        child: Row(children: [
          Expanded(
              child: Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: s.onSurface))),
          Icon(Icons.chevron_right_rounded,
              size: 20, color: s.onSurfaceVariant),
        ]));
  }
}

class ErpVatSwitch extends StatelessWidget {
  const ErpVatSwitch(
      {super.key,
      required this.included,
      required this.onChanged,
      this.compact = false});
  final bool included, compact;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final accent = included
        ? (dark ? const Color(0xFF64E3BD) : const Color(0xFF006C50))
        : (dark ? const Color(0xFFFFCB81) : const Color(0xFF965100));
    final caption = included ? 'Dahil' : 'Hariç';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const ErpFieldLabel('KDV'),
      Semantics(
          label: 'KDV dahil',
          toggled: included,
          onTap: () => onChanged(!included),
          excludeSemantics: true,
          child: InkWell(
              borderRadius: BorderRadius.circular(13),
              onTap: () => onChanged(!included),
              child: AnimatedContainer(
                  duration: ErpMotion.reduced(context)
                      ? Duration.zero
                      : ErpMotion.feedback,
                  height: 48,
                  padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 12),
                  decoration: BoxDecoration(
                      color: accent.withValues(alpha: .09),
                      border: Border.all(color: accent.withValues(alpha: .32)),
                      borderRadius: BorderRadius.circular(13)),
                  child: Row(children: [
                    Expanded(
                        child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(compact ? caption : 'KDV $caption',
                                    style: TextStyle(
                                        color: accent,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13))))),
                    SizedBox(
                        width: compact ? 34 : 42,
                        child: FittedBox(
                            child: Switch(
                                value: included,
                                activeTrackColor: accent,
                                activeThumbColor:
                                    dark ? scheme.surface : Colors.white,
                                onChanged: onChanged))),
                  ])))),
    ]);
  }
}
