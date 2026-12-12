import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_notification.dart';
import '../../kitchen/services/kitchen_service.dart';
import '../../kitchen/widgets/kitchen_order_card.dart';
import '../services/live_sales.dart';
import '../widgets/charts.dart';
import '../widgets/dashboard_widgets.dart';
import '../widgets/order_details_panel.dart';
import '../widgets/revenue_hero.dart';

/// The four groups an order moves through on the dashboard.
enum OrderStage {
  fresh('New', 'Waiting to start', 'assets/images/stage_new.png'),
  preparing('Preparing', 'In the kitchen', 'assets/images/stage_preparing.png'),
  leaving(
    'Ready / On the way',
    'Leaving the store',
    'assets/images/stage_on_the_way.png',
  ),
  completed('Completed', 'Finished today', 'assets/images/stage_completed.png');

  const OrderStage(this.label, this.hint, this.image);

  final String label;
  final String hint;
  final String image;

  bool contains(String status) => switch (this) {
    OrderStage.fresh => status == OrderStatuses.placed,
    OrderStage.preparing => status == OrderStatuses.preparing,
    OrderStage.leaving =>
      status == OrderStatuses.outForDelivery ||
          status == OrderStatuses.readyForPickup,
    OrderStage.completed =>
      status == OrderStatuses.delivered || status == OrderStatuses.collected,
  };
}

