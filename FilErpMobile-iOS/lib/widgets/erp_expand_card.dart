import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../theme/erp_motion.dart';
import 'permission_page.dart';

/// A list card that grows into its page and shrinks back into place.
///
/// The page is laid out once at full size and only transformed and clipped, so
/// a slow page does not relayout during the transition. Edge swipes keep the
/// platform's own back transition, and reduced motion skips the growth.
class ErpExpandCard extends StatefulWidget {
  const ErpExpandCard(
      {super.key,
      required this.card,
      required this.page,
      required this.settings,
      required this.onClosed,
      this.margin = EdgeInsets.zero,
      this.radius = 14});

  /// Builds the card; [open] is what a tap should call.
  final Widget Function(BuildContext context, VoidCallback open) card;
  final WidgetBuilder page;
  final RouteSettings settings;

  /// Called as soon as the page starts to close.
  final VoidCallback onClosed;

  /// Space inside the card widget that is not part of its visible surface.
  final EdgeInsets margin;
  final double radius;

  @override
  State<ErpExpandCard> createState() => _ErpExpandCardState();
}

class _ErpExpandCardState extends State<ErpExpandCard> {
  final _hidden = ValueNotifier(false);
  bool _open = false;

  /// Where the visible card is now, or null when it has left the screen.
  Rect? _measure(NavigatorState navigator) {
    if (!mounted) return null;
    final box = context.findRenderObject(),
        root = navigator.context.findRenderObject();
    if (box is! RenderBox || root is! RenderBox) return null;
    if (!box.attached || !box.hasSize || !root.attached) return null;
    return widget.margin
        .deflateRect(box.localToGlobal(Offset.zero, ancestor: root) & box.size);
  }

  void _hide(bool value) {
    if (mounted) _hidden.value = value;
  }

  Future<void> _push() async {
    if (_open) return;
    final navigator = Navigator.of(context);
    final rect = _measure(navigator);
    if (rect == null) return;
    _open = true;
    final themes = InheritedTheme.capture(from: context, to: navigator.context);
    final card = widget.card(context, () {});
    await navigator.push(_ExpandRoute(
        builder: widget.page,
        settings: widget.settings,
        start: rect,
        margin: widget.margin,
        radius: widget.radius,
        copy: ExcludeSemantics(child: IgnorePointer(child: themes.wrap(card))),
        measure: () => _measure(navigator),
        hide: _hide));
    _open = false;
    if (mounted) widget.onClosed();
  }

  @override
  void dispose() {
    _hidden.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
      valueListenable: _hidden,
      child: widget.card(context, _push),
      builder: (_, hidden, child) =>
          Opacity(opacity: hidden ? 0 : 1, child: child));
}

class _ExpandRoute extends PermissionMaterialPageRoute<void> {
  _ExpandRoute(
      {required super.builder,
      required super.settings,
      required this.start,
      required this.margin,
      required this.radius,
      required this.copy,
      required this.measure,
      required this.hide});
  final Rect start;
  final EdgeInsets margin;
  final double radius;
  final Widget copy;
  final Rect? Function() measure;
  final ValueChanged<bool> hide;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 420);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 300);

  // The list stays still underneath: the card grows out of its own place.
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) =>
      ErpMotion.reduced(navigator!.context) &&
      super.canTransitionFrom(previousRoute);

  bool get _still => ErpMotion.reduced(navigator!.context);

  @override
  TickerFuture didPush() {
    final result = super.didPush();
    if (!_still) {
      hide(true);
      animation!.addStatusListener(_status);
    }
    return result;
  }

  void _status(AnimationStatus status) {
    // An opaque page covers the list; the card must be there for a back swipe.
    if (!status.isAnimating) hide(false);
  }

  @override
  bool didPop(void result) {
    if (!_still && !popGestureInProgress) hide(true);
    return super.didPop(result);
  }

  @override
  void dispose() {
    hide(false);
    super.dispose();
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (ErpMotion.reduced(context)) {
      return super
          .buildTransitions(context, animation, secondaryAnimation, child);
    }
    final swipe = popGestureInProgress;
    return super.buildTransitions(
        context,
        swipe ? animation : kAlwaysCompleteAnimation,
        secondaryAnimation,
        _ExpandView(
            route: this,
            animation: swipe ? kAlwaysCompleteAnimation : animation,
            child: child));
  }
}

class _ExpandView extends StatefulWidget {
  const _ExpandView(
      {required this.route, required this.animation, required this.child});
  final _ExpandRoute route;
  final Animation<double> animation;
  final Widget child;
  @override
  State<_ExpandView> createState() => _ExpandViewState();
}

class _ExpandViewState extends State<_ExpandView> {
  final _progress = ErpTwoWayProgress(ErpMotion.easeOut);
  late Rect _card = widget.route.start;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, constraints) => AnimatedBuilder(
          animation: widget.animation,
          child: widget.child,
          builder: (context, page) {
            final size = constraints.biggest;
            final t = _progress.at(widget.animation);
            final closing = widget.animation.status == AnimationStatus.reverse;
            // The list may have been scrolled by the keyboard or refreshed.
            if (closing) _card = widget.route.measure() ?? _card;
            final rect = Rect.lerp(_card, Offset.zero & size, t)!;
            final scale = rect.width / size.width;
            final radius = lerpDouble(widget.route.radius, 0, t)!;
            final cardOpacity = (1 - t / .4).clamp(0.0, 1.0);
            final pageOpacity = ((t - .12) / .4).clamp(0.0, 1.0);
            final surface = Theme.of(context).colorScheme.surface;
            return Stack(fit: StackFit.expand, children: [
              IgnorePointer(
                  child: ColoredBox(
                      color: Colors.black.withValues(alpha: .18 * t))),
              ClipRRect(
                clipper: _RectClipper(rect, radius),
                clipBehavior: t == 1 ? Clip.none : Clip.antiAlias,
                child: Stack(fit: StackFit.expand, children: [
                  ColoredBox(color: surface),
                  Transform(
                      transform:
                          Matrix4.translationValues(rect.left, rect.top, 0)
                            ..scaleByDouble(scale, scale, 1, 1),
                      child: Opacity(opacity: pageOpacity, child: page)),
                  if (cardOpacity > 0)
                    Positioned(
                        left: rect.left - widget.route.margin.left,
                        top: rect.top - widget.route.margin.top,
                        width: _card.width + widget.route.margin.horizontal,
                        child: Opacity(
                            opacity: cardOpacity, child: widget.route.copy)),
                ]),
              ),
            ]);
          }));
}

class _RectClipper extends CustomClipper<RRect> {
  const _RectClipper(this.rect, this.radius);
  final Rect rect;
  final double radius;
  @override
  RRect getClip(Size size) =>
      RRect.fromRectAndRadius(rect, Radius.circular(radius));
  @override
  bool shouldReclip(_RectClipper old) =>
      old.rect != rect || old.radius != radius;
}
