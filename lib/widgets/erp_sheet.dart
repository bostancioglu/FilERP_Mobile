import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/erp_motion.dart';

/// Opens a tall sheet from the bottom. Tapping outside does not close it, so a
/// half-filled form is not lost by accident; [ErpSheetHandle] makes it follow
/// the finger.
Future<T?> showErpSheet<T>(BuildContext context,
    {required WidgetBuilder builder}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push(_ErpSheetRoute<T>(
      builder: builder,
      still: ErpMotion.reduced(context),
      themes: InheritedTheme.capture(from: context, to: navigator.context)));
}

class _ErpSheetRoute<T> extends PopupRoute<T> {
  _ErpSheetRoute(
      {required this.builder, required this.still, required this.themes});
  final WidgetBuilder builder;
  final bool still;
  final CapturedThemes themes;

  @override
  Color get barrierColor => Colors.black54;
  @override
  bool get barrierDismissible => false;
  @override
  String? get barrierLabel => null;
  @override
  Duration get transitionDuration =>
      still ? Duration.zero : const Duration(milliseconds: 420);
  @override
  Duration get reverseTransitionDuration =>
      still ? Duration.zero : const Duration(milliseconds: 260);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation) =>
      Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          child: themes.wrap(
              _Sheet(animation: animation, child: Builder(builder: builder))));
}

class _Sheet extends StatefulWidget {
  const _Sheet({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;
  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> with SingleTickerProviderStateMixin {
  static const _drawer = Cubic(.32, .72, 0, 1);
  static const _tail = 48.0;
  final _progress = ErpTwoWayProgress(_drawer, closing: ErpMotion.easeOut);
  late final _drag = AnimationController.unbounded(vsync: this, value: 0);
  double _raw = 0, _height = 1;
  bool _closing = false;

  void _start() {
    _drag.stop();
    _raw = _drag.value;
  }

  void _update(double delta) {
    if (_closing) return;
    _raw += delta;
    // Above its resting place the sheet resists instead of stopping dead.
    _drag.value = _raw >= 0 ? _raw : -24 * (1 - math.exp(_raw / 80));
  }

  void _settle(double velocity) {
    if (ErpMotion.reduced(context)) {
      _drag.value = 0;
      return;
    }
    _drag.animateWith(SpringSimulation(
        SpringDescription.withDurationAndBounce(
            duration: const Duration(milliseconds: 380), bounce: .18),
        _drag.value,
        0,
        velocity,
        snapToEnd: true));
  }

  void _end(double velocity, ErpSheetHandle handle) {
    if (_closing) return;
    final flicked = velocity > 700 && _drag.value > 0;
    final far = _drag.value > _height * .3 && velocity > -200;
    if (!flicked && !far) return _settle(velocity);
    if (!handle.canClose()) {
      _settle(0);
      handle.onBlocked();
      return;
    }
    _closing = true;
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, constraints) {
      _height = math.max(1, constraints.maxHeight - media.viewPadding.top - 12);
      return AnimatedBuilder(
        animation: Listenable.merge([widget.animation, _drag]),
        builder: (_, child) {
          final t = _progress.at(widget.animation);
          return Transform.translate(
              offset:
                  Offset(0, _drag.value + (_height - _drag.value) * (1 - t)),
              child: child);
        },
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SizedBox(
              height: _height,
              width: double.infinity,
              child: Stack(clipBehavior: Clip.none, children: [
                // Covers the gap when the sheet is pulled above its place.
                Positioned(
                    left: 0,
                    right: 0,
                    bottom: -_tail,
                    height: _tail + 1,
                    child: ColoredBox(color: scheme.surface)),
                Positioned.fill(
                  child: Material(
                    color: scheme.surface,
                    clipBehavior: Clip.antiAlias,
                    shape: const RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.vertical(top: Radius.circular(24))),
                    child: Padding(
                      padding: EdgeInsets.only(
                          bottom: math.max(
                              media.viewInsets.bottom, media.padding.bottom)),
                      child: MediaQuery.removeViewInsets(
                        context: context,
                        removeBottom: true,
                        child: MediaQuery.removePadding(
                            context: context,
                            removeTop: true,
                            removeBottom: true,
                            child: widget.child),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
    });
  }
}

/// The part of a sheet that can be dragged: a grip above [child].
class ErpSheetHandle extends StatelessWidget {
  const ErpSheetHandle(
      {super.key,
      required this.child,
      required this.canClose,
      required this.onBlocked});
  final Widget child;

  /// False while closing would lose entered data; the sheet then springs back
  /// and [onBlocked] asks the user.
  final bool Function() canClose;
  final VoidCallback onBlocked;

  @override
  Widget build(BuildContext context) {
    final sheet = context.findAncestorStateOfType<_SheetState>();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: sheet == null ? null : (_) => sheet._start(),
      onVerticalDragUpdate:
          sheet == null ? null : (d) => sheet._update(d.delta.dy),
      onVerticalDragEnd: sheet == null
          ? null
          : (d) => sheet._end(d.velocity.pixelsPerSecond.dy, this),
      onVerticalDragCancel: sheet == null ? null : () => sheet._settle(0),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 10),
          child: Container(
              key: const ValueKey('sheet-grip'),
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(3))),
        ),
        child,
      ]),
    );
  }
}
