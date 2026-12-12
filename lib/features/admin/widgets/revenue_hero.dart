import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import 'charts.dart';
import 'dashboard_widgets.dart';

/// The red banner at the top of the dashboard: the revenue headline, how it
/// compares, three supporting numbers and the sales curve.
class RevenueHero extends StatelessWidget {
  const RevenueHero({
    super.key,
    required this.title,
    required this.revenueCents,
    required this.stats,
    required this.points,
    required this.chartLabel,
    this.previousCents,
    this.comparison = '',
    this.note,
  });

  final String title;
  final int revenueCents;

  /// Revenue to compare with; null hides the comparison.
  final int? previousCents;

  /// Completes "12% more than …", e.g. "this time yesterday".
  final String comparison;

  /// Shown instead when there is nothing to compare with.
  final String? note;
  final List<(String value, String label)> stats;
  final List<ChartPoint> points;
  final String chartLabel;

  @override
  Widget build(BuildContext context) {
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            usd(revenueCents / 100),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 52,
              height: 1.1,
              fontWeight: FontWeight.w700,
              letterSpacing: -2.3,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 6),
        _Comparison(
          current: revenueCents,
          previous: previousCents,
          comparison: comparison,
          note: note,
        ),
        const SizedBox(height: 14),
        Container(height: 1, color: const Color(0xFFE8606E)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 34,
          runSpacing: 14,
          children: [
            for (final (value, label) in stats)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.5,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  ),
                ],
              ),
          ],
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(30, 20, 24, 18),
      decoration: BoxDecoration(
        color: DashboardColors.red,
        borderRadius: BorderRadius.circular(22),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final chart = SalesAreaChart(
            points: points,
            semanticsLabel: chartLabel,
          );
          if (constraints.maxWidth < 820) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [summary, const SizedBox(height: 26), chart],
            );
          }
          return Row(
            children: [
              SizedBox(width: constraints.maxWidth * .32, child: summary),
              const SizedBox(width: 40),
              Expanded(child: chart),
            ],
          );
        },
      ),
    );
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison({
    required this.current,
    required this.previous,
    required this.comparison,
    required this.note,
  });

  final int current;
  final int? previous;
  final String comparison;
  final String? note;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(color: Colors.white, fontSize: 14.5, height: 1.35);
    final before = previous;
    if (before == null || before == 0) return Text(note ?? '', style: style);
    final percent = ((current - before) / before * 100).round();
    if (percent == 0) {
      return Text('About the same as $comparison', style: style);
    }
    final up = percent > 0;
    return Row(
      children: [
        Icon(
          up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
          size: 20,
          color: DashboardColors.yellow,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${percent.abs()}%',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: ' ${up ? 'more' : 'less'} than $comparison'),
              ],
            ),
            style: style,
          ),
        ),
      ],
    );
  }
}

/// Yellow sales line over a deeper red area, with a hover readout.
class SalesAreaChart extends StatefulWidget {
  const SalesAreaChart({
    super.key,
    required this.points,
    required this.semanticsLabel,
    this.height = 182,
  });

  final List<ChartPoint> points;
  final String semanticsLabel;
  final double height;

  @override
  State<SalesAreaChart> createState() => _SalesAreaChartState();
}

class _SalesAreaChartState extends State<SalesAreaChart> {
  static const _left = 48.0;
  static const _right = 26.0;
  static const _top = 28.0;
  static const _bottom = 26.0;

  int? _hovered;

  @override
  void didUpdateWidget(SalesAreaChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((_hovered ?? 0) >= widget.points.length) _hovered = null;
  }

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    if (points.length < 2) return SizedBox(height: widget.height);
    final highest = points.fold<double>(0, (m, p) => math.max(m, p.value));
    // A round scale instead of cents while nothing has sold yet.
    final max = highest == 0 ? 100.0 : niceAxisMax(highest);

