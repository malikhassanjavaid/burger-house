import 'dart:math' as math;

import '../../kitchen/services/kitchen_service.dart';

class LiveBestSeller {
  const LiveBestSeller({
    required this.menuItemId,
    required this.name,
    required this.quantity,
    required this.revenueCents,
  });

  final String? menuItemId;
  final String name;
  final int quantity;
  final int revenueCents;
}

/// Today's numbers, worked out from the live order stream so they move the
/// moment an order arrives or changes. Cancelled orders never count.
class LiveSales {
  const LiveSales({
    required this.revenueCents,
    required this.orders,
    required this.yesterdayCents,
    required this.averagePrepMinutes,
    required this.firstHour,
    required this.hourlyCents,
    required this.hourlyOrders,
    required this.bestSellers,
  });

  /// [limit] is how many orders the stream loads at most. When that cuts off
  /// part of yesterday, the comparison is left out rather than shown wrong.
  factory LiveSales.from(
    List<KitchenOrder> orders, {
    required DateTime now,
    required int limit,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final sameTimeYesterday = DateTime(
      now.year,
      now.month,
      now.day - 1,
      now.hour,
      now.minute,
      now.second,
    );
    final sold = orders.where((o) => o.status != OrderStatuses.cancelled);

    var revenue = 0;
    var count = 0;
    var before = 0;
    var prepMinutes = 0.0;
    var prepared = 0;
    final cents = List<int>.filled(24, 0);
    final counts = List<int>.filled(24, 0);
    final items = <String, LiveBestSeller>{};

    for (final order in sold) {
      // A just-placed order has no server time for a moment: it is "now".
      final placed = order.createdAt ?? now;
      if (placed.isBefore(today)) {
        if (!placed.isBefore(yesterday) && placed.isBefore(sameTimeYesterday)) {
          before += order.totalCents;
        }
        continue;
      }
      revenue += order.totalCents;
      count += 1;
      cents[placed.hour] += order.totalCents;
      counts[placed.hour] += 1;

      final started = order.prepStartedAt;
      final finished = order.prepFinishedAt;
      if (started != null && finished != null) {
        prepMinutes += finished.difference(started).inSeconds / 60;
        prepared += 1;
      }
      for (final item in order.items) {
        final key = item.menuItemId ?? item.name;
        final existing = items[key];
        items[key] = LiveBestSeller(
          menuItemId: item.menuItemId,
          name: item.name,
          quantity: (existing?.quantity ?? 0) + item.quantity,
          revenueCents: (existing?.revenueCents ?? 0) + item.totalCents,
        );
      }
    }

    // The kitchen opens at 11am; start earlier only if something sold earlier.
    final firstSale = counts.indexWhere((n) => n > 0);
    var first = math.min(11, now.hour);
    if (firstSale >= 0) first = math.min(first, firstSale);
    final last = math.max(now.hour, 1);
    // Early in the day, show the last few hours rather than a stub.
    first = math.max(0, math.min(first, last - 6));

    final oldest = orders.isEmpty ? null : orders.last.createdAt;
    final hasAllOfYesterday =
        orders.length < limit || (oldest != null && oldest.isBefore(yesterday));

    return LiveSales(
      revenueCents: revenue,
      orders: count,
      yesterdayCents: hasAllOfYesterday ? before : null,
      averagePrepMinutes: prepared == 0
          ? null
          : (prepMinutes / prepared).round(),
      firstHour: first,
      hourlyCents: cents.sublist(first, last + 1),
      hourlyOrders: counts.sublist(first, last + 1),
      bestSellers:
          (items.values.toList()..sort((a, b) {
                final byQuantity = b.quantity.compareTo(a.quantity);
                return byQuantity != 0
                    ? byQuantity
                    : b.revenueCents.compareTo(a.revenueCents);
              }))
              .take(5)
              .toList(),
    );
  }

  final int revenueCents;
  final int orders;

  /// Sales by this time yesterday, or null when not fully loaded.
  final int? yesterdayCents;

  /// From "Start preparing" until sent out or ready; null before the first.
  final int? averagePrepMinutes;

  /// The hour of the first entry in [hourlyCents], up to the current hour.
  final int firstHour;
  final List<int> hourlyCents;
  final List<int> hourlyOrders;
  final List<LiveBestSeller> bestSellers;
}
