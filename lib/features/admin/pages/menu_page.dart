import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_notification.dart';
import '../../home/data/sample_menu.dart';
import '../../home/models/menu_item.dart';
import '../../home/services/menu_availability.dart';
import '../../kitchen/widgets/kitchen_order_card.dart';
import '../widgets/dashboard_widgets.dart';

enum MenuFilter { all, available, soldOut }

/// Every menu item with a switch, so the manager can mark it sold out.
class MenuPage extends StatefulWidget {
  const MenuPage({super.key, required this.service});

  final MenuAvailability service;

  @override
  State<MenuPage> createState() => _MenuPageState();
}

class _MenuPageState extends State<MenuPage> {
  late final Stream<Set<String>> _soldOut = widget.service.watch();
  final _search = TextEditingController();
  MenuFilter _filter = MenuFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _switch(MenuItem item, {required bool available}) async {
    try {
      await widget.service.setSoldOut(item.id, !available);
    } catch (_) {
      if (!mounted) return;
      AppNotification.show(
        context,
        message:
            '${item.name} could not be changed. Check your internet '
            'connection and try again.',
        tone: AppNotificationTone.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Set<String>>(
      stream: _soldOut,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const KitchenMessage(
            icon: Icons.cloud_off_outlined,
            title: 'The menu could not load',
            message: 'Check your internet connection and refresh the page.',
          );
        }
        if (!snapshot.hasData) return const Center(child: AppLoader());

        final soldOut = snapshot.data!;
        final query = _search.text.trim().toLowerCase();
        final visible = sampleMenu.where(
          (item) =>
              (query.isEmpty ||
                  '${item.name} ${item.category}'.toLowerCase().contains(
                    query,
                  )) &&
              switch (_filter) {
                MenuFilter.all => true,
                MenuFilter.available => !soldOut.contains(item.id),
                MenuFilter.soldOut => soldOut.contains(item.id),
              },
        );
        final categories = <String, List<MenuItem>>{};
        for (final item in visible) {
          (categories[item.category] ??= []).add(item);
        }
        final soldOutCount = sampleMenu
            .where((item) => soldOut.contains(item.id))
            .length;

        return ListView(
          padding: dashboardPagePadding,
          children: [
            DashboardHeader(
              title: 'Menu',
              subtitle:
                  'Switch an item off when it runs out. Customers see '
                  '“Sold out” straight away.',
              trailing: DashboardSearchField(
                key: const ValueKey('menu-search'),
                controller: _search,
                hint: 'Search the menu',
                onChanged: () => setState(() {}),
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: DashboardSegments<MenuFilter>(
                values: MenuFilter.values,
                selected: _filter,
                label: (filter) => switch (filter) {
                  MenuFilter.all => 'All ${sampleMenu.length}',
                  MenuFilter.available =>
                    'Available ${sampleMenu.length - soldOutCount}',
                  MenuFilter.soldOut => 'Sold out $soldOutCount',
                },
                onSelect: (filter) => setState(() => _filter = filter),
              ),
            ),
            const SizedBox(height: 14),
            if (categories.isEmpty)
              DashboardPanel(
                child: DashboardEmpty(
                  query.isEmpty && _filter == MenuFilter.soldOut
                      ? 'Nothing is sold out. Everything on the menu can be '
                            'ordered.'
                      : 'No menu item matches. Try a different search or '
                            'filter.',
                ),
              ),
            for (final MapEntry(key: name, value: items)
                in categories.entries) ...[
              DashboardPanel(
                title: name,
                gap: 6,
                trailing: Text(
                  countOf(items.length, 'item'),
                  style: const TextStyle(
                    color: DashboardColors.muted,
                    fontSize: 13.5,
                  ),
                ),
                child: _ItemGrid(
                  children: [
                    for (final item in items)
                      _ItemRow(
                        key: ValueKey('menu-item-${item.id}'),
                        item: item,
                        available: !soldOut.contains(item.id),
                        onChanged: (available) =>
                            unawaited(_switch(item, available: available)),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
          ],
        );
      },
    );
  }
}

/// As many equal columns as fit comfortably.
class _ItemGrid extends StatelessWidget {
  const _ItemGrid({required this.children});

  final List<Widget> children;

  static const _gap = 36.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = ((constraints.maxWidth + _gap) / (290 + _gap))
          .floor()
          .clamp(1, 4);
      final width = (constraints.maxWidth - _gap * (columns - 1)) / columns;
      return Wrap(
        spacing: _gap,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    super.key,
    required this.item,
    required this.available,
    required this.onChanged,
  });

  final MenuItem item;
  final bool available;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    const detail = TextStyle(color: DashboardColors.muted, fontSize: 13);
    return SizedBox(
      height: 64,
      child: Row(
        children: [
          Opacity(
            opacity: available ? 1 : .4,
            child: FoodPhoto(menuItemId: item.id, size: 46),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: DashboardColors.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    text: usd(item.price),
                    children: [
                      if (!available)
                        const TextSpan(
                          text: '  Sold out',
                          style: TextStyle(
                            color: DashboardColors.late,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  style: detail,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Semantics(
            label: '${item.name} available',
            child: Switch(
              value: available,
              onChanged: onChanged,
              activeThumbColor: Colors.white,
              activeTrackColor: DashboardColors.green,
              inactiveThumbColor: Colors.white,
              inactiveTrackColor: const Color(0xFFB9AFB2),
              trackOutlineColor: const WidgetStatePropertyAll(
                Colors.transparent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
