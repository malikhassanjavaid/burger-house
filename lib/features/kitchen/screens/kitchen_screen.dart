import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/cloud_functions_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../../core/widgets/app_back_button.dart';
import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_notification.dart';
import '../services/kitchen_service.dart';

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
    if (status == OrderStatuses.cancelled) {
      final confirmed = await _confirmCancel(order);
      if (confirmed != true || !mounted) return;
    }
    setState(() => _updating.add(order.id));
    try {
      await _service.updateStatus(order.id, status);
      if (!mounted) return;
      AppNotification.show(
        context,
        message: status == OrderStatuses.cancelled
            ? '${order.orderNumber} cancelled'
                  '${order.paidByCard && order.paymentStatus == 'paid' ? ' and refunded' : ''}.'
            : '${order.orderNumber} is now ${OrderStatuses.label(status).toLowerCase()}.',
        tone: AppNotificationTone.success,
      );
    } on CloudFunctionException catch (error) {
      if (!mounted) return;
      AppNotification.show(
        context,
        message: error.message,
        tone: AppNotificationTone.error,
      );
    } catch (_) {
      if (!mounted) return;
      AppNotification.show(
        context,
        message: 'The order could not be updated. Please try again.',
        tone: AppNotificationTone.error,
      );
    } finally {
      if (mounted) setState(() => _updating.remove(order.id));
    }
  }

  Future<bool?> _confirmCancel(KitchenOrder order) {
    final refund = order.paidByCard && order.paymentStatus == 'paid';
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Cancel ${order.orderNumber}?'),
        content: Text(
          refund
              ? 'The customer will be refunded '
                    '${formatUsd(order.totalCents / 100)} to their card.'
              : 'The customer will see this order as cancelled.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep order'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.red),
            child: Text(refund ? 'Cancel and refund' : 'Cancel order'),
          ),
        ],
      ),
    );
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
                      ? const _KitchenMessage(
                          icon: Icons.lock_outline_rounded,
                          title: 'Orders could not load',
                          message:
                              'This account may not be set up as Hungry Spot '
                              'staff, or the connection dropped.',
                        )
                      : snapshot.connectionState == ConnectionState.waiting
                      ? const Center(child: AppLoader())
                      : shown.isEmpty
                      ? _KitchenMessage(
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
                            return _KitchenOrderCard(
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
              const _LiveBadge(),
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

class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Orders update live',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFE8F7EE),
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 8, color: Color(0xFF15803D)),
            SizedBox(width: 6),
            Text(
              'Live',
              style: TextStyle(
                color: Color(0xFF15803D),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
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

class _KitchenOrderCard extends StatelessWidget {
  const _KitchenOrderCard({
    super.key,
    required this.order,
    required this.updating,
    required this.onMove,
  });

  final KitchenOrder order;
  final bool updating;
  final ValueChanged<String> onMove;

  String get _age {
    final createdAt = order.createdAt;
    if (createdAt == null) return 'Just now';
    final minutes = DateTime.now().difference(createdAt).inMinutes;
    if (minutes < 1) return 'Just now';
    if (minutes < 60) return '$minutes min ago';
    final hours = minutes ~/ 60;
    if (hours < 24) return '$hours h ${minutes % 60} min ago';
    return '${createdAt.day}/${createdAt.month} '
        '${createdAt.hour.toString().padLeft(2, '0')}:'
        '${createdAt.minute.toString().padLeft(2, '0')}';
  }

  String get _payment {
    final total = formatUsd(order.totalCents / 100);
    if (order.paymentStatus == 'refunded') return 'Card · refunded $total';
    if (order.paidByCard) return 'Card · paid $total';
    if (order.paymentStatus == 'paid') return 'Cash · collected $total';
    if (order.status == OrderStatuses.cancelled) return 'Cash · not collected';
    return 'Cash · collect $total';
  }

  Future<void> _call() async {
    final number = order.phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (number.isEmpty) return;
    await launchUrl(Uri(scheme: 'tel', path: number));
  }

  @override
  Widget build(BuildContext context) {
    final next = order.nextStatus;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A111827),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.orderNumber,
                      style: const TextStyle(
                        color: _ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$_age · ${order.isPickup ? 'Pickup' : 'Delivery'}',
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              _StatusPill(status: order.status),
            ],
          ),
          const SizedBox(height: 12),
          for (final item in order.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 30,
                    child: Text(
                      '${item.quantity}×',
                      style: const TextStyle(
                        color: AppColors.red,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: const TextStyle(
                            color: _ink,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (item.details.isNotEmpty)
                          Text(
                            item.details,
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                        if (item.instructions.isNotEmpty)
                          Text(
                            '“${item.instructions}”',
                            style: const TextStyle(
                              color: _ink,
                              fontSize: 12.5,
                              height: 1.35,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: _line),
          ),
          _DetailLine(
            icon: Icons.person_outline_rounded,
            text: order.customerName.isEmpty
                ? order.phone
                : '${order.customerName} · ${order.phone}',
            onTap: order.phone.isEmpty ? null : _call,
            actionIcon: Icons.call_rounded,
          ),
          if (!order.isPickup && order.address.isNotEmpty)
            _DetailLine(icon: Icons.place_outlined, text: order.address),
          if (order.notes.isNotEmpty)
            _DetailLine(icon: Icons.sticky_note_2_outlined, text: order.notes),
          _DetailLine(
            icon: order.paidByCard
                ? Icons.credit_card_rounded
                : Icons.payments_outlined,
            text: _payment,
            strong: true,
          ),
          if (next != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton(
                key: ValueKey('kitchen-advance-${order.id}'),
                onPressed: updating ? null : () => onMove(next),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.red,
                  disabledBackgroundColor: AppColors.red.withValues(alpha: .5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontFamily: AppTypography.fontFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: updating
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      )
                    : Text(OrderStatuses.actionLabel(next)),
              ),
            ),
            Center(
              child: TextButton(
                key: ValueKey('kitchen-cancel-${order.id}'),
                onPressed: updating
                    ? null
                    : () => onMove(OrderStatuses.cancelled),
                style: TextButton.styleFrom(foregroundColor: _muted),
                child: const Text('Cancel order'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({
    required this.icon,
    required this.text,
    this.onTap,
    this.actionIcon,
    this.strong = false,
  });

  final IconData icon;
  final String text;
  final VoidCallback? onTap;
  final IconData? actionIcon;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: _muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: _ink,
                fontSize: 13.5,
                height: 1.35,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (onTap != null && actionIcon != null)
            Icon(actionIcon, size: 18, color: AppColors.red),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: row,
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (status) {
      OrderStatuses.placed => (AppColors.blush, AppColors.redDark),
      OrderStatuses.preparing => (
        const Color(0xFFFEF3C7),
        const Color(0xFF92400E),
      ),
      OrderStatuses.outForDelivery ||
      OrderStatuses.readyForPickup => (const Color(0xFFE5E7EB), _ink),
      OrderStatuses.delivered || OrderStatuses.collected => (
        const Color(0xFFDCFCE7),
        const Color(0xFF166534),
      ),
      _ => (const Color(0xFFF3F4F6), _muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        OrderStatuses.label(status),
        style: TextStyle(
          color: foreground,
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _KitchenMessage extends StatelessWidget {
  const _KitchenMessage({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: _muted),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _ink,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _muted,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
