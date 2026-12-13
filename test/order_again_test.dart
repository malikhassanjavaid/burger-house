import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/src/pigeon/mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/theme/app_theme.dart';
import 'package:flutter_application_1/features/home/models/fulfillment_method.dart';
import 'package:flutter_application_1/features/home/screens/cart_screen.dart';
import 'package:flutter_application_1/features/home/screens/home_screen.dart';
import 'package:flutter_application_1/features/home/screens/profile_orders_screen.dart';
import 'package:flutter_application_1/features/home/services/menu_availability.dart';
import 'package:flutter_application_1/features/home/services/order_again.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupFirebaseCoreMocks();
  setUpAll(Firebase.initializeApp);

  test('a past order comes back with the same choices at menu prices', () {
    final again = OrderAgain.fromOrder({
      'fulfillmentMethod': 'pickup',
      'items': [
        {
          'menuItemId': 'cheese-pizza',
          'name': 'Classic Cheese Pizza',
          'quantity': 2,
          'size': 'Medium',
          // A price from the past, and a topping that has left the menu.
          'unitPrice': 1.0,
          'addOns': ['Cheese Stuffed crust', 'Fresh Mushrooms', 'Pineapple'],
          'instructions': ' Well done ',
        },
        {'menuItemId': 'fries', 'quantity': 1, 'size': 'Bucket'},
      ],
    });

    expect(again.fulfillmentMethod, FulfillmentMethod.pickup);
    expect(again.unavailable, isEmpty);
    final [pizza, fries] = again.items;
    expect(pizza.quantity, 2);
    expect(pizza.size, 'Medium');
    expect(pizza.addOns, ['Cheese Stuffed crust', 'Fresh Mushrooms']);
    expect(pizza.unitPrice, 19.24);
    expect(pizza.instructions, 'Well done');
    expect(fries.size, 'Regular');
  });

  test('sold out and removed items are left out and named', () {
    final again = OrderAgain.fromOrder(
      {
        'items': [
          {'menuItemId': 'cola', 'name': 'Classic Cola', 'quantity': 1},
          {'name': 'Old Special', 'quantity': 1},
          {'menuItemId': 'fries', 'quantity': 3},
        ],
      },
      soldOut: {'cola'},
    );
    expect(again.unavailable, ['Classic Cola', 'Old Special']);
    expect(again.items.single.menuItem.id, 'fries');
    expect(again.items.single.quantity, 3);
    expect(again.fulfillmentMethod, FulfillmentMethod.delivery);

    expect(OrderAgain.fromOrder(const {}).items, isEmpty);
  });

  testWidgets('Order again asks the home screen for that order', (
    tester,
  ) async {
    const order = {'items': <Object>[]};
    final asked = expectLater(OrderAgain.requests, emits(same(order)));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: OrderAgainButton(order: order)),
      ),
    );
    await tester.tap(find.text('Order again'));
    await asked;
  });

  testWidgets('a past order opens in the cart from the orders page', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => MenuAvailability.soldOut.value = const {});
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        navigatorKey: navigator,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(.8)),
          child: child!,
        ),
        home: HomeScreen(hasOrderHistoryLoader: () async => true),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    MenuAvailability.soldOut.value = {'cola'};

    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileOrdersScreen(
          orders: Stream.value({
            'order1': {
              'status': 'delivered',
              'total': 20,
              'items': [
                {
                  'menuItemId': 'firehouse',
                  'name': 'Firehouse Burger',
                  'quantity': 2,
                  'size': 'Double',
                },
                {
                  'menuItemId': 'cola',
                  'name': 'Classic Cola',
                  'quantity': 1,
                  'size': 'Regular',
                },
              ],
            },
          }),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Order again'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final cart = tester.widget<CartScreen>(find.byType(CartScreen));
    expect(cart.items.single.menuItem.id, 'firehouse');
    expect(cart.items.single.quantity, 2);
    expect(cart.items.single.size, 'Double');
    expect(find.byType(ProfileOrdersScreen), findsNothing);
    expect(
      find.text(
        'Classic Cola is not available right now. The rest is in your cart.',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 6));
  });
}
