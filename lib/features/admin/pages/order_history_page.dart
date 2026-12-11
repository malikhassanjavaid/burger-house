import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_notification.dart';
import '../../kitchen/services/kitchen_service.dart';
import '../../kitchen/widgets/kitchen_order_card.dart';
import '../widgets/dashboard_widgets.dart';

enum HistoryFilter { all, active, completed, cancelled }

extension on HistoryFilter {
  String get label => switch (this) {
    HistoryFilter.all => 'All',
    HistoryFilter.active => 'Active',
    HistoryFilter.completed => 'Completed',
    HistoryFilter.cancelled => 'Cancelled',
  };

  bool matches(KitchenOrder order) => switch (this) {
    HistoryFilter.all => true,
    HistoryFilter.active => !order.isFinished,
    HistoryFilter.completed =>
      order.status == OrderStatuses.delivered ||
          order.status == OrderStatuses.collected,
    HistoryFilter.cancelled => order.status == OrderStatuses.cancelled,
  };
}

String _dateTime(DateTime? value) {
  if (value == null) return 'Just now';
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year} '
      '${two(local.hour)}:${two(local.minute)}';
}

String _payment(KitchenOrder order) {
  if (order.paymentStatus == 'refunded') return 'Card · refunded';
  if (order.paidByCard) return 'Card';
  return order.paymentStatus == 'paid' ? 'Cash · collected' : 'Cash';
}

/// CSV of [orders] for Excel or Google Sheets.
String ordersToCsv(List<KitchenOrder> orders) {
  String cell(Object? value) {
    final text = '${value ?? ''}';
    return text.contains(RegExp(r'[",\n]'))
        ? '"${text.replaceAll('"', '""')}"'
        : text;
  }

  final rows = [
    [
      'Order',
      'Placed',
      'Status',
      'Type',
      'Payment',
      'Customer',
      'Phone',
      'Address',
      'Items',
      'Coupon',
      'Total',
    ],
    for (final order in orders)
      [
        order.orderNumber,
        _dateTime(order.createdAt),
        OrderStatuses.label(order.status),
        order.isPickup ? 'Pickup' : 'Delivery',
        _payment(order),
        order.customerName,
        order.phone,
        order.isPickup ? '' : order.address,
        order.items.map((i) => '${i.quantity}x ${i.name}').join('; '),
        order.couponCode ?? '',
        (order.totalCents / 100).toStringAsFixed(2),
      ],
  ];
  return rows.map((row) => row.map(cell).join(',')).join('\n');
}

/// Searchable list of recent orders.
class OrderHistoryPage extends StatefulWidget {
  const OrderHistoryPage({super.key, required this.service});

  final KitchenService service;

  @override
  State<OrderHistoryPage> createState() => _OrderHistoryPageState();
}

class _OrderHistoryPageState extends State<OrderHistoryPage> {
  late final Stream<List<KitchenOrder>> _orders = widget.service.watchOrders(
    limit: 300,
  );
  final _search = TextEditingController();
  HistoryFilter _filter = HistoryFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<KitchenOrder> _visible(List<KitchenOrder> orders) {
    final query = _search.text.trim().toLowerCase();
    return orders.where((order) {
      if (!_filter.matches(order)) return false;
      if (query.isEmpty) return true;
      return order.orderNumber.toLowerCase().contains(query) ||
          order.customerName.toLowerCase().contains(query) ||
          order.phone.replaceAll(' ', '').contains(query.replaceAll(' ', ''));
    }).toList();
  }

  Future<void> _copyCsv(List<KitchenOrder> orders) async {
    await Clipboard.setData(ClipboardData(text: ordersToCsv(orders)));
    if (!mounted) return;
    AppNotification.show(
      context,
      message:
          'Copied ${orders.length} order${orders.length == 1 ? '' : 's'} as '
          'CSV. Paste into Excel or Google Sheets.',
      tone: AppNotificationTone.success,
    );
  }

