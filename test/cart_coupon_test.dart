import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/core/theme/app_theme.dart';
import 'package:flutter_application_1/features/home/data/sample_menu.dart';
import 'package:flutter_application_1/features/home/models/cart_item.dart';
import 'package:flutter_application_1/features/home/screens/cart_screen.dart';
import 'package:flutter_application_1/features/home/services/order_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for the quoteOrder Cloud Function.
class _FakeOrderService extends OrderService {
  _FakeOrderService(this.status, {this.freeDelivery = false});

  final CouponStatus status;
  final bool freeDelivery;
  final requestedCodes = <String?>[];

  @override
  Future<OrderQuote> quote(OrderCart cart) async {
    requestedCodes.add(cart.couponCode);
    final applied = status == CouponStatus.applied;
    return OrderQuote(
      subtotalCents: 749,
      deliveryFeeCents: 150,
      serviceFeeCents: 37,
      discountCents: applied ? 75 : 0,
      totalCents: applied ? 861 : 936,
      couponCode: applied ? cart.couponCode : null,
      couponStatus: status,
      couponFreeDelivery: freeDelivery,
    );
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final fonts = FontLoader('Plus Jakarta Sans')
      ..addFont(rootBundle.load('assets/fonts/PlusJakartaSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/PlusJakartaSans-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/PlusJakartaSans-Bold.ttf'));
    await fonts.load();
  });

  Future<void> applyCoupon(
    WidgetTester tester,
    _FakeOrderService service,
    String code,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final burger = sampleMenu.firstWhere((item) => item.id == 'classic-smash');

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: CartScreen(
          items: [
            CartItem(menuItem: burger, quantity: 1, unitPrice: burger.price),
          ],
          deliveryAddress: 'Test address',
          onCartChanged: (_) {},
          orderService: service,
        ),
      ),
    );

    await tester.scrollUntilVisible(
      find.text('Apply Coupon'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Apply Coupon'));
    await tester.pumpAndSettle();

    final couponField = find.widgetWithText(TextField, 'Coupon code');
    expect(couponField, findsOneWidget);

    await tester.enterText(couponField, code);
    await tester.pump();

    await tester.tap(find.text('APPLY COUPON'));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('a coupon is applied only after the server accepts it', (
    tester,
  ) async {
    final service = _FakeOrderService(CouponStatus.applied);
    await applyCoupon(tester, service, 'burger10');

    expect(service.requestedCodes, ['BURGER10']);
    expect(find.text('Coupon BURGER10 applied'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a coupon the server rejects is not applied', (tester) async {
    final service = _FakeOrderService(CouponStatus.notEligible);
    await applyCoupon(tester, service, 'BURGER10');

    expect(find.text('Coupon BURGER10 applied'), findsNothing);
    expect(
      find.text('That coupon is only valid on your first order.'),
      findsOneWidget,
    );

    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a free-delivery code says so instead of a saving', (
    tester,
  ) async {
    final service = _FakeOrderService(CouponStatus.applied, freeDelivery: true);
    await applyCoupon(tester, service, 'hungryfd');

    expect(service.requestedCodes, ['HUNGRYFD']);
    expect(find.text('HUNGRYFD applied — free delivery!'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });
}
