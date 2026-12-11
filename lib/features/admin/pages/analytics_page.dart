import 'package:flutter/material.dart';

import '../../../core/services/cloud_functions_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/widgets/app_loader.dart';
import '../services/admin_analytics_service.dart';
import '../widgets/charts.dart';
import '../widgets/dashboard_widgets.dart';

enum SalesRange { today, week, month }

extension on SalesRange {
  String get label => switch (this) {
    SalesRange.today => 'Today',
    SalesRange.week => 'Last 7 days',
    SalesRange.month => 'Last 30 days',
  };

  int get days => switch (this) {
    SalesRange.today => 1,
    SalesRange.week => 7,
    SalesRange.month => 30,
  };
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _orders(int count) => '$count order${count == 1 ? '' : 's'}';

String _hourLabel(int hour) {
  final h = hour % 12 == 0 ? 12 : hour % 12;
  return '$h${hour < 12 ? 'am' : 'pm'}';
}

/// Sales figures for the chosen period, calculated by the server.
class AnalyticsPage extends StatefulWidget {
  const AnalyticsPage({super.key, required this.service});

  final AdminAnalyticsService service;

  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage> {
  SalesRange _range = SalesRange.week;
  late Future<SalesSummary> _summary = _load();

  Future<SalesSummary> _load() {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final from = DateTime(
      tomorrow.year,
      tomorrow.month,
      tomorrow.day - _range.days,
    );
    return widget.service.load(from: from, to: tomorrow);
  }

  void _select(SalesRange range) {
    setState(() {
      _range = range;
      _summary = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 12,
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sales analytics',
                  style: TextStyle(
                    color: AppColors.dark,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.6,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Calculated by the server from every order. Cancelled '
                  'orders are excluded from revenue.',
                  style: TextStyle(color: dashboardMuted, fontSize: 14),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<SalesRange>(
                  key: const ValueKey('analytics-range'),
                  segments: [
                    for (final range in SalesRange.values)
                      ButtonSegment(value: range, label: Text(range.label)),
                  ],
                  selected: {_range},
                  showSelectedIcon: false,
                  onSelectionChanged: (selection) => _select(selection.first),
                  style: SegmentedButton.styleFrom(
                    selectedBackgroundColor: AppColors.dark,
                    selectedForegroundColor: Colors.white,
                    textStyle: const TextStyle(
                      fontFamily: AppTypography.fontFamily,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: () => _select(_range),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 18),
        FutureBuilder<SalesSummary>(
          future: _summary,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              final error = snapshot.error;
              return _Problem(
                message: error is CloudFunctionException
                    ? error.message
                    : 'Sales figures could not be loaded.',
                onRetry: () => _select(_range),
              );
            }
            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: AppLoader()),
              );
            }
            return _AnalyticsBody(summary: snapshot.data!, range: _range);
          },
        ),
      ],
    );
  }
}

class _AnalyticsBody extends StatelessWidget {
  const _AnalyticsBody({required this.summary, required this.range});

  final SalesSummary summary;
  final SalesRange range;

