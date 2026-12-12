import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_application_1/features/admin/services/live_sales.dart';
import 'package:flutter_application_1/features/kitchen/services/kitchen_service.dart';
import 'package:flutter_test/flutter_test.dart';

KitchenOrder _order(
  DateTime at, {
  int cents = 1000,
  String status = 'placed',
  int quantity = 1,
  String item = 'Classic Smash',
  DateTime? started,
  DateTime? finished,
}) => KitchenOrder.fromMap('${at.microsecondsSinceEpoch}', {
  'status': status,
  'createdAt': Timestamp.fromDate(at),
  'totalCents': cents,
  'statusHistory': {
    if (started != null) 'preparing': Timestamp.fromDate(started),
    if (finished != null) 'out_for_delivery': Timestamp.fromDate(finished),
  },
  'items': [
    {'name': item, 'quantity': quantity, 'totalPriceCents': cents},
  ],
});

void main() {
  final now = DateTime(2026, 12, 12, 18, 42);

  test('counts today only, without cancelled orders', () {
    final sales = LiveSales.from(
      [
        _order(DateTime(2026, 12, 12, 18, 5), cents: 2500, quantity: 2),
        _order(DateTime(2026, 12, 12, 13), cents: 1500, item: 'Cola'),
        _order(DateTime(2026, 12, 12, 12), status: 'cancelled'),
        _order(DateTime(2026, 12, 11, 17), cents: 3000),
        // Later than this time yesterday, so not part of the comparison.
        _order(DateTime(2026, 12, 11, 20), cents: 9000),
      ],
      now: now,
      limit: 300,
    );
    expect(sales.revenueCents, 4000);
    expect(sales.orders, 2);
    expect(sales.yesterdayCents, 3000);
    expect(sales.firstHour, 11);
    expect(sales.hourlyCents, [0, 0, 1500, 0, 0, 0, 0, 2500]);
    expect(sales.bestSellers.first.name, 'Classic Smash');
    expect(sales.bestSellers.first.quantity, 2);
  });

  test('averages the time from starting to sending out', () {
    final placed = DateTime(2026, 12, 12, 17);
    final sales = LiveSales.from(
      [
        _order(
          placed,
          started: placed,
          finished: placed.add(const Duration(minutes: 12)),
        ),
        _order(
          placed.add(const Duration(minutes: 1)),
          started: placed,
          finished: placed.add(const Duration(minutes: 20)),
        ),
        _order(placed.add(const Duration(minutes: 2)), started: placed),
      ],
      now: now,
      limit: 300,
    );
    expect(sales.averagePrepMinutes, 16);
  });

  test('leaves the comparison out when yesterday is cut off', () {
    final sales = LiveSales.from(
      [_order(DateTime(2026, 12, 12, 12)), _order(DateTime(2026, 12, 11, 17))],
      now: now,
      limit: 2,
    );
    expect(sales.yesterdayCents, isNull);
  });

  test('shows the last few hours early in the day', () {
    final sales = LiveSales.from(
      const [],
      now: DateTime(2026, 12, 12, 9, 50),
      limit: 300,
    );
    expect(sales.firstHour, 3);
    expect(sales.hourlyCents, hasLength(7));
  });

  test('works just after midnight with no orders', () {
    final sales = LiveSales.from(
      const [],
      now: DateTime(2026, 12, 12, 0, 5),
      limit: 300,
    );
    expect(sales.revenueCents, 0);
    expect(sales.averagePrepMinutes, isNull);
    expect(sales.hourlyCents.length, greaterThanOrEqualTo(2));
  });
}
