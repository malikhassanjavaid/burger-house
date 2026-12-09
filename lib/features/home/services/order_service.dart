import '../../../core/services/cloud_functions_client.dart';
import '../models/cart_item.dart';
import '../models/fulfillment_method.dart';

/// What the customer wants to order. It deliberately carries no prices: the
/// server prices every order from its own menu.
class OrderCart {
  const OrderCart({
    required this.items,
    required this.fulfillmentMethod,
    this.couponCode,
  });

  final List<CartItem> items;
  final FulfillmentMethod fulfillmentMethod;
  final String? couponCode;

  Map<String, dynamic> toPayload() => {
    'fulfillmentMethod': fulfillmentMethod.firestoreValue,
    if (couponCode != null) 'couponCode': couponCode,
    'items': [
      for (final item in items)
        {
          'menuItemId': item.menuItem.id,
          'quantity': item.quantity,
          'size': item.size,
          'addOns': item.addOns,
          'instructions': item.instructions,
        },
    ],
  };
}

/// Coupon outcome reported by the server.
enum CouponStatus { none, applied, invalid, notEligible, notApplicable }

/// Server-calculated prices for a cart. All amounts are integer cents.
class OrderQuote {
  const OrderQuote({
    required this.subtotalCents,
    required this.deliveryFeeCents,
    required this.serviceFeeCents,
    required this.discountCents,
    required this.totalCents,
    this.couponCode,
    this.couponStatus = CouponStatus.none,
    this.meetsMinimum = true,
    this.lineTotalsCents = const [],
    this.couponFreeDelivery = false,
  });

  factory OrderQuote.fromMap(Map<String, dynamic> map) {
    int cents(String key) => (map[key] as num?)?.toInt() ?? 0;
    return OrderQuote(
      subtotalCents: cents('subtotalCents'),
      deliveryFeeCents: cents('deliveryFeeCents'),
      serviceFeeCents: cents('serviceFeeCents'),
      discountCents: cents('discountCents'),
      totalCents: cents('totalCents'),
      couponCode: map['couponCode'] as String?,
      couponStatus: switch (map['couponStatus']) {
        'applied' => CouponStatus.applied,
        'invalid' => CouponStatus.invalid,
        'not_eligible' => CouponStatus.notEligible,
        'not_applicable' => CouponStatus.notApplicable,
        _ => CouponStatus.none,
      },
      meetsMinimum: map['meetsMinimum'] as bool? ?? true,
      couponFreeDelivery: map['couponKind'] == 'free_delivery',
      lineTotalsCents: [
        for (final line in (map['items'] as List?) ?? const [])
          if (line is Map) (line['totalPriceCents'] as num?)?.toInt() ?? 0,
      ],
    );
  }

  final int subtotalCents;
  final int deliveryFeeCents;
  final int serviceFeeCents;
  final int discountCents;
  final int totalCents;
  final String? couponCode;
  final CouponStatus couponStatus;
  final bool meetsMinimum;

  /// The server price of each cart line, in the same order as the cart.
  final List<int> lineTotalsCents;

  /// Whether the applied coupon waives the delivery fee (rather than taking
  /// a percentage off the food).
  final bool couponFreeDelivery;

  double get subtotal => subtotalCents / 100;
  double get deliveryFee => deliveryFeeCents / 100;
  double get serviceFee => serviceFeeCents / 100;
  double get discount => discountCents / 100;
  double get total => totalCents / 100;
}

class PlaceOrderRequest {
  const PlaceOrderRequest({
    required this.cart,
    required this.receiverName,
    required this.phone,
    required this.deliveryAddress,
    this.landmark = '',
    this.deliveryNotes = '',
    required this.paymentMethod,
    this.paymentIntentId,
    this.expectedTotalCents,
    this.requestId,
  });

  final OrderCart cart;
  final String receiverName;
  final String phone;
  final String deliveryAddress;
  final String landmark;
  final String deliveryNotes;

  /// `cash_on_delivery` or `card_payment`.
  final String paymentMethod;

  /// The succeeded Stripe PaymentIntent for card orders.
  final String? paymentIntentId;

  /// The total the customer saw. The server rejects a cash order if its own
  /// price differs, so customers are never surprised at the door.
  final int? expectedTotalCents;

  /// Identifies this order attempt so a retried cash order is only created
  /// once. Reuse the same id when retrying the same checkout.
  final String? requestId;

  Map<String, dynamic> toPayload() => {
    'paymentMethod': paymentMethod,
    if (paymentIntentId != null) 'paymentIntentId': paymentIntentId,
    if (expectedTotalCents != null) 'expectedTotalCents': expectedTotalCents,
    if (requestId != null) 'requestId': requestId,
    'cart': cart.toPayload(),
    'contact': {
      'receiverName': receiverName,
      'phone': phone,
      'deliveryAddress': deliveryAddress,
      'landmark': landmark,
      'deliveryNotes': deliveryNotes,
    },
  };
}

class PlacedOrder {
  const PlacedOrder({
    required this.id,
    required this.orderNumber,
    required this.etaMinMinutes,
    required this.etaMaxMinutes,
    required this.deliveryAddress,
    required this.total,
    this.fulfillmentMethod = FulfillmentMethod.delivery,
    this.pickupStoreName = HungrySpotPickup.storeName,
    this.pickupInstructions = HungrySpotPickup.instructions,
  });

  final String id;
  final String orderNumber;
  final int etaMinMinutes;
  final int etaMaxMinutes;
  final String deliveryAddress;
  final double total;
  final FulfillmentMethod fulfillmentMethod;
  final String pickupStoreName;
  final String pickupInstructions;
}

/// Prices carts and places orders through Cloud Functions.
///
/// Orders can no longer be written from the app: the server calculates every
/// amount, creates the order and clears the customer's cart.
class OrderService {
  OrderService({CloudFunctionsClient? functions})
    : _functions = functions ?? CloudFunctionsClient();

  final CloudFunctionsClient _functions;

  Future<OrderQuote> quote(OrderCart cart) async {
    final data = await _functions.call('quoteOrder', {
      'cart': cart.toPayload(),
    });
    return OrderQuote.fromMap(data);
  }

  Future<PlacedOrder> placeOrder(PlaceOrderRequest request) async {
    if (request.cart.items.isEmpty) {
      throw StateError('An order must contain at least one item.');
    }
    final data = await _functions.call('placeOrder', request.toPayload());
    final fulfillmentMethod = data['fulfillmentMethod'] == 'pickup'
        ? FulfillmentMethod.pickup
        : FulfillmentMethod.delivery;
    return PlacedOrder(
      id: data['orderId'] as String,
      orderNumber: data['orderNumber'] as String,
      etaMinMinutes: (data['etaMinMinutes'] as num?)?.toInt() ?? 30,
      etaMaxMinutes: (data['etaMaxMinutes'] as num?)?.toInt() ?? 40,
      deliveryAddress:
          data['deliveryAddress'] as String? ?? request.deliveryAddress,
      total: ((data['totalCents'] as num?)?.toInt() ?? 0) / 100,
      fulfillmentMethod: fulfillmentMethod,
    );
  }
}