  void _open(KitchenOrder order) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          // Live, so the dialog reflects changes made from here or elsewhere.
          child: StreamBuilder<List<KitchenOrder>>(
            stream: widget.service.watchOrders(limit: 300),
            initialData: [order],
            builder: (context, snapshot) {
              final current = (snapshot.data ?? [order]).firstWhere(
                (o) => o.id == order.id,
                orElse: () => order,
              );
              return SingleChildScrollView(
                child: KitchenOrderCard(
                  order: current,
                  updating: false,
                  onMove: (status) => KitchenActions.move(
                    dialogContext,
                    widget.service,
                    current,
                    status,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<KitchenOrder>>(
      stream: _orders,
      builder: (context, snapshot) {
        final orders = snapshot.data ?? const <KitchenOrder>[];
        final visible = _visible(orders);
        return ListView(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
          children: [
            const Text(
              'Order history',
              style: TextStyle(
                color: AppColors.dark,
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: -.6,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'The latest 300 orders. Click an order for details.',
              style: TextStyle(color: dashboardMuted, fontSize: 14),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 320,
                  child: TextField(
                    key: const ValueKey('history-search'),
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Search order, name or phone',
                      prefixIcon: Icon(Icons.search_rounded),
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                SegmentedButton<HistoryFilter>(
                  segments: [
                    for (final filter in HistoryFilter.values)
                      ButtonSegment(value: filter, label: Text(filter.label)),
                  ],
                  selected: {_filter},
                  showSelectedIcon: false,
                  onSelectionChanged: (selection) =>
                      setState(() => _filter = selection.first),
                  style: SegmentedButton.styleFrom(
                    selectedBackgroundColor: AppColors.dark,
                    selectedForegroundColor: Colors.white,
                    textStyle: const TextStyle(
                      fontFamily: AppTypography.fontFamily,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('history-export'),
                  onPressed: visible.isEmpty ? null : () => _copyCsv(visible),
                  icon: const Icon(Icons.content_copy_rounded, size: 18),
                  label: Text('Copy ${visible.length} as CSV'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (snapshot.hasError)
              const KitchenMessage(
                icon: Icons.cloud_off_outlined,
                title: 'Orders could not load',
                message: 'Check your internet connection and refresh.',
              )
            else if (!snapshot.hasData)
              const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(child: AppLoader()),
              )
            else
              _OrdersTable(orders: visible, onOpen: _open),
          ],
        );
      },
    );
  }
}

class _OrdersTable extends StatelessWidget {
  const _OrdersTable({required this.orders, required this.onOpen});

  final List<KitchenOrder> orders;
  final ValueChanged<KitchenOrder> onOpen;

  static const _columns = [
    ('Order', 2),
    ('Placed', 2),
    ('Customer', 3),
    ('Type', 2),
    ('Payment', 2),
    ('Status', 2),
    ('Total', 2),
  ];

  @override
  Widget build(BuildContext context) {
    Widget cell(int flex, Widget child) => Expanded(flex: flex, child: child);
    const header = TextStyle(
      color: dashboardMuted,
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
    );
    const body = TextStyle(color: AppColors.dark, fontSize: 13.5);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: dashboardLine),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
            child: Row(
              children: [
                for (final (label, flex) in _columns)
                  cell(
                    flex,
                    Text(
                      label,
                      textAlign: label == 'Total'
                          ? TextAlign.right
                          : TextAlign.left,
                      style: header,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: dashboardLine),
          if (orders.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'No orders match. Try a different search or filter.',
                style: TextStyle(color: dashboardMuted, fontSize: 14),
              ),
            ),
          for (final order in orders)
            InkWell(
              key: ValueKey('history-row-${order.id}'),
              onTap: () => onOpen(order),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: dashboardLine)),
                ),
                child: Row(
                  children: [
                    cell(
                      2,
                      Text(
                        order.orderNumber,
                        style: body.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    cell(2, Text(_dateTime(order.createdAt), style: body)),
                    cell(
                      3,
                      Text(
                        order.customerName.isEmpty
                            ? order.phone
                            : '${order.customerName} · ${order.phone}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: body,
                      ),
                    ),
                    cell(
                      2,
                      Text(order.isPickup ? 'Pickup' : 'Delivery', style: body),
                    ),
                    cell(2, Text(_payment(order), style: body)),
                    cell(
                      2,
                      Align(
                        alignment: Alignment.centerLeft,
                        child: KitchenStatusPill(status: order.status),
                      ),
                    ),
                    cell(
                      2,
                      Text(
                        formatUsd(order.totalCents / 100),
                        textAlign: TextAlign.right,
                        style: body.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
