import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/widgets/app_notification.dart';
import '../home/services/menu_availability.dart';
import '../kitchen/services/kitchen_service.dart';
import 'pages/analytics_page.dart';
import 'pages/live_board_page.dart';
import 'pages/menu_page.dart';
import 'pages/order_history_page.dart';
import 'services/admin_analytics_service.dart';
import 'services/order_alert.dart';
import 'services/photo_picker.dart';
import 'services/staff_profile_service.dart';
import 'widgets/account_menu.dart';
import 'widgets/dashboard_icons.dart';
import 'widgets/dashboard_widgets.dart';
import 'widgets/edit_profile_dialog.dart';

enum AdminSection { live, menu, analytics, history }

/// Sidebar navigation around the dashboard pages.
class AdminShell extends StatefulWidget {
  const AdminShell({
    super.key,
    required this.user,
    this.kitchenService,
    this.analyticsService,
    this.profileService,
    this.menuAvailability,
    this.orderAlert,
    this.pickPhoto = pickProfilePhoto,
  });

  final User? user;

  /// Injected in tests.
  final KitchenService? kitchenService;
  final AdminAnalyticsService? analyticsService;
  final StaffProfileService? profileService;
  final MenuAvailability? menuAvailability;
  final OrderAlert? orderAlert;
  final PickPhoto pickPhoto;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  late final KitchenService _kitchen =
      widget.kitchenService ?? KitchenService();
  late final AdminAnalyticsService _analytics =
      widget.analyticsService ?? AdminAnalyticsService();
  AdminSection _section = AdminSection.live;
  late final MenuAvailability _menu =
      widget.menuAvailability ?? MenuAvailability();

  late final OrderAlert _alert = widget.orderAlert ?? OrderAlert();
  late final StreamSubscription<List<KitchenOrder>> _ordersSubscription;
  late final Timer _clock;
  List<KitchenOrder> _orders = const [];
  Set<String>? _knownOrders;
  int _newOrders = 0;

  late final StaffProfileService? _profiles =
      widget.profileService ??
      (widget.user == null ? null : StaffProfileService(widget.user!));
  late StaffProfile _profile = StaffProfile.from(
    name: widget.user?.displayName,
    email: widget.user?.email,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_loadPhoto());
    unawaited(_alert.load());
    // Followed here rather than on one page, so a new order is noticed from
    // every page. The same query is shared, so it costs no extra reads.
    _ordersSubscription = _kitchen
        .watchOrders(limit: LiveBoardPage.limit)
        .listen(_noticeOrders, onError: (_) {});
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => _countNew());
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _clock.cancel();
    _ordersSubscription.cancel();
    if (widget.orderAlert == null) _alert.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyUpEvent) unawaited(_alert.unlock());
    return false;
  }

  Iterable<KitchenOrder> get _waiting {
    final now = DateTime.now();
    return _orders.where(
      (order) => order.status == OrderStatuses.placed && order.isCurrent(now),
    );
  }

  void _countNew() {
    final count = _waiting.length;
    if (mounted && count != _newOrders) setState(() => _newOrders = count);
  }

  void _noticeOrders(List<KitchenOrder> orders) {
    _orders = orders;
    _countNew();
    final known = _knownOrders;
    final arrivals = known == null
        ? const <KitchenOrder>[] // First load: nothing is "new" yet.
        : [
            for (final order in _waiting)
              if (!known.contains(order.id)) order,
          ];
    _knownOrders = {...?known, for (final order in orders) order.id};
    if (arrivals.isEmpty || !mounted) return;
    _alert.ring();
    final order = arrivals.first;
    AppNotification.show(
      context,
      message: arrivals.length == 1
          ? 'New order ${order.orderNumber} · ${usd(order.totalCents / 100)}'
          : '${arrivals.length} new orders',
      tone: AppNotificationTone.success,
      actionLabel: _section == AdminSection.live ? null : 'VIEW',
      onAction: () => setState(() => _section = AdminSection.live),
    );
  }

  Future<void> _loadPhoto() async {
    try {
      final photo = await _profiles?.loadPhoto();
      if (photo != null) _showProfile(photo: photo);
    } catch (_) {
      // The initials stay; a missing picture must not get in the way.
    }
  }

  void _showProfile({String? name, required Uint8List? photo}) {
    if (!mounted) return;
    setState(
      () => _profile = StaffProfile.from(
        name: name ?? _profile.name,
        email: _profile.email,
        photo: photo,
      ),
    );
  }

  Future<void> _changePhoto() async {
    try {
      final photo = await widget.pickPhoto();
      if (photo == null) return;
      await _profiles?.savePhoto(photo);
      if (!mounted) return;
      _showProfile(photo: photo);
      AppNotification.show(
        context,
        message: 'Your new photo is saved.',
        tone: AppNotificationTone.success,
      );
    } catch (error) {
      if (!mounted) return;
      AppNotification.show(
        context,
        message: photoProblem(error),
        tone: AppNotificationTone.error,
      );
    }
  }

  Future<void> _saveProfile(String name, Uint8List? photo) async {
    if (photo != _profile.photo) {
      await _profiles?.savePhoto(photo);
      _showProfile(photo: photo);
    }
    if (name != _profile.name) {
      await _profiles?.saveName(name);
      _showProfile(name: name, photo: photo);
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = switch (_section) {
      AdminSection.live => LiveBoardPage(service: _kitchen, alert: _alert),
      AdminSection.menu => MenuPage(service: _menu),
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
            // Any click lets the browser play the new order sound.
            return Listener(
              onPointerUp: (_) => unawaited(_alert.unlock()),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Sidebar(
                    compact: compact,
                    section: _section,
                    newOrders: _newOrders,
                    account: AccountMenu(
                      profile: _profile,
                      compact: compact,
                      onEditProfile: () => showEditProfile(
                        context,
                        profile: _profile,
                        pickPhoto: widget.pickPhoto,
                        onSave: _saveProfile,
                      ),
                      onChangePhoto: _changePhoto,
                      onSignOut: () =>
                          unawaited(FirebaseAuth.instance.signOut()),
                    ),
                    onSelect: (section) => setState(() => _section = section),
                  ),
                  Expanded(child: page),
                ],
              ),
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
    required this.account,
    required this.onSelect,
  });

  final bool compact;
  final AdminSection section;
  final int newOrders;
  final Widget account;
  final ValueChanged<AdminSection> onSelect;

  @override
  Widget build(BuildContext context) {
    final items = [
      (AdminSection.live, DashboardIcons.liveOrders, 'Live orders'),
      (AdminSection.menu, DashboardIcons.menu, 'Menu'),
      (AdminSection.analytics, DashboardIcons.analytics, 'Sales analytics'),
      (AdminSection.history, DashboardIcons.history, 'Order history'),
    ];
    return Container(
      width: compact ? 84 : 248,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: DashboardColors.line)),
      ),
      padding: EdgeInsets.fromLTRB(
        compact ? 12 : 16,
        compact ? 22 : 24,
        compact ? 12 : 16,
        16,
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
          account,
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
