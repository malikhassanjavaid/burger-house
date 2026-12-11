import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/theme/app_theme.dart';
import 'package:flutter_application_1/features/home/models/fulfillment_method.dart';
import 'package:flutter_application_1/features/home/screens/order_confirmation_screen.dart';
import 'package:flutter_application_1/features/home/services/order_service.dart';
import 'package:flutter_application_1/features/home/widgets/profile_tab.dart';
import 'package:flutter_application_1/features/kitchen/screens/kitchen_screen.dart';
import 'package:flutter_application_1/features/kitchen/services/kitchen_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeKitchenService extends KitchenService {
  _FakeKitchenService(this.orders);

  final StreamController<List<KitchenOrder>> orders;
  final updates = <(String, String)>[];

  @override
  Stream<List<KitchenOrder>> watchOrders({int limit = 100}) => orders.stream;

  @override
  Future<void> updateStatus(String orderId, String status) async {
    updates.add((orderId, status));
  }
}

KitchenOrder _order({
  String id = 'order-1',
  String status = 'placed',
  bool pickup = false,
  String paymentMethod = 'cash_on_delivery',
}) {
  return KitchenOrder.fromMap(id, {
    'orderNumber': 'HS-${id.toUpperCase()}',
    'status': status,
    'fulfillmentMethod': pickup ? 'pickup' : 'delivery',
    'receiverName': 'Ayesha',
    'phone': '+923001234567',
    'deliveryAddress': '42 Mall Road, Lahore',
    'paymentMethod': paymentMethod,
    'paymentStatus': paymentMethod == 'card_payment' ? 'paid' : 'pending',
    'totalCents': 2824,
    'items': [
      {
        'name': 'Pepperoni Pizza',
        'quantity': 1,
        'size': 'Medium',
        'addOns': ['Pan crust'],
      },
    ],
  });
}

Future<void> _phone(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  test('status steps follow delivery and pickup flows', () {
    expect(OrderStatuses.next('placed', isPickup: false), 'preparing');
    expect(
      OrderStatuses.next('preparing', isPickup: false),
      'out_for_delivery',
    );
    expect(OrderStatuses.next('preparing', isPickup: true), 'ready_for_pickup');
    expect(OrderStatuses.next('ready_for_pickup', isPickup: true), 'collected');
    expect(OrderStatuses.next('delivered', isPickup: false), isNull);
  });

  testWidgets('kitchen shows active orders and moves one to the next step', (
    tester,
  ) async {
    await _phone(tester);
    final orders = StreamController<List<KitchenOrder>>();
    addTearDown(orders.close);
    final service = _FakeKitchenService(orders);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: KitchenScreen(service: service),
      ),
    );
    orders.add([_order(), _order(id: 'done', status: 'delivered')]);
    await tester.pump();

    expect(find.text('Active (1)'), findsOneWidget);
    expect(find.text('HS-ORDER-1'), findsOneWidget);
    expect(find.text('HS-DONE'), findsNothing);
    expect(find.text('Cash · collect \$28.24'), findsOneWidget);
    expect(find.text('Start preparing'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('kitchen-advance-order-1')));
    await tester.pump();
    expect(service.updates, [('order-1', 'preparing')]);

    // The live stream moves the card on.
    orders.add([_order(status: 'preparing')]);
    await tester.pump();
    expect(find.text('Send out for delivery'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('kitchen-tab-completed')));
    await tester.pump();
    expect(find.text('No completed orders yet'), findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelling a paid card order asks before refunding', (
    tester,
  ) async {
    await _phone(tester);
    final orders = StreamController<List<KitchenOrder>>();
    addTearDown(orders.close);
    final service = _FakeKitchenService(orders);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: KitchenScreen(service: service),
      ),
    );
    orders.add([_order(paymentMethod: 'card_payment', pickup: true)]);
    await tester.pump();

    expect(find.text('Card · paid \$28.24'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kitchen-cancel-order-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('refunded \$28.24'), findsOneWidget);

    await tester.tap(find.text('Keep order'));
    await tester.pumpAndSettle();
    expect(service.updates, isEmpty);

    await tester.tap(find.byKey(const ValueKey('kitchen-cancel-order-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel and refund'));
    await tester.pump();
    expect(service.updates, [('order-1', 'cancelled')]);

    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('confirmation tracker follows the live order status', (
    tester,
  ) async {
    await _phone(tester);
    final status = StreamController<String?>();
    addTearDown(status.close);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: OrderConfirmationScreen(
          order: const PlacedOrder(
            id: 'order-1',
            orderNumber: 'HS-ORDER-1',
            etaMinMinutes: 30,
            etaMaxMinutes: 40,
            deliveryAddress: '42 Mall Road',
            total: 28.24,
            fulfillmentMethod: FulfillmentMethod.delivery,
          ),
          statusStream: status.stream,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Placed'), findsOneWidget);
    expect(find.text('Next'), findsNWidgets(2));

    status.add('preparing');
    await tester.pump();
    await tester.pump();
    expect(find.text('Now'), findsOneWidget);

    status.add('delivered');
    await tester.pump();
    await tester.pump();
    expect(find.text('Delivered'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
  });

  testWidgets('kitchen entry only appears for staff', (tester) async {
    Widget profile({VoidCallback? onKitchen}) => MaterialApp(
      home: Scaffold(
        body: ProfileTab(
          onDetails: () {},
          onAddress: () {},
          onOrders: () {},
          onPrivacy: () {},
          onKitchen: onKitchen,
        ),
      ),
    );

    await tester.pumpWidget(profile());
    expect(find.text('KITCHEN DASHBOARD'), findsNothing);

    var opened = false;
    await tester.pumpWidget(profile(onKitchen: () => opened = true));
    await tester.tap(find.text('KITCHEN DASHBOARD'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(opened, isTrue);
  });
}
