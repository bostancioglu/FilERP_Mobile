import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/erp_motion.dart';

enum HomePeriod {
  day('Bugün'),
  week('Hafta'),
  month('Ay');

  const HomePeriod(this.label);
  final String label;

  /// First calendar day of the period containing [now]. Weeks start on Monday.
  DateTime start(DateTime now) => switch (this) {
        day => DateTime(now.year, now.month, now.day),
        week => DateTime(now.year, now.month, now.day - now.weekday + 1),
        month => DateTime(now.year, now.month),
      };
}

/// Running sales total for the chart. A day moves per invoice; longer periods
/// move once per calendar day, so days without sales stay flat.
List<double> homeTrend(HomePeriod period, DateTime now,
    Iterable<({DateTime date, double amount})> sales) {
  double running = 0;
  if (period == HomePeriod.day) {
    final sorted = sales.toList()..sort((a, b) => a.date.compareTo(b.date));
    return [0, for (final sale in sorted) running += sale.amount];
  }
  final first = period.start(now);
  final days = DateTime.utc(now.year, now.month, now.day)
          .difference(DateTime.utc(first.year, first.month, first.day))
          .inDays +
      1;
  final totals = List<double>.filled(days, 0);
  for (final sale in sales) {
    final index = DateTime.utc(sale.date.year, sale.date.month, sale.date.day)
        .difference(DateTime.utc(first.year, first.month, first.day))
        .inDays;
    if (index >= 0 && index < days) totals[index] += sale.amount;
  }
  return [0, for (final total in totals) running += total];
}

/// Segmented period choice. The selected pill slides to the tapped period.
class HomePeriodSwitch extends StatelessWidget {
  const HomePeriodSwitch(
      {super.key,
      required this.value,
      required this.onChanged,
      required this.foreground,
      required this.track,
      required this.pill,
      required this.selectedForeground});
  final HomePeriod value;
  final ValueChanged<HomePeriod> onChanged;
  final Color foreground, track, pill, selectedForeground;

  @override
  Widget build(BuildContext context) {
    final duration = ErpMotion.reduced(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
    const periods = HomePeriod.values;
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration:
          BoxDecoration(color: track, borderRadius: BorderRadius.circular(12)),
      child: Stack(children: [
        AnimatedAlign(
          duration: duration,
          curve: ErpMotion.easeOut,
          alignment: Alignment(value.index * 2 / (periods.length - 1) - 1, 0),
          child: FractionallySizedBox(
            widthFactor: 1 / periods.length,
            heightFactor: 1,
            child: DecoratedBox(
                key: const ValueKey('home-period-pill'),
                decoration: BoxDecoration(
                    color: pill, borderRadius: BorderRadius.circular(9))),
          ),
        ),
        Row(children: [
          for (final period in periods)
            Expanded(
              child: Semantics(
                button: true,
                selected: period == value,
                child: GestureDetector(
                  key: ValueKey('home-period-${period.name}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(period),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: AnimatedDefaultTextStyle(
                          duration: duration,
                          style: DefaultTextStyle.of(context).style.copyWith(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: period == value
                                  ? selectedForeground
                                  : foreground),
                          child: Text(period.label)),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

/// Draws itself from left to right once, then morphs whenever the values
/// change. It shows shape only; the amounts beside it are never interpolated.
class HomeSalesChart extends StatefulWidget {
  const HomeSalesChart(this.values, {super.key, this.dimmed = false});
  final List<double> values;

  /// The values still belong to the previous period.
  final bool dimmed;

  @override
  State<HomeSalesChart> createState() => _HomeSalesChartState();
}

class _HomeSalesChartState extends State<HomeSalesChart>
    with TickerProviderStateMixin {
  static const _samples = 61;
  late final _draw = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));
  late final _morph = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 420), value: 1);
  late List<double> _from = _shape(widget.values), _to = _from;

  /// Heights from 0 to 1 at evenly spaced points, so any two series can blend.
  static List<double> _shape(List<double> values) {
    final low = values.reduce(math.min), high = values.reduce(math.max);
    final span = high == low ? 1.0 : high - low;
    return [
      for (var i = 0; i < _samples; i++)
        () {
          final at = i * (values.length - 1) / (_samples - 1);
          final left = at.floor(), right = at.ceil();
          final value =
              values[left] + (values[right] - values[left]) * (at - left);
          return (value - low) / span;
        }()
    ];
  }

  double get _blend => const Cubic(.77, 0, .175, 1).transform(_morph.value);

  List<double> get _current => [
        for (var i = 0; i < _samples; i++)
          _from[i] + (_to[i] - _from[i]) * _blend
      ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ErpMotion.reduced(context)) {
      _draw.value = 1;
      _morph.value = 1;
    } else if (_draw.isDismissed) {
      _draw.forward();
    }
  }

  @override
  void didUpdateWidget(HomeSalesChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _shape(widget.values);
    if (List.generate(_samples, (i) => next[i] == _to[i]).every((e) => e)) {
      return;
    }
    // Start from what is on screen, so a quick second tap does not jump.
    _from = _current;
    _to = next;
    if (ErpMotion.reduced(context)) {
      _morph.value = 1;
    } else {
      _morph.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    _morph.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: widget.dimmed ? .35 : 1,
        duration: ErpMotion.reduced(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        child: AnimatedBuilder(
          animation: Listenable.merge([_draw, _morph]),
          builder: (_, __) => CustomPaint(
              size: const Size(115, 48),
              painter: _SalesLine(_current, _draw.value)),
        ),
      );
}

class _SalesLine extends CustomPainter {
  const _SalesLine(this.heights, this.progress);
  final List<double> heights;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const color = Color(0xFF50CFFF);
    final line =
        const Interval(0, .8, curve: Curves.easeInOutCubic).transform(progress);
    final fill =
        const Interval(.35, 1, curve: Curves.easeOut).transform(progress);
    final dot =
        const Interval(.75, 1, curve: ErpMotion.easeOut).transform(progress);
    Offset at(int i) => Offset(
        i * size.width / (heights.length - 1), size.height * (1 - heights[i]));
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < heights.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(
        -4, -6, size.width * line + (line == 1 ? 5 : 0), size.height + 6));
    canvas.drawPath(
        Path.from(path)
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height)
          ..close(),
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                color.withValues(alpha: .27 * fill),
                color.withValues(alpha: 0)
              ]).createShader(Offset.zero & size));
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke);
    canvas.restore();
    if (dot > 0) {
      final end = at(heights.length - 1);
      // A single ring marks the latest point, then leaves.
      if (dot < 1) {
        canvas.drawCircle(end, 4 + 7 * dot,
            Paint()..color = color.withValues(alpha: .4 * (1 - dot)));
      }
      canvas.drawCircle(end, 4 * (.5 + .5 * dot),
          Paint()..color = color.withValues(alpha: dot));
      canvas.drawCircle(end, 2 * (.5 + .5 * dot),
          Paint()..color = Colors.white.withValues(alpha: dot));
    }
  }

  @override
  bool shouldRepaint(_SalesLine oldDelegate) =>
      oldDelegate.heights != heights || oldDelegate.progress != progress;
}
