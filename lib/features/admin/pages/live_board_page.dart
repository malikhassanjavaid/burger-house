import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_notification.dart';
import '../../kitchen/services/kitchen_service.dart';
import '../../kitchen/widgets/kitchen_order_card.dart';
import '../widgets/dashboard_widgets.dart';

/// The manager's live board: today's numbers on top, then one column per
/// stage. Orders move between columns the moment their status changes.
class LiveBoardPage extends StatefulWidget {
  const LiveBoardPage({
    super.key,
    required this.service,
    required this.onNewOrderCount,
  });

  final KitchenService service;

  /// Reports how many orders are waiting to be started.
  final ValueChanged<int> onNewOrderCount;

  @override
  State<LiveBoardPage> createState() => _LiveBoardPageState();
}

class _LiveBoardPageState extends State<LiveBoardPage> {
  late final Stream<List<KitchenOrder>> _orders = widget.service.watchOrders(
    limit: 150,
  );
  final Set<String> _updating = {};

  /// Orders that arrived while the board was open and haven't been touched.
  final Set<String> _fresh = {};
  Set<String>? _knownIds;
  int _reportedNew = -1;

  void _noticeNewOrders(List<KitchenOrder> orders) {
    final placed = orders.where((o) => o.status == OrderStatuses.placed);
    final ids = orders.map((o) => o.id).toSet();
    final known = _knownIds;
    _knownIds = ids;
    final waiting = placed.length;
    if (waiting != _reportedNew) {
      _reportedNew = waiting;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => widget.onNewOrderCount(waiting),
      );
    }
    _fresh.removeWhere((id) => !placed.any((order) => order.id == id));
    if (known == null) return; // First load: nothing is "new" yet.
    final arrivals = placed.where((order) => !known.contains(order.id));
    for (final order in arrivals) {
      _fresh.add(order.id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        AppNotification.show(
          context,
          message:
              'New order ${order.orderNumber} · '
              '${formatUsd(order.totalCents / 100)}',
          tone: AppNotificationTone.success,
        );
      });
    }
  }

  Future<void> _move(KitchenOrder order, String status) async {
    _fresh.remove(order.id);
    try {
      await KitchenActions.move(
        context,
        widget.service,
        order,
        status,
        onStart: () => setState(() => _updating.add(order.id)),
      );
    } finally {
      if (mounted) setState(() => _updating.remove(order.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<KitchenOrder>>(
      stream: _orders,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const KitchenMessage(
            icon: Icons.cloud_off_outlined,
            title: 'Orders could not load',
            message: 'Check your internet connection and refresh the page.',
          );
        }
        if (!snapshot.hasData) return const Center(child: AppLoader());

        final orders = snapshot.data!;
        _noticeNewOrders(orders);
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        bool isToday(KitchenOrder o) =>
            o.createdAt != null && !o.createdAt!.isBefore(today);
        final todays = orders.where(isToday).toList();
        final sold = todays.where((o) => o.status != OrderStatuses.cancelled);
        final revenueCents = sold.fold<int>(0, (sum, o) => sum + o.totalCents);

        List<KitchenOrder> oldestFirst(Iterable<KitchenOrder> list) =>
            list.toList()..sort(
              (a, b) => (a.createdAt ?? now).compareTo(b.createdAt ?? now),
            );

        final columns = [
          _BoardColumn(
            title: 'New',
            hint: 'Waiting to be started',
            orders: oldestFirst(
              orders.where((o) => o.status == OrderStatuses.placed),
            ),
          ),
          _BoardColumn(
            title: 'Preparing',
            hint: 'In the kitchen',
            orders: oldestFirst(
              orders.where((o) => o.status == OrderStatuses.preparing),
            ),
          ),
          _BoardColumn(
            title: 'Ready / On the way',
            hint: 'Out for delivery or waiting at the counter',
            orders: oldestFirst(
              orders.where(
                (o) =>
                    o.status == OrderStatuses.outForDelivery ||
                    o.status == OrderStatuses.readyForPickup,
              ),
            ),
          ),
          _BoardColumn(
            title: 'Completed today',
            hint: 'Delivered, collected or cancelled',
            orders: todays.where((o) => o.isFinished).take(30).toList(),
          ),
        ];
        final active = orders.where((o) => !o.isFinished).length;

        return Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _PageTitle(
                title: 'Live orders',
                subtitle:
                    'Updates instantly as customers order and staff '
                    'move orders along.',
              ),
              const SizedBox(height: 18),
              StatRow(
                children: [
                  StatTile(
                    icon: Icons.payments_outlined,
                    label: 'Revenue today',
                    value: formatUsd(revenueCents / 100),
                    detail: 'Excludes cancelled orders',
                  ),
                  StatTile(
                    icon: Icons.receipt_long_outlined,
                    label: 'Orders today',
                    value: '${sold.length}',
                    detail: '${todays.length - sold.length} cancelled',
                  ),
                  StatTile(
                    icon: Icons.local_fire_department_outlined,
                    label: 'In progress now',
                    value: '$active',
                    detail: '${columns[0].orders.length} waiting to start',
                  ),
                  StatTile(
                    icon: Icons.storefront_outlined,
                    label: 'Average order today',
                    value: sold.isEmpty
                        ? '—'
                        : formatUsd(revenueCents / sold.length / 100),
                    detail:
                        'Across ${sold.length} order${sold.length == 1 ? '' : 's'}',
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const gap = 14.0;
                    const minWidth = 262.0;
                    final fits =
                        (constraints.maxWidth - gap * 3) / 4 >= minWidth;
                    final width = fits
                        ? (constraints.maxWidth - gap * 3) / 4
                        : minWidth;
                    final board = Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < columns.length; i++) ...[
                          if (i > 0) const SizedBox(width: gap),
                          SizedBox(
                            width: width,
                            child: _ColumnView(
                              column: columns[i],
                              fresh: _fresh,
                              updating: _updating,
                              onMove: _move,
                            ),
                          ),
                        ],
                      ],
                    );
                    return fits
                        ? board
                        : SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: board,
                          );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PageTitle extends StatelessWidget {
  const _PageTitle({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppColors.dark,
            fontSize: 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -.6,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(color: dashboardMuted, fontSize: 14),
        ),
      ],
    );
  }
}

class _BoardColumn {
  const _BoardColumn({
    required this.title,
    required this.hint,
    required this.orders,
  });

  final String title;
  final String hint;
  final List<KitchenOrder> orders;
}

class _ColumnView extends StatelessWidget {
  const _ColumnView({
    required this.column,
    required this.fresh,
    required this.updating,
    required this.onMove,
  });

  final _BoardColumn column;
  final Set<String> fresh;
  final Set<String> updating;
  final Future<void> Function(KitchenOrder order, String status) onMove;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFEEF0F3),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        column.title,
                        style: const TextStyle(
                          color: AppColors.dark,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        column.hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: dashboardMuted,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${column.orders.length}',
                    style: const TextStyle(
                      color: AppColors.dark,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: column.orders.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'Nothing here',
                        style: TextStyle(color: dashboardMuted, fontSize: 13),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
                    itemCount: column.orders.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final order = column.orders[index];
                      final card = KitchenOrderCard(
                        key: ValueKey('board-order-${order.id}'),
                        order: order,
                        updating: updating.contains(order.id),
                        onMove: (status) => onMove(order, status),
                      );
                      if (!fresh.contains(order.id)) return card;
                      // Orders that arrived while watching get a red ring
                      // until someone acts on them.
                      return DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppColors.red, width: 2),
                        ),
                        child: card,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
