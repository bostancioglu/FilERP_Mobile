import 'package:FilERP/theme/erp_motion.dart';
import 'package:flutter/material.dart';

class ErpAuthLayout extends StatefulWidget {
  static ThemeData themeFor(BuildContext context) {
    final base = Theme.of(context);
    final dark = base.brightness == Brightness.dark;
    final scheme = dark
        ? base.colorScheme.copyWith(
            primary: const Color(0xFFEE3445),
            onPrimary: Colors.white,
            surface: const Color(0xFF111113),
            onSurface: const Color(0xFFF4F4F5),
            onSurfaceVariant: const Color(0xFF96969F),
            surfaceContainerLow: const Color(0xFF19191D),
            surfaceContainerHighest: const Color(0xFF242429),
            outlineVariant: const Color(0xFF2B2B31),
          )
        : base.colorScheme.copyWith(
            primary: const Color(0xFFEE3445), onPrimary: Colors.white);
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor:
          dark ? const Color(0xFF080809) : base.scaffoldBackgroundColor,
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        fillColor: dark ? const Color(0xFF19191D) : scheme.surfaceContainerLow,
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        prefixIconColor: scheme.onSurfaceVariant,
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: scheme.outlineVariant)),
      ),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      )),
      bottomSheetTheme:
          base.bottomSheetTheme.copyWith(backgroundColor: scheme.surface),
      dialogTheme: base.dialogTheme.copyWith(backgroundColor: scheme.surface),
    );
  }

  final Widget child;
  final Widget? footer;
  final VoidCallback? onBrandLongPress;
  final bool intro;
  const ErpAuthLayout(
      {super.key,
      required this.child,
      this.footer,
      this.onBrandLongPress,
      this.intro = false});
  @override
  State<ErpAuthLayout> createState() => _AuthState();
}

class _AuthState extends State<ErpAuthLayout>
    with SingleTickerProviderStateMixin {
  late final _time = AnimationController(
      vsync: this, duration: Duration(milliseconds: widget.intro ? 2100 : 820));
  bool _started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ErpMotion.reduced(context)) {
      _time.value = 1;
    } else if (!_started) {
      _time.forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  Widget _brand() {
    return AnimatedBuilder(
        animation: _time,
        child: GestureDetector(
            key: const ValueKey('auth-brand'),
            onLongPress: widget.onBrandLongPress,
            behavior: HitTestBehavior.opaque,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                  width: 68,
                  height: 68,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(19)),
                  child: Image.asset('assets/images/logo_filerp.png',
                      cacheWidth: 256)),
              const SizedBox(width: 14),
              const Flexible(
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text('FilERP',
                                style: TextStyle(
                                    fontSize: 36,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -1.5,
                                    color: Colors.white)),
                            SizedBox(width: 8),
                            Text('Mobile',
                                style: TextStyle(
                                    fontSize: 21, color: Color(0xFFDAE6FF)))
                          ])))
            ])),
        builder: (_, child) {
          final t = _time.value;
          final reveal =
              const Interval(0, .26, curve: Curves.easeOutCubic).transform(t);
          final lift = widget.intro
              ? const Interval(.21, .61, curve: Curves.easeInOutCubic)
                  .transform(t)
              : 1.0;
          return Transform.translate(
              offset: Offset(0, 184 * (1 - lift)),
              child: Opacity(
                  opacity: reveal,
                  child: Transform.scale(
                      scale: .78 + .22 * reveal + .07 * (1 - lift),
                      child: child)));
        });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
        body: Stack(fit: StackFit.expand, children: [
      RepaintBoundary(child: CustomPaint(painter: _Waves(_time, widget.intro))),
      SafeArea(
          child: LayoutBuilder(
              builder: (_, box) => SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
                  child: ConstrainedBox(
                      constraints: BoxConstraints(
                          minHeight:
                              (box.maxHeight - 40).clamp(0, double.infinity)),
                      child: Center(
                          child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 414),
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _brand(),
                                    const SizedBox(height: 30),
                                    _Rise(
                                        time: _time,
                                        start: widget.intro ? .38 : .12,
                                        end: widget.intro ? .76 : .88,
                                        dy: 86,
                                        child: DecoratedBox(
                                            decoration: BoxDecoration(
                                                color: scheme.surface,
                                                borderRadius:
                                                    BorderRadius.circular(26),
                                                border: Border.all(
                                                    color: scheme.outlineVariant
                                                        .withValues(alpha: .55)),
                                                boxShadow: const [
                                                  BoxShadow(
                                                      color: Color(0x22122349),
                                                      offset: Offset(0, 14),
                                                      blurRadius: 34)
                                                ]),
                                            child: Padding(
                                                padding: EdgeInsets.symmetric(
                                                    horizontal:
                                                        box.maxWidth < 360
                                                            ? 16
                                                            : 24,
                                                    vertical: 24),
                                                child: _AuthTimeline(
                                                    time: _time,
                                                    child: widget.child)))),
                                    if (widget.footer != null) ...[
                                      const SizedBox(height: 12),
                                      _Rise(
                                          time: _time,
                                          start: widget.intro ? .76 : .45,
                                          end: 1,
                                          dy: 16,
                                          child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6),
                                              child: widget.footer!))
                                    ]
                                  ]))))))),
    ]));
  }
}

