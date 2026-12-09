import 'package:flutter/material.dart';
import 'package:flutter_application_1/features/home/data/sample_menu.dart';
import 'package:flutter_application_1/features/home/models/fulfillment_method.dart';
import 'package:flutter_application_1/features/home/models/menu_item.dart';
import 'package:flutter_application_1/features/home/widgets/home_hero_carousel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final deals = sampleMenu
      .where(
        (item) => item.id == 'wow-pizza-deal' || item.id == 'wow-burger-deal',
      )
      .toList(growable: false);
  const bestSellerBurgerIds = [
    'classic-smash',
    'fish-burger',
    'cheese-burger',
    'grilled-burger',
  ];
  final bestSellerBurgers = bestSellerBurgerIds
      .map((id) => sampleMenu.firstWhere((item) => item.id == id))
      .toList(growable: false);
  final pizzas = sampleMenu
      .where((item) => item.category == 'Pizzas')
      .toList(growable: false);
  final topPicks = sampleMenu
      .where((item) => item.id == 'beef-wrap' || item.id == 'loaded-fries')
      .toList(growable: false);

  testWidgets('home hero carousel advances every three seconds', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: HomeHeroCarousel(
              deals: deals,
              onDealSelected: (_) {},
              bestSellerBurgers: bestSellerBurgers,
              pizzas: pizzas,
              favourites: const {},
              onPizzaSelected: (_) {},
              onFavourite: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.bySemanticsLabel('Promotion 1 of 3'), findsOneWidget);
    final firstHeroImage = tester.widget<Image>(
      find.byKey(const ValueKey('home-hero-banner-0')),
    );
    expect(firstHeroImage.fit, BoxFit.cover);
    expect(tester.takeException(), isNull);

    final homeList = find.byKey(const PageStorageKey('home-content'));
    final hero = find.byType(PageView);
    final initialHeroTop = tester.getTopLeft(hero).dy;
    await tester.drag(homeList, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(hero).dy, lessThanOrEqualTo(initialHeroTop - 80));

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.bySemanticsLabel('Promotion 2 of 3'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('best seller poster returns the selected deal', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    MenuItem? selectedDeal;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: HomeHeroCarousel(
              deals: deals,
              onDealSelected: (deal) => selectedDeal = deal,
              bestSellerBurgers: bestSellerBurgers,
              pizzas: pizzas,
              favourites: const {},
              onPizzaSelected: (_) {},
              onFavourite: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Featured Deals'), findsOneWidget);
    expect(find.text('VIEW ALL'), findsNothing);

    final pizzaPoster = find.byKey(
      const ValueKey('deal-poster-wow-pizza-deal'),
    );
    expect(pizzaPoster, findsOneWidget);
    await tester.tap(pizzaPoster);
    await tester.pump();

    expect(selectedDeal?.id, 'wow-pizza-deal');
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('home pizza row matches menu card sizing and opens details', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    MenuItem? selectedPizza;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: HomeHeroCarousel(
              deals: deals,
              onDealSelected: (_) {},
              bestSellerBurgers: bestSellerBurgers,
              pizzas: pizzas,
              topPicks: topPicks,
              favourites: const {},
              onPizzaSelected: (pizza) => selectedPizza = pizza,
              onFavourite: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final homeList = find.byKey(const PageStorageKey('home-content'));
    final homeScrollable = find
        .descendant(of: homeList, matching: find.byType(Scrollable))
        .first;
    final poster = find.byKey(const ValueKey('deal-poster-wow-pizza-deal'));
    expect(poster, findsOneWidget);
    final posterSize = tester.getSize(poster);

    await tester.scrollUntilVisible(
      find.text('Best Seller'),
      240,
      scrollable: homeScrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('Best Seller'), findsOneWidget);

    for (final id in bestSellerBurgerIds.take(3)) {
      expect(find.byKey(ValueKey('home-best-seller-$id')), findsOneWidget);
    }

    final classicSmash = find.byKey(
      const ValueKey('home-best-seller-classic-smash'),
    );
    await tester.tap(classicSmash);
    await tester.pump();
    expect(selectedPizza?.id, 'classic-smash');

    final bestSellerList = find.byKey(
      const PageStorageKey<String>('home-best-seller-list'),
    );
    await tester.drag(bestSellerList, const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('home-best-seller-grilled-burger')),
      findsOneWidget,
    );
    final bestSellerScrollable = find
        .descendant(of: bestSellerList, matching: find.byType(Scrollable))
        .first;
    final horizontalOffsetBeforeHeroAdvance = tester
        .state<ScrollableState>(bestSellerScrollable)
        .position
        .pixels;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 700));
    expect(
      tester.state<ScrollableState>(bestSellerScrollable).position.pixels,
      horizontalOffsetBeforeHeroAdvance,
    );

    await tester.scrollUntilVisible(
      find.text('For the Love of Pizza \u{2764}\u{FE0F}'),
      240,
      scrollable: homeScrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('For the Love of Pizza \u{2764}\u{FE0F}'), findsOneWidget);
    final pizzaCard = find.byKey(const ValueKey('home-pizza-cheese-pizza'));

    expect(pizzaCard, findsOneWidget);
    final cardSize = tester.getSize(pizzaCard);
    expect(cardSize.width, closeTo(posterSize.width, .1));
    expect(cardSize.height, closeTo(cardSize.width / .68, .1));
    expect(cardSize.height, lessThan(posterSize.height));

    await tester.ensureVisible(pizzaCard);
    await tester.pumpAndSettle();
    await tester.tap(pizzaCard);
    await tester.pump();

    expect(selectedPizza?.id, 'cheese-pizza');
    expect(tester.takeException(), isNull);

    final topPicksHeading = find.text('Top Picks');
    await tester.ensureVisible(topPicksHeading);
    await tester.pumpAndSettle();
    expect(topPicksHeading, findsOneWidget);

    final wrapCard = find.byKey(const ValueKey('home-top-pick-beef-wrap'));
    final friesCard = find.byKey(const ValueKey('home-top-pick-loaded-fries'));
    expect(wrapCard, findsOneWidget);
    expect(friesCard, findsOneWidget);

    await tester.ensureVisible(wrapCard);
    await tester.pumpAndSettle();
    await tester.tap(wrapCard);
    await tester.pump();

    expect(selectedPizza?.id, 'beef-wrap');
    expect(tester.takeException(), isNull);

    // The decorative footer banner was removed so the menu ends the page.
    expect(find.byKey(const ValueKey('home-bottom-banner')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
  testWidgets('compact selector and pickup poster appear in delivery mode', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: HomeHeroCarousel(
              deals: deals,
              onDealSelected: (_) {},
              bestSellerBurgers: bestSellerBurgers,
              pizzas: pizzas,
              fulfillmentMethod: FulfillmentMethod.delivery,
              favourites: const {},
              onPizzaSelected: (_) {},
              onFavourite: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('home-delivery-option')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-pickup-option')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('home-fulfillment-selector'))),
      const Size(324, 46),
    );
    final homeList = find.byKey(const PageStorageKey('home-content'));
    final homeScrollable = find
        .descendant(of: homeList, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home-pickup-store-heading')),
      220,
      scrollable: homeScrollable,
    );
    await tester.pumpAndSettle();

    final pickupPoster = find.byKey(const ValueKey('home-pickup-store-poster'));
    expect(find.text('Pickup from Store'), findsOneWidget);
    expect(pickupPoster, findsOneWidget);
    // The promo is real text now, readable by screen readers.
    expect(
      find.descendant(of: pickupPoster, matching: find.text('Skip the wait')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('pickup promo switches the order to pickup', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    FulfillmentMethod? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: HomeHeroCarousel(
              deals: deals,
              onDealSelected: (_) {},
              bestSellerBurgers: bestSellerBurgers,
              pizzas: pizzas,
              fulfillmentMethod: FulfillmentMethod.delivery,
              onFulfillmentChanged: (method) => chosen = method,
              favourites: const {},
              onPizzaSelected: (_) {},
              onFavourite: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final switchButton = find.byKey(const ValueKey('home-pickup-switch'));
    await tester.scrollUntilVisible(
      switchButton,
      220,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('home-content')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(switchButton);
    await tester.pumpAndSettle();
    await tester.tap(switchButton);
    await tester.pump();

    expect(chosen, FulfillmentMethod.pickup);
  });
}
