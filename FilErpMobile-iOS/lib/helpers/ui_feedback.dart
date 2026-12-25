import 'dart:async';
import 'dart:math' as math;

import 'package:FilERP/theme/erp_motion.dart';
import 'package:FilERP/widgets/erp_dialog_action.dart';
import 'package:flutter/material.dart';
import 'response.dart';

/// Uygulama genelinde standart geri bildirim servisi.
class UiFeedback {
  static Future<void> showSuccess(BuildContext context, String message,
      {Duration duration = const Duration(seconds: 2),
      bool autoPop = false}) async {
    await _show(context, _ToastType.success, message, duration);
    if (autoPop && context.mounted) Navigator.pop(context, true);
  }

  static Future<void> showError(BuildContext context, String message,
          {Duration duration = const Duration(seconds: 3)}) =>
      _show(context, _ToastType.error, message, duration);

  /// Hata tipine göre otomatik karar — YetkiHatasi ise dialog, diğerleri toast
  static Future<void> showException(BuildContext context, Object e,
      {VoidCallback? onYenile}) async {
    if (e is YetkiHatasi) {
      await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
                title: const Text('Yetkisiz İşlem'),
                content: const Text('Bu işlem için yetkiniz yok.'),
                scrollable: true,
                actions: [
                  if (onYenile != null)
                    ErpDialogAction(
                        onPressed: () {
                          Navigator.pop(ctx);
                          onYenile();
                        },
                        child: const Text('Tekrar Dene')),
                  ErpDialogAction(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Tamam'))
                ],
              ));
    } else {
      final msg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      await showError(context, msg);
    }
  }

  static Future<void> showWarning(BuildContext context, String message,
          {Duration duration = const Duration(seconds: 3)}) =>
      _show(context, _ToastType.warning, message, duration);

  static Future<void> showInfo(BuildContext context, String message,
          {Duration duration = const Duration(seconds: 2)}) =>
      _show(context, _ToastType.info, message, duration);

  /// Silme işlemi sonrası — çöp kutusu ikonu, kırmızı ton
  static Future<void> showDeleted(BuildContext context, String message,
          {Duration duration = const Duration(seconds: 2)}) =>
      _showCustom(context, message, Icons.delete_rounded,
          const Color(0xFFDC2626), duration);

  /// Güncelleme sonrası — kalem ikonu, mavi ton
  static Future<void> showUpdated(BuildContext context, String message,
          {Duration duration = const Duration(seconds: 2)}) =>
      _showCustom(context, message, Icons.edit_rounded, const Color(0xFF2563EB),
          duration);

  /// Yeni kayıt sonrası — belge + check ikonu, yeşil ton
  static Future<void> showSaved(BuildContext context, String message,
          {Duration duration = const Duration(seconds: 2)}) =>
      _showCustom(context, message, Icons.task_alt_rounded,
          const Color(0xFF16A34A), duration);

  /// Portala gönderme sonrası — bulut ikonu, mor ton
  static Future<void> showSent(BuildContext context, String message,
          {Duration duration = const Duration(seconds: 2)}) =>
      _showCustom(context, message, Icons.cloud_done_rounded,
          const Color(0xFF7C3AED), duration);

  static Future<bool> confirm(BuildContext context,
      {required String title,
      required String message,
      String confirmLabel = 'Evet',
      String cancelLabel = 'Vazgeç',
      bool destructive = false}) async {
    final result = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          final scheme = Theme.of(ctx).colorScheme;
          final exiting = title.toLowerCase().contains('çık');
          final accent = destructive ? scheme.error : scheme.primary;
          final foreground = destructive ? scheme.onError : scheme.onPrimary;
          return Dialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24)),
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: SingleChildScrollView(
                      child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Align(
                                    alignment: Alignment.centerLeft,
                                    child: Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                            color:
                                                accent.withValues(alpha: .12),
                                            borderRadius:
                                                BorderRadius.circular(16)),
                                        child: Icon(
                                            exiting
                                                ? Icons.logout_rounded
                                                : destructive
                                                    ? Icons
                                                        .delete_outline_rounded
                                                    : Icons.task_alt_rounded,
                                            color: accent,
                                            size: 26))),
                                const SizedBox(height: 18),
                                Text(title,
                                    style: TextStyle(
                                        color: scheme.onSurface,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800)),
                                const SizedBox(height: 10),
                                Text(message,
                                    style: TextStyle(
                                        color: scheme.onSurfaceVariant,
                                        fontSize: 14,
                                        height: 1.5)),
                                const SizedBox(height: 24),
                                FilledButton.icon(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    style: FilledButton.styleFrom(
                                        backgroundColor: accent,
                                        foregroundColor: foreground,
                                        minimumSize: const Size.fromHeight(48),
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12))),
                                    icon: Icon(
                                        exiting
                                            ? Icons.logout_rounded
                                            : destructive
                                                ? Icons.delete_outline_rounded
                                                : Icons.check_rounded,
                                        size: 19),
                                    label: Text(confirmLabel)),
                                const SizedBox(height: 10),
                                OutlinedButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            scheme.onSurfaceVariant,
                                        side: BorderSide(
                                            color: scheme.outlineVariant),
                                        minimumSize: const Size.fromHeight(46),
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12))),
                                    child: Text(cancelLabel)),
                              ])))));
        });
    return result ?? false;
  }

  static OverlayEntry showLoading(BuildContext context, {String? text}) {
    final entry = OverlayEntry(builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return Stack(children: [
        ModalBarrier(
            color: Colors.black.withValues(alpha: .3), dismissible: false),
        Center(
            child: Material(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2)),
                          if (text != null) ...[
                            const SizedBox(width: 12),
                            Flexible(
                                child: Text(text,
                                    style: TextStyle(
                                        fontSize: 13, color: scheme.onSurface)))
                          ]
                        ])))))
      ]);
    });
    Overlay.of(context).insert(entry);
    return entry;
  }

  static void hideLoading(OverlayEntry entry) => entry.remove();

  /// Uygulama açıkken gelen duyuru; bir sayfaya bağlı değildir.
  static Future<void> showAnnouncement(OverlayState overlay, String message) =>
      _showOn(overlay, message, Icons.campaign_rounded,
          const Color(0xFFD60620), const Duration(seconds: 6));

  static Future<void> _show(BuildContext context, _ToastType type,
      String message, Duration duration) async {
    final cfg = _config(type);
    await _showCustom(context, message, cfg.icon, cfg.color, duration);
  }

  static Future<void> _showCustom(BuildContext context, String message,
          IconData icon, Color color, Duration duration) =>
      _showOn(Overlay.of(context), message, icon, color, duration);

  static Future<void> _showOn(OverlayState overlay, String message,
      IconData icon, Color color, Duration duration) async {
    var toast = _toast;
    final shown = toast?.key.currentState;
    if (toast != null &&
        shown != null &&
        !toast.leaving &&
        identical(toast.overlay, overlay) &&
        toast.message == message &&
        toast.icon == icon) {
      // Pressing Kaydet again must not stack the same message.
      toast.shows++;
      shown.repeat(duration);
    } else {
      if (shown != null) {
        shown.leave();
      } else if (toast != null) {
        _remove(toast);
      }
      final next = toast = _Toast(overlay, message, icon);
      next.entry = OverlayEntry(
          builder: (_) => _ToastWidget(
              key: next.key,
              toast: next,
              accentColor: color,
              onDismiss: () => _remove(next),
              duration: duration));
      _toast = next;
      overlay.insert(next.entry);
    }
    await Future.delayed(duration + const Duration(milliseconds: 350));
    // A covered page stops its animations, so removal cannot rely on them.
    if (--toast.shows == 0) _remove(toast);
  }

  static _Toast? _toast;

  static void _remove(_Toast toast) {
    if (identical(_toast, toast)) _toast = null;
    if (toast.removed) return;
    toast.removed = true;
    try {
      toast.entry.remove();
    } catch (_) {}
  }

  static _ToastConfig _config(_ToastType t) {
    switch (t) {
      case _ToastType.success:
        return const _ToastConfig(
            Icons.check_circle_rounded, Color(0xFF16A34A));
      case _ToastType.error:
        return const _ToastConfig(Icons.cancel_rounded, Color(0xFFDC2626));
      case _ToastType.warning:
        return const _ToastConfig(Icons.warning_rounded, Color(0xFFD97706));
      case _ToastType.info:
        return const _ToastConfig(Icons.info_rounded, Color(0xFF2563EB));
    }
  }
}

