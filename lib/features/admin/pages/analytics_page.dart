import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/services/cloud_functions_client.dart';
import '../../../core/widgets/app_loader.dart';
import '../services/admin_analytics_service.dart';
import '../widgets/charts.dart';
import '../widgets/dashboard_widgets.dart';
import '../widgets/revenue_hero.dart';

enum SalesRange { today, week, month }

extension on SalesRange {
  String get label => switch (this) {
    SalesRange.today => 'Today',
    SalesRange.week => 'Last 7 days',
    SalesRange.month => 'Last 30 days',
  };

  String get comparison => switch (this) {
    SalesRange.today => 'this time yesterday',
    SalesRange.week => 'the 7 days before',
    SalesRange.month => 'the 30 days before',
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
    final from = DateTime(now.year, now.month, now.day - _range.days + 1);
    // Up to now, not midnight, so today is compared with the same part of
    // the earlier day. The spare minute allows for clock differences.
    return widget.service.load(
      from: from,
      to: now.add(const Duration(minutes: 1)),
    );
  }

  void _select(SalesRange range) {
    setState(() {
      _range = range;
      _summary = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final header = DashboardHeader(
      title: 'Sales analytics',
      subtitle: 'Cancelled orders are not counted',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DashboardSegments<SalesRange>(
            key: const ValueKey('analytics-range'),
            values: SalesRange.values,
            selected: _range,
            label: (range) => range.label,
            onSelect: _select,
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => _select(_range),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
    Widget content({required bool fill}) => FutureBuilder<SalesSummary>(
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
        return _AnalyticsBody(
          summary: snapshot.data!,
          range: _range,
          fill: fill,
        );
      },
    );
    return LayoutBuilder(
      builder: (context, constraints) => fitsOneScreen(constraints)
          ? Padding(
              padding: dashboardPagePadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 16),
                  Expanded(child: content(fill: true)),
                ],
              ),
            )
          : ListView(
              padding: dashboardPagePadding,
              children: [
                header,
                const SizedBox(height: 16),
                content(fill: false),
              ],
            ),
    );
  }
}

class _AnalyticsBody extends StatelessWidget {
  const _AnalyticsBody({
    required this.summary,
    required this.range,
    required this.fill,
  });

  final SalesSummary summary;
  final SalesRange range;

  /// Fills the height given instead of growing with its content.
  final bool fill;

  static String _split(SalesSplit split) =>
      '${countOf(split.orders, 'order')}, '
      '${usd(split.revenueCents / 100)}';