class _AuthTimeline extends InheritedWidget {
  const _AuthTimeline({required this.time, required super.child});
  final Animation<double> time;
  @override
  bool updateShouldNotify(_AuthTimeline oldWidget) => time != oldWidget.time;
}

class AuthFieldEntrance extends StatelessWidget {
  const AuthFieldEntrance(this.index, {super.key, required this.child});
  final int index;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final time =
        context.dependOnInheritedWidgetOfExactType<_AuthTimeline>()!.time;
    final start = .46 + .075 * index;
    return _Rise(
        time: time, start: start, end: start + .24, dy: 32, child: child);
  }
}

class _Rise extends StatelessWidget {
  const _Rise(
      {required this.time,
      required this.start,
      required this.end,
      required this.dy,
      required this.child});
  final Animation<double> time;
  final double start, end, dy;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: time,
      child: child,
      builder: (_, content) {
        final t = Interval(start, end, curve: Curves.easeOutCubic)
            .transform(time.value);
        return IgnorePointer(
            ignoring: t < .15,
            child: Transform.translate(
                offset: Offset(0, dy * (1 - t)),
                child: Opacity(opacity: t, child: content)));
      });
}

class _Waves extends CustomPainter {
  _Waves(this.time, this.intro) : super(repaint: time);
  final Animation<double> time;
  final bool intro;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final t = time.value;
    final lift = intro
        ? const Interval(.12, .8, curve: Curves.easeInOutCubic).transform(t)
        : 1.0;
    final y = h * (1.28 - .83 * lift);
    final drift = Curves.easeInOutSine.transform(t);
    final rect = Offset.zero & size;
    void wave(double base, double left, double right, List<Color> colors) {
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(w, 0)
        ..lineTo(w, base + right * .45)
        ..cubicTo(
            w * .68, base + right, w * .32, base + left, 0, base + left * .45)
        ..close();
      canvas.drawPath(
          path,
          Paint()
            ..shader = LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: colors)
                .createShader(rect));
    }

    wave(y + 18, 160 - 260 * drift, -135 + 250 * drift,
        [const Color(0xFFFF5465), const Color(0xFFBE1534)]);
    wave(y + 6, 100 - 210 * drift, -160 + 215 * drift,
        [const Color(0xFF3879EE), const Color(0xFF6054C8)]);
    wave(y - 12, 120 - 275 * drift, -135 + 220 * drift, [
      const Color(0xFF081A3A),
      const Color(0xFF183F86),
      const Color(0xFF4172D0)
    ]);
    wave(h * (.27 - .12 * drift), 96 - 170 * drift, -110 + 198 * drift,
        const [Color(0x054885FF), Color(0x554F8CFF)]);
    wave(h * (.06 + .07 * drift), -120 + 202 * drift, 120 - 212 * drift,
        const [Color(0x30447EDC), Color(0x05569DFF)]);
    final glow = Offset(w * (.1 + .78 * drift), y - h * .34);
    canvas.drawCircle(
        glow,
        w * .68,
        Paint()
          ..shader = const RadialGradient(
                  colors: [Color(0x404188FF), Color(0x004188FF)])
              .createShader(Rect.fromCircle(center: glow, radius: w * .68)));
  }

  @override
  bool shouldRepaint(_Waves oldDelegate) =>
      oldDelegate.time != time || oldDelegate.intro != intro;
}
