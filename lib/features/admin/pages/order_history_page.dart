import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_notification.dart';
import '../../kitchen/services/kitchen_service.dart';
import '../../kitchen/widgets/kitchen_order_card.dart';
import '../widgets/dashboard_widgets.dart';
import '../widgets/order_details_panel.dart';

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
        paymentLabel(order),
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

  List<KitchenOrder> _visible(List<KitchenOrder> orders) => orders
      .where((o) => _filter.matches(o) && orderMatches(o, _search.text))
      .toList();

  Future<void> _copyCsv(List<KitchenOrder> orders) async {
    await Clipboard.setData(ClipboardData(text: ordersToCsv(orders)));
    if (!mounted) return;
    AppNotification.show(
      context,
      message:
          'Copied ${countOf(orders.length, 'order')}. '
          'Paste into Excel or Google Sheets.',
      tone: AppNotificationTone.success,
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
          padding: const EdgeInsets.fromLTRB(32, 30, 32, 34),
          children: [
            DashboardHeader(
              title: 'Order history',
              subtitle: 'The latest 300 orders',
              trailing: DashboardSearchField(
                key: const ValueKey('history-search'),
                controller: _search,
                onChanged: () => setState(() {}),
              ),
            ),
            const SizedBox(height: 22),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                DashboardSegments<HistoryFilter>(
                  values: HistoryFilter.values,
                  selected: _filter,
                  label: (filter) => filter.label,
                  onSelect: (filter) => setState(() => _filter = filter),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('history-export'),
                  onPressed: visible.isEmpty ? null : () => _copyCsv(visible),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: DashboardColors.ink,
                    backgroundColor: Colors.white,
                    minimumSize: const Size(0, 46),
                    side: const BorderSide(color: DashboardColors.line),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.content_copy_rounded, size: 18),
                  label: Text('Copy ${visible.length} for Excel'),
                ),
              ],
            ),
            const SizedBox(height: 18),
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
              _OrdersTable(
                orders: visible,
                onOpen: (order) =>
                    showOrderDetails(context, widget.service, order),
              ),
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

  static const _minWidth = 860.0;

  static Widget _cells(List<Widget> cells) => Row(
    children: [
      Expanded(flex: 11, child: cells[0]),
      const SizedBox(width: 14),
      Expanded(flex: 11, child: cells[1]),
      const SizedBox(width: 14),
      SizedBox(width: 138, child: cells[2]),
      SizedBox(width: 136, child: cells[3]),
      SizedBox(width: 108, child: cells[4]),
      SizedBox(width: 82, child: cells[5]),
    ],
  );

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(color: DashboardColors.muted, fontSize: 13.5);
    const body = TextStyle(
      color: DashboardColors.ink,
      fontSize: 14,
      height: 1.35,
    );
    const small = TextStyle(color: DashboardColors.muted, fontSize: 12.5);

    Widget row(KitchenOrder order) {
      final first = order.items.isEmpty ? null : order.items.first;
      return Material(
        key: ValueKey('history-row-${order.id}'),
        color: Colors.transparent,
        child: InkWell(
          onTap: () => onOpen(order),
          hoverColor: DashboardColors.page,
          child: Container(
            constraints: const BoxConstraints(minHeight: 61),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: DashboardColors.line)),
            ),
            child: _cells([
              Row(
                children: [
                  FoodPhoto(menuItemId: first?.menuItemId, name: first?.name),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          order.customerName.isEmpty
                              ? order.phone
                              : order.customerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: body.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          order.orderNumber,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Text(
                itemsLine(order),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: body,
              ),
              Text(_dateTime(order.createdAt), style: body),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(order.isPickup ? 'Pickup' : 'Delivery', style: body),
                  Text(
                    paymentLabel(order),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: StagePill(status: order.status),
              ),
              Text(
                usd(order.totalCents / 100),
                textAlign: TextAlign.right,
                style: body.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ]),
          ),
        ),
      );
    }

    final table = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _cells(const [
            Text('Order', style: head),
            Text('Items', style: head),
            Text('Placed', style: head),
            Text('Type', style: head),
            Text('Stage', style: head),
            Text('Total', textAlign: TextAlign.right, style: head),
          ]),
        ),
        if (orders.isEmpty)
          const DashboardEmpty(
            'No orders match. Try a different search or filter.',
          ),
        for (final order in orders) row(order),
      ],
    );
    return DashboardPanel(
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth >= _minWidth
            ? table
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(width: _minWidth, child: table),
              ),
      ),
    );
  }
}
