import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../kitchen/services/kitchen_service.dart';
import 'pages/analytics_page.dart';
import 'pages/live_board_page.dart';
import 'pages/order_history_page.dart';
import 'services/admin_analytics_service.dart';
import 'widgets/dashboard_widgets.dart';

enum AdminSection { live, analytics, history }

/// Sidebar navigation around the three dashboard pages.
class AdminShell extends StatefulWidget {
  const AdminShell({
    super.key,
    required this.user,
    this.kitchenService,
    this.analyticsService,
  });

  final User? user;

  /// Injected in tests.
  final KitchenService? kitchenService;
  final AdminAnalyticsService? analyticsService;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  late final KitchenService _kitchen =
      widget.kitchenService ?? KitchenService();
  late final AdminAnalyticsService _analytics =
      widget.analyticsService ?? AdminAnalyticsService();
  AdminSection _section = AdminSection.live;
  int _newOrders = 0;

  @override
  Widget build(BuildContext context) {
    final page = switch (_section) {
      AdminSection.live => LiveBoardPage(
        service: _kitchen,
        onNewOrderCount: (count) {
          if (count != _newOrders) setState(() => _newOrders = count);
        },
      ),
      AdminSection.analytics => AnalyticsPage(service: _analytics),
      AdminSection.history => OrderHistoryPage(service: _kitchen),
    };

    // The browser tab shows how many orders are waiting, so the manager
    // notices new orders even from another tab.
    return Title(
      title: _newOrders > 0
          ? '($_newOrders) New orders · Hungry Spot Manager'
          : 'Hungry Spot Manager',
      color: DashboardColors.red,
      child: Scaffold(
        backgroundColor: DashboardColors.page,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 1000;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Sidebar(
                  compact: compact,
                  section: _section,
                  newOrders: _newOrders,
                  email: widget.user?.email ?? '',
                  onSelect: (section) => setState(() => _section = section),
                ),
                Expanded(child: page),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.compact,
    required this.section,
    required this.newOrders,
    required this.email,
    required this.onSelect,
  });

  final bool compact;
  final AdminSection section;
  final int newOrders;
  final String email;
  final ValueChanged<AdminSection> onSelect;

  @override
  Widget build(BuildContext context) {
    final items = [
      (AdminSection.live, Icons.dashboard_rounded, 'Live orders'),
      (AdminSection.analytics, Icons.bar_chart_rounded, 'Sales analytics'),
      (AdminSection.history, Icons.receipt_long_rounded, 'Order history'),
    ];
    return Container(
      width: compact ? 84 : 220,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: DashboardColors.line)),
      ),
      padding: EdgeInsets.fromLTRB(
        compact ? 12 : 18,
        compact ? 22 : 24,
        compact ? 12 : 18,
        22,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(left: compact ? 0 : 12),
            child: Align(
              alignment: compact ? Alignment.center : Alignment.centerLeft,
              child: DashboardLogo(width: compact ? 58 : 118),
            ),
          ),
          SizedBox(height: compact ? 26 : 30),
          for (final (value, icon, label) in items) ...[
            _NavItem(
              key: ValueKey('admin-nav-${value.name}'),
              compact: compact,
              icon: icon,
              label: label,
              selected: section == value,
              badge: value == AdminSection.live && newOrders > 0
                  ? newOrders
                  : null,
              onTap: () => onSelect(value),
            ),
            const SizedBox(height: 4),
          ],
          const Spacer(),
          if (!compact && email.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 14, bottom: 8),
              child: Text(
                email,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: DashboardColors.muted,
                  fontSize: 13,
                ),
              ),
            ),
          _NavItem(
            compact: compact,
            icon: Icons.logout_rounded,
            label: 'Sign out',
            selected: false,
            onTap: () => unawaited(FirebaseAuth.instance.signOut()),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    super.key,
    required this.compact,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final bool compact;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final color = selected ? DashboardColors.redDeep : const Color(0xFF5F5558);
    final content = Row(
      mainAxisAlignment: compact
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [
        Badge(
          isLabelVisible: compact && badge != null,
          label: Text('${badge ?? ''}'),
          backgroundColor: DashboardColors.red,
          child: Icon(icon, size: 22, color: color),
        ),
        if (!compact) ...[
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 14.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (badge != null)
            Container(
              key: const ValueKey('admin-new-badge'),
              constraints: const BoxConstraints(minWidth: 24),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: DashboardColors.red,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '$badge',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ],
    );
    final item = Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? DashboardColors.blush : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 0 : 14,
              vertical: 11,
            ),
            child: content,
          ),
        ),
      ),
    );
    // Icon-only sidebar: show the name on hover.
    return compact ? Tooltip(message: label, child: item) : item;
  }
}
