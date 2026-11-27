import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/src/pigeon/mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/theme/app_theme.dart';
import 'package:flutter_application_1/features/home/data/sample_menu.dart';
import 'package:flutter_application_1/features/home/models/cart_item.dart';
import 'package:flutter_application_1/features/home/screens/checkout_screen.dart';
import 'package:flutter_application_1/features/home/services/order_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _QuotingOrderService extends OrderService {
  OrderCart? quotedCart;

  @override
  Future<OrderQuote> quote(OrderCart cart) async {
    quotedCart = cart;
    return const OrderQuote(
      subtotalCents: 749,
      deliveryFeeCents: 150,
      serviceFeeCents: 37,
      discountCents: 0,
      totalCents: 936,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupFirebaseCoreMocks();

  setUpAll(Firebase.initializeApp);

  testWidgets('checkout shows the server total, not the price in the cart', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final burger = sampleMenu.firstWhere((item) => item.id == 'classic-smash');
    final service = _QuotingOrderService();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: CheckoutScreen(
          // A tampered cart price: the server ignores it.
          items: [CartItem(menuItem: burger, quantity: 1, unitPrice: 0.01)],
          initialAddress: 'Test address',
          deliveryFee: 1.5,
          profileLoader: () async => null,
          orderService: service,
          onOrderPlaced: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(service.quotedCart?.items.single.menuItem.id, 'classic-smash');
    expect(
      service.quotedCart?.toPayload()['items'],
      isNot(contains(containsPair('unitPrice', anything))),
    );
    expect(find.textContaining('9.36'), findsWidgets);
    expect(find.textContaining('1.51'), findsNothing);
  });
}
