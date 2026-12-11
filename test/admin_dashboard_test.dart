import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/core/theme/app_theme.dart';
import 'package:flutter_application_1/features/admin/admin_shell.dart';
import 'package:flutter_application_1/features/admin/pages/order_history_page.dart';
import 'package:flutter_application_1/features/admin/services/admin_analytics_service.dart';
import 'package:flutter_application_1/features/admin/widgets/charts.dart';
import 'package:flutter_application_1/features/kitchen/services/kitchen_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeKitchen extends KitchenService {
  _FakeKitchen(this.orders);

  final StreamController<List<KitchenOrder>> orders;
  final updates = <(String, String)>[];

  @override
  Stream<List<KitchenOrder>> watchOrders({int limit = 100}) => orders.stream;

  @override
  Future<void> updateStatus(String orderId, String status) async {
    updates.add((orderId, status));
  }
}

class _FakeAnalytics extends AdminAnalyticsService {
  final ranges = <(DateTime, DateTime)>[];

  @override
  Future<SalesSummary> load({
    required DateTime from,
    required DateTime to,
  }) async {
    ranges.add((from, to));
    return SalesSummary.fromMap({
      'revenueCents': 12550,
      'orders': 5,
      'averageOrderCents': 2510,
      'cancelledOrders': 1,
      'cancellationRate': 1 / 6,
      'discountCents': 300,
      'delivery': {'orders': 3, 'revenueCents': 9000},
      'pickup': {'orders': 2, 'revenueCents': 3550},
      'card': {'orders': 4, 'revenueCents': 11000},
      'cash': {'orders': 1, 'revenueCents': 1550},
      'byDay': [
        for (var i = 0; i < 7; i++)
          {'day': '2026-12-0${i + 1}', 'revenueCents': i * 1000, 'orders': i},
      ],
      'byHour': [
        for (var h = 0; h < 24; h++) {'hour': h, 'orders': h == 19 ? 4 : 0},
      ],
      'topItems': [
        {'name': 'Pepperoni Pizza', 'quantity': 3, 'revenueCents': 4947},
      ],
      'coupons': [
        {'code': 'HUNGRY10', 'orders': 2, 'discountCents': 300},
      ],
    });
  }
}

KitchenOrder _order(
  String id, {
  String status = 'placed',
  String name = 'Ayesha',
  DateTime? createdAt,
}) {
  return KitchenOrder.fromMap(id, {
    'orderNumber': 'HS-${id.toUpperCase()}',
    'status': status,
    'fulfillmentMethod': 'delivery',
    'createdAt': Timestamp.fromDate(createdAt ?? DateTime.now()),
    'receiverName': name,
    'phone': '+923001234567',
    'deliveryAddress': '42 Mall Road',
    'paymentMethod': 'cash_on_delivery',
    'paymentStatus': 'pending',
    'totalCents': 2824,
    'items': [
      {'name': 'Pepperoni Pizza', 'quantity': 1, 'size': 'Medium'},
    ],
  });
}

Future<void> _desktop(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1440, 900);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  testWidgets('live board sorts orders into columns and flags new ones', (
    tester,
  ) async {
    await _desktop(tester);
    final orders = StreamController<List<KitchenOrder>>.broadcast();
    addTearDown(orders.close);
    final kitchen = _FakeKitchen(orders);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AdminShell(
          user: null,
          kitchenService: kitchen,
          analyticsService: _FakeAnalytics(),
        ),
      ),
    );
    orders.add([
      _order('a'),
      _order('b', status: 'preparing'),
      _order('c', status: 'out_for_delivery'),
      _order('d', status: 'delivered'),
    ]);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('New'), findsWidgets);
    expect(find.text('Completed today'), findsOneWidget);
    expect(find.text('Revenue today'), findsOneWidget);
    // Four orders today, none cancelled: 4 × $28.24.
    expect(find.text('\$112.96'), findsOneWidget);
    expect(find.text('1 new'), findsOneWidget);

    // A new order arrives while the board is open.
    orders.add([
      _order('e'),
      _order('a'),
      _order('b', status: 'preparing'),
      _order('c', status: 'out_for_delivery'),
      _order('d', status: 'delivered'),
    ]);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('2 new'), findsOneWidget);
    expect(find.textContaining('New order HS-E'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey('kitchen-advance-a')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('kitchen-advance-a')));
    await tester.pump();
    expect(kitchen.updates, [('a', 'preparing')]);

    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('analytics shows server figures and reloads per range', (
    tester,
  ) async {
    await _desktop(tester);
    final analytics = _FakeAnalytics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AdminShell(
          user: null,
          kitchenService: _FakeKitchen(StreamController.broadcast()),
          analyticsService: analytics,
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('admin-nav-analytics')));
    await tester.pump();
    await tester.pump();

    expect(find.text('\$125.50'), findsOneWidget);
    expect(find.text('Pepperoni Pizza'), findsOneWidget);
    expect(find.text('HUNGRY10'), findsOneWidget);
    expect(find.text('Busiest: 7pm–8pm'), findsOneWidget);
    expect(find.byType(ColumnChart), findsNWidgets(2));
    expect(find.text('Delivery · 72%'), findsOneWidget);
    // Last 7 days = 7 local days ending tomorrow at midnight.
    final (from, to) = analytics.ranges.single;
    expect(to.difference(from).inDays, 7);

    await tester.tap(find.text('Last 30 days'));
    await tester.pump();
    await tester.pump();
    expect(analytics.ranges, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('order history searches and copies CSV', (tester) async {
    await _desktop(tester);
    final orders = StreamController<List<KitchenOrder>>.broadcast();
    addTearDown(orders.close);
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AdminShell(
          user: null,
          kitchenService: _FakeKitchen(orders),
          analyticsService: _FakeAnalytics(),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('admin-nav-history')));
    await tester.pump();
    orders.add([
      _order('a', name: 'Ayesha'),
      _order('b', name: 'Bilal', status: 'cancelled'),
    ]);
    await tester.pump();
    await tester.pump();

    expect(find.text('HS-A'), findsOneWidget);
    expect(find.text('HS-B'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('history-search')),
      'bilal',
    );
    await tester.pump();
    expect(find.text('HS-A'), findsNothing);
    expect(find.text('HS-B'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('history-export')));
    await tester.pump();
    expect(copied, contains('HS-B'));
    expect(copied, isNot(contains('HS-A')));

    await tester.pump(const Duration(seconds: 6));
  });

  test('CSV quotes commas and quotes', () {
    final csv = ordersToCsv([_order('x', name: 'Doe, "J"')]);
    expect(csv.split('\n').first, startsWith('Order,Placed,Status'));
    expect(csv, contains('"Doe, ""J"""'));
  });

  test('axis maximum rounds up to a clean number', () {
    expect(niceAxisMax(0), 1);
    expect(niceAxisMax(87), 100);
    expect(niceAxisMax(130), 200);
    expect(niceAxisMax(2100), 2500);
  });
}
