import '../../../core/services/cloud_functions_client.dart';

class SalesSplit {
  const SalesSplit({required this.orders, required this.revenueCents});

  factory SalesSplit.fromMap(Object? raw) {
    final map = raw is Map ? raw : const {};
    return SalesSplit(
      orders: (map['orders'] as num?)?.toInt() ?? 0,
      revenueCents: (map['revenueCents'] as num?)?.toInt() ?? 0,
    );
  }

  final int orders;
  final int revenueCents;
}

class DaySales {
  const DaySales(this.day, this.revenueCents, this.orders);

  /// Local calendar day.
  final DateTime day;
  final int revenueCents;
  final int orders;
}

class TopItem {
  const TopItem(this.name, this.quantity, this.revenueCents);

  final String name;
  final int quantity;
  final int revenueCents;
}

class CouponUse {
  const CouponUse(this.code, this.orders, this.discountCents);

  final String code;
  final int orders;
  final int discountCents;
}

/// Sales figures for a date range, calculated by the server.
class SalesSummary {
  const SalesSummary({
    required this.revenueCents,
    required this.orders,
    required this.averageOrderCents,
    required this.cancelledOrders,
    required this.cancellationRate,
    required this.discountCents,
    required this.delivery,
    required this.pickup,
    required this.card,
    required this.cash,
    required this.byDay,
    required this.ordersByHour,
    required this.revenueCentsByHour,
    required this.topItems,
    required this.coupons,
    this.previousCents,
  });

  factory SalesSummary.fromMap(Map<String, dynamic> map) {
    int intOf(String key) => (map[key] as num?)?.toInt() ?? 0;
    List<Map> listOf(String key) =>
        ((map[key] as List?) ?? const []).whereType<Map>().toList();

    final hours = List<int>.filled(24, 0);
    final hourCents = List<int>.filled(24, 0);
    for (final entry in listOf('byHour')) {
      final hour = (entry['hour'] as num?)?.toInt() ?? -1;
      if (hour >= 0 && hour < 24) {
        hours[hour] = (entry['orders'] as num?)?.toInt() ?? 0;
        hourCents[hour] = (entry['revenueCents'] as num?)?.toInt() ?? 0;
      }
    }

    final previous = map['previous'];
    return SalesSummary(
      previousCents: previous is Map
          ? (previous['revenueCents'] as num?)?.toInt()
          : null,
      revenueCents: intOf('revenueCents'),
      orders: intOf('orders'),
      averageOrderCents: intOf('averageOrderCents'),
      cancelledOrders: intOf('cancelledOrders'),
      cancellationRate: (map['cancellationRate'] as num?)?.toDouble() ?? 0,
      discountCents: intOf('discountCents'),
      delivery: SalesSplit.fromMap(map['delivery']),
      pickup: SalesSplit.fromMap(map['pickup']),
      card: SalesSplit.fromMap(map['card']),
      cash: SalesSplit.fromMap(map['cash']),
      byDay: [
        for (final entry in listOf('byDay'))
          DaySales(
            DateTime.parse(entry['day'] as String),
            (entry['revenueCents'] as num?)?.toInt() ?? 0,
            (entry['orders'] as num?)?.toInt() ?? 0,
          ),
      ],
      ordersByHour: hours,
      revenueCentsByHour: hourCents,
      topItems: [
        for (final entry in listOf('topItems'))
          TopItem(
            (entry['name'] as String?) ?? 'Item',
            (entry['quantity'] as num?)?.toInt() ?? 0,
            (entry['revenueCents'] as num?)?.toInt() ?? 0,
          ),
      ],
      coupons: [
        for (final entry in listOf('coupons'))
          CouponUse(
            (entry['code'] as String?) ?? '',
            (entry['orders'] as num?)?.toInt() ?? 0,
            (entry['discountCents'] as num?)?.toInt() ?? 0,
          ),
      ],
    );
  }

  final int revenueCents;
  final int orders;
  final int averageOrderCents;
  final int cancelledOrders;
  final double cancellationRate;
  final int discountCents;
  final SalesSplit delivery;
  final SalesSplit pickup;
  final SalesSplit card;
  final SalesSplit cash;
  final List<DaySales> byDay;
  final List<int> ordersByHour;
  final List<int> revenueCentsByHour;

  /// Revenue of the equally long period just before this one.
  final int? previousCents;
  final List<TopItem> topItems;
  final List<CouponUse> coupons;
}

class AdminAnalyticsService {
  AdminAnalyticsService({CloudFunctionsClient? functions})
    : _functions = functions ?? CloudFunctionsClient();

  final CloudFunctionsClient _functions;

  /// Sales from [from] (inclusive) to [to] (exclusive), bucketed by the
  /// manager's local days and hours.
  Future<SalesSummary> load({
    required DateTime from,
    required DateTime to,
  }) async {
    final data = await _functions.call('salesSummary', {
      'fromMs': from.millisecondsSinceEpoch,
      'toMs': to.millisecondsSinceEpoch,
      'timezoneOffsetMinutes': from.timeZoneOffset.inMinutes,
    });
    return SalesSummary.fromMap(data);
  }
}