enum _ToastType { success, error, warning, info }

class _ToastConfig {
  final IconData icon;
  final Color color;
  const _ToastConfig(this.icon, this.color);
}

class _Toast {
  _Toast(this.overlay, this.message, this.icon);
  final OverlayState overlay;
  final String message;
  final IconData icon;
  final key = GlobalKey<_ToastWidgetState>();
  late final OverlayEntry entry;

  /// Calls still waiting for this message to finish.
  int shows = 1;
  bool leaving = false, removed = false;
}

class _ToastWidget extends StatefulWidget {
  final _Toast toast;
  final Color accentColor;
  final VoidCallback onDismiss;
  final Duration duration;
  const _ToastWidget(
      {super.key,
      required this.toast,
      required this.accentColor,
      required this.onDismiss,
      required this.duration});
  @override
  State<_ToastWidget> createState() => _ToastWidgetState();
}

class _ToastWidgetState extends State<_ToastWidget>
    with TickerProviderStateMixin {
  ColorScheme get _scheme => Theme.of(context).colorScheme;
  Color get _accent => Theme.of(context).brightness == Brightness.dark
      ? HSLColor.fromColor(widget.accentColor).withLightness(.76).toColor()
      : widget.accentColor;

  /// The card drops in from above the screen and leaves the same way, faster.
  late final _card = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      reverseDuration: const Duration(milliseconds: 200));

  /// The accent bar and the icon follow once the card is almost in place.
  late final _accentMotion = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 950));

  /// Shakes the card when the same message is asked for again.
  late final _nudge = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 360), value: 1);

  /// Vertical offset under the finger.
  late final _drag = AnimationController.unbounded(vsync: this, value: 0);
  final _travel = ErpTwoWayProgress(ErpMotion.easeOut);
  Timer? _timer;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ErpMotion.reduced(context)) {
      _card.value = 1;
      _accentMotion.value = 1;
    } else {
      _card.forward();
      _accentMotion.forward();
    }
    _timer = Timer(widget.duration, leave);
  }

  void repeat(Duration duration) {
    _timer?.cancel();
    _timer = Timer(duration, leave);
    if (!ErpMotion.reduced(context)) _nudge.forward(from: 0);
  }

  Future<void> leave() async {
    if (widget.toast.leaving) return;
    widget.toast.leaving = true;
    _timer?.cancel();
    if (!ErpMotion.reduced(context)) await _card.reverse();
    widget.onDismiss();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _card.dispose();
    _accentMotion.dispose();
    _nudge.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _settle() {
    if (_drag.value == 0) return;
    if (ErpMotion.reduced(context)) {
      _drag.value = 0;
    } else {
      _drag.animateTo(0,
          duration: ErpMotion.feedback, curve: ErpMotion.easeOut);
    }
  }

  /// A swing that starts and ends at rest, for the icon and the card.
  static double _swing(double t, double turns) =>
      math.sin(t * math.pi * 2 * turns) * (1 - t);

  Widget _icon() {
    final icon = widget.toast.icon;
    final still = Icon(icon, color: _accent, size: 20);
    if (icon == Icons.check_circle_rounded || icon == Icons.task_alt_rounded) {
      // The tick is drawn after the card has arrived.
      return AnimatedBuilder(
          animation: _accentMotion,
          builder: (_, __) => _accentMotion.value < .22
              ? const SizedBox.square(dimension: 20)
              : ErpCheck(color: _accent, size: 20));
    }
    return AnimatedBuilder(
        animation: _accentMotion,
        child: still,
        builder: (_, child) {
          final t = const Interval(.24, .95).transform(_accentMotion.value);
          if (icon == Icons.cancel_rounded) {
            return Transform.translate(
                offset: Offset(4 * _swing(t, 3), 0), child: child);
          }
          if (icon == Icons.info_rounded) {
            return Transform.scale(
                scale: 1 + .22 * math.sin(t * math.pi) * (1 - t), child: child);
          }
          if (icon == Icons.cloud_done_rounded) {
            final rise = ErpMotion.easeOut.transform(t);
            return Transform.translate(
                offset: Offset(0, 8 * (1 - rise)), child: child);
          }
          // Warnings ring like a bell; the bin and the pencil tilt likewise.
          return Transform.rotate(
              angle: .42 * _swing(t, 2.5),
              alignment: Alignment.topCenter,
              child: child);
        });
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top + 16;
    return Positioned(
      top: top,
      left: 16,
      right: 16,
      child: AnimatedBuilder(
        animation: Listenable.merge([_card, _nudge, _drag]),
        builder: (_, child) {
          final shown = _travel.at(_card);
          return Transform.translate(
            offset: Offset(7 * _swing(_nudge.value, 2.5), _drag.value),
            child: FractionalTranslation(
              translation: Offset(0, -1.1 * (1 - shown)),
              child: Transform.translate(
                offset: Offset(0, -top * (1 - shown)),
                child: Transform.scale(
                    scale: .94 + .06 * shown,
                    child: Opacity(opacity: shown, child: child)),
              ),
            ),
          );
        },
        child: Material(
          color: Colors.transparent,
          child: GestureDetector(
            onTap: leave,
            onVerticalDragUpdate: (event) {
              // Follows the finger up; pulling down meets resistance.
              final down = _drag.value > 0 && event.delta.dy > 0;
              _drag.value =
                  math.min(_drag.value + event.delta.dy * (down ? .25 : 1), 14);
            },
            onVerticalDragCancel: _settle,
            onVerticalDragEnd: (event) {
              if (_drag.value < -24 || (event.primaryVelocity ?? 0) < -250) {
                leave();
              } else {
                _settle();
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _scheme.surface,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: .13),
                      blurRadius: 20,
                      offset: const Offset(0, 4))
                ],
                border: Border.all(color: _scheme.outlineVariant),
              ),
              child: Row(children: [
                ScaleTransition(
                  scale: CurvedAnimation(
                      parent: _accentMotion,
                      curve: const Interval(.12, .5, curve: ErpMotion.easeOut)),
                  child: Container(
                      width: 4,
                      height: 28,
                      decoration: BoxDecoration(
                          color: _accent,
                          borderRadius: BorderRadius.circular(4))),
                ),
                const SizedBox(width: 12),
                Stack(alignment: Alignment.center, children: [
                  // One ring spreads from the icon and fades.
                  Positioned.fill(
                      child: AnimatedBuilder(
                          animation: _accentMotion,
                          builder: (_, __) {
                            final t =
                                const Interval(.24, .9, curve: Curves.easeOut)
                                    .transform(_accentMotion.value);
                            return Transform.scale(
                                scale: 1 + .5 * t,
                                child: DecoratedBox(
                                    decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: _accent.withValues(
                                            alpha: t == 0 || t == 1
                                                ? 0
                                                : .28 * (1 - t)))));
                          })),
                  Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                          color: _accent.withValues(alpha: .1),
                          shape: BoxShape.circle),
                      child: _icon()),
                ]),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(widget.toast.message,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _scheme.onSurface,
                            decoration: TextDecoration.none))),
                Icon(Icons.close_rounded,
                    size: 16, color: _scheme.onSurfaceVariant),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
