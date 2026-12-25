import 'theme_controller.dart' show animationsEnabled;
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// Shared timing for FilERP. Visual feedback never gates a business action.
abstract final class ErpMotion {
  static const page = Duration(milliseconds: 340);
  static const back = Duration(milliseconds: 280);
  static const theme = Duration(milliseconds: 260);
  static const feedback = Duration(milliseconds: 160);

  /// Starts fast and settles without overshoot.
  static const easeOut = Cubic(.23, 1, .32, 1);
  static const pressedScale = .97;

  // Always keep the same tree above the Navigator when the preference changes.
  static Widget applyPreference(BuildContext context, Widget? child) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        disableAnimations: media.disableAnimations || !animationsEnabled.value,
      ),
      child: child!,
    );
  }

  // Explicit tab controllers are created in initState, before MediaQuery can
  // be watched. Null preserves Flutter's standard tab duration.
  static Duration? get tabDuration => !animationsEnabled.value ||
          WidgetsBinding.instance.platformDispatcher.accessibilityFeatures
              .disableAnimations
      ? Duration.zero
      : null;

  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  // The touch target and the Material ink stay put as the contents move.
  static Widget buttonLayer(
      BuildContext context, Set<WidgetState> states, Widget? child) {
    final down = states.contains(WidgetState.pressed) &&
        !states.contains(WidgetState.disabled);
    final still = reduced(context);
    if (still) return child ?? const SizedBox.shrink();
    return AnimatedContainer(
      duration: down ? const Duration(milliseconds: 90) : feedback,
      color: down ? const Color(0x1F000000) : Colors.transparent,
      child: AnimatedScale(
        scale: down ? pressedScale : 1,
        duration: down ? const Duration(milliseconds: 90) : feedback,
        curve: easeOut,
        child: child,
      ),
    );
  }

  static const transitions = PageTransitionsTheme(builders: {
    TargetPlatform.android:
        _MobileTransition(PredictiveBackPageTransitionsBuilder()),
    TargetPlatform.iOS: _MobileTransition(CupertinoPageTransitionsBuilder()),
    TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    TargetPlatform.windows: ZoomPageTransitionsBuilder(),
    TargetPlatform.linux: ZoomPageTransitionsBuilder(),
  });
}

/// Keep the platform gesture detectors and their interactive back transitions.
class _MobileTransition extends PageTransitionsBuilder {
  const _MobileTransition(this.platform);
  final PageTransitionsBuilder platform;

  @override
  Duration get transitionDuration => ErpMotion.page;
  @override
  Duration get reverseTransitionDuration => ErpMotion.back;
  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      platform.delegatedTransition;

  @override
  Widget buildTransitions<T>(
      PageRoute<T> route,
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child) {
    final still = ErpMotion.reduced(context) && !route.popGestureInProgress;
    return platform.buildTransitions(
        route,
        context,
        still ? kAlwaysCompleteAnimation : animation,
        still ? kAlwaysDismissedAnimation : secondaryAnimation,
        FadeTransition(
          opacity: Tween(begin: .72, end: 1.0)
              .chain(CurveTween(curve: Curves.easeOutCubic))
              .animate(still || route.popGestureInProgress
                  ? kAlwaysCompleteAnimation
                  : animation),
          child: child,
        ));
  }
}

/// Entry order is capped so long lists and rapid scans don't queue animations.
class ErpReveal extends StatelessWidget {
  const ErpReveal({super.key, required this.child, this.order = 0});
  final Widget child;
  final int order;

  @override
  Widget build(BuildContext context) {
    if (order >= 6) return child;
    final skip = ErpMotion.reduced(context);
    final delay = order.clamp(0, 5) * 40;
    final total = delay + 240;
    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: skip ? 0 : total),
      tween: Tween(begin: skip ? 1.0 : 0.0, end: 1.0),
      curve: Interval(delay / total, 1, curve: ErpMotion.easeOut),
      builder: (_, progress, content) {
        final t = skip ? 1.0 : progress;
        return Transform.translate(
            offset: Offset(0, 12 * (1 - t)),
            child: Opacity(opacity: t, child: content));
      },
      child: child,
    );
  }
}

