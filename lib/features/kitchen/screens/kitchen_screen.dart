import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_back_button.dart';
import '../../../core/widgets/app_loader.dart';
import '../services/kitchen_service.dart';
import '../widgets/kitchen_order_card.dart';

const _ink = AppColors.dark;
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);
const _surface = Color(0xFFF6F7F9);

/// The restaurant's live order board: new orders appear instantly and each
/// card offers exactly one next step.
class KitchenScreen extends StatefulWidget {
  const KitchenScreen({super.key, this.service});

  /// Injected in tests.
  final KitchenService? service;

  @override
  State<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends State<KitchenScreen> {
  late final KitchenService _service = widget.service ?? KitchenService();
  late final Stream<List<KitchenOrder>> _orders = _service.watchOrders();
  final Set<String> _updating = {};
  bool _showCompleted = false;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    // Keep "5 min ago" labels honest.
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _move(KitchenOrder order, String status) async {
    try {
      await KitchenActions.move(
        context,
        _service,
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
    return Scaffold(
      backgroundColor: _surface,
      body: SafeArea(
        bottom: false,
        child: StreamBuilder<List<KitchenOrder>>(
          stream: _orders,
          builder: (context, snapshot) {
            final orders = snapshot.data ?? const <KitchenOrder>[];
            final active = orders.where((o) => !o.isFinished).toList()
              ..sort(
                (a, b) => (a.createdAt ?? DateTime.now()).compareTo(
                  b.createdAt ?? DateTime.now(),
                ),
              );
            final completed = orders.where((o) => o.isFinished).toList();
            final shown = _showCompleted ? completed : active;

            return Column(
              children: [
                _KitchenHeader(
                  activeCount: active.length,
                  showCompleted: _showCompleted,
                  onShowCompleted: (value) =>
                      setState(() => _showCompleted = value),
                ),
                Expanded(
                  child: snapshot.hasError
                      ? const KitchenMessage(
                          icon: Icons.lock_outline_rounded,
                          title: 'Orders could not load',
                          message:
                              'This account may not be set up as Hungry Spot '
                              'staff, or the connection dropped.',
                        )
                      : snapshot.connectionState == ConnectionState.waiting
                      ? const Center(child: AppLoader())
                      : shown.isEmpty
                      ? KitchenMessage(
                          icon: _showCompleted
                              ? Icons.inventory_2_outlined
                              : Icons.soup_kitchen_outlined,
                          title: _showCompleted
                              ? 'No completed orders yet'
                              : 'No active orders',
                          message: _showCompleted
                              ? 'Delivered, collected and cancelled orders '
                                    'show up here.'
                              : 'New orders appear here the moment a '
                                    'customer places them.',
                        )
                      : ListView.separated(
                          key: const ValueKey('kitchen-orders'),
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
                          itemCount: shown.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final order = shown[index];
                            return KitchenOrderCard(
                              key: ValueKey('kitchen-order-${order.id}'),
                              order: order,
                              updating: _updating.contains(order.id),
                              onMove: (status) => _move(order, status),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _KitchenHeader extends StatelessWidget {
  const _KitchenHeader({
    required this.activeCount,
    required this.showCompleted,
    required this.onShowCompleted,
  });

  final int activeCount;
  final bool showCompleted;
  final ValueChanged<bool> onShowCompleted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppBackButton(
                onPressed: () => Navigator.pop(context),
                tooltip: 'Back to profile',
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Text(
                  'Kitchen',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.4,
                  ),
                ),
              ),
              const KitchenLiveBadge(),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _line),
            ),
            child: Row(
              children: [
                _SegmentButton(
                  key: const ValueKey('kitchen-tab-active'),
                  label: 'Active ($activeCount)',
                  selected: !showCompleted,
                  onTap: () => onShowCompleted(false),
                ),
                _SegmentButton(
                  key: const ValueKey('kitchen-tab-completed'),
                  label: 'Completed',
                  selected: showCompleted,
                  onTap: () => onShowCompleted(true),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? _ink : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              height: 40,
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? Colors.white : _muted,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