  @override
  Widget build(BuildContext context) {
    final cancelledPercent = (summary.cancellationRate * 100).round();
    final dayPoints = [
      for (final day in summary.byDay)
        ChartPoint(
          label: range == SalesRange.month
              ? '${day.day.day}'
              : _weekdays[day.day.weekday - 1],
          value: day.revenueCents / 100,
          tooltip:
              '${_weekdays[day.day.weekday - 1]} ${day.day.day} '
              '${_months[day.day.month - 1]} · '
              '${formatUsd(day.revenueCents / 100)} · '
              '${day.orders} order${day.orders == 1 ? '' : 's'}',
        ),
    ];
    final hourPoints = [
      for (var hour = 0; hour < 24; hour++)
        ChartPoint(
          label: _hourLabel(hour),
          value: summary.ordersByHour[hour].toDouble(),
          tooltip:
              '${_hourLabel(hour)}–${_hourLabel((hour + 1) % 24)} · '
              '${summary.ordersByHour[hour]} '
              'order${summary.ordersByHour[hour] == 1 ? '' : 's'}',
        ),
    ];
    final busiestHour = summary.ordersByHour.indexOf(
      summary.ordersByHour.reduce((a, b) => a > b ? a : b),
    );

    final revenueChart = DashboardPanel(
      title: 'Revenue by day',
      subtitle: summary.byDay.isEmpty
          ? null
          : 'Hover a bar for the day’s total and order count',
      child: range == SalesRange.today
          ? _SingleDay(summary: summary)
          : ColumnChart(
              key: const ValueKey('analytics-revenue-chart'),
              points: dayPoints,
              axisFormat: compactUsd,
              labelEvery: range == SalesRange.month ? 3 : 1,
              semanticsLabel:
                  'Revenue by day, ${range.label.toLowerCase()}, '
                  'total ${formatUsd(summary.revenueCents / 100)}',
            ),
    );
    final hoursChart = DashboardPanel(
      title: 'Orders by hour',
      subtitle: summary.orders == 0
          ? 'No orders in this period yet'
          : 'Busiest: ${_hourLabel(busiestHour)}–'
                '${_hourLabel((busiestHour + 1) % 24)}',
      child: ColumnChart(
        key: const ValueKey('analytics-hours-chart'),
        points: hourPoints,
        axisFormat: (value) => value.toStringAsFixed(0),
        integerTicks: true,
        labelEvery: 3,
        semanticsLabel: 'Orders by hour of day',
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatRow(
          children: [
            StatTile(
              icon: Icons.payments_outlined,
              label: 'Revenue',
              value: formatUsd(summary.revenueCents / 100),
              detail: summary.discountCents > 0
                  ? '${formatUsd(summary.discountCents / 100)} in coupons'
                  : 'No coupon discounts',
            ),
            StatTile(
              icon: Icons.receipt_long_outlined,
              label: 'Orders',
              value: '${summary.orders}',
              detail: range.label,
            ),
            StatTile(
              icon: Icons.shopping_basket_outlined,
              label: 'Average order',
              value: summary.orders == 0
                  ? '—'
                  : formatUsd(summary.averageOrderCents / 100),
              detail: 'Per order, after discounts',
            ),
            StatTile(
              icon: Icons.cancel_outlined,
              label: 'Cancelled',
              value: '${summary.cancelledOrders}',
              detail: '$cancelledPercent% of orders placed',
            ),
          ],
        ),
        const SizedBox(height: 14),
        _TwoUp(left: revenueChart, right: hoursChart),
        const SizedBox(height: 14),
        _TwoUp(
          left: DashboardPanel(
            title: 'Best sellers',
            subtitle: 'By revenue · hover for quantity sold',
            child: summary.topItems.isEmpty
                ? const _Empty('No items sold in this period yet')
                : RankedBars(
                    rows: [
                      for (final item in summary.topItems)
                        (
                          name: item.name,
                          value: item.revenueCents / 100,
                          tooltip:
                              '${item.name} · ${item.quantity} sold · '
                              '${formatUsd(item.revenueCents / 100)}',
                        ),
                    ],
                    format: formatUsd,
                  ),
          ),
          right: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DashboardPanel(
                title: 'Delivery vs pickup',
                subtitle: 'Share of revenue',
                child: SplitBar(
                  firstLabel: 'Delivery',
                  firstValue: summary.delivery.revenueCents.toDouble(),
                  firstDetail:
                      '${_orders(summary.delivery.orders)} · '
                      '${formatUsd(summary.delivery.revenueCents / 100)}',
                  secondLabel: 'Pickup',
                  secondValue: summary.pickup.revenueCents.toDouble(),
                  secondDetail:
                      '${_orders(summary.pickup.orders)} · '
                      '${formatUsd(summary.pickup.revenueCents / 100)}',
                ),
              ),
              const SizedBox(height: 14),
              DashboardPanel(
                title: 'Card vs cash',
                subtitle: 'Share of revenue',
                child: SplitBar(
                  firstLabel: 'Card',
                  firstValue: summary.card.revenueCents.toDouble(),
                  firstDetail:
                      '${_orders(summary.card.orders)} · '
                      '${formatUsd(summary.card.revenueCents / 100)}',
                  secondLabel: 'Cash',
                  secondValue: summary.cash.revenueCents.toDouble(),
                  secondDetail:
                      '${_orders(summary.cash.orders)} · '
                      '${formatUsd(summary.cash.revenueCents / 100)}',
                ),
              ),
              const SizedBox(height: 14),
              DashboardPanel(
                title: 'Coupons',
                child: summary.coupons.isEmpty
                    ? const _Empty('No coupons used in this period')
                    : Column(
                        children: [
                          for (final coupon in summary.coupons)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      coupon.code,
                                      style: const TextStyle(
                                        color: AppColors.dark,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${coupon.orders} '
                                    'order${coupon.orders == 1 ? '' : 's'}'
                                    ' · ${formatUsd(coupon.discountCents / 100)}'
                                    ' off',
                                    style: const TextStyle(
                                      color: dashboardMuted,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Two panels side by side on wide screens, stacked on narrow ones.
class _TwoUp extends StatelessWidget {
  const _TwoUp({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 900) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [left, const SizedBox(height: 14), right],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 14),
            Expanded(child: right),
          ],
        );
      },
    );
  }
}

class _SingleDay extends StatelessWidget {
  const _SingleDay({required this.summary});

  final SalesSummary summary;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 220,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatUsd(summary.revenueCents / 100),
              style: const TextStyle(
                color: AppColors.dark,
                fontSize: 40,
                fontWeight: FontWeight.w800,
                letterSpacing: -1,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'from ${summary.orders} order${summary.orders == 1 ? '' : 's'} '
              'today. Choose a longer range to compare days.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: dashboardMuted, fontSize: 13.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Text(
        message,
        style: const TextStyle(color: dashboardMuted, fontSize: 13.5),
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 60),
      child: Column(
        children: [
          const Icon(Icons.cloud_off_outlined, size: 40, color: dashboardMuted),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.dark, fontSize: 15),
          ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
