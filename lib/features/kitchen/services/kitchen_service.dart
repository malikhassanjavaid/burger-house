import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/services/cloud_functions_client.dart';

/// The steps an order moves through. Mirrors functions/order_status.js; the
/// server enforces them, the app only uses them to label buttons.
abstract final class OrderStatuses {
  static const placed = 'placed';
  static const preparing = 'preparing';
  static const outForDelivery = 'out_for_delivery';
  static const readyForPickup = 'ready_for_pickup';
  static const delivered = 'delivered';
  static const collected = 'collected';
  static const cancelled = 'cancelled';

  static const _deliverySteps = {
    placed: preparing,
    preparing: outForDelivery,
    outForDelivery: delivered,
  };
  static const _pickupSteps = {
    placed: preparing,
    preparing: readyForPickup,
    readyForPickup: collected,
  };

  static bool isFinished(String status) =>
      status == delivered || status == collected || status == cancelled;

  static String? next(String status, {required bool isPickup}) =>
      (isPickup ? _pickupSteps : _deliverySteps)[status];

  /// Short label for a status pill.
  static String label(String status) => switch (status) {
    placed => 'New',
    preparing => 'Preparing',
    outForDelivery => 'On the way',
    readyForPickup => 'Ready',
    delivered => 'Delivered',
    collected => 'Collected',
    cancelled => 'Cancelled',
    _ => status,
  };

  /// The action that moves an order to [status].
  static String actionLabel(String status) => switch (status) {
    preparing => 'Start preparing',
    outForDelivery => 'Send out for delivery',
    readyForPickup => 'Mark ready for pickup',
    delivered => 'Mark delivered',
    collected => 'Mark collected',
    _ => 'Update',
  };
}

class KitchenOrderItem {
  const KitchenOrderItem({
    required this.name,
    required this.quantity,
    required this.details,
    required this.instructions,
  });

  final String name;
  final int quantity;
  final String details;
  final String instructions;
}

/// An order as the kitchen sees it.
class KitchenOrder {
  const KitchenOrder({
    required this.id,
    required this.orderNumber,
    required this.status,
    required this.isPickup,
    required this.createdAt,
    required this.customerName,
    required this.phone,
    required this.address,
    required this.notes,
    required this.items,
    required this.totalCents,
    required this.paidByCard,
    required this.paymentStatus,
    this.couponCode,
  });

  factory KitchenOrder.fromMap(String id, Map<String, dynamic> data) {
    final rawItems = (data['items'] as List?) ?? const [];
    final totalCents =
        (data['totalCents'] as num?)?.toInt() ??
        (((data['total'] as num?) ?? 0) * 100).round();
    return KitchenOrder(
      id: id,
      orderNumber: (data['orderNumber'] as String?) ?? id,
      status: (data['status'] as String?) ?? OrderStatuses.placed,
      isPickup: data['fulfillmentMethod'] == 'pickup',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      customerName: (data['receiverName'] as String?)?.trim() ?? '',
      phone: (data['phone'] as String?)?.trim() ?? '',
      address: (data['deliveryAddress'] as String?)?.trim() ?? '',
      notes: [
        (data['landmark'] as String?)?.trim() ?? '',
        (data['deliveryNotes'] as String?)?.trim() ?? '',
      ].where((note) => note.isNotEmpty).join(' · '),
      items: [
        for (final raw in rawItems)
          if (raw is Map)
            KitchenOrderItem(
              name: (raw['name'] as String?) ?? 'Item',
              quantity: (raw['quantity'] as num?)?.toInt() ?? 1,
              details: [
                if ((raw['size'] as String?) != null &&
                    raw['size'] != 'Regular')
                  raw['size'] as String,
                ...((raw['addOns'] as List?) ?? const []).map(
                  (addOn) => '$addOn',
                ),
              ].join(', '),
              instructions: (raw['instructions'] as String?)?.trim() ?? '',
            ),
      ],
      totalCents: totalCents,
      paidByCard: data['paymentMethod'] == 'card_payment',
      paymentStatus: (data['paymentStatus'] as String?) ?? 'pending',
      couponCode: data['couponCode'] as String?,
    );
  }

  final String id;
  final String orderNumber;
  final String status;
  final bool isPickup;
  final DateTime? createdAt;
  final String customerName;
  final String phone;
  final String address;
  final String notes;
  final List<KitchenOrderItem> items;
  final int totalCents;
  final bool paidByCard;
  final String paymentStatus;
  final String? couponCode;

  bool get isFinished => OrderStatuses.isFinished(status);
  String? get nextStatus => OrderStatuses.next(status, isPickup: isPickup);
}

/// Live orders for staff, and status changes through the server.
class KitchenService {
  KitchenService({this._firestore, CloudFunctionsClient? functions})
    : _functions = functions ?? CloudFunctionsClient();

  final FirebaseFirestore? _firestore;
  final CloudFunctionsClient _functions;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  /// Whether [uid] is listed as staff in `admins/{uid}`.
  Stream<bool> watchIsAdmin(String uid) => _db
      .collection('admins')
      .doc(uid)
      .snapshots()
      .map((snapshot) => snapshot.exists);

  /// The latest [limit] orders, newest first, updating live.
  Stream<List<KitchenOrder>> watchOrders({int limit = 100}) => _db
      .collection('orders')
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            KitchenOrder.fromMap(doc.id, doc.data()),
        ],
      );

  Future<void> updateStatus(String orderId, String status) async {
    await _functions.call('updateOrderStatus', {
      'orderId': orderId,
      'status': status,
    });
  }
}