  List<ChartPoint> get _heroPoints {
    if (range != SalesRange.today) {
      return [
        for (final day in summary.byDay)
          ChartPoint(
            label: range == SalesRange.month
                ? '${day.day.day} ${_months[day.day.month - 1]}'
                : _weekdays[day.day.weekday - 1],
            value: day.revenueCents / 100,
            tooltip:
                '${_weekdays[day.day.weekday - 1]} ${day.day.day} '
                '${_months[day.day.month - 1]}\n'
                '${usd(day.revenueCents / 100)} from '
                '${countOf(day.orders, 'order')}',
          ),
      ];
    }
    // Today by the hour, from opening (or the first sale) until now.
    final last = math.max(DateTime.now().hour, 1);
    final sale = summary.ordersByHour.indexWhere((n) => n > 0);
    var first = sale >= 0 ? math.min(11, sale) : 11;
    first = math.max(0, math.min(first, last - 6));
    return [
      for (var hour = first; hour <= last; hour++)
        ChartPoint(
          label: hourLabel(hour),
          value: summary.revenueCentsByHour[hour] / 100,
          tooltip:
              '${hourLabel(hour)} to ${hourLabel(hour + 1)}\n'
              '${usd(summary.revenueCentsByHour[hour] / 100)} from '
              '${countOf(summary.ordersByHour[hour], 'order')}',
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final busiest = summary.ordersByHour.indexOf(
      summary.ordersByHour.reduce(math.max),
    );
    const gap = SizedBox(height: 14);
    Widget scrollable(Widget child) =>
        fill ? SingleChildScrollView(child: child) : child;

    final hours = DashboardPanel(
      title: 'Orders by hour',
      fill: fill,
      subtitle: summary.orders == 0
          ? 'No orders in this period yet'
          : 'Busiest from ${hourLabel(busiest)} to ${hourLabel(busiest + 1)}',
      child: LayoutBuilder(
        builder: (context, constraints) => ColumnChart(
          height: fill ? constraints.maxHeight : 220,
          key: const ValueKey('analytics-hours-chart'),
          points: [
            for (var hour = 0; hour < 24; hour++)
              ChartPoint(
                label: hourLabel(hour),
                value: summary.ordersByHour[hour].toDouble(),
                tooltip:
                    '${hourLabel(hour)} to ${hourLabel(hour + 1)}: '
                    '${countOf(summary.ordersByHour[hour], 'order')}',
              ),
          ],
          axisFormat: (value) => value.toStringAsFixed(0),
          integerTicks: true,
          labelEvery: 3,
          semanticsLabel: 'Orders by hour of day',
        ),
      ),
    );
    final sellers = DashboardPanel(
      title: 'Best sellers',
      fill: fill,
      trailing: const Text(
        'by revenue',
        style: TextStyle(color: DashboardColors.muted, fontSize: 13.5),
      ),
      child: summary.topItems.isEmpty
          ? const DashboardEmpty('No items sold in this period yet.')
          : scrollable(
              BestSellers(
                items: [
                  for (final item in summary.topItems)
                    (
                      id: null,
                      name: item.name,
                      value: item.revenueCents,
                      label: usd(item.revenueCents / 100),
                      tooltip: '${item.quantity} sold',
                    ),
                ],
              ),
            ),
    );
    final types = DashboardPanel(
      title: 'Delivery and pickup',
      child: SplitBar(
        firstLabel: 'Delivery',
        firstValue: summary.delivery.revenueCents.toDouble(),
        firstDetail: _split(summary.delivery),
        secondLabel: 'Pickup',
        secondValue: summary.pickup.revenueCents.toDouble(),
        secondDetail: _split(summary.pickup),
      ),
    );
    final payments = DashboardPanel(
      title: 'Card and cash',
      child: SplitBar(
        firstLabel: 'Card',
        firstValue: summary.card.revenueCents.toDouble(),
        firstDetail: _split(summary.card),
        secondLabel: 'Cash',
        secondValue: summary.cash.revenueCents.toDouble(),
        secondDetail: _split(summary.cash),
      ),
    );
    final coupons = DashboardPanel(
      title: 'Coupons',
      fill: fill,
      gap: 10,
      child: summary.coupons.isEmpty
          ? const DashboardEmpty('No coupons used in this period.')
          : scrollable(
              Column(
                children: [
                  for (final coupon in summary.coupons)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              coupon.code,
                              style: const TextStyle(
                                color: DashboardColors.ink,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            '${countOf(coupon.orders, 'order')}, '
                            '${usd(coupon.discountCents / 100)} off',
                            style: const TextStyle(
                              color: DashboardColors.muted,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
    );

    final hero = RevenueHero(
      title: 'Revenue, ${range.label.toLowerCase()}',
      revenueCents: summary.revenueCents,
      previousCents: summary.previousCents,
      comparison: range.comparison,
      note: 'No earlier sales to compare with',
      stats: [
        ('${summary.orders}', summary.orders == 1 ? 'order' : 'orders'),
        (
          summary.orders == 0 ? '–' : usd(summary.averageOrderCents / 100),
          'average',
        ),
        ('${summary.cancelledOrders}', 'cancelled'),
      ],
      points: _heroPoints,
      chartLabel:
          'Revenue, ${range.label.toLowerCase()}, total '
          '${usd(summary.revenueCents / 100)}',
    );

    if (fill) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          hero,
          gap,
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 6, child: hours),
                const SizedBox(width: 14),
                Expanded(flex: 5, child: sellers),
                const SizedBox(width: 14),
                Expanded(
                  flex: 5,
                  child: CustomScrollView(
                    slivers: [
                      SliverList.list(children: [types, gap, payments, gap]),
                      SliverFillRemaining(hasScrollBody: false, child: coupons),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        hero,
        gap,
        DashboardColumns(
          left: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [hours, gap, types, gap, payments],
          ),
          right: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [sellers, gap, coupons],
          ),
        ),
      ],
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
          const Icon(
            Icons.cloud_off_outlined,
            size: 40,
            color: DashboardColors.muted,
          ),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: DashboardColors.ink, fontSize: 15),
          ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
