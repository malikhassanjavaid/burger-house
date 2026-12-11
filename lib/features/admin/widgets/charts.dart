import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// Chart colours. Single-series charts use the brand red; two-way splits pair
/// it with blue. The pair passes colour-blind separation checks.
abstract final class ChartColors {
  static const primary = Color(0xFFF23846);
  static const secondary = Color(0xFF3B6FD8);
  static const grid = Color(0xFFECEEF1);
  static const axisText = Color(0xFF6B7280);
  static const ink = AppColors.dark;
}

class ChartPoint {
  const ChartPoint({
    required this.label,
    required this.value,
    required this.tooltip,
  });

  /// Short axis label, e.g. "Mon" or "14".
  final String label;
  final double value;

  /// Full hover text, e.g. "Mon 8 Dec · $124.50 · 9 orders".
  final String tooltip;
}

/// Rounds [value] up to a clean axis maximum (1, 2, 2.5 or 5 × 10ⁿ).
double niceAxisMax(double value) {
  if (value <= 0) return 1;
  final magnitude = math.pow(10, (math.log(value) / math.ln10).floor());
  for (final step in const [1, 2, 2.5, 5, 10]) {
    final candidate = step * magnitude;
    if (candidate >= value) return candidate.toDouble();
  }
  return 10.0 * magnitude;
}

/// Vertical columns growing from one baseline, with a recessive grid,
/// four clean y-axis ticks and a hover tooltip per column.
class ColumnChart extends StatelessWidget {
  const ColumnChart({
    super.key,
    required this.points,
    required this.axisFormat,
    required this.semanticsLabel,
    this.color = ChartColors.primary,
    this.height = 220,
    this.labelEvery = 1,
    this.integerTicks = false,
  });

  final List<ChartPoint> points;
  final String Function(double value) axisFormat;
  final String semanticsLabel;
  final Color color;
  final double height;

  /// Show every n-th x-axis label so they never collide.
  final int labelEvery;

  /// For counts: every tick is a whole number.
  final bool integerTicks;

  static const _axisWidth = 52.0;
  static const _labelHeight = 22.0;

  /// Room above the plot so the top tick label is never clipped.
  static const _topPadding = 10.0;

