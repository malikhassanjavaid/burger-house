import 'dart:convert';
import 'dart:io';

import 'package:flutter_application_1/features/home/data/menu_pricing.dart';
import 'package:flutter_application_1/features/home/data/sample_menu.dart';
import 'package:flutter_test/flutter_test.dart';

/// The server charges customers from functions/menu_catalog.json while the
/// app displays prices from sample_menu.dart and MenuPricing. If they drift,
/// customers would see one price and be charged another, so keep them equal.
void main() {
  final catalog =
      jsonDecode(File('functions/menu_catalog.json').readAsStringSync())
          as Map<String, dynamic>;

  int cents(num dollars) => (dollars * 100).round();
  Map<String, int> centsTable(Map<String, double> table) => {
    for (final entry in table.entries) entry.key: cents(entry.value),
  };
  Map<String, int> jsonTable(Object? table) => {
    for (final entry in (table as Map<String, dynamic>).entries)
      entry.key: (entry.value as num).toInt(),
  };

  test('every menu item has the same name, category and price', () {
    final serverItems = {
      for (final item in catalog['items'] as List)
        (item as Map<String, dynamic>)['id'] as String: item,
    };
    expect(serverItems.keys.toSet(), sampleMenu.map((item) => item.id).toSet());
    for (final item in sampleMenu) {
      final server = serverItems[item.id]!;
      expect(server['name'], item.name, reason: item.id);
      expect(server['category'], item.category, reason: item.id);
      expect(server['priceCents'], cents(item.price), reason: item.id);
    }
  });

  test('size prices match for every menu item', () {
    final sizes = catalog['sizes'] as Map<String, dynamic>;
    for (final item in sampleMenu) {
      final key = item.category == 'Burgers'
          ? (MenuPricing.supportsPattyChoice(item)
                ? 'BurgersPattyChoice'
                : 'Burgers')
          : (sizes.containsKey(item.category) ? item.category : 'default');
      expect(
        centsTable(MenuPricing.sizesFor(item)),
        jsonTable(sizes[key]),
        reason: item.id,
      );
    }
  });

  test('crust and topping prices match', () {
    final pizza = sampleMenu.firstWhere((item) => item.category == 'Pizzas');
    final burger = sampleMenu.firstWhere((item) => item.category == 'Burgers');
    final toppings = catalog['toppings'] as Map<String, dynamic>;

    expect(
      centsTable(MenuPricing.pizzaCrusts),
      jsonTable(catalog['pizzaCrusts']),
    );
    expect(
      centsTable(MenuPricing.toppingsFor(pizza)),
      jsonTable(toppings['Pizzas']),
    );
    expect(
      centsTable(MenuPricing.toppingsFor(burger)),
      jsonTable(toppings['Burgers']),
    );
    expect(
      MenuPricing.pattyChoiceBurgerIds,
      (catalog['pattyChoiceBurgerIds'] as List).cast<String>().toSet(),
    );
  });

  test('restored cart prices are recalculated from the menu', () {
    final pizza = sampleMenu.firstWhere((item) => item.id == 'pepperoni-pizza');
    expect(
      MenuPricing.unitPrice(pizza, 'Large', const [
        'Cheese Stuffed crust',
        'Fresh Mushrooms',
      ]),
      23.74,
    );
  });
}
