import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../kitchen/services/kitchen_service.dart';
import '../../kitchen/widgets/kitchen_order_card.dart';
import 'dashboard_widgets.dart';

/// Slides in everything about one order from the right edge.
Future<void> showOrderDetails(
  BuildContext context,
  KitchenService service,
  KitchenOrder order,
) {
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close order details',
    barrierColor: const Color(0x66171315),
    transitionDuration: reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 240),
    pageBuilder: (_, _, _) => Align(
      alignment: Alignment.centerRight,
      child: OrderDetailsPanel(service: service, order: order),
    ),
    transitionBuilder: (_, animation, _, child) => SlideTransition(
      position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
        CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      ),
      child: child,
    ),
  );
}

class OrderDetailsPanel extends StatefulWidget {
  const OrderDetailsPanel({
    super.key,
    required this.service,
    required this.order,
  });

  final KitchenService service;
  final KitchenOrder order;

  @override
  State<OrderDetailsPanel> createState() => _OrderDetailsPanelState();
}

class _OrderDetailsPanelState extends State<OrderDetailsPanel> {
  // Live, so the panel follows changes made here or by someone else.
  late final Stream<List<KitchenOrder>> _orders = widget.service.watchOrders(
    limit: 300,
  );
  late KitchenOrder _order = widget.order;
  bool _updating = false;

  Future<void> _move(String status) async {
    try {
      await KitchenActions.move(
        context,
        widget.service,
        _order,
        status,
        onStart: () => setState(() => _updating = true),
      );
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<KitchenOrder>>(
      stream: _orders,
      builder: (context, snapshot) {
        for (final order in snapshot.data ?? const <KitchenOrder>[]) {
          if (order.id == _order.id) _order = order;
        }
        final order = _order;
        return Material(
          color: Colors.white,
          child: SizedBox(
            width: 480,
            height: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Heading(order: order),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(28, 22, 28, 28),
                    children: [
                      for (final item in order.items) _ItemRow(item: item),
                      const _Rule(),
                      if (order.subtotalCents > 0) ...[
                        _AmountRow('Subtotal', order.subtotalCents),
                        if (!order.isPickup)
                          _AmountRow('Delivery fee', order.deliveryFeeCents),
                        if (order.serviceFeeCents > 0)
                          _AmountRow('Service fee', order.serviceFeeCents),
                        if (order.discountCents > 0)
                          _AmountRow(
                            order.couponCode == null
                                ? 'Discount'
                                : 'Coupon ${order.couponCode}',
                            -order.discountCents,
                          ),
                        const SizedBox(height: 6),
                      ],
                      _AmountRow('Total', order.totalCents, strong: true),
                      const SizedBox(height: 4),
                      Text(
                        paymentLabel(order),
                        style: const TextStyle(
                          color: DashboardColors.muted,
                          fontSize: 14,
                        ),
                      ),
                      const _Rule(),
                      _Customer(order: order),
                    ],
                  ),
                ),
                if (!order.isFinished)
                  Container(
                    padding: const EdgeInsets.fromLTRB(28, 16, 28, 18),
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: DashboardColors.line),
                      ),
                    ),
                    child: Column(
                      children: [
                        NextStepButton(
                          key: const ValueKey('details-advance'),
                          order: order,
                          updating: _updating,
                          onMove: _move,
                          large: true,
                        ),
                        const SizedBox(height: 6),
                        TextButton(
                          key: const ValueKey('details-cancel'),
                          onPressed: _updating
                              ? null
                              : () => _move(OrderStatuses.cancelled),
                          style: TextButton.styleFrom(
                            foregroundColor: DashboardColors.muted,
                          ),
                          child: const Text('Cancel order'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({required this.order});

  final KitchenOrder order;

  @override
  Widget build(BuildContext context) {
    final placed = order.createdAt;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 24, 28, 20),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: DashboardColors.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // On the left: notifications appear over the top right corner.
          IconButton(
            key: const ValueKey('details-close'),
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  order.orderNumber,
                  style: const TextStyle(
                    color: DashboardColors.ink,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${order.isPickup ? 'Pickup' : 'Delivery'}, placed '
                  '${placed == null ? 'just now' : longDateTime(placed)}',
                  style: const TextStyle(
                    color: DashboardColors.muted,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 12),
                StagePill(status: order.status),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item});

  final KitchenOrderItem item;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FoodPhoto(menuItemId: item.menuItemId, name: item.name, size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${item.quantity} × ${item.name}',
                  style: const TextStyle(
                    color: DashboardColors.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (item.details.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      item.details,
                      style: const TextStyle(
                        color: DashboardColors.muted,
                        fontSize: 13.5,
                        height: 1.4,
                      ),
                    ),
                  ),
                if (item.instructions.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF3C2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      item.instructions,
                      style: const TextStyle(
                        color: Color(0xFF5A4200),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (item.totalCents > 0) ...[
            const SizedBox(width: 12),
            Text(
              usd(item.totalCents / 100),
              style: const TextStyle(
                color: DashboardColors.ink,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow(this.label, this.cents, {this.strong = false});

  final String label;
  final int cents;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: DashboardColors.ink,
      fontSize: strong ? 18 : 14.5,
      fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(
            cents < 0 ? '−${usd(-cents / 100)}' : usd(cents / 100),
            style: style,
          ),
        ],
      ),
    );
  }
}

class _Customer extends StatelessWidget {
  const _Customer({required this.order});

  final KitchenOrder order;

  Future<void> _call() async {
    final number = order.phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (number.isEmpty) return;
    await launchUrl(Uri(scheme: 'tel', path: number));
  }

  @override
  Widget build(BuildContext context) {
    const body = TextStyle(
      color: DashboardColors.ink,
      fontSize: 14.5,
      height: 1.45,
    );
    Widget line(IconData icon, Widget child) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: DashboardColors.muted),
          const SizedBox(width: 12),
          Expanded(child: child),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          order.customerName.isEmpty ? 'Customer' : order.customerName,
          style: body.copyWith(fontSize: 16.5, fontWeight: FontWeight.w700),
        ),
        if (order.phone.isNotEmpty)
          line(
            Icons.call_rounded,
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                onTap: _call,
                child: Text(
                  order.phone,
                  style: body.copyWith(
                    color: DashboardColors.redDeep,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        if (!order.isPickup && order.address.isNotEmpty)
          line(
            Icons.location_on_rounded,
            SelectableText(order.address, style: body),
          ),
        if (order.isPickup)
          line(
            Icons.storefront_rounded,
            const Text('Collecting from the store', style: body),
          ),
        if (order.notes.isNotEmpty)
          line(Icons.sticky_note_2_rounded, Text(order.notes, style: body)),
      ],
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 18),
    child: Divider(height: 1, color: DashboardColors.line),
  );
}