/// The manager's live page: today's revenue, how many orders are at each
/// stage, and the orders themselves with their next step.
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
  /// Enough for today and yesterday, which the comparison needs.
  static const _limit = 300;
  static const _shownAtFirst = 8;

  late final Stream<List<KitchenOrder>> _orders = widget.service.watchOrders(
    limit: _limit,
  );
  final _search = TextEditingController();
  final Set<String> _updating = {};

  /// Orders that arrived while the page was open and haven't been touched.
  final Set<String> _fresh = {};
  Set<String>? _knownIds;
  int _reportedNew = -1;
  OrderStage? _stage;
  bool _showAll = false;

  /// Keeps the clock and the waiting times moving between orders.
  late final Timer _clock = Timer.periodic(
    const Duration(seconds: 30),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    _clock;
  }

  @override
  void dispose() {
    _clock.cancel();
    _search.dispose();
    super.dispose();
  }

  void _noticeNewOrders(List<KitchenOrder> orders) {
    final placed = orders.where((o) => o.status == OrderStatuses.placed);
    final ids = orders.map((o) => o.id).toSet();
    final known = _knownIds;
    _knownIds = ids;
    final waiting = placed.length;
    if (waiting != _reportedNew) {
      _reportedNew = waiting;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onNewOrderCount(waiting);
      });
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
              '${usd(order.totalCents / 100)}',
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
        final sales = LiveSales.from(orders, now: now, limit: _limit);

        List<KitchenOrder> inStage(OrderStage stage) {
          final list = orders.where((o) => stage.contains(o.status));
          if (stage == OrderStage.completed) {
            return list
                .where((o) => !(o.createdAt ?? now).isBefore(today))
                .toList();
          }
          // Whoever has waited longest comes first.
          return list.toList()..sort(
            (a, b) => (a.createdAt ?? now).compareTo(b.createdAt ?? now),
          );
        }

        final stages = {for (final s in OrderStage.values) s: inStage(s)};
        final active = [
          for (final s in OrderStage.values)
            if (s != OrderStage.completed) ...stages[s]!,
        ];
        final selected = _stage;
        final searching = _search.text.trim().isNotEmpty;
        final pool = selected != null
            ? stages[selected]!
            : searching
            ? [...active, ...stages[OrderStage.completed]!]
            : active;
        final found = pool.where((o) => orderMatches(o, _search.text)).toList();
        final rows = _showAll ? found : found.take(_shownAtFirst).toList();

        return ListView(
          padding: const EdgeInsets.fromLTRB(32, 30, 32, 34),
          children: [
            DashboardHeader(
              title: 'Live orders',
              subtitle: longDateTime(now),
              trailing: DashboardSearchField(
                key: const ValueKey('live-search'),
                controller: _search,
                onChanged: () => setState(() {}),
              ),
            ),
            const SizedBox(height: 22),
            RevenueHero(
              title: 'Revenue today',
              revenueCents: sales.revenueCents,
              previousCents: sales.yesterdayCents,
              comparison: 'this time yesterday',
              note: 'Cancelled orders are not counted',
              stats: [
                ('${sales.orders}', sales.orders == 1 ? 'order' : 'orders'),
                (
                  sales.orders == 0
                      ? '–'
                      : usd(sales.revenueCents / sales.orders / 100),
                  'average',
                ),
                (
                  sales.averagePrepMinutes == null
                      ? '–'
                      : '${sales.averagePrepMinutes} min',
                  'prep time',
                ),
              ],
              chartLabel:
                  'Sales by hour today, total '
                  '${usd(sales.revenueCents / 100)}',
              points: [
                for (var i = 0; i < sales.hourlyCents.length; i++)
                  ChartPoint(
                    label: hourLabel(sales.firstHour + i),
                    value: sales.hourlyCents[i] / 100,
                    tooltip:
                        '${hourLabel(sales.firstHour + i)} to '
                        '${hourLabel(sales.firstHour + i + 1)}\n'
                        '${usd(sales.hourlyCents[i] / 100)} from '
                        '${countOf(sales.hourlyOrders[i], 'order')}',
                  ),
              ],
            ),
            const SizedBox(height: 20),
            _StageTiles(
              counts: {
                for (final entry in stages.entries)
                  entry.key: entry.value.length,
              },
              selected: selected,
              onSelect: (stage) => setState(() {
                _stage = stage == _stage ? null : stage;
                _showAll = false;
              }),
            ),
            const SizedBox(height: 20),
            DashboardColumns(
              rightWidth: 270,
              left: DashboardPanel(
                title: selected == null ? 'Active orders' : selected.label,
                gap: 10,
                trailing: selected != null
                    ? _PanelLink(
                        label: 'Show all active',
                        onPressed: () => setState(() => _stage = null),
                      )
                    : found.length > _shownAtFirst
                    ? _PanelLink(
                        label: _showAll
                            ? 'Show fewer'
                            : 'See all ${found.length}',
                        onPressed: () => setState(() => _showAll = !_showAll),
                      )
                    : null,
                child: rows.isEmpty
                    ? DashboardEmpty(
                        searching
                            ? 'No order matches that search. Older orders are '
                                  'in Order history.'
                            : selected == null
                            ? 'No active orders right now. New ones appear '
                                  'here the moment a customer orders.'
                            : 'No orders at this stage right now.',
                      )
                    : _OrdersTable(
                        orders: rows,
                        now: now,
                        fresh: _fresh,
                        updating: _updating,
                        onMove: _move,
                        onOpen: (order) =>
                            showOrderDetails(context, widget.service, order),
                      ),
              ),
              right: DashboardPanel(
                title: 'Best sellers',
                trailing: const Text(
                  'sold today',
                  style: TextStyle(
                    color: DashboardColors.muted,
                    fontSize: 13.5,
                  ),
                ),
                child: sales.bestSellers.isEmpty
                    ? const DashboardEmpty('Nothing sold yet today.')
                    : BestSellers(
                        items: [
                          for (final item in sales.bestSellers)
                            (
                              id: item.menuItemId,
                              name: item.name,
                              value: item.quantity,
                              label: '${item.quantity}',
                              tooltip:
                                  '${item.quantity} sold for '
                                  '${usd(item.revenueCents / 100)}',
                            ),
                        ],
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PanelLink extends StatelessWidget {
  const _PanelLink({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: DashboardColors.redDeep,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(
          fontFamily: 'Plus Jakarta Sans',
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Text(label),
    );
  }
}

/// Four illustrated counters. Clicking one shows only those orders.
class _StageTiles extends StatelessWidget {
  const _StageTiles({
    required this.counts,
    required this.selected,
    required this.onSelect,
  });

  final Map<OrderStage, int> counts;
  final OrderStage? selected;
  final ValueChanged<OrderStage> onSelect;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 16.0;
        final perRow = constraints.maxWidth >= 940
            ? 4
            : constraints.maxWidth >= 480
            ? 2
            : 1;
        // Floor, so rounding never pushes the last tile to a new row.
        final width = ((constraints.maxWidth - gap * (perRow - 1)) / perRow)
            .floorToDouble();
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final stage in OrderStage.values)
              SizedBox(
                width: width,
                child: _StageTile(
                  key: ValueKey('stage-${stage.name}'),
                  stage: stage,
                  count: counts[stage] ?? 0,
                  selected: stage == selected,
                  onTap: () => onSelect(stage),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StageTile extends StatelessWidget {
  const _StageTile({
    super.key,
    required this.stage,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final OrderStage stage;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${stage.label}: $count. Show these orders',
      excludeSemantics: true,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: selected ? DashboardColors.red : DashboardColors.line,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: DashboardColors.blush,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            child: Row(
              children: [
                Image.asset(
                  stage.image,
                  width: 66,
                  height: 66,
                  filterQuality: FilterQuality.medium,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$count',
                        style: const TextStyle(
                          color: DashboardColors.ink,
                          fontSize: 32,
                          height: 1.05,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -1.2,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          stage.label,
                          style: const TextStyle(
                            color: DashboardColors.ink,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        stage.hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: DashboardColors.muted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OrdersTable extends StatelessWidget {
  const _OrdersTable({
    required this.orders,
    required this.now,
    required this.fresh,
    required this.updating,
    required this.onMove,
    required this.onOpen,
  });

  final List<KitchenOrder> orders;
  final DateTime now;
  final Set<String> fresh;
  final Set<String> updating;
  final Future<void> Function(KitchenOrder order, String status) onMove;
  final ValueChanged<KitchenOrder> onOpen;

  static const _minWidth = 760.0;

  static Widget _cells(List<Widget> cells) => Row(
    children: [
      Expanded(flex: 10, child: cells[0]),
      const SizedBox(width: 14),
      Expanded(flex: 10, child: cells[1]),
      const SizedBox(width: 14),
      SizedBox(width: 78, child: cells[2]),
      SizedBox(width: 106, child: cells[3]),
      SizedBox(width: 82, child: cells[4]),
      SizedBox(width: 132, child: cells[5]),
    ],
  );

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(color: DashboardColors.muted, fontSize: 13.5);
    final table = Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _cells(const [
            Text('Order', style: head),
            Text('Items', style: head),
            Text('Waiting', style: head),
            Text('Stage', style: head),
            Text('Total', style: head),
            Text('Next step', style: head),
          ]),
        ),
        for (final order in orders)
          _OrderRow(
            key: ValueKey('live-row-${order.id}'),
            order: order,
            now: now,
            fresh: fresh.contains(order.id),
            updating: updating.contains(order.id),
            onMove: (status) => onMove(order, status),
            onOpen: () => onOpen(order),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= _minWidth
          ? table
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(width: _minWidth, child: table),
            ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({
    super.key,
    required this.order,
    required this.now,
    required this.fresh,
    required this.updating,
    required this.onMove,
    required this.onOpen,
  });

  final KitchenOrder order;
  final DateTime now;
  final bool fresh;
  final bool updating;
  final ValueChanged<String> onMove;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    const body = TextStyle(
      color: DashboardColors.ink,
      fontSize: 14,
      height: 1.35,
    );
    final waited = now.difference(order.createdAt ?? now);
    final late = !order.isFinished && waited.inMinutes >= 30;
    final first = order.items.isEmpty ? null : order.items.first;

    return Material(
      // Orders that arrived while the page was open stay tinted until
      // someone acts on them.
      color: fresh ? DashboardColors.blush : Colors.transparent,
      child: InkWell(
        onTap: onOpen,
        hoverColor: DashboardColors.page,
        child: Container(
          constraints: const BoxConstraints(minHeight: 61),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: DashboardColors.line)),
          ),
          child: _OrdersTable._cells([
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
                        style: const TextStyle(
                          color: DashboardColors.muted,
                          fontSize: 12.5,
                        ),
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
            Text(
              order.isFinished
                  ? clockTime(order.createdAt ?? now)
                  : waitingFor(waited),
              style: body.copyWith(
                color: late ? DashboardColors.late : null,
                fontWeight: late ? FontWeight.w700 : null,
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: StagePill(status: order.status),
            ),
            Text(
              usd(order.totalCents / 100),
              style: body.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            NextStepButton(
              key: ValueKey('live-advance-${order.id}'),
              order: order,
              updating: updating,
              onMove: onMove,
            ),
          ]),
        ),
      ),
    );
  }
}
