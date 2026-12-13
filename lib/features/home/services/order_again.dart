import 'dart:async';

import '../data/menu_pricing.dart';
import '../data/sample_menu.dart';
import '../models/cart_item.dart';
import '../models/fulfillment_method.dart';
import '../models/menu_item.dart';

/// A past order turned back into cart lines at today's prices.
class OrderAgain {
  const OrderAgain._({
    required this.items,
    required this.unavailable,
    required this.fulfillmentMethod,
  });

  /// Reads an order document. Items that are sold out or no longer on the
  /// menu are left out and named in [unavailable].
  factory OrderAgain.fromOrder(
    Map<String, dynamic> order, {
    Set<String> soldOut = const {},
  }) {
    final items = <CartItem>[];
    final unavailable = <String>{};
    for (final raw in (order['items'] as List?) ?? const []) {
      if (raw is! Map) continue;
      final item = _menu[raw['menuItemId'] ?? raw['id']];
      if (item == null || soldOut.contains(item.id)) {
        unavailable.add(item?.name ?? (raw['name'] as String?) ?? 'An item');
        continue;
      }
      final sizes = MenuPricing.sizesFor(item);
      final size = sizes.containsKey(raw['size'])
          ? raw['size'] as String
          : sizes.keys.first;
      final addOns = [
        for (final addOn in (raw['addOns'] as List?) ?? const [])
          if (addOn is String && _isOffered(item, addOn)) addOn,
      ];
      items.add(
        CartItem(
          menuItem: item,
          quantity: ((raw['quantity'] as num?)?.toInt() ?? 1).clamp(1, 50),
          unitPrice: MenuPricing.unitPrice(item, size, addOns),
          size: size,
          addOns: addOns,
          instructions: (raw['instructions'] as String?)?.trim() ?? '',
        ),
      );
    }
    return OrderAgain._(
      items: items,
      unavailable: unavailable.toList(),
      fulfillmentMethod: order['fulfillmentMethod'] == 'pickup'
          ? FulfillmentMethod.pickup
          : FulfillmentMethod.delivery,
    );
  }

  final List<CartItem> items;
  final List<String> unavailable;
  final FulfillmentMethod fulfillmentMethod;

  static final _menu = {for (final item in sampleMenu) item.id: item};

  /// The server refuses options that have since left the menu.
  static bool _isOffered(MenuItem item, String addOn) =>
      switch (item.category) {
        'Deals' => true,
        'Pizzas' when addOn.endsWith(' crust') =>
          MenuPricing.pizzaCrusts.containsKey(
            addOn.substring(0, addOn.length - ' crust'.length),
          ),
        'Pizzas' ||
        'Burgers' => MenuPricing.toppingsFor(item).containsKey(addOn),
        _ => false,
      };

  static final _requests = StreamController<Map<String, dynamic>>.broadcast();

  /// Orders the customer asked to repeat. The home screen owns the carts, so
  /// it listens here however the order list was opened.
  static Stream<Map<String, dynamic>> get requests => _requests.stream;

  static void request(Map<String, dynamic> order) => _requests.add(order);
}