/// Observe pointer events without competing with InkWell, swipes or scrolling.
class ErpPress extends StatefulWidget {
  const ErpPress({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;
  @override
  State<ErpPress> createState() => _ErpPressState();
}

class _ErpPressState extends State<ErpPress> {
  int? pointer;
  Offset origin = Offset.zero;
  void release(PointerEvent event) {
    if (pointer == event.pointer) setState(() => pointer = null);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled && !ErpMotion.reduced(context);
    return Listener(
      onPointerDown: (event) {
        if (!enabled || pointer != null) return;
        origin = event.position;
        setState(() => pointer = event.pointer);
      },
      onPointerMove: (event) {
        if ((event.position - origin).distanceSquared > 100) release(event);
      },
      onPointerCancel: release,
      onPointerUp: release,
      child: AnimatedScale(
        scale: enabled && pointer != null ? ErpMotion.pressedScale : 1,
        duration: !enabled
            ? Duration.zero
            : pointer == null
                ? ErpMotion.feedback
                : const Duration(milliseconds: 90),
        curve: ErpMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

class ErpStatusSwitch extends StatelessWidget {
  const ErpStatusSwitch({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration:
            ErpMotion.reduced(context) ? Duration.zero : ErpMotion.feedback,
        switchInCurve: ErpMotion.easeOut,
        transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
                scale: Tween(begin: .95, end: 1.0).animate(animation),
                child: child)),
        child: child,
      );
}

/// Tint the scanned row without moving it; the next scan may already be coming.
class ErpScanPulse extends StatelessWidget {
  const ErpScanPulse({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (ErpMotion.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 370),
      tween: Tween(begin: 0, end: 1),
      child: child,
      builder: (_, t, content) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: const Color(0xFF15BB85).withValues(alpha: .16 * (1 - t))),
        child: content,
      ),
    );
  }
}

/// Totals change at once: an interpolated amount is a wrong amount on screen
/// during a burst of scans.
class ErpTotal extends StatelessWidget {
  const ErpTotal(this.value, this.format, {super.key, this.style});
  final double value;
  final String Function(double) format;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(format(value), style: style);
}

class ErpCheck extends StatelessWidget {
  const ErpCheck({super.key, required this.color, this.size = 24});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) {
    final still = ErpMotion.reduced(context);
    return TweenAnimationBuilder<double>(
      duration: still ? Duration.zero : const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      tween: Tween(begin: still ? 1.0 : 0.0, end: 1),
      builder: (_, t, __) => CustomPaint(
          size: Size.square(size), painter: _CheckPainter(color, t)),
    );
  }
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter(this.color, this.progress);
  final Color color;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.shortestSide;
    final path = Path()
      ..moveTo(.13 * w, .53 * w)
      ..lineTo(.38 * w, .78 * w)
      ..lineTo(.88 * w, .23 * w);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
        metric.extractPath(0, metric.length * progress),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = .12 * w
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.color != color || old.progress != progress;
}

/// A short vertical nudge for already formatted amounts and unit labels.
/// No parsing, no outgoing copy of the old amount during list recycling.
class ErpChangingLabel extends StatefulWidget {
  const ErpChangingLabel(this.label, {super.key, this.style, this.textAlign});
  final String label;
  final TextStyle? style;
  final TextAlign? textAlign;
  @override
  State<ErpChangingLabel> createState() => _ErpChangingLabelState();
}

class _ErpChangingLabelState extends State<ErpChangingLabel> {
  int changes = 0;
  @override
  void didUpdateWidget(ErpChangingLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.label != widget.label) changes++;
  }

  @override
  Widget build(BuildContext context) {
    final label =
        Text(widget.label, style: widget.style, textAlign: widget.textAlign);
    if (changes == 0 || ErpMotion.reduced(context)) return label;
    return TweenAnimationBuilder<double>(
      key: ValueKey(changes),
      duration: const Duration(milliseconds: 270),
      tween: Tween(begin: 0, end: 1),
      child: label,
      builder: (_, t, child) => Transform.translate(
        offset: Offset(0, -4 * (1 - (2 * t - 1).abs())),
        child: child,
      ),
    );
  }
}

/// Eases both directions of one controller. Closing starts fast as well, and
/// continues from the visible position when opening is interrupted.
class ErpTwoWayProgress {
  ErpTwoWayProgress(this.curve, {Curve? closing}) : closing = closing ?? curve;
  final Curve curve, closing;
  double _shown = 0;
  ({double value, double shown})? _turn;

  double at(Animation<double> animation) {
    final value = animation.value;
    if (animation.status == AnimationStatus.reverse) {
      final turn = _turn ??= (value: value, shown: _shown);
      if (turn.value <= 0) return _shown = 0;
      final gone = (1 - value / turn.value).clamp(0.0, 1.0);
      return _shown = turn.shown * (1 - closing.transform(gone));
    }
    _turn = null;
    return _shown = value <= 0
        ? 0
        : value >= 1
            ? 1
            : curve.transform(value);
  }
}

/// Brings one just-added row into its list with a short tint. [play] is read
/// once, so scrolling the row away and back does not repeat it.
class ErpAddedRow extends StatefulWidget {
  const ErpAddedRow({super.key, required this.child, required this.play});
  final Widget child;

  /// Returns true once for a row that was just added.
  final bool Function() play;
  @override
  State<ErpAddedRow> createState() => _ErpAddedRowState();
}

class _ErpAddedRowState extends State<ErpAddedRow> {
  late final bool _play = widget.play();

  @override
  Widget build(BuildContext context) {
    if (!_play || ErpMotion.reduced(context)) return widget.child;
    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 900),
      tween: Tween(begin: 0, end: 1),
      child: widget.child,
      builder: (_, t, content) {
        // Wait for the tab to slide in, then move; the tint leaves last.
        final move =
            const Interval(.2, .6, curve: ErpMotion.easeOut).transform(t);
        final tint = t < .2 ? 0.0 : 1 - const Interval(.45, 1).transform(t);
        return Opacity(
            opacity: move,
            child: Transform.translate(
                offset: Offset(0, 28 * (1 - move)),
                child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: const Color(0xFF15BB85)
                            .withValues(alpha: .16 * tint)),
                    child: content)));
      },
    );
  }
}
