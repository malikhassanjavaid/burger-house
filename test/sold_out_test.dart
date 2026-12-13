import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/core/theme/app_theme.dart';
import 'package:flutter_application_1/features/home/data/menu_pricing.dart';
import 'package:flutter_application_1/features/home/data/sample_menu.dart';
import 'package:flutter_application_1/features/home/models/cart_item.dart';
import 'package:flutter_application_1/features/home/screens/cart_screen.dart';
import 'package:flutter_application_1/features/home/screens/menu_details_screen.dart';
import 'package:flutter_application_1/features/home/services/menu_availability.dart';
import 'package:flutter_application_1/features/home/widgets/restaurant_menu_tab.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final burger = sampleMenu.firstWhere((item) => item.id == 'classic-smash');
  final wings = sampleMenu.firstWhere((item) => item.id == 'spicy-wings');

  setUpAll(() async {
    final fonts = FontLoader('Plus Jakarta Sans')
      ..addFont(rootBundle.load('assets/fonts/PlusJakartaSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/PlusJakartaSans-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/PlusJakartaSans-Bold.ttf'));
    await fonts.load();
  });

  setUp(() => MenuAvailability.soldOut.value = const {});

  Future<void> show(WidgetTester tester, Widget screen) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: screen));
  }

  test('items added in one tap have a size the server accepts', () {
    for (final item in sampleMenu) {
      expect(
        MenuPricing.sizesFor(item)[CartItem.standard(item).size],
        0,
        reason: item.id,
      );
    }
  });

  test('every menu item has a small dashboard picture', () {
    for (final item in sampleMenu) {
      expect(
        File('assets/images/menu_thumbs/${item.id}.webp').existsSync(),
        isTrue,
        reason: 'Run node tools/make_menu_thumbs.js for ${item.id}',
      );
    }
  });

  testWidgets('a menu card is labelled the moment an item sells out', (
    tester,
  ) async {
    await show(
      tester,
      Center(
        child: SizedBox(
          width: 140,
          height: 206,
          child: RestaurantMenuCard(
            item: burger,
            favourite: false,
            compact: true,
            onTap: () {},
            onFavourite: () {},
          ),
        ),
      ),
    );
    expect(find.text('Sold out'), findsNothing);
    MenuAvailability.soldOut.value = {burger.id};
    await tester.pump();
    expect(find.text('Sold out'), findsOneWidget);
    MenuAvailability.soldOut.value = const {};
    await tester.pump();
    expect(find.text('Sold out'), findsNothing);
  });

  testWidgets('a sold out item cannot be added to the cart', (tester) async {
    final added = <CartItem>[];
    await show(tester, MenuDetailsScreen(item: burger, onAddToCart: added.add));
    MenuAvailability.soldOut.value = {burger.id};
    await tester.pump();
    expect(find.text('ADD TO CART'), findsNothing);
    await tester.tap(find.text('SOLD OUT'));
    await tester.pump();
    expect(added, isEmpty);
  });

  testWidgets('the cart explains a sold out item and removes it in one tap', (
    tester,
  ) async {
    var saved = <CartItem>[];
    await show(
      tester,
      CartScreen(
        items: [
          for (final item in [burger, wings])
            CartItem(menuItem: item, quantity: 1, unitPrice: item.price),
        ],
        deliveryAddress: 'Test address',
        onCartChanged: (items) => saved = items,
      ),
    );
    FilledButton checkout() => tester.widget(
      find.ancestor(
        of: find.text('CHECKOUT'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(checkout().onPressed, isNotNull);

    MenuAvailability.soldOut.value = {burger.id};
    await tester.pump();
    expect(checkout().onPressed, isNull);
    expect(
      find.text('${burger.name} has sold out. Remove it to check out.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('cart-remove-sold-out')));
    await tester.pump();
    expect(saved.single.menuItem.id, wings.id);
    expect(find.byKey(const ValueKey('cart-sold-out')), findsNothing);
    expect(checkout().onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