    return Semantics(
      label: widget.semanticsLabel,
      child: SizedBox(
        height: widget.height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final plotWidth = math.max(1.0, width - _left - _right);
            final plotHeight = widget.height - _top - _bottom;
            final step = plotWidth / (points.length - 1);
            Offset at(int i) => Offset(
              _left + step * i,
              _top + plotHeight * (1 - points[i].value / max),
            );
            final hovered = _hovered;

            return MouseRegion(
              onHover: (event) {
                final index = ((event.localPosition.dx - _left) / step)
                    .round()
                    .clamp(0, points.length - 1);
                if (index != _hovered) setState(() => _hovered = index);
              },
              onExit: (_) => setState(() => _hovered = null),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _AreaPainter(
                        offsets: [
                          for (var i = 0; i < points.length; i++) at(i),
                        ],
                        labels: [for (final p in points) p.label],
                        max: max,
                        hovered: hovered,
                        plot: Rect.fromLTWH(_left, _top, plotWidth, plotHeight),
                        // Room for roughly one label every 46 px.
                        labelEvery: math.max(1, (46 / step).ceil()),
                        endLabel: hovered == null && points.last.value > 0
                            ? compactUsd(points.last.value.round())
                            : null,
                      ),
                    ),
                  ),
                  if (hovered != null)
                    Positioned(
                      left: (at(hovered).dx - 90).clamp(
                        0.0,
                        math.max(0.0, width - 180),
                      ),
                      top: at(hovered).dy > 70
                          ? at(hovered).dy - 52
                          : at(hovered).dy + 16,
                      width: 180,
                      child: IgnorePointer(
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: DashboardColors.ink,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              points[hovered].tooltip,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AreaPainter extends CustomPainter {
  _AreaPainter({
    required this.offsets,
    required this.labels,
    required this.max,
    required this.plot,
    required this.labelEvery,
    required this.hovered,
    required this.endLabel,
  });

  final List<Offset> offsets;
  final List<String> labels;
  final double max;
  final Rect plot;
  final int labelEvery;
  final int? hovered;
  final String? endLabel;

  void _text(
    Canvas canvas,
    String text,
    Offset anchor, {
    double align = .5,
    double size = 12,
    FontWeight weight = FontWeight.w400,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: AppTypography.fontFamily,
          color: Colors.white,
          fontSize: size,
          fontWeight: weight,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      anchor - Offset(painter.width * align, painter.height / 2),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = DashboardColors.redLine
      ..strokeWidth = 1;
    for (final share in const [0.0, .5, 1.0]) {
      final y = plot.bottom - plot.height * share;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      _text(
        canvas,
        compactUsd(max * share),
        Offset(plot.left - 10, y),
        align: 1,
      );
    }

    final line = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (final point in offsets.skip(1)) {
      line.lineTo(point.dx, point.dy);
    }
    final area = Path.from(line)
      ..lineTo(offsets.last.dx, plot.bottom)
      ..lineTo(offsets.first.dx, plot.bottom)
      ..close();
    canvas.drawPath(area, Paint()..color = DashboardColors.redArea);

    for (var i = 0; i < labels.length; i += labelEvery) {
      _text(canvas, labels[i], Offset(offsets[i].dx, plot.bottom + 16));
    }

    final marked = hovered;
    if (marked != null) {
      canvas.drawLine(
        Offset(offsets[marked].dx, plot.top),
        Offset(offsets[marked].dx, plot.bottom),
        Paint()
          ..color = const Color(0xFFF0A0A9)
          ..strokeWidth = 1,
      );
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = DashboardColors.yellow
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    final dot = offsets[marked ?? offsets.length - 1];
    canvas.drawCircle(dot, 7, Paint()..color = DashboardColors.red);
    canvas.drawCircle(dot, 5, Paint()..color = DashboardColors.yellow);
    final falling =
        offsets.length > 1 && offsets[offsets.length - 2].dy < dot.dy - 10;
    if (endLabel != null) {
      _text(
        canvas,
        endLabel!,
        // Below the dot when the line comes down into it, so they never cross.
        dot + Offset(0, falling && dot.dy + 28 < plot.bottom ? 19 : -17),
        size: 13.5,
        weight: FontWeight.w700,
      );
    }
  }

  @override
  bool shouldRepaint(_AreaPainter old) => true;
}