  @override
  Widget build(BuildContext context) {
    final maxValue = points.fold<double>(0, (m, p) => math.max(m, p.value));
    const tickCount = 4;
    final axisMax = integerTicks
        ? math
              .max(tickCount, (maxValue / tickCount).ceil() * tickCount)
              .toDouble()
        : niceAxisMax(maxValue);

    return Semantics(
      label: semanticsLabel,
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final plotHeight = height - _labelHeight - _topPadding;
            final plotWidth = constraints.maxWidth - _axisWidth;
            final slot = points.isEmpty ? plotWidth : plotWidth / points.length;
            final barWidth = math.min(24.0, math.max(4.0, slot - 2));

            return Stack(
              children: [
                // Gridlines and y-axis labels.
                for (var i = 0; i <= tickCount; i++)
                  Positioned(
                    left: 0,
                    right: 0,
                    top:
                        _topPadding +
                        plotHeight -
                        plotHeight * i / tickCount -
                        .5,
                    child: Row(
                      children: [
                        SizedBox(
                          width: _axisWidth - 8,
                          child: Transform.translate(
                            offset: const Offset(0, -8),
                            child: Text(
                              axisFormat(axisMax * i / tickCount),
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                color: ChartColors.axisText,
                                fontSize: 11.5,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            height: 1,
                            color: i == 0
                                ? const Color(0xFFD9DCE1)
                                : ChartColors.grid,
                          ),
                        ),
                      ],
                    ),
                  ),
                // Columns.
                Positioned(
                  left: _axisWidth,
                  right: 0,
                  top: _topPadding,
                  height: plotHeight,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final point in points)
                        SizedBox(
                          width: slot,
                          height: plotHeight,
                          child: Tooltip(
                            message: point.tooltip,
                            waitDuration: Duration.zero,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: barWidth,
                                height: point.value <= 0
                                    ? 0
                                    : math.max(
                                        2,
                                        plotHeight * point.value / axisMax,
                                      ),
                                decoration: BoxDecoration(
                                  color: color,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // X-axis labels.
                Positioned(
                  left: _axisWidth,
                  right: 0,
                  bottom: 0,
                  height: _labelHeight - 4,
                  child: Row(
                    children: [
                      for (var i = 0; i < points.length; i++)
                        SizedBox(
                          width: slot,
                          child: i % labelEvery == 0
                              ? Text(
                                  points[i].label,
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.visible,
                                  softWrap: false,
                                  style: const TextStyle(
                                    color: ChartColors.axisText,
                                    fontSize: 11.5,
                                  ),
                                )
                              : null,
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Ranked horizontal bars with the name on the left and one value at the end.
class RankedBars extends StatelessWidget {
  const RankedBars({super.key, required this.rows, required this.format});

  final List<({String name, double value, String tooltip})> rows;
  final String Function(double value) format;

  @override
  Widget build(BuildContext context) {
    final maxValue = rows.fold<double>(0, (m, r) => math.max(m, r.value));
    return Column(
      children: [
        for (final row in rows)
          Tooltip(
            message: row.tooltip,
            waitDuration: Duration.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 170,
                    child: Text(
                      row.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: ChartColors.ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // The bar shrinks to make room for the value, so the label
                  // is never clipped.
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: maxValue <= 0
                            ? 0.01
                            : math.max(.01, row.value / maxValue),
                        child: Container(
                          height: 18,
                          decoration: const BoxDecoration(
                            color: ChartColors.primary,
                            borderRadius: BorderRadius.horizontal(
                              right: Radius.circular(4),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    format(row.value),
                    style: const TextStyle(
                      color: ChartColors.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A two-way part-to-whole bar (e.g. delivery vs pickup) with a legend that
/// carries names and values, so identity never relies on colour alone.
class SplitBar extends StatelessWidget {
  const SplitBar({
    super.key,
    required this.firstLabel,
    required this.firstValue,
    required this.firstDetail,
    required this.secondLabel,
    required this.secondValue,
    required this.secondDetail,
  });

  final String firstLabel;
  final double firstValue;
  final String firstDetail;
  final String secondLabel;
  final double secondValue;
  final String secondDetail;

  @override
  Widget build(BuildContext context) {
    final total = firstValue + secondValue;
    final firstShare = total <= 0 ? .5 : firstValue / total;
    String percent(double share) => '${(share * 100).round()}%';

    Widget legend(Color color, String label, String detail, double share) {
      return Expanded(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    total <= 0 ? label : '$label · ${percent(share)}',
                    style: const TextStyle(
                      color: ChartColors.ink,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    detail,
                    style: const TextStyle(
                      color: ChartColors.axisText,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Semantics(
      label:
          '$firstLabel ${percent(firstShare)}, '
          '$secondLabel ${percent(1 - firstShare)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 14,
              child: total <= 0
                  ? const ColoredBox(
                      color: ChartColors.grid,
                      child: SizedBox.expand(),
                    )
                  : Row(
                      children: [
                        if (firstValue > 0)
                          Expanded(
                            flex: (firstShare * 1000).round().clamp(1, 1000),
                            child: const ColoredBox(
                              color: ChartColors.primary,
                              child: SizedBox.expand(),
                            ),
                          ),
                        if (firstValue > 0 && secondValue > 0)
                          const SizedBox(width: 2),
                        if (secondValue > 0)
                          Expanded(
                            flex: ((1 - firstShare) * 1000).round().clamp(
                              1,
                              1000,
                            ),
                            child: const ColoredBox(
                              color: ChartColors.secondary,
                              child: SizedBox.expand(),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              legend(ChartColors.primary, firstLabel, firstDetail, firstShare),
              const SizedBox(width: 12),
              legend(
                ChartColors.secondary,
                secondLabel,
                secondDetail,
                1 - firstShare,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
