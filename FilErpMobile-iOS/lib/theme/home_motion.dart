import 'package:flutter/material.dart';
import 'erp_motion.dart';

// Callers give each stage a relative start (0 to .6). It maps to a delay of at
// most 320 ms, so sections visibly rise one after another and the whole screen
// is in place within 740 ms. This plays once per opening of the home screen and
// never blocks touches.
const _stageMs = 420;
const _maxDelayMs = 320;
const _entranceMs = _stageMs + _maxDelayMs;
const _dataMs = 320;

/// One timeline per home route. Rebuilding tiles or returning from a detail
/// screen does not start the entrance again.
class HomeMotion extends StatefulWidget {
  const HomeMotion(
      {super.key, required this.child, this.loading = false, this.revision});
  final Widget child;
  final bool loading;

  /// Figures are revealed again when this changes, e.g. the chosen period.
  final Object? revision;
  @override
  State<HomeMotion> createState() => _HomeMotionState();
}

class _HomeMotionState extends State<HomeMotion> with TickerProviderStateMixin {
  late final entrance = AnimationController(
      vsync: this, duration: const Duration(milliseconds: _entranceMs));
  late final data = AnimationController(
      vsync: this, duration: const Duration(milliseconds: _dataMs));
  bool reduced = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduced = ErpMotion.reduced(context);
    if (reduced) {
      entrance.value = 1;
      data.value = 1;
    } else {
      if (entrance.isDismissed) entrance.forward();
      if (!widget.loading && data.isDismissed) data.forward();
    }
  }

  @override
  void didUpdateWidget(HomeMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.loading &&
        !reduced &&
        (oldWidget.loading || oldWidget.revision != widget.revision)) {
      data.forward(from: 0);
    }
  }

  @override
  void dispose() {
    entrance.dispose();
    data.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _Clock(entrance: entrance, data: data, child: widget.child);
}

class _Clock extends InheritedWidget {
  const _Clock(
      {required this.entrance, required this.data, required super.child});
  final Animation<double> entrance, data;
  @override
  bool updateShouldNotify(_Clock oldWidget) =>
      oldWidget.entrance != entrance || oldWidget.data != data;
}

/// Only paint moves: a stage accepts touches from its first frame. [height] and
/// [scale] are capped so every caller keeps the same small travel.
class HomeStage extends StatelessWidget {
  const HomeStage(this.start,
      {super.key,
      required this.child,
      this.height = 24,
      this.scale = 1,
      // Kept for existing callers; stages no longer overshoot.
      bool spring = false});
  final double start, height, scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final clock = context.dependOnInheritedWidgetOfExactType<_Clock>();
    if (clock == null) return child;
    final delay = (start / .6).clamp(0.0, 1.0) * _maxDelayMs;
    final travel = height.clamp(-28.0, 28.0);
    final from = scale.clamp(.9, 1.0);
    return AnimatedBuilder(
        animation: clock.entrance,
        child: child,
        builder: (_, content) {
          final t = Interval(
                  delay / _entranceMs, (delay + _stageMs) / _entranceMs,
                  curve: ErpMotion.easeOut)
              .transform(clock.entrance.value);
          return Opacity(
              opacity: t,
              // Touches land where the stage will settle, not where it is now.
              child: Transform.translate(
                  transformHitTests: false,
                  offset: Offset(0, travel * (1 - t)),
                  child: Transform.scale(
                      transformHitTests: false,
                      scale: from + (1 - from) * t, child: content)));
        });
  }
}

/// Reveal actual amounts as a unit. Never interpolate currency or keep old
/// values on screen when visibility or branch permissions change.
class HomeDataReveal extends StatelessWidget {
  const HomeDataReveal({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final clock = context.dependOnInheritedWidgetOfExactType<_Clock>();
    if (clock == null) return child;
    return AnimatedBuilder(
        animation: Listenable.merge([clock.entrance, clock.data]),
        child: child,
        builder: (_, content) {
          final intro = clock.entrance.value;
          final fresh = clock.data.value;
          final progress =
              ErpMotion.easeOut.transform(intro < fresh ? intro : fresh);
          return ClipRect(
              child: FractionalTranslation(
                  translation: Offset(0, .6 * (1 - progress)),
                  child: Opacity(opacity: progress, child: content)));
        });
  }
}
