import '../models/menu_item.dart';

/// Option prices shown in the app.
///
/// These are display prices only. The server prices every order from
/// `functions/menu_catalog.json`, and `test/menu_catalog_parity_test.dart`
/// fails if the two ever drift apart.
abstract final class MenuPricing {
  static const pattyChoiceBurgerIds = {
    'classic-smash',
    'firehouse',
    'cheese-burger',
  };

  static bool supportsPattyChoice(MenuItem item) =>
      item.category == 'Burgers' && pattyChoiceBurgerIds.contains(item.id);

  static Map<String, double> sizesFor(MenuItem item) => switch (item.category) {
    'Pizzas' => const {'Small': 0, 'Medium': 4, 'Large': 7},
    'Burgers' =>
      supportsPattyChoice(item)
          ? const {'Single': 0, 'Double': 2.5, 'Triple': 4.5}
          : const {'Regular': 0},
    'Wraps' => const {'8 Inches': 0, '12 Inches': 3},
    'Chicken' => const {'4 Pieces': 0, '8 Pieces': 3.5, '12 Pieces': 6.5},
    'Sides' => const {'Regular': 0, 'Large': 1.5},
    'Drinks' => const {'Regular': 0, 'Large': 1.5},
    'Deals' => const {'Meal Deal': 0},
    _ => const {'Regular': 0, 'Large': 1.5},
  };

  static const pizzaCrusts = {
    'Pan': 0.0,
    'Thin & Crispy': 1.0,
    'Cheese Stuffed': 3.0,
  };

  static Map<String, double> crustsFor(MenuItem item) =>
      item.category == 'Pizzas'
      ? pizzaCrusts
      : const {'Classic': 0, 'Toasted': .75};

  static Map<String, double> toppingsFor(MenuItem item) =>
      switch (item.category) {
        'Pizzas' => const {
          'Fresh Mushrooms': 1.25,
          'Mozzarella': 0,
          'Red Onion': 0,
          'Sliced Jalapeños': 1,
          'Green Capsicum': 0,
        },
        'Burgers' => const {
          'Cheese Slice': 0,
          'Fresh Tomatoes': 0,
          'Crisp Lettuce': 0,
        },
        'Wraps' => const {
          'Fresh Cut Onions': 0,
          'Cheddar Cheese': 0,
          'Jalapenos': .75,
        },
        _ => const {'Extra serving': 1, 'Fresh herbs': .5},
      };

  /// The unit price of a configured cart line, rounded to cents.
  static double unitPrice(MenuItem item, String size, List<String> addOns) {
    var price = item.price + (sizesFor(item)[size] ?? 0);
    if (item.category != 'Deals') {
      final toppings = toppingsFor(item);
      for (final addOn in addOns) {
        if (item.category == 'Pizzas' && addOn.endsWith(' crust')) {
          price += pizzaCrusts[addOn.substring(0, addOn.length - 6)] ?? 0;
        } else {
          price += toppings[addOn] ?? 0;
        }
      }
    }
    return (price * 100).round() / 100;
  }
}
